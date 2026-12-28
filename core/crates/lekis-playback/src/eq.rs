//! 10 段图形均衡器（GEQ）与发烧友参数均衡器（PEQ，含 AutoEQ `ParametricEQ.txt` 导入，PLY-04）。
//!
//! 只在**共享输出链路**启用：解码线程把样本转换成设备格式之后、写进环形缓冲之前
//! 依次经过 10 段图形均衡器（启用时）与最多 32 段任意参数双二阶滤波器组（启用时）。
//! 比特完美独占链路完全绕过本模块，样本位模式保持不变。
//!
//! - 10 段图形均衡器：31 / 62 / 125 / 250 / 500 / 1k / 2k / 4k / 8k / 16k Hz，每段 -12..=+12 dB；
//! - 参数均衡器（PEQ）：支持 Peaking（PK）、LowShelf（LS/LSC）、HighShelf（HS/HSC）、
//!   LowPass（LP/LPQ）、HighPass（HP/HPQ），任意中心频率 / 增益 / Q 值，兼容标准 AutoEQ 文本；
//! - 参数更新通过 [`EqControl`] 的无锁原子量 + seqlock 传到解码线程，运行中修改零锁零分配即时生效；
//! - 参数变化按块做一阶平滑，滤波器历史在旁路 / seek 时清空，避免爆音；
//! - 输出非有限值会替换成 0，并限制在安全幅度内，防止 NaN / Inf 扩散。

use lekis_types::{ErrorCode, LekisError, Result};
use std::sync::atomic::{fence, AtomicBool, AtomicU32, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};

/// 图形均衡器频段数。
pub const BAND_COUNT: usize = 10;

/// 参数均衡器最大滤波器段数（覆盖所有常见 AutoEQ 10–15 段与高阶耳机补偿曲线）。
pub const MAX_PEQ_FILTERS: usize = 32;

/// 10 段中心频率（Hz）。
pub const BAND_FREQUENCIES_HZ: [f32; BAND_COUNT] = [
    31.0, 62.0, 125.0, 250.0, 500.0, 1_000.0, 2_000.0, 4_000.0, 8_000.0, 16_000.0,
];

/// 图形均衡器每段允许的最小增益（dB）。
pub const MIN_GAIN_DB: f32 = -12.0;

/// 图形均衡器每段允许的最大增益（dB）。
pub const MAX_GAIN_DB: f32 = 12.0;

/// 参数均衡器每段允许的最小增益（dB）。
pub const MIN_PEQ_GAIN_DB: f32 = -24.0;

/// 参数均衡器每段允许的最大增益（dB）。
pub const MAX_PEQ_GAIN_DB: f32 = 24.0;

/// 默认 peaking 滤波器的 Q 值。10 段按倍频程排列，Q=1 时相邻频段有适量重叠。
pub const DEFAULT_Q: f32 = 1.0;

/// 输出安全上限。正常音频在 ±1 以内，这里只用于兜底拦住滤波后的异常值。
const SAFETY_LIMIT: f32 = 16.0;

/// 每个解码块的参数平滑比例。0.35 大约 10~20 个块收敛，听感上不会有台阶。
const SMOOTHING: f32 = 0.35;

/// 把图形均衡器增益限制到合法范围；NaN / Inf 归零。
pub fn clamp_gain_db(db: f32) -> f32 {
    if db.is_finite() {
        db.clamp(MIN_GAIN_DB, MAX_GAIN_DB)
    } else {
        0.0
    }
}

/// 把参数均衡器增益限制到合法范围（`-24..=+24 dB`）；NaN / Inf 归零。
pub fn clamp_peq_gain_db(db: f32) -> f32 {
    if db.is_finite() {
        db.clamp(MIN_PEQ_GAIN_DB, MAX_PEQ_GAIN_DB)
    } else {
        0.0
    }
}

/// 一份完整的 10 段图形均衡器设置。
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct EqSettings {
    /// 是否启用。关闭时 DSP 只做一次原子读取，不遍历样本。
    pub enabled: bool,
    /// 全局前级增益（dB）。
    pub preamp_db: f32,
    /// 10 段增益（dB）。
    pub bands_db: [f32; BAND_COUNT],
}

impl Default for EqSettings {
    fn default() -> Self {
        Self::flat()
    }
}

impl EqSettings {
    /// 平直曲线：全部 0 dB，默认关闭。
    pub fn flat() -> Self {
        Self {
            enabled: false,
            preamp_db: 0.0,
            bands_db: [0.0; BAND_COUNT],
        }
    }

    /// 从任意长度的增益切片构造；缺的段补 0，多的忽略，并做范围钳制。
    pub fn new(enabled: bool, preamp_db: f32, bands_db: &[f32]) -> Self {
        let mut bands = [0.0f32; BAND_COUNT];
        for (slot, value) in bands.iter_mut().zip(bands_db.iter().copied()) {
            *slot = clamp_gain_db(value);
        }
        Self {
            enabled,
            preamp_db: clamp_gain_db(preamp_db),
            bands_db: bands,
        }
    }

    /// 再钳制一次，保证从设置文件 / FFI 进来的值都安全。
    pub fn sanitized(self) -> Self {
        let mut bands = [0.0f32; BAND_COUNT];
        for (slot, value) in bands.iter_mut().zip(self.bands_db.iter().copied()) {
            *slot = clamp_gain_db(value);
        }
        Self {
            enabled: self.enabled,
            preamp_db: clamp_gain_db(self.preamp_db),
            bands_db: bands,
        }
    }

    /// 曲线是否完全平直（preamp 也是 0 dB）。
    pub fn is_flat(&self) -> bool {
        self.preamp_db.abs() < f32::EPSILON
            && self.bands_db.iter().all(|gain| gain.abs() < f32::EPSILON)
    }
}

/// 参数均衡器（PEQ）双二阶滤波器类型。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum PeqFilterKind {
    /// 峰值滤波器（PK / PEQ）。
    Peaking = 0,
    /// 低频搁架滤波器（LS / LSC）。
    LowShelf = 1,
    /// 高频搁架滤波器（HS / HSC）。
    HighShelf = 2,
    /// 低通滤波器（LP / LPQ）。
    LowPass = 3,
    /// 高通滤波器（HP / HPQ）。
    HighPass = 4,
}

impl PeqFilterKind {
    fn from_u8(v: u8) -> Self {
        match v {
            1 => Self::LowShelf,
            2 => Self::HighShelf,
            3 => Self::LowPass,
            4 => Self::HighPass,
            _ => Self::Peaking,
        }
    }
}

/// 单段参数均衡器滤波器定义。
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct PeqFilter {
    /// 本段是否启用。
    pub enabled: bool,
    /// 滤波器拓扑类型。
    pub kind: PeqFilterKind,
    /// 中心 / 截止频率（Hz，`10.0..=24000.0`）。
    pub frequency_hz: f32,
    /// 增益（dB，`-24.0..=+24.0`；低通 / 高通忽略该值）。
    pub gain_db: f32,
    /// 品质因数 Q（`0.1..=20.0`）。
    pub q: f32,
}

impl Default for PeqFilter {
    fn default() -> Self {
        Self {
            enabled: false,
            kind: PeqFilterKind::Peaking,
            frequency_hz: 1_000.0,
            gain_db: 0.0,
            q: DEFAULT_Q,
        }
    }
}

impl PeqFilter {
    /// 钳制所有参数到安全有限范围。
    pub fn sanitized(self) -> Self {
        let frequency_hz = if self.frequency_hz.is_finite() {
            self.frequency_hz.clamp(10.0, 24_000.0)
        } else {
            1_000.0
        };
        let gain_db = clamp_peq_gain_db(self.gain_db);
        let q = if self.q.is_finite() {
            self.q.clamp(0.1, 20.0)
        } else {
            DEFAULT_Q
        };
        Self {
            enabled: self.enabled,
            kind: self.kind,
            frequency_hz,
            gain_db,
            q,
        }
    }
}

/// 完整的参数均衡器（PEQ）配置。
#[derive(Debug, Clone, PartialEq)]
pub struct PeqSettings {
    /// 是否启用 PEQ 滤波器组。
    pub enabled: bool,
    /// PEQ 前级增益（dB，`-24.0..=+24.0`）。
    pub preamp_db: f32,
    /// 任意参数滤波器列表（最多 [`MAX_PEQ_FILTERS`] 段）。
    pub filters: Vec<PeqFilter>,
}

impl Default for PeqSettings {
    fn default() -> Self {
        Self {
            enabled: false,
            preamp_db: 0.0,
            filters: Vec::new(),
        }
    }
}

impl PeqSettings {
    /// 钳制所有字段并截断到 [`MAX_PEQ_FILTERS`] 段。
    pub fn sanitized(mut self) -> Self {
        self.preamp_db = clamp_peq_gain_db(self.preamp_db);
        self.filters.truncate(MAX_PEQ_FILTERS);
        for f in &mut self.filters {
            *f = f.sanitized();
        }
        self
    }
}

/// 解析标准 AutoEQ / EqualizerAPO `ParametricEQ.txt` 文本为 [`PeqSettings`]。
///
/// 支持的典型格式：
/// ```text
/// Preamp: -6.2 dB
/// Filter 1: ON LSC Fc 105 Hz Gain 4.1 dB Q 0.70
/// Filter 2: ON PK Fc 2400 Hz Gain -3.5 dB Q 2.10
/// Filter 3: ON HSC Fc 10000 Hz Gain 2.0 dB Q 0.71
/// Filter 4: OFF LPQ Fc 18000 Hz Q 0.7071
/// ```
/// 忽略 `#` 注释行与空行，支持 `PK`/`PEQ`/`LS`/`LSC`/`HS`/`HSC`/`LP`/`LPQ`/`HP`/`HPQ`。
pub fn parse_autoeq_parametric_eq(text: &str) -> Result<PeqSettings> {
    let mut preamp_db = 0.0f32;
    let mut filters = Vec::new();
    let mut saw_preamp = false;

    for raw_line in text.lines() {
        let line = raw_line.split('#').next().unwrap_or("").trim();
        if line.is_empty() {
            continue;
        }
        let lower = line.to_ascii_lowercase();
        if lower.starts_with("preamp:") {
            let rest = line[7..].trim();
            if let Some(val) = rest.split_whitespace().next().and_then(parse_f32_flexible) {
                preamp_db = clamp_peq_gain_db(val);
                saw_preamp = true;
            }
            continue;
        }
        if lower.starts_with("filter") {
            let Some((_, body)) = line.split_once(':') else {
                continue;
            };
            let tokens: Vec<&str> = body.split_whitespace().collect();
            if tokens.len() < 4 {
                continue;
            }
            let mut idx = 0usize;
            let enabled = match tokens[idx].to_ascii_uppercase().as_str() {
                "ON" => {
                    idx += 1;
                    true
                }
                "OFF" => {
                    idx += 1;
                    false
                }
                _ => true,
            };
            if idx >= tokens.len() {
                continue;
            }
            let kind_tok = tokens[idx].to_ascii_uppercase();
            let Some(kind) = parse_filter_kind(&kind_tok) else {
                continue;
            };
            idx += 1;

            let mut freq_hz: Option<f32> = None;
            let mut gain_db = 0.0f32;
            let mut q = match kind {
                PeqFilterKind::Peaking => DEFAULT_Q,
                _ => std::f32::consts::FRAC_1_SQRT_2,
            };

            while idx < tokens.len() {
                let key = tokens[idx].to_ascii_uppercase();
                match key.as_str() {
                    "FC" => {
                        if let Some(v) = tokens.get(idx + 1).and_then(|s| parse_f32_flexible(s)) {
                            freq_hz = Some(v);
                            idx += 2;
                            if tokens
                                .get(idx)
                                .is_some_and(|u| u.eq_ignore_ascii_case("hz"))
                            {
                                idx += 1;
                            }
                            continue;
                        }
                    }
                    "GAIN" => {
                        if let Some(v) = tokens.get(idx + 1).and_then(|s| parse_f32_flexible(s)) {
                            gain_db = v;
                            idx += 2;
                            if tokens
                                .get(idx)
                                .is_some_and(|u| u.eq_ignore_ascii_case("db"))
                            {
                                idx += 1;
                            }
                            continue;
                        }
                    }
                    "Q" => {
                        if let Some(v) = tokens.get(idx + 1).and_then(|s| parse_f32_flexible(s)) {
                            q = v;
                            idx += 2;
                            continue;
                        }
                    }
                    _ => {}
                }
                idx += 1;
            }

            if let Some(frequency_hz) = freq_hz {
                if filters.len() < MAX_PEQ_FILTERS {
                    filters.push(
                        PeqFilter {
                            enabled,
                            kind,
                            frequency_hz,
                            gain_db,
                            q,
                        }
                        .sanitized(),
                    );
                }
            }
        }
    }

    if filters.is_empty() && !saw_preamp {
        return Err(LekisError::new(
            ErrorCode::InvalidArgument,
            "no valid AutoEQ Preamp or Filter entries found",
        ));
    }

    Ok(PeqSettings {
        enabled: true,
        preamp_db,
        filters,
    }
    .sanitized())
}

fn parse_filter_kind(token: &str) -> Option<PeqFilterKind> {
    match token {
        "PK" | "PEQ" | "PEAKING" => Some(PeqFilterKind::Peaking),
        "LS" | "LSC" | "LOWSHELF" | "LOW_SHELF" => Some(PeqFilterKind::LowShelf),
        "HS" | "HSC" | "HIGHSHELF" | "HIGH_SHELF" => Some(PeqFilterKind::HighShelf),
        "LP" | "LPQ" | "LOWPASS" | "LOW_PASS" => Some(PeqFilterKind::LowPass),
        "HP" | "HPQ" | "HIGHPASS" | "HIGH_PASS" => Some(PeqFilterKind::HighPass),
        _ => None,
    }
}

fn parse_f32_flexible(raw: &str) -> Option<f32> {
    let trimmed = raw
        .trim()
        .trim_end_matches(|c: char| c.is_ascii_alphabetic())
        .replace(',', ".");
    trimmed.parse::<f32>().ok().filter(|v| v.is_finite())
}

/// 单个 PEQ 滤波器的原子槽（无锁跨线程传递）。
#[derive(Debug)]
struct AtomicPeqSlot {
    /// bit 0 = enabled, bits 1..4 = kind
    flags: AtomicU32,
    freq_bits: AtomicU32,
    gain_bits: AtomicU32,
    q_bits: AtomicU32,
}

impl AtomicPeqSlot {
    fn new() -> Self {
        let def = PeqFilter::default();
        Self {
            flags: AtomicU32::new(pack_flags(def.enabled, def.kind)),
            freq_bits: AtomicU32::new(def.frequency_hz.to_bits()),
            gain_bits: AtomicU32::new(def.gain_db.to_bits()),
            q_bits: AtomicU32::new(def.q.to_bits()),
        }
    }

    fn store(&self, filter: PeqFilter) {
        let f = filter.sanitized();
        self.flags
            .store(pack_flags(f.enabled, f.kind), Ordering::Relaxed);
        self.freq_bits
            .store(f.frequency_hz.to_bits(), Ordering::Relaxed);
        self.gain_bits.store(f.gain_db.to_bits(), Ordering::Relaxed);
        self.q_bits.store(f.q.to_bits(), Ordering::Relaxed);
    }

    fn load(&self) -> PeqFilter {
        let flags = self.flags.load(Ordering::Relaxed);
        PeqFilter {
            enabled: (flags & 1) != 0,
            kind: PeqFilterKind::from_u8(((flags >> 1) & 0x7) as u8),
            frequency_hz: f32::from_bits(self.freq_bits.load(Ordering::Relaxed)),
            gain_db: f32::from_bits(self.gain_bits.load(Ordering::Relaxed)),
            q: f32::from_bits(self.q_bits.load(Ordering::Relaxed)),
        }
        .sanitized()
    }
}

fn pack_flags(enabled: bool, kind: PeqFilterKind) -> u32 {
    u32::from(enabled) | ((kind as u32) << 1)
}

/// 跨线程共享的均衡器参数（同时承载 10 段 GEQ 与最多 32 段 PEQ）。
///
/// 引擎 / 设置线程写，解码线程每个块读一次。
///
/// 采用 seqlock：写者之间用 `write_lock` 串行化（只在控制线程上加锁），
/// 写入前把 `generation` 置为奇数、写完后再置为偶数；读者（音频线程）完全无锁，
/// 只在读到奇数或前后版本不一致时重试，因此永远不会看到撕裂的 GEQ / PEQ 组合。
#[derive(Debug)]
pub struct EqControl {
    enabled: AtomicBool,
    preamp_bits: AtomicU32,
    bands_bits: [AtomicU32; BAND_COUNT],
    peq_enabled: AtomicBool,
    peq_preamp_bits: AtomicU32,
    peq_len: AtomicUsize,
    peq_slots: [AtomicPeqSlot; MAX_PEQ_FILTERS],
    /// seqlock 版本号：奇数 = 写入进行中，偶数 = 稳定。
    generation: AtomicU64,
    /// 串行化写者；读者从不获取。
    write_lock: Mutex<()>,
}

impl Default for EqControl {
    fn default() -> Self {
        Self::new(EqSettings::flat())
    }
}

impl EqControl {
    /// 用初始 10 段图形均衡器设置创建（PEQ 默认关闭）。
    pub fn new(settings: EqSettings) -> Self {
        let settings = settings.sanitized();
        let bands_bits = std::array::from_fn(|i| AtomicU32::new(settings.bands_db[i].to_bits()));
        let peq_slots = std::array::from_fn(|_| AtomicPeqSlot::new());
        Self {
            enabled: AtomicBool::new(settings.enabled),
            preamp_bits: AtomicU32::new(settings.preamp_db.to_bits()),
            bands_bits,
            peq_enabled: AtomicBool::new(false),
            peq_preamp_bits: AtomicU32::new(0.0f32.to_bits()),
            peq_len: AtomicUsize::new(0),
            peq_slots,
            generation: AtomicU64::new(0),
            write_lock: Mutex::new(()),
        }
    }

    /// 开始一次写入：获取写锁，并把版本号推进到奇数。
    ///
    /// 返回的守卫必须传给 [`Self::end_write`]。
    fn begin_write(&self) -> MutexGuard<'_, ()> {
        let guard = self
            .write_lock
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let prev = self.generation.fetch_add(1, Ordering::Relaxed);
        debug_assert!(prev & 1 == 0, "EqControl seqlock writer re-entered");
        // 保证奇数版本号先于随后的字段写入对读者可见。
        fence(Ordering::Release);
        guard
    }

    /// 结束写入：把版本号推进回偶数（Release 发布全部字段写入），再释放写锁。
    fn end_write(&self, guard: MutexGuard<'_, ()>) {
        self.generation.fetch_add(1, Ordering::Release);
        drop(guard);
    }

    /// 无锁一致性读取：`read` 闭包只能做 `Relaxed` 原子读，可能被重复调用。
    #[inline]
    fn read_consistent<T>(&self, mut read: impl FnMut() -> T) -> T {
        loop {
            let before = self.generation.load(Ordering::Acquire);
            if before & 1 != 0 {
                std::hint::spin_loop();
                continue;
            }
            let value = read();
            // 防止上面的 Relaxed 字段读取被重排到 `after` 之后（ARM64）。
            fence(Ordering::Acquire);
            let after = self.generation.load(Ordering::Relaxed);
            if before == after {
                return value;
            }
            std::hint::spin_loop();
        }
    }

    /// 写入新的 10 段图形均衡器设置；正在播放的会话会在下一个解码块看到新参数。
    pub fn set(&self, settings: EqSettings) {
        let settings = settings.sanitized();
        let guard = self.begin_write();
        for (atom, value) in self.bands_bits.iter().zip(settings.bands_db.iter()) {
            atom.store(value.to_bits(), Ordering::Relaxed);
        }
        self.preamp_bits
            .store(settings.preamp_db.to_bits(), Ordering::Relaxed);
        self.enabled.store(settings.enabled, Ordering::Relaxed);
        self.end_write(guard);
    }

    /// 写入新的参数均衡器（PEQ）设置；正在播放的会话在下一个解码块即时生效。
    pub fn set_peq(&self, settings: &PeqSettings) {
        let clean = settings.clone().sanitized();
        let count = clean.filters.len().min(MAX_PEQ_FILTERS);
        let guard = self.begin_write();
        for (slot, filter) in self.peq_slots.iter().zip(clean.filters.iter()) {
            slot.store(*filter);
        }
        self.peq_len.store(count, Ordering::Relaxed);
        self.peq_preamp_bits
            .store(clean.preamp_db.to_bits(), Ordering::Relaxed);
        self.peq_enabled.store(clean.enabled, Ordering::Relaxed);
        self.end_write(guard);
    }

    /// 当前 10 段图形均衡器设置（诊断 / 设置页回读用）。
    pub fn settings(&self) -> EqSettings {
        let (enabled, preamp_db, bands_db) = self.read_consistent(|| {
            let bands_db: [f32; BAND_COUNT] =
                std::array::from_fn(|i| f32::from_bits(self.bands_bits[i].load(Ordering::Relaxed)));
            let preamp_db = f32::from_bits(self.preamp_bits.load(Ordering::Relaxed));
            let enabled = self.enabled.load(Ordering::Relaxed);
            (enabled, preamp_db, bands_db)
        });
        EqSettings {
            enabled,
            preamp_db: clamp_gain_db(preamp_db),
            bands_db,
        }
        .sanitized()
    }

    /// 当前参数均衡器（PEQ）设置快照。
    pub fn peq_settings(&self) -> PeqSettings {
        let mut defs = [PeqFilter::default(); MAX_PEQ_FILTERS];
        let (enabled, preamp_db, len) = self.load_peq_into(&mut defs);
        PeqSettings {
            enabled,
            preamp_db,
            filters: defs[..len].to_vec(),
        }
    }

    /// 在解码线程无分配地读取 PEQ 快照到固定数组。
    fn load_peq_into(&self, out: &mut [PeqFilter; MAX_PEQ_FILTERS]) -> (bool, f32, usize) {
        self.read_consistent(|| {
            let enabled = self.peq_enabled.load(Ordering::Relaxed);
            let preamp_db =
                clamp_peq_gain_db(f32::from_bits(self.peq_preamp_bits.load(Ordering::Relaxed)));
            let len = self.peq_len.load(Ordering::Relaxed).min(MAX_PEQ_FILTERS);
            for (slot, dst) in self.peq_slots.iter().zip(out.iter_mut()).take(len) {
                *dst = slot.load();
            }
            (enabled, preamp_db, len)
        })
    }

    /// 已配置的 PEQ 段数（不论启用与否）。
    pub fn peq_band_count(&self) -> usize {
        self.read_consistent(|| self.peq_len.load(Ordering::Relaxed).min(MAX_PEQ_FILTERS))
    }

    /// 已启用的 PEQ 滤波器段数（无锁一致性读取）。
    pub fn peq_active_band_count(&self) -> usize {
        self.read_consistent(|| {
            let len = self.peq_len.load(Ordering::Relaxed).min(MAX_PEQ_FILTERS);
            self.peq_slots
                .iter()
                .take(len)
                .filter(|slot| (slot.flags.load(Ordering::Relaxed) & 1) != 0)
                .count()
        })
    }

    /// 10 段图形均衡器是否启用。
    pub fn enabled(&self) -> bool {
        self.enabled.load(Ordering::Relaxed)
    }

    /// 参数均衡器（PEQ）是否启用。
    pub fn peq_enabled(&self) -> bool {
        self.peq_enabled.load(Ordering::Relaxed)
    }

    /// 任意均衡器（GEQ 或 PEQ）是否处于开启状态。
    pub fn any_enabled(&self) -> bool {
        self.enabled() || self.peq_enabled()
    }

    /// 参数版本号；变化后 DSP 需要重建系数。
    pub fn generation(&self) -> u64 {
        self.generation.load(Ordering::Acquire)
    }
}

/// 单个双二阶滤波器（Direct Form II Transposed，全 `f64` 系数与状态）。
///
/// 在 192–384 kHz 等高采样率（如 Android USB HAL 默认共享率）下，低频（10–31 Hz）
/// biquad 极点极度贴近单位圆，`f32` 量化会导致 Jury 稳定性违约（指数振荡）或
/// `cos(w0) == 1.0f32`（LowPass 完全静音）；使用 `f64` 系数与状态可彻底消除该问题。
#[derive(Debug, Clone, Copy)]
struct Biquad {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    z1: f64,
    z2: f64,
}

impl Biquad {
    const IDENTITY: Self = Self {
        b0: 1.0,
        b1: 0.0,
        b2: 0.0,
        a1: 0.0,
        a2: 0.0,
        z1: 0.0,
        z2: 0.0,
    };

    fn from_normalized(b0: f64, b1: f64, b2: f64, a0: f64, a1: f64, a2: f64) -> Self {
        if !a0.is_finite() || a0.abs() < f64::MIN_POSITIVE {
            return Self::IDENTITY;
        }
        let c = [b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0];
        let a1_n = c[3];
        let a2_n = c[4];
        // Jury 二阶稳定性充要条件：|a2| < 1 && 1 + a1 + a2 > 0 && 1 - a1 + a2 > 0。
        let stable = a2_n.abs() < 1.0 && (1.0 + a1_n + a2_n) > 0.0 && (1.0 - a1_n + a2_n) > 0.0;
        if c.iter().all(|v| v.is_finite()) && stable {
            Self {
                b0: c[0],
                b1: c[1],
                b2: c[2],
                a1: a1_n,
                a2: a2_n,
                z1: 0.0,
                z2: 0.0,
            }
        } else {
            Self::IDENTITY
        }
    }

    fn from_peq(sample_rate: u32, filter: PeqFilter) -> Self {
        if !filter.enabled {
            return Self::IDENTITY;
        }
        match filter.kind {
            PeqFilterKind::Peaking => {
                Self::peaking(sample_rate, filter.frequency_hz, filter.q, filter.gain_db)
            }
            PeqFilterKind::LowShelf => {
                Self::low_shelf(sample_rate, filter.frequency_hz, filter.q, filter.gain_db)
            }
            PeqFilterKind::HighShelf => {
                Self::high_shelf(sample_rate, filter.frequency_hz, filter.q, filter.gain_db)
            }
            PeqFilterKind::LowPass => Self::low_pass(sample_rate, filter.frequency_hz, filter.q),
            PeqFilterKind::HighPass => Self::high_pass(sample_rate, filter.frequency_hz, filter.q),
        }
    }

    /// RBJ cookbook peaking EQ。频率非法 / 非有限参数时返回直通。
    fn peaking(sample_rate: u32, frequency: f32, q: f32, gain_db: f32) -> Self {
        let rate = f64::from(sample_rate.max(8_000));
        let frequency = f64::from(frequency);
        let q = f64::from(q);
        let gain_db = f64::from(gain_db);
        if !frequency.is_finite()
            || frequency <= 0.0
            || frequency >= rate * 0.49
            || !gain_db.is_finite()
            || gain_db.abs() < 1e-6
            || !q.is_finite()
            || q <= 0.0
        {
            return Self::IDENTITY;
        }
        let a = 10f64.powf(gain_db / 40.0);
        let w0 = 2.0 * std::f64::consts::PI * frequency / rate;
        let cos_w0 = w0.cos();
        let sin_w0 = w0.sin();
        let alpha = sin_w0 / (2.0 * q);
        Self::from_normalized(
            1.0 + alpha * a,
            -2.0 * cos_w0,
            1.0 - alpha * a,
            1.0 + alpha / a,
            -2.0 * cos_w0,
            1.0 - alpha / a,
        )
    }

    /// RBJ cookbook low-shelf filter。
    fn low_shelf(sample_rate: u32, frequency: f32, q: f32, gain_db: f32) -> Self {
        let rate = f64::from(sample_rate.max(8_000));
        let frequency = f64::from(frequency);
        let q = f64::from(q);
        let gain_db = f64::from(gain_db);
        if !frequency.is_finite()
            || frequency <= 0.0
            || frequency >= rate * 0.49
            || !gain_db.is_finite()
            || gain_db.abs() < 1e-6
            || !q.is_finite()
            || q <= 0.0
        {
            return Self::IDENTITY;
        }
        let a = 10f64.powf(gain_db / 40.0);
        let w0 = 2.0 * std::f64::consts::PI * frequency / rate;
        let cos_w0 = w0.cos();
        let sin_w0 = w0.sin();
        let alpha = sin_w0 / (2.0 * q);
        let two_sqrt_a_alpha = 2.0 * a.sqrt() * alpha;
        Self::from_normalized(
            a * ((a + 1.0) - (a - 1.0) * cos_w0 + two_sqrt_a_alpha),
            2.0 * a * ((a - 1.0) - (a + 1.0) * cos_w0),
            a * ((a + 1.0) - (a - 1.0) * cos_w0 - two_sqrt_a_alpha),
            (a + 1.0) + (a - 1.0) * cos_w0 + two_sqrt_a_alpha,
            -2.0 * ((a - 1.0) + (a + 1.0) * cos_w0),
            (a + 1.0) + (a - 1.0) * cos_w0 - two_sqrt_a_alpha,
        )
    }

    /// RBJ cookbook high-shelf filter。
    fn high_shelf(sample_rate: u32, frequency: f32, q: f32, gain_db: f32) -> Self {
        let rate = f64::from(sample_rate.max(8_000));
        let frequency = f64::from(frequency);
        let q = f64::from(q);
        let gain_db = f64::from(gain_db);
        if !frequency.is_finite()
            || frequency <= 0.0
            || frequency >= rate * 0.49
            || !gain_db.is_finite()
            || gain_db.abs() < 1e-6
            || !q.is_finite()
            || q <= 0.0
        {
            return Self::IDENTITY;
        }
        let a = 10f64.powf(gain_db / 40.0);
        let w0 = 2.0 * std::f64::consts::PI * frequency / rate;
        let cos_w0 = w0.cos();
        let sin_w0 = w0.sin();
        let alpha = sin_w0 / (2.0 * q);
        let two_sqrt_a_alpha = 2.0 * a.sqrt() * alpha;
        Self::from_normalized(
            a * ((a + 1.0) + (a - 1.0) * cos_w0 + two_sqrt_a_alpha),
            -2.0 * a * ((a - 1.0) + (a + 1.0) * cos_w0),
            a * ((a + 1.0) + (a - 1.0) * cos_w0 - two_sqrt_a_alpha),
            (a + 1.0) - (a - 1.0) * cos_w0 + two_sqrt_a_alpha,
            2.0 * ((a - 1.0) - (a + 1.0) * cos_w0),
            (a + 1.0) - (a - 1.0) * cos_w0 - two_sqrt_a_alpha,
        )
    }

    /// RBJ cookbook 2nd-order low-pass filter。
    fn low_pass(sample_rate: u32, frequency: f32, q: f32) -> Self {
        let rate = f64::from(sample_rate.max(8_000));
        let frequency = f64::from(frequency);
        let q = f64::from(q);
        if !frequency.is_finite()
            || frequency <= 0.0
            || frequency >= rate * 0.49
            || !q.is_finite()
            || q <= 0.0
        {
            return Self::IDENTITY;
        }
        let w0 = 2.0 * std::f64::consts::PI * frequency / rate;
        let cos_w0 = w0.cos();
        // 使用半角恒等式 `1 - cos(w0) = 2 * sin^2(w0 / 2)` 避免超高采样率低频处相消误差。
        let sin_half = (w0 * 0.5).sin();
        let one_minus_cos = 2.0 * sin_half * sin_half;
        let alpha = w0.sin() / (2.0 * q);
        Self::from_normalized(
            one_minus_cos * 0.5,
            one_minus_cos,
            one_minus_cos * 0.5,
            1.0 + alpha,
            -2.0 * cos_w0,
            1.0 - alpha,
        )
    }

    /// RBJ cookbook 2nd-order high-pass filter。
    fn high_pass(sample_rate: u32, frequency: f32, q: f32) -> Self {
        let rate = f64::from(sample_rate.max(8_000));
        let frequency = f64::from(frequency);
        let q = f64::from(q);
        if !frequency.is_finite()
            || frequency <= 0.0
            || frequency >= rate * 0.49
            || !q.is_finite()
            || q <= 0.0
        {
            return Self::IDENTITY;
        }
        let w0 = 2.0 * std::f64::consts::PI * frequency / rate;
        let cos_w0 = w0.cos();
        let cos_half = (w0 * 0.5).cos();
        let one_plus_cos = 2.0 * cos_half * cos_half;
        let alpha = w0.sin() / (2.0 * q);
        Self::from_normalized(
            one_plus_cos * 0.5,
            -one_plus_cos,
            one_plus_cos * 0.5,
            1.0 + alpha,
            -2.0 * cos_w0,
            1.0 - alpha,
        )
    }

    #[inline]
    fn copy_coeffs_from(&mut self, other: Biquad) {
        self.b0 = other.b0;
        self.b1 = other.b1;
        self.b2 = other.b2;
        self.a1 = other.a1;
        self.a2 = other.a2;
    }

    #[inline]
    fn process(&mut self, x: f64) -> f64 {
        let y = self.b0.mul_add(x, self.z1);
        self.z1 = self.b1.mul_add(x, self.z2 - self.a1 * y);
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }

    fn reset(&mut self) {
        self.z1 = 0.0;
        self.z2 = 0.0;
    }
}

/// 解码线程里的综合均衡器节点（10 段 GEQ + 最多 32 段任意参数 PEQ）。
///
/// `process` 全程不分配、不加锁，只做浮点运算。两者均关闭时只读原子量并立即返回。
pub struct ParametricEq {
    control: Arc<EqControl>,
    sample_rate: u32,
    channels: usize,
    /// 每个声道一组 10 个 GEQ biquad；系数相同，状态独立。
    filters: Vec<Biquad>,
    /// 每个声道一组最多 32 个 PEQ biquad（构造时预分配，运行期零堆分配）。
    peq_biquads: Vec<Biquad>,
    generation: u64,
    // GEQ 状态
    target_preamp: f32,
    current_preamp: f32,
    target_gains: [f32; BAND_COUNT],
    current_gains: [f32; BAND_COUNT],
    smoothing: bool,
    active: bool,
    ran_once: bool,
    // PEQ 状态
    peq_active: bool,
    peq_preamp: f32,
    peq_count: usize,
    peq_defs: [PeqFilter; MAX_PEQ_FILTERS],
}

impl ParametricEq {
    /// 按输出采样率和声道数创建。`channels` 为 0 时按 1 处理。
    pub fn new(control: Arc<EqControl>, sample_rate: u32, channels: u16) -> Self {
        let channels = usize::from(channels.max(1));
        let settings = control.settings();
        let mut peq_defs = [PeqFilter::default(); MAX_PEQ_FILTERS];
        let (peq_enabled, peq_preamp, peq_count) = control.load_peq_into(&mut peq_defs);
        let mut eq = Self {
            control,
            sample_rate: sample_rate.max(8_000),
            channels,
            filters: vec![Biquad::IDENTITY; channels * BAND_COUNT],
            peq_biquads: vec![Biquad::IDENTITY; channels * MAX_PEQ_FILTERS],
            generation: 0,
            target_preamp: settings.preamp_db,
            current_preamp: settings.preamp_db,
            target_gains: settings.bands_db,
            current_gains: settings.bands_db,
            smoothing: false,
            active: false,
            ran_once: false,
            peq_active: peq_enabled,
            peq_preamp,
            peq_count,
            peq_defs,
        };
        eq.rebuild();
        eq.rebuild_peq();
        eq
    }

    /// 当前使用的采样率（测试 / 诊断用）。
    pub fn sample_rate(&self) -> u32 {
        self.sample_rate
    }

    /// 切换采样率并立即重建 GEQ 与 PEQ 系数，同时清空滤波器历史。
    pub fn set_sample_rate(&mut self, sample_rate: u32) {
        let sample_rate = sample_rate.max(8_000);
        if sample_rate == self.sample_rate {
            return;
        }
        self.sample_rate = sample_rate;
        self.rebuild();
        self.rebuild_peq();
        self.reset_filters();
    }

    /// 清空全部滤波器历史（seek / flush / 旁路时调用），系数不变。
    pub fn reset(&mut self) {
        self.reset_filters();
    }

    /// 原地处理一块交错样本（零分配、零锁）。
    pub fn process(&mut self, samples: &mut [f32], channels: u16) {
        let first_block = !self.ran_once;
        self.ran_once = true;

        let geq_on = self.control.enabled();
        let peq_on = self.control.peq_enabled();
        if !geq_on && !peq_on {
            if self.active || self.peq_active {
                self.reset_filters();
                self.active = false;
                self.peq_active = false;
            }
            return;
        }

        let current_gen = self.control.generation();
        let gen_changed = current_gen != self.generation;

        // 1) 同步 GEQ 状态
        if !geq_on {
            if self.active {
                self.reset_geq_filters();
                self.active = false;
            }
        } else if !self.active {
            self.active = true;
            let settings = self.control.settings();
            self.target_preamp = settings.preamp_db;
            self.target_gains = settings.bands_db;
            if !first_block {
                self.current_preamp = 0.0;
                self.current_gains = [0.0; BAND_COUNT];
                self.smoothing = true;
            } else {
                self.current_preamp = settings.preamp_db;
                self.current_gains = settings.bands_db;
                self.smoothing = false;
            }
            self.rebuild();
            self.reset_geq_filters();
        } else if gen_changed {
            let settings = self.control.settings();
            self.target_preamp = settings.preamp_db;
            self.target_gains = settings.bands_db;
            self.smoothing = true;
        }

        // 2) 同步 PEQ 状态
        if !peq_on {
            if self.peq_active {
                self.reset_peq_filters();
                self.peq_active = false;
            }
        } else if !self.peq_active || gen_changed || first_block {
            let was_active = self.peq_active;
            let prev_defs = self.peq_defs;
            let prev_count = self.peq_count;
            let (en, preamp, count) = self.control.load_peq_into(&mut self.peq_defs);
            self.peq_active = en;
            self.peq_preamp = preamp;
            self.peq_count = count;
            if !was_active {
                self.rebuild_peq();
                self.reset_peq_filters();
            } else {
                self.rebuild_peq_with_prev(&prev_defs, prev_count);
            }
        }
        self.generation = current_gen;

        if self.active && self.smoothing && !self.smooth_towards_targets() {
            self.smoothing = false;
        }

        let geq_run = self.active
            && !(self.current_preamp.abs() < 1e-5
                && self.current_gains.iter().all(|g| g.abs() < 1e-5));
        if self.active && !geq_run {
            self.reset_geq_filters();
        }

        let peq_run = self.peq_active
            && (self.peq_preamp.abs() >= 1e-5
                || self.peq_defs[..self.peq_count].iter().any(|f| f.enabled));
        if self.peq_active && !peq_run {
            self.reset_peq_filters();
        }

        if !geq_run && !peq_run {
            return;
        }

        let channels = usize::from(channels.max(1)).min(self.channels);
        if channels == 0 || samples.is_empty() {
            return;
        }
        let frames = samples.len() / channels;
        let geq_preamp = if geq_run {
            f64::from(db_to_linear(self.current_preamp))
        } else {
            1.0
        };
        let peq_preamp = if peq_run {
            f64::from(db_to_linear(self.peq_preamp))
        } else {
            1.0
        };
        let safety_limit = f64::from(SAFETY_LIMIT);
        let peq_count = self.peq_count;
        let mut non_finite = false;

        for frame in 0..frames {
            let start = frame * channels;
            for channel in 0..channels {
                let mut value = f64::from(samples[start + channel]);
                if geq_run {
                    value *= geq_preamp;
                    let base = channel * BAND_COUNT;
                    for band in 0..BAND_COUNT {
                        value = self.filters[base + band].process(value);
                    }
                }
                if peq_run {
                    value *= peq_preamp;
                    let base = channel * MAX_PEQ_FILTERS;
                    for band in 0..peq_count {
                        if self.peq_defs[band].enabled {
                            value = self.peq_biquads[base + band].process(value);
                        }
                    }
                }
                if value.is_finite() {
                    samples[start + channel] = value.clamp(-safety_limit, safety_limit) as f32;
                } else {
                    samples[start + channel] = 0.0;
                    non_finite = true;
                }
            }
        }
        if non_finite {
            self.reset_filters();
        }
    }

    fn reset_geq_filters(&mut self) {
        for filter in &mut self.filters {
            filter.reset();
        }
    }

    fn reset_peq_filters(&mut self) {
        for filter in &mut self.peq_biquads {
            filter.reset();
        }
    }

    fn reset_filters(&mut self) {
        self.reset_geq_filters();
        self.reset_peq_filters();
    }

    /// 返回是否还有未收敛的参数。
    fn smooth_towards_targets(&mut self) -> bool {
        let mut moving = false;
        if smooth_value(&mut self.current_preamp, self.target_preamp) {
            moving = true;
        }
        for band in 0..BAND_COUNT {
            if smooth_value(&mut self.current_gains[band], self.target_gains[band]) {
                moving = true;
            }
        }
        self.rebuild();
        moving
    }

    fn rebuild(&mut self) {
        for channel in 0..self.channels {
            for (band, frequency) in BAND_FREQUENCIES_HZ.iter().enumerate() {
                let index = channel * BAND_COUNT + band;
                let coefficients = Biquad::peaking(
                    self.sample_rate,
                    *frequency,
                    DEFAULT_Q,
                    self.current_gains[band],
                );
                self.filters[index].copy_coeffs_from(coefficients);
            }
        }
    }

    fn rebuild_peq(&mut self) {
        for band in 0..MAX_PEQ_FILTERS {
            let is_active = band < self.peq_count && self.peq_defs[band].enabled;
            let coeffs = if is_active {
                Biquad::from_peq(self.sample_rate, self.peq_defs[band])
            } else {
                Biquad::IDENTITY
            };
            for channel in 0..self.channels {
                let index = channel * MAX_PEQ_FILTERS + band;
                self.peq_biquads[index].copy_coeffs_from(coeffs);
                if !is_active {
                    self.peq_biquads[index].reset();
                }
            }
        }
    }

    /// 逐段重建 PEQ 系数：当某段被关闭、超出 `peq_count`、重新开启或滤波器类型变更时
    /// 清零其 `z1`/`z2` 状态，避免残留历史在重新启用或换型时产生爆音；
    /// 同一类型实时拖动参数时保留状态实现无爆音平滑过渡。
    fn rebuild_peq_with_prev(
        &mut self,
        prev_defs: &[PeqFilter; MAX_PEQ_FILTERS],
        prev_count: usize,
    ) {
        for (band, prev_def) in prev_defs.iter().enumerate() {
            let is_active = band < self.peq_count && self.peq_defs[band].enabled;
            let was_active = band < prev_count && prev_def.enabled;
            let kind_changed = is_active && was_active && self.peq_defs[band].kind != prev_def.kind;
            let should_reset = !is_active || !was_active || kind_changed;
            let coeffs = if is_active {
                Biquad::from_peq(self.sample_rate, self.peq_defs[band])
            } else {
                Biquad::IDENTITY
            };
            for channel in 0..self.channels {
                let index = channel * MAX_PEQ_FILTERS + band;
                self.peq_biquads[index].copy_coeffs_from(coeffs);
                if should_reset {
                    self.peq_biquads[index].reset();
                }
            }
        }
    }
}

/// 把 `current` 向 `target` 推进一步；返回是否还在移动。
fn smooth_value(current: &mut f32, target: f32) -> bool {
    let delta = target - *current;
    if delta.abs() < 1e-4 {
        *current = target;
        return false;
    }
    *current += delta * SMOOTHING;
    if (target - *current).abs() < 1e-4 {
        *current = target;
        false
    } else {
        true
    }
}

/// dB 转线性增益。
fn db_to_linear(db: f32) -> f32 {
    10f32.powf(db / 20.0)
}

/// 内置均衡器预设分类。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EqPresetCategory {
    /// 通用音乐风格 / 听感预设（流行、摇滚、爵士、人声等）。
    Style,
    /// 耳机型号 AutoEQ 风格近似补偿预设。
    Headphone,
}

/// 一个内置预设（音乐风格预设与 AutoEQ 风格耳机预设）。
#[derive(Debug, Clone, Copy)]
pub struct EqPreset {
    /// 稳定 ID，写进 `playback.eq.preset`。
    pub id: &'static str,
    /// 显示名称。
    pub name: &'static str,
    /// 说明（来源 / 适用场景）。
    pub description: &'static str,
    /// 预设分类（风格预设 vs 耳机 AutoEQ 预设）。
    pub category: EqPresetCategory,
    /// 建议 preamp（dB）。
    pub preamp_db: f32,
    /// 10 段增益（dB），顺序同 [`BAND_FREQUENCIES_HZ`]。
    pub bands_db: [f32; BAND_COUNT],
}

impl EqPreset {
    /// 转成可应用的设置（默认不改变启用状态）。
    pub fn settings(&self, enabled: bool) -> EqSettings {
        EqSettings::new(enabled, self.preamp_db, &self.bands_db)
    }
}

/// 内置 10 段均衡器预设列表（9 款音乐风格预设 + 10 款 AutoEQ 风格耳机预设）。
pub const PRESETS: &[EqPreset] = &[
    // ---- 音乐风格 / 听感预设（Style）----
    EqPreset {
        id: "style-pop",
        name: "Pop",
        description: "饱满中低频与明亮人声细节，适合流行与现代制作",
        category: EqPresetCategory::Style,
        preamp_db: -3.5,
        bands_db: [-1.0, 1.5, 3.0, 2.0, 0.0, -0.5, 1.0, 2.5, 3.0, 1.5],
    },
    EqPreset {
        id: "style-rock",
        name: "Rock",
        description: "强化鼓点冲击力与吉他临场感，适当收敛中频拥挤",
        category: EqPresetCategory::Style,
        preamp_db: -4.5,
        bands_db: [4.0, 3.0, 1.5, -1.0, -2.0, -0.5, 2.0, 3.5, 4.0, 3.0],
    },
    EqPreset {
        id: "style-jazz",
        name: "Jazz",
        description: "温暖低音提琴厚度与顺滑铜管高频，兼顾器乐分离度",
        category: EqPresetCategory::Style,
        preamp_db: -3.0,
        bands_db: [2.5, 2.0, 1.0, 1.5, -1.0, -1.0, 0.5, 1.5, 2.5, 2.0],
    },
    EqPreset {
        id: "style-electronic",
        name: "Electronic",
        description: "深沉次低频下潜与清脆合成器泛音，适合电音与舞曲",
        category: EqPresetCategory::Style,
        preamp_db: -5.0,
        bands_db: [5.0, 4.5, 2.0, 0.0, -2.0, 0.5, 1.5, 3.0, 4.0, 3.5],
    },
    EqPreset {
        id: "style-vocal",
        name: "Vocal",
        description: "突出人声质感与咬字清晰度，轻度收敛低频轰鸣与齿音",
        category: EqPresetCategory::Style,
        preamp_db: -3.5,
        bands_db: [-2.5, -1.5, -0.5, 1.0, 2.5, 3.5, 3.0, 1.5, 0.0, -1.0],
    },
    EqPreset {
        id: "style-bass-boost",
        name: "Bass Boost",
        description: "强劲低频与次低频增益，同时保持中频人声不浑浊",
        category: EqPresetCategory::Style,
        preamp_db: -6.0,
        bands_db: [6.0, 5.0, 3.5, 1.5, 0.0, 0.0, 0.0, 0.0, 0.5, 0.5],
    },
    EqPreset {
        id: "style-classical",
        name: "Classical",
        description: "开阔声场与自然弦乐空气感，保留大动态层次",
        category: EqPresetCategory::Style,
        preamp_db: -3.5,
        bands_db: [3.0, 2.0, 0.5, -0.5, -1.0, -0.5, 0.5, 2.0, 3.0, 3.5],
    },
    EqPreset {
        id: "style-acoustic",
        name: "Acoustic",
        description: "温润箱体共鸣与自然拨弦瞬态，适合民谣与不插电现场",
        category: EqPresetCategory::Style,
        preamp_db: -3.0,
        bands_db: [1.5, 1.5, 1.0, 0.5, 1.5, 1.5, 2.0, 2.5, 2.0, 1.0],
    },
    EqPreset {
        id: "style-late-night",
        name: "Late Night",
        description: "低音量等响补偿并柔化中高频刺激，适合夜间轻声聆听",
        category: EqPresetCategory::Style,
        preamp_db: -3.0,
        bands_db: [3.0, 2.5, 1.0, 0.0, -0.5, -1.5, -2.0, -1.5, 1.0, 1.5],
    },
    // ---- 耳机型号 AutoEQ 风格预设（Headphone）----
    EqPreset {
        id: "sony-wh-1000xm5",
        name: "Sony WH-1000XM5",
        description: "降低低频轰鸣、轻微提升高频细节（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -5.5,
        bands_db: [4.5, 4.0, 2.0, 0.0, -1.5, -2.0, -1.0, 0.5, 2.0, 2.5],
    },
    EqPreset {
        id: "apple-airpods-pro-2",
        name: "Apple AirPods Pro 2",
        description: "收敛低频、平衡中高频（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -3.0,
        bands_db: [2.5, 2.0, 0.5, -0.5, -1.0, -0.5, 0.0, 0.5, 1.5, 1.0],
    },
    EqPreset {
        id: "sennheiser-hd-600",
        name: "Sennheiser HD 600",
        description: "接近中性的微调，保留自然中频（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -2.0,
        bands_db: [0.5, 0.5, 0.0, -0.5, -0.5, 0.0, 0.5, 0.5, 0.0, -0.5],
    },
    EqPreset {
        id: "sennheiser-hd-650",
        name: "Sennheiser HD 650",
        description: "减少一点中低频厚度，补足空气感（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -1.5,
        bands_db: [1.0, 0.5, 0.0, -0.5, -0.5, 0.0, 0.5, 0.5, 0.0, -1.0],
    },
    EqPreset {
        id: "beyerdynamic-dt-770-pro",
        name: "Beyerdynamic DT 770 Pro",
        description: "压低低频与刺耳高频，适合封闭式监听（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -4.5,
        bands_db: [-3.0, -2.0, -0.5, 0.5, 0.0, -0.5, 0.0, 1.5, 2.0, 1.0],
    },
    EqPreset {
        id: "moondrop-aria",
        name: "Moondrop Aria",
        description: "柔化高频、增加一点低频下潜（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -2.5,
        bands_db: [1.5, 1.0, 0.0, -0.5, 0.0, 0.5, 0.5, 0.5, 0.0, -0.5],
    },
    EqPreset {
        id: "7hz-salnotes-zero",
        name: "7Hz Salnotes Zero",
        description: "补足低频、保留清晰的极高频（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -2.0,
        bands_db: [2.5, 1.5, 0.0, -0.5, 0.5, 0.5, 0.0, 0.5, 0.0, -0.5],
    },
    EqPreset {
        id: "apple-airpods-max",
        name: "Apple AirPods Max",
        description: "收敛低频、提升高频通透度（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -4.0,
        bands_db: [3.0, 2.0, 0.5, -0.5, -1.0, -0.5, 0.0, 0.5, 1.5, 1.0],
    },
    EqPreset {
        id: "sony-wf-1000xm5",
        name: "Sony WF-1000XM5",
        description: "减少低频堆积、平衡人声（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -4.0,
        bands_db: [3.5, 2.5, 0.5, -0.5, -1.0, -0.5, 0.0, 0.5, 1.5, 1.0],
    },
    EqPreset {
        id: "sennheiser-ie-600",
        name: "Sennheiser IE 600",
        description: "轻微低频增益与高频顺滑（近似）",
        category: EqPresetCategory::Headphone,
        preamp_db: -2.0,
        bands_db: [1.0, 0.5, 0.0, -0.5, 0.0, 0.5, 0.5, 0.5, 0.0, -0.5],
    },
];

/// 按 ID 找预设。
pub fn preset(id: &str) -> Option<&'static EqPreset> {
    PRESETS.iter().find(|preset| preset.id == id)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    /// 生成一组"自洽"的 GEQ 设置：所有频段 = `v`，前级 = `-v`，enabled = `k` 为偶数。
    fn coherent_geq(k: u32) -> EqSettings {
        let v = (k % 21) as f32 - 10.0;
        EqSettings {
            enabled: k % 2 == 0,
            preamp_db: -v,
            bands_db: [v; BAND_COUNT],
        }
    }

    fn assert_coherent_geq(s: &EqSettings) {
        let v = s.bands_db[0];
        assert!(
            s.bands_db.iter().all(|b| *b == v),
            "torn GEQ bands: {:?}",
            s.bands_db
        );
        assert_eq!(s.preamp_db, -v, "torn GEQ preamp vs bands: {s:?}");
    }

    /// 生成一组"自洽"的 PEQ 设置：len = n，每段 gain = n/4、freq = 100n，前级 = -n/4。
    fn coherent_peq(k: u32) -> PeqSettings {
        let n = (k as usize % MAX_PEQ_FILTERS) + 1;
        let g = n as f32 * 0.25;
        PeqSettings {
            enabled: n % 2 == 0,
            preamp_db: -g,
            filters: (0..n)
                .map(|_| PeqFilter {
                    enabled: true,
                    kind: PeqFilterKind::Peaking,
                    frequency_hz: 100.0 * n as f32,
                    gain_db: g,
                    q: 1.0,
                })
                .collect(),
        }
    }

    fn assert_coherent_peq(enabled: bool, preamp: f32, filters: &[PeqFilter]) {
        let n = filters.len();
        assert!(n >= 1, "PEQ length must be >= 1 after first write");
        let g = n as f32 * 0.25;
        assert_eq!(preamp, -g, "torn PEQ preamp vs len {n}");
        assert_eq!(enabled, n % 2 == 0, "torn PEQ enabled vs len {n}");
        for f in filters {
            assert_eq!(f.gain_db, g, "torn PEQ slot gain vs len {n}: {f:?}");
            assert_eq!(
                f.frequency_hz,
                100.0 * n as f32,
                "torn PEQ slot freq vs len {n}"
            );
        }
    }

    #[test]
    fn seqlock_generation_is_even_when_idle_and_advances_by_two() {
        let control = EqControl::default();
        assert_eq!(control.generation() & 1, 0);
        let g0 = control.generation();
        control.set(coherent_geq(3));
        assert_eq!(control.generation(), g0 + 2);
        control.set_peq(&coherent_peq(5));
        assert_eq!(control.generation(), g0 + 4);
        assert_eq!(control.peq_band_count(), 6);
        assert_eq!(control.peq_settings(), coherent_peq(5).sanitized());
    }

    #[test]
    fn seqlock_readers_never_observe_torn_geq_or_peq() {
        use std::sync::atomic::AtomicBool as Flag;
        use std::thread;

        let control = Arc::new(EqControl::default());
        control.set(coherent_geq(0));
        control.set_peq(&coherent_peq(0));
        let stop = Arc::new(Flag::new(false));

        // 两个写者并发写（验证写者串行化），交替写 GEQ 与 PEQ。
        let writers: Vec<_> = (0..2u32)
            .map(|w| {
                let control = Arc::clone(&control);
                let stop = Arc::clone(&stop);
                thread::spawn(move || {
                    let mut k = w * 7919;
                    while !stop.load(Ordering::Relaxed) {
                        control.set(coherent_geq(k));
                        control.set_peq(&coherent_peq(k.wrapping_mul(31)));
                        k = k.wrapping_add(1);
                    }
                })
            })
            .collect();

        let readers: Vec<_> = (0..3)
            .map(|r| {
                let control = Arc::clone(&control);
                thread::spawn(move || {
                    let mut defs = [PeqFilter::default(); MAX_PEQ_FILTERS];
                    for i in 0..20_000u32 {
                        match (i + r) % 3 {
                            0 => assert_coherent_geq(&control.settings()),
                            1 => {
                                let (en, pre, len) = control.load_peq_into(&mut defs);
                                assert_coherent_peq(en, pre, &defs[..len]);
                            }
                            _ => {
                                let s = control.peq_settings();
                                assert_coherent_peq(s.enabled, s.preamp_db, &s.filters);
                            }
                        }
                    }
                })
            })
            .collect();

        let mut reader_panic = None;
        for r in readers {
            if let Err(e) = r.join() {
                reader_panic = Some(e);
            }
        }
        stop.store(true, Ordering::Relaxed);
        for w in writers {
            w.join().expect("writer thread panicked");
        }
        if let Some(e) = reader_panic {
            std::panic::resume_unwind(e);
        }
        assert_eq!(
            control.generation() & 1,
            0,
            "seqlock left odd after writers"
        );
    }

    fn rms(samples: &[f32]) -> f32 {
        if samples.is_empty() {
            return 0.0;
        }
        (samples.iter().map(|s| s * s).sum::<f32>() / samples.len() as f32).sqrt()
    }

    fn sine(rate: u32, frequency: f32, frames: usize) -> Vec<f32> {
        (0..frames)
            .map(|i| (2.0 * std::f32::consts::PI * frequency * i as f32 / rate as f32).sin() * 0.25)
            .collect()
    }

    #[test]
    fn bypass_is_bit_exact_and_does_not_touch_buffers() {
        let control = Arc::new(EqControl::new(EqSettings::new(
            false,
            6.0,
            &[12.0, 12.0, 12.0, 12.0, 12.0, 12.0, 12.0, 12.0, 12.0, 12.0],
        )));
        let mut eq = ParametricEq::new(control, 48_000, 2);
        let original = vec![0.1, -0.2, 0.3, -0.4, 0.5, -0.6];
        let mut samples = original.clone();
        eq.process(&mut samples, 2);
        assert_eq!(samples, original);
    }

    #[test]
    fn single_band_boost_at_center_frequency() {
        let control = Arc::new(EqControl::new(EqSettings::new(
            true,
            0.0,
            &[0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
        )));
        let rate = 48_000;
        let mut eq = ParametricEq::new(control, rate, 1);
        let mut samples = sine(rate, 1_000.0, 24_000);
        eq.process(&mut samples, 1);
        let before = rms(&sine(rate, 1_000.0, 12_000));
        let after = rms(&samples[12_000..]);
        let gain_db = 20.0 * (after / before).log10();
        assert!(
            (gain_db - 6.0).abs() < 0.6,
            "1 kHz 中心频率应接近 +6 dB，实际 {gain_db:.2} dB"
        );
    }

    #[test]
    fn peq_shelf_and_pass_filters_shape_frequency_response() {
        let rate = 48_000u32;
        let control = Arc::new(EqControl::default());

        // Low-shelf +6 dB @ 200 Hz boosts 50 Hz and leaves 4 kHz untouched.
        control.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: 0.0,
            filters: vec![PeqFilter {
                enabled: true,
                kind: PeqFilterKind::LowShelf,
                frequency_hz: 200.0,
                gain_db: 6.0,
                q: 0.707,
            }],
        });
        let mut eq = ParametricEq::new(control.clone(), rate, 1);
        let mut low = sine(rate, 50.0, 24_000);
        let base_low = rms(&low[12_000..]);
        eq.process(&mut low, 1);
        let low_db = 20.0 * (rms(&low[12_000..]) / base_low).log10();
        assert!(
            (low_db - 6.0).abs() < 1.0,
            "low-shelf 50Hz expected ~+6 dB, got {low_db:.2} dB"
        );

        let mut high = sine(rate, 4_000.0, 24_000);
        let base_high = rms(&high[12_000..]);
        eq.reset();
        eq.process(&mut high, 1);
        let high_db = 20.0 * (rms(&high[12_000..]) / base_high).log10();
        assert!(
            high_db.abs() < 0.3,
            "low-shelf 4kHz expected ~0 dB, got {high_db:.2} dB"
        );

        // Low-pass @ 500 Hz strongly attenuates 8 kHz while passing 100 Hz.
        control.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: 0.0,
            filters: vec![PeqFilter {
                enabled: true,
                kind: PeqFilterKind::LowPass,
                frequency_hz: 500.0,
                gain_db: 0.0,
                q: 0.707,
            }],
        });
        let mut eq_lp = ParametricEq::new(control.clone(), rate, 1);
        let mut tone_8k = sine(rate, 8_000.0, 24_000);
        let base_8k = rms(&tone_8k[12_000..]);
        eq_lp.process(&mut tone_8k, 1);
        let atten_db = 20.0 * (rms(&tone_8k[12_000..]) / base_8k).log10();
        assert!(
            atten_db < -20.0,
            "low-pass 500Hz should attenuate 8kHz by >20 dB, got {atten_db:.2} dB"
        );
    }

    #[test]
    fn parses_real_autoeq_parametric_eq_txt() {
        let sample = "\
# Sennheiser HD 600 AutoEQ
Preamp: -6.4 dB
Filter 1: ON LSC Fc 105 Hz Gain 5.8 dB Q 0.70
Filter 2: ON PK Fc 240 Hz Gain -1.9 dB Q 1.41
Filter 3: ON HSC Fc 10000 Hz Gain 2.3 dB Q 0.71
Filter 4: OFF HPQ Fc 25 Hz Q 0.7071
Filter 5: ON LP Fc 18500 Hz Q 0.707
";
        let peq = parse_autoeq_parametric_eq(sample).expect("parse AutoEQ");
        assert!(peq.enabled);
        assert!((peq.preamp_db - (-6.4)).abs() < 1e-4);
        assert_eq!(peq.filters.len(), 5);
        assert_eq!(peq.filters[0].kind, PeqFilterKind::LowShelf);
        assert_eq!(peq.filters[1].kind, PeqFilterKind::Peaking);
        assert_eq!(peq.filters[2].kind, PeqFilterKind::HighShelf);
        assert_eq!(peq.filters[3].kind, PeqFilterKind::HighPass);
        assert!(!peq.filters[3].enabled);
        assert_eq!(peq.filters[4].kind, PeqFilterKind::LowPass);
        assert!((peq.filters[1].frequency_hz - 240.0).abs() < 1e-3);
        assert!((peq.filters[1].gain_db - (-1.9)).abs() < 1e-3);
        assert!((peq.filters[1].q - 1.41).abs() < 1e-3);

        assert!(parse_autoeq_parametric_eq("# empty comment only").is_err());
    }

    #[test]
    fn preamp_scales_the_whole_signal() {
        let control = Arc::new(EqControl::new(EqSettings::new(
            true,
            -6.020_6,
            &[0.0; BAND_COUNT],
        )));
        let mut eq = ParametricEq::new(control, 48_000, 2);
        let mut samples = vec![0.2, -0.2, 0.4, -0.4];
        eq.process(&mut samples, 2);
        let expected = 10f32.powf(-6.020_6 / 20.0);
        let input = [0.2f32, -0.2, 0.4, -0.4];
        for (sample, original) in samples.iter().zip(input) {
            assert!(
                (sample - original * expected).abs() < 1e-5,
                "preamp 应为线性缩放，实际 {samples:?}"
            );
        }
    }

    #[test]
    fn coefficients_stay_finite_at_all_supported_rates() {
        let bands = [
            12.0f32, -12.0, 12.0, -12.0, 12.0, -12.0, 12.0, -12.0, 12.0, -12.0,
        ];
        let control = Arc::new(EqControl::new(EqSettings::new(true, 12.0, &bands)));
        for rate in [8_000u32, 44_100, 48_000, 96_000, 192_000] {
            let mut eq = ParametricEq::new(control.clone(), rate, 2);
            assert_eq!(eq.sample_rate(), rate);
            for filter in &eq.filters {
                assert!(filter.b0.is_finite());
                assert!(filter.b1.is_finite());
                assert!(filter.b2.is_finite());
                assert!(filter.a1.is_finite());
                assert!(filter.a2.is_finite());
            }
            let mut samples = vec![0.5f32; 4_096];
            eq.process(&mut samples, 2);
            assert!(
                samples.iter().all(|s| s.is_finite()),
                "{rate} Hz 处理后的样本必须有限"
            );
        }
    }

    #[test]
    fn sample_rate_change_rebuilds_coefficients() {
        let control = Arc::new(EqControl::new(EqSettings::new(
            true,
            0.0,
            &[0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
        )));
        let mut eq = ParametricEq::new(control, 44_100, 1);
        let before = eq.filters[5].b0;
        eq.set_sample_rate(96_000);
        let after = eq.filters[5].b0;
        assert_eq!(eq.sample_rate(), 96_000);
        assert!(
            (before - after).abs() > 1e-6,
            "不同采样率必须重算系数：{before} vs {after}"
        );
    }

    #[test]
    fn settings_are_clamped_and_non_finite_is_rejected() {
        let settings = EqSettings::new(
            true,
            99.0,
            &[
                -99.0,
                99.0,
                f32::NAN,
                f32::INFINITY,
                f32::NEG_INFINITY,
                1.0,
                -1.0,
                0.0,
                12.0,
                -12.0,
            ],
        )
        .sanitized();
        assert_eq!(settings.preamp_db, MAX_GAIN_DB);
        assert_eq!(settings.bands_db[0], MIN_GAIN_DB);
        assert_eq!(settings.bands_db[1], MAX_GAIN_DB);
        assert_eq!(settings.bands_db[2], 0.0);
        assert_eq!(settings.bands_db[3], 0.0);
        assert_eq!(settings.bands_db[4], 0.0);
        assert_eq!(settings.bands_db[8], MAX_GAIN_DB);
        assert_eq!(settings.bands_db[9], MIN_GAIN_DB);
    }

    #[test]
    fn presets_are_complete_and_in_range() {
        let styles: Vec<_> = PRESETS
            .iter()
            .filter(|p| p.category == EqPresetCategory::Style)
            .collect();
        let headphones: Vec<_> = PRESETS
            .iter()
            .filter(|p| p.category == EqPresetCategory::Headphone)
            .collect();
        assert!(styles.len() >= 9, "至少要有 9 个音乐风格预设");
        assert!(headphones.len() >= 10, "现有 10 个耳机预设必须完整保留");

        let mut ids = std::collections::HashSet::new();
        for preset in PRESETS {
            assert!(!preset.id.is_empty());
            assert!(ids.insert(preset.id), "预设 ID 重复: {}", preset.id);
            assert!(!preset.name.is_empty());
            assert!(preset.preamp_db >= MIN_GAIN_DB && preset.preamp_db <= MAX_GAIN_DB);
            assert!(
                preset
                    .bands_db
                    .iter()
                    .all(|gain| gain.is_finite() && *gain >= MIN_GAIN_DB && *gain <= MAX_GAIN_DB),
                "{} 的频段越界",
                preset.id
            );
            // Style presets should carry enough headroom so peak boosts never clip.
            if preset.category == EqPresetCategory::Style {
                let peak = preset.bands_db.iter().copied().fold(0.0f32, f32::max);
                assert!(
                    preset.preamp_db <= -peak + 1e-4,
                    "style preset {} preamp {} should offset peak +{peak} dB",
                    preset.id,
                    preset.preamp_db
                );
            }
        }
        assert_eq!(
            preset("style-pop").map(|p| p.category),
            Some(EqPresetCategory::Style)
        );
        assert_eq!(
            preset("sennheiser-hd-600").map(|p| p.category),
            Some(EqPresetCategory::Headphone)
        );
        assert!(preset("not-a-real-headphone").is_none());
    }

    #[test]
    fn non_finite_input_does_not_escape() {
        let control = Arc::new(EqControl::new(EqSettings::new(
            true,
            0.0,
            &[6.0; BAND_COUNT],
        )));
        let mut eq = ParametricEq::new(control, 48_000, 2);
        let mut samples = vec![f32::NAN, f32::INFINITY, f32::NEG_INFINITY, 0.5];
        eq.process(&mut samples, 2);
        assert!(
            samples.iter().all(|s| s.is_finite()),
            "NaN / Inf 不能扩散到输出：{samples:?}"
        );
        let mut recovered = vec![0.5f32; 512];
        eq.process(&mut recovered, 2);
        assert!(
            recovered.iter().all(|s| s.is_finite()) && recovered.iter().any(|s| *s != 0.0),
            "清理状态后必须恢复处理：{recovered:?}"
        );
    }

    #[test]
    fn stereo_channels_have_independent_state() {
        let control = Arc::new(EqControl::new(EqSettings::new(
            true,
            0.0,
            &[0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 0.0, 0.0, 0.0, 0.0],
        )));
        let mut eq = ParametricEq::new(control, 48_000, 2);
        let mut left = sine(48_000, 1_000.0, 4_096);
        let mut interleaved = Vec::with_capacity(left.len() * 2);
        for sample in &left {
            interleaved.push(*sample);
            interleaved.push(0.0);
        }
        eq.process(&mut interleaved, 2);
        for (i, frame) in interleaved.chunks_exact(2).enumerate() {
            left[i] = frame[0];
            assert_eq!(frame[1], 0.0, "右声道输入为 0 时输出也必须为 0");
        }
        assert!(left.iter().any(|sample| sample.abs() > 0.25));
    }

    #[test]
    fn f64_biquads_stay_stable_at_192khz_and_384khz_and_lowpass_is_not_silent() {
        let mk = |kind: PeqFilterKind, frequency_hz: f32, gain_db: f32, q: f32, enabled: bool| {
            PeqFilter {
                enabled,
                kind,
                frequency_hz,
                gain_db,
                q,
            }
        };
        for rate in [192_000u32, 384_000] {
            // 1) Low-frequency PEQ bands (10 Hz, 20 Hz, 31 Hz) must stay strictly stable (no blowup).
            let control = Arc::new(EqControl::default());
            control.set_peq(&PeqSettings {
                enabled: true,
                preamp_db: 0.0,
                filters: vec![
                    mk(PeqFilterKind::Peaking, 10.0, 12.0, 4.0, true),
                    mk(PeqFilterKind::LowShelf, 20.0, 10.0, 0.707, true),
                    mk(PeqFilterKind::Peaking, 31.0, -8.0, 3.0, true),
                    mk(PeqFilterKind::HighPass, 15.0, 0.0, 0.707, true),
                ],
            });
            let mut eq = ParametricEq::new(control, rate, 2);
            let mut buf = vec![0.0f32; 8_192 * 2];
            // Impulse followed by quiet sine to catch any pole outside the unit circle.
            buf[0] = 0.5;
            buf[1] = 0.5;
            for i in 1..8_192 {
                let s = (2.0 * std::f32::consts::PI * 440.0 * i as f32 / rate as f32).sin() * 0.1;
                buf[i * 2] = s;
                buf[i * 2 + 1] = s;
            }
            eq.process(&mut buf, 2);
            let peak = buf.iter().fold(0.0f32, |acc, &v| acc.max(v.abs()));
            assert!(
                buf.iter().all(|s| s.is_finite()) && peak < 2.0,
                "EQ unstable at {rate} Hz: peak={peak}"
            );

            // 2) 10 Hz LowPass at 192 kHz / 384 kHz must pass DC instead of collapsing to 0.0 silence.
            let lp_ctrl = Arc::new(EqControl::default());
            lp_ctrl.set_peq(&PeqSettings {
                enabled: true,
                preamp_db: 0.0,
                filters: vec![mk(PeqFilterKind::LowPass, 10.0, 0.0, 0.707, true)],
            });
            let mut lp_eq = ParametricEq::new(lp_ctrl, rate, 1);
            // Feed ~0.25 s of constant DC (0.5) so 10 Hz LPF rises well above 0.4.
            let n = (rate as usize) / 4;
            let mut dc = vec![0.5f32; n];
            lp_eq.process(&mut dc, 1);
            let tail = dc[n - 1];
            assert!(
                tail.is_finite() && (tail - 0.5).abs() < 0.05,
                "10 Hz LowPass at {rate} Hz collapsed/drifted: tail={tail}"
            );
        }
    }

    #[test]
    fn peq_resets_band_state_on_disable_and_kind_change() {
        let mk = |kind: PeqFilterKind, frequency_hz: f32, gain_db: f32, q: f32, enabled: bool| {
            PeqFilter {
                enabled,
                kind,
                frequency_hz,
                gain_db,
                q,
            }
        };
        let control = Arc::new(EqControl::default());
        control.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: 0.0,
            filters: vec![
                mk(PeqFilterKind::Peaking, 100.0, 12.0, 4.0, true),
                mk(PeqFilterKind::Peaking, 1_000.0, 6.0, 1.0, true),
            ],
        });
        let mut eq = ParametricEq::new(control.clone(), 48_000, 1);
        // Excite band 0 so z1/z2 become large and non-zero.
        let mut excite = sine(48_000, 100.0, 256);
        eq.process(&mut excite, 1);
        assert!(
            eq.peq_biquads[0].z1.abs() > 1e-3 || eq.peq_biquads[0].z2.abs() > 1e-3,
            "band 0 state should be excited"
        );

        // Disable band 0 while band 1 keeps PEQ active: band 0 state must be zeroed immediately.
        control.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: 0.0,
            filters: vec![
                mk(PeqFilterKind::Peaking, 100.0, 12.0, 4.0, false),
                mk(PeqFilterKind::Peaking, 1_000.0, 6.0, 1.0, true),
            ],
        });
        let mut zero_block = vec![0.0f32; 64];
        eq.process(&mut zero_block, 1);
        assert_eq!(eq.peq_biquads[0].z1, 0.0);
        assert_eq!(eq.peq_biquads[0].z2, 0.0);

        // Re-enable band 0 with band 1 disabled, feed silence -> output must be exact 0.0.
        control.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: 0.0,
            filters: vec![
                mk(PeqFilterKind::Peaking, 100.0, 12.0, 4.0, true),
                mk(PeqFilterKind::Peaking, 1_000.0, 6.0, 1.0, false),
            ],
        });
        let mut silence = vec![0.0f32; 64];
        eq.process(&mut silence, 1);
        assert!(
            silence.iter().all(|&s| s == 0.0),
            "re-enabling band 0 leaked stale state: {:?}",
            &silence[..8]
        );

        // Excite band 0 again, then switch its kind from Peaking -> HighPass: state must reset.
        let mut excite2 = sine(48_000, 100.0, 256);
        eq.process(&mut excite2, 1);
        assert!(eq.peq_biquads[0].z1.abs() > 1e-3 || eq.peq_biquads[0].z2.abs() > 1e-3);

        control.set_peq(&PeqSettings {
            enabled: true,
            preamp_db: 0.0,
            filters: vec![mk(PeqFilterKind::HighPass, 200.0, 0.0, 0.707, true)],
        });
        let mut silence2 = vec![0.0f32; 64];
        eq.process(&mut silence2, 1);
        assert!(
            silence2.iter().all(|&s| s == 0.0),
            "changing PEQ filter kind leaked stale state: {:?}",
            &silence2[..8]
        );
    }
}
