//! 纯 Rust UAC1 / UAC2 USB 描述符解析与格式匹配（零 `unsafe`）。
//!
//! 结合 `unom-io/usbfs-iso`（Apache-2.0 / MIT）、`moss-apps/Flick`（MIT）与 USB-IF UAC1/UAC2
//! 公开规范实现：
//! - 严格过滤非 PCM 备用设置（例如 UAC2 `bmFormats = 0x8000_0000` 的原生 DSD raw alt），
//!   避免把 PCM 字节发进 DSD 通道产生超声噪声；
//! - 支持 UAC2 `CLOCK_SOURCE (0x0A)`、`CLOCK_SELECTOR (0x0B)` 与 `CLOCK_MULTIPLIER (0x0C)`
//!   拓扑解析（带环路保护）；
//! - 沿 `USB Streaming InputTerminal -> ... -> FeatureUnit -> OutputTerminal` 追踪播放路径的
//!   Feature Unit，不会误碰麦克风采集通路；
//! - 仅在同一备用设置内选择显式异步反馈端点（优先 `bSynchAddress`，其次 `UsageType::Feedback`），
//!   不把隐式反馈音频端点（`UsageType::ImplicitFeedback`）误当成定点反馈端点。

use crate::decode::{NativeSampleFormat, PcmFormat};
use crate::output::bitperfect::NativePacking;

const DT_CONFIGURATION: u8 = 0x02;
const DT_INTERFACE: u8 = 0x04;
const DT_ENDPOINT: u8 = 0x05;
const DT_CS_INTERFACE: u8 = 0x24;
const DT_CS_ENDPOINT: u8 = 0x25;

const CLASS_AUDIO: u8 = 0x01;
const SUBCLASS_AUDIOCONTROL: u8 = 0x01;
const SUBCLASS_AUDIOSTREAMING: u8 = 0x02;
const PROTOCOL_UAC2: u8 = 0x20;

const AC_INPUT_TERMINAL: u8 = 0x02;
const AC_OUTPUT_TERMINAL: u8 = 0x03;
const AC_MIXER_UNIT: u8 = 0x04;
const AC_SELECTOR_UNIT: u8 = 0x05;
const AC_FEATURE_UNIT: u8 = 0x06;
const AC_CLOCK_SOURCE: u8 = 0x0A;
const AC_CLOCK_SELECTOR: u8 = 0x0B;
const AC_CLOCK_MULTIPLIER: u8 = 0x0C;

const AS_GENERAL: u8 = 0x01;
const AS_FORMAT_TYPE: u8 = 0x02;
const FORMAT_TYPE_I: u8 = 0x01;
const UAC1_FORMAT_TAG_PCM: u16 = 0x0001;
const UAC2_FORMAT_PCM_BIT: u32 = 0x0000_0001;
const TERMINAL_USB_STREAMING: u16 = 0x0101;

const EP_DIR_IN: u8 = 0x80;
const EP_XFER_MASK: u8 = 0x03;
const EP_XFER_ISO: u8 = 0x01;
const EP_XFER_INTERRUPT: u8 = 0x03;

/// USB 总线速度（对应 Linux `enum usb_device_speed`）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BusSpeed {
    /// 1.5 Mbps（不支持等时音频）。
    Low,
    /// 12 Mbps（帧间隔 1 ms）。
    Full,
    /// 480 Mbps（微帧间隔 125 µs）。
    High,
    /// 5 Gbps+（微帧间隔 125 µs）。
    Super,
}

impl BusSpeed {
    /// 从 Linux `USBDEVFS_GET_SPEED` 返回值转换。
    pub const fn from_linux_speed(raw: i32) -> Option<Self> {
        match raw {
            1 => Some(Self::Low),
            2 => Some(Self::Full),
            3 | 4 => Some(Self::High),
            5 | 6 => Some(Self::Super),
            _ => None,
        }
    }

    /// 是否使用 125 µs 微帧（High / SuperSpeed）。
    pub const fn is_high_speed_or_faster(self) -> bool {
        matches!(self, Self::High | Self::Super)
    }
}

/// 根据 USB 总线速度和端点 `bInterval` 计算等时服务间隔（微秒）。
///
/// Full-Speed 单位是 1 ms（1000 µs），High/SuperSpeed 单位是 125 µs；
/// `bInterval` 在 1..=16 范围内表示 `2^(bInterval - 1)` 个单位。
pub fn packet_interval_us(speed: BusSpeed, b_interval: u8) -> Option<u32> {
    if b_interval == 0 || b_interval > 16 {
        return None;
    }
    let unit_us: u32 = match speed {
        BusSpeed::Low => return None,
        BusSpeed::Full => 1_000,
        BusSpeed::High | BusSpeed::Super => 125,
    };
    let mult = 1u32.checked_shl(u32::from(b_interval - 1))?;
    unit_us.checked_mul(mult)
}

/// UAC 协议版本。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UacVersion {
    /// USB Audio Class 1.0。
    Uac1,
    /// USB Audio Class 2.0。
    Uac2,
}

/// UAC Type I PCM 线缆样本格式（全部为小端有符号整数，有效位左对齐）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum UacFormat {
    /// 16-bit（2 字节）。
    S16Le,
    /// 24-bit 打包（3 字节）。
    S24Le3,
    /// 24-bit 装入 4 字节子槽（高位有效、低字节补零）。
    S24Le4,
    /// 32-bit（4 字节）。
    S32Le,
}

impl UacFormat {
    /// 从 `bSubframeSize`/`bSubslotSize` 与 `bBitResolution` 解析。
    pub const fn from_descriptor(subslot_size: u8, bit_resolution: u8) -> Option<Self> {
        match (subslot_size, bit_resolution) {
            (2, 16) => Some(Self::S16Le),
            (3, 24) => Some(Self::S24Le3),
            (4, 24) => Some(Self::S24Le4),
            (4, 32) => Some(Self::S32Le),
            _ => None,
        }
    }

    /// 每样本线缆字节数。
    pub const fn bytes_per_sample(self) -> usize {
        match self {
            Self::S16Le => 2,
            Self::S24Le3 => 3,
            Self::S24Le4 | Self::S32Le => 4,
        }
    }

    /// 映射到 Lekis 内部的 [`NativePacking`]。
    pub const fn native_packing(self) -> NativePacking {
        match self {
            Self::S16Le => NativePacking::Int16,
            Self::S24Le3 => NativePacking::Int24Packed,
            Self::S24Le4 => NativePacking::Int24In32,
            Self::S32Le => NativePacking::Int32,
        }
    }
}

/// 等时端点同步类型（`bmAttributes` bits 3:2）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncType {
    /// 无同步（0b00）。
    None,
    /// 异步（0b01）：DAC 主时钟，主机需跟随反馈端点。
    Asynchronous,
    /// 自适应（0b10）：DAC 锁定主机发包速率。
    Adaptive,
    /// 同步（0b11）：锁定 USB SOF。
    Synchronous,
}

/// 等时端点用途类型（`bmAttributes` bits 5:4）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UsageType {
    /// 数据端点（0b00）。
    Data,
    /// 显式反馈端点（0b01）。
    Feedback,
    /// 隐式反馈数据端点（0b10）。
    ImplicitFeedback,
    /// 保留（0b11）。
    Reserved,
}

/// 原始 USB 端点摘要。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct EndpointInfo {
    /// 端点地址（含方向位）。
    pub address: u8,
    /// `bmAttributes`。
    pub attributes: u8,
    /// 原始 `wMaxPacketSize`（高带宽端点含 bits 12:11 额外事务数）。
    pub max_packet_size: u16,
    /// `bInterval`。
    pub interval: u8,
}

impl EndpointInfo {
    /// 传输类型（`bmAttributes & 0x03`）。
    pub const fn transfer_type(self) -> u8 {
        self.attributes & EP_XFER_MASK
    }

    /// 是否为 IN 端点。
    pub const fn is_in(self) -> bool {
        (self.address & EP_DIR_IN) != 0
    }

    /// 同步类型。
    pub const fn sync_type(self) -> SyncType {
        match (self.attributes >> 2) & 0x03 {
            1 => SyncType::Asynchronous,
            2 => SyncType::Adaptive,
            3 => SyncType::Synchronous,
            _ => SyncType::None,
        }
    }

    /// 用途类型。
    pub const fn usage_type(self) -> UsageType {
        match (self.attributes >> 4) & 0x03 {
            1 => UsageType::Feedback,
            2 => UsageType::ImplicitFeedback,
            3 => UsageType::Reserved,
            _ => UsageType::Data,
        }
    }

    /// 单个服务间隔的最大负载字节数（High-Speed 含 `1 + ((wMaxPacketSize >> 11) & 3)` 倍乘）。
    pub const fn bytes_per_interval(self, speed: BusSpeed) -> usize {
        let base = (self.max_packet_size & 0x07FF) as usize;
        if matches!(speed, BusSpeed::High) {
            let mult = 1 + (((self.max_packet_size >> 11) & 0x03) as usize);
            base * mult
        } else {
            base
        }
    }
}

/// 显式异步反馈端点。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FeedbackEndpoint {
    /// IN 端点地址。
    pub address: u8,
    /// `bInterval`。
    pub interval: u8,
    /// 原始单包最大字节数（`wMaxPacketSize & 0x07FF`）。
    pub max_packet_size: u16,
    /// `true` = Interrupt IN，`false` = Isochronous IN。
    pub is_interrupt: bool,
}

/// UAC2 时钟拓扑引用（已解析 Clock Selector / Clock Multiplier）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ClockRef {
    /// 终端直接指向的时钟实体 ID（可能是 Clock Source 或 Clock Selector）。
    pub terminal_clock_id: u8,
    /// 若经过 Clock Selector，记录其 ID（`wValue = 0x0100` 可读写当前选中的 1-based 引脚）。
    pub selector_id: Option<u8>,
    /// 按拓扑顺序列出的候选 Clock Source ID（`SET_CUR` / `GET_RANGE` 发往这里）。
    pub source_ids: Vec<u8>,
}

impl ClockRef {
    /// 首选 Clock Source ID。
    pub fn primary_source(&self) -> u8 {
        self.source_ids
            .first()
            .copied()
            .unwrap_or(self.terminal_clock_id)
    }
}

/// 音频流支持的采样率集合。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UacRates {
    /// 离散采样率列表（Hz）。
    Discrete(Vec<u32>),
    /// 连续范围（Hz，含端点）。
    Continuous {
        /// 最低采样率。
        min: u32,
        /// 最高采样率。
        max: u32,
    },
    /// UAC2：需通过 `GET_RANGE` 控制请求向时钟源查询。
    Clock(ClockRef),
}

impl UacRates {
    /// 判断 `rate` 是否在已解析的采样率集合内。未解析的 `Clock` 返回 `false`。
    pub fn contains(&self, rate: u32) -> bool {
        match self {
            Self::Discrete(list) => list.contains(&rate),
            Self::Continuous { min, max } => rate >= *min && rate <= *max,
            Self::Clock(_) => false,
        }
    }

    /// 如果只支持唯一一个采样率，返回它。
    pub fn single_rate(&self) -> Option<u32> {
        match self {
            Self::Discrete(list) if list.len() == 1 => Some(list[0]),
            Self::Continuous { min, max } if min == max => Some(*min),
            _ => None,
        }
    }

    /// 列出离散采样率（排序去重；连续范围按常见 Hi-Fi 采样率展开交集）。
    pub fn candidate_rates(&self) -> Vec<u32> {
        match self {
            Self::Discrete(list) => {
                let mut out = list.clone();
                out.sort_unstable();
                out.dedup();
                out
            }
            Self::Continuous { min, max } => {
                const COMMON: &[u32] = &[
                    44_100, 48_000, 88_200, 96_000, 176_400, 192_000, 352_800, 384_000, 705_600,
                    768_000,
                ];
                COMMON
                    .iter()
                    .copied()
                    .filter(|r| *r >= *min && *r <= *max)
                    .collect()
            }
            Self::Clock(_) => Vec::new(),
        }
    }
}

/// 一条可打开的 USB Audio Type I PCM 输出备用设置。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UacOutputStream {
    /// 协议版本（UAC1 / UAC2）。
    pub version: UacVersion,
    /// 所属 AudioControl 接口号（UAC2 时钟 / Feature Unit 请求的 `wIndex` 低字节）。
    pub control_interface: u8,
    /// AudioStreaming 接口号。
    pub interface: u8,
    /// 非零备用设置号（alternate setting）。
    pub alt_setting: u8,
    /// 声道数。
    pub channels: u8,
    /// 线缆 PCM 格式。
    pub format: UacFormat,
    /// 采样率（UAC1 已在描述符里，UAC2 为 `Clock(...)`）。
    pub rates: UacRates,
    /// 等时 OUT 数据端点。
    pub data_endpoint: EndpointInfo,
    /// 可选显式反馈端点（同备用设置内）。
    pub feedback_endpoint: Option<FeedbackEndpoint>,
    /// CS_ENDPOINT `bmAttributes` bit 0：UAC1 端点是否声明支持采样率控制。
    pub sampling_freq_control: bool,
    /// 关联的 Input Terminal ID。
    pub terminal_link: u8,
    /// 播放拓扑上的 Feature Unit ID（用于安全检查并解除静音，绝不拉满音量）。
    pub feature_unit: Option<u8>,
}

impl UacOutputStream {
    /// 单帧字节数（`channels * bytes_per_sample`）。
    pub const fn frame_bytes(&self) -> usize {
        self.channels as usize * self.format.bytes_per_sample()
    }

    /// 校验在 `speed` 总线下该端点能否承载 `rate` Hz 的峰值包长（含异步 +1 帧余量）。
    pub fn fits_bandwidth(&self, speed: BusSpeed, rate: u32) -> bool {
        let Some(interval_us) = packet_interval_us(speed, self.data_endpoint.interval) else {
            return false;
        };
        let frame_bytes = self.frame_bytes();
        if frame_bytes == 0 {
            return false;
        }
        let max_nominal_frames =
            (u64::from(rate) * u64::from(interval_us)).div_ceil(1_000_000) as usize;
        max_nominal_frames.saturating_mul(frame_bytes)
            <= self.data_endpoint.bytes_per_interval(speed)
    }

    /// UAC2 时钟引用（UAC1 为 `None`）。
    pub fn clock_ref(&self) -> Option<&ClockRef> {
        match &self.rates {
            UacRates::Clock(c) => Some(c),
            _ => None,
        }
    }
}

/// 解析 UAC2 `GET_RANGE` `CS_SAM_FREQ_CONTROL`（§5.2.5.1）返回的采样率表。
pub fn parse_uac2_rate_range(buf: &[u8]) -> Option<UacRates> {
    if buf.len() < 2 {
        return None;
    }
    let count = u16::from_le_bytes([buf[0], buf[1]]) as usize;
    let mut discrete = Vec::new();
    let mut continuous: Option<(u32, u32)> = None;
    for i in 0..count {
        let off = 2 + i * 12;
        if off + 12 > buf.len() {
            break;
        }
        let min = u32::from_le_bytes([buf[off], buf[off + 1], buf[off + 2], buf[off + 3]]);
        let max = u32::from_le_bytes([buf[off + 4], buf[off + 5], buf[off + 6], buf[off + 7]]);
        let res = u32::from_le_bytes([buf[off + 8], buf[off + 9], buf[off + 10], buf[off + 11]]);
        if min == 0 || max < min {
            continue;
        }
        if res == 0 || min == max {
            if !discrete.contains(&min) {
                discrete.push(min);
            }
        } else {
            let (lo, hi) = continuous.unwrap_or((min, max));
            continuous = Some((lo.min(min), hi.max(max)));
        }
    }
    if !discrete.is_empty() && continuous.is_none() {
        discrete.sort_unstable();
        return Some(UacRates::Discrete(discrete));
    }
    if let Some((min, max)) = continuous {
        return Some(UacRates::Continuous { min, max });
    }
    None
}

/// 从原始 USB 描述符字节流（`UsbDeviceConnection.rawDescriptors`）解析活动配置的全部 PCM 输出流。
pub fn parse_output_streams(blob: &[u8]) -> Vec<UacOutputStream> {
    let mut streams = Vec::new();
    let mut current: Option<AcFunction> = None;
    let mut pending: Option<PendingAlt> = None;
    let mut seen_config = false;

    let mut pos = 0usize;
    while pos + 2 <= blob.len() {
        let len = blob[pos] as usize;
        if len < 2 || pos + len > blob.len() {
            break;
        }
        let d = &blob[pos..pos + len];
        pos += len;
        let dtype = d[1];
        match dtype {
            DT_CONFIGURATION => {
                if seen_config {
                    // 多配置 USB DAC（如同时暴露 UAC1 与 UAC2 配置）：仅解析第一个活动配置，
                    // 避免将非活动配置的接口混入并覆盖活动配置的 `AcFunction`。
                    break;
                }
                seen_config = true;
            }
            DT_INTERFACE => {
                if let Some(alt) = pending.take() {
                    if let Some(ac) = current.as_ref() {
                        if let Some(stream) = alt.finish(ac) {
                            streams.push(stream);
                        }
                    }
                }
                if d.len() < 9 {
                    continue;
                }
                let iface_num = d[2];
                let alt_setting = d[3];
                let class = d[5];
                let subclass = d[6];
                let protocol = d[7];
                if class != CLASS_AUDIO {
                    continue;
                }
                match subclass {
                    SUBCLASS_AUDIOCONTROL => {
                        let version = if protocol == PROTOCOL_UAC2 {
                            UacVersion::Uac2
                        } else {
                            UacVersion::Uac1
                        };
                        current = Some(AcFunction::new(version, iface_num));
                    }
                    SUBCLASS_AUDIOSTREAMING => {
                        if alt_setting == 0 {
                            continue;
                        }
                        if let Some(ac) = current.as_ref() {
                            pending = Some(PendingAlt::new(
                                ac.version,
                                ac.interface,
                                iface_num,
                                alt_setting,
                            ));
                        }
                    }
                    _ => {}
                }
            }
            DT_CS_INTERFACE => {
                if let Some(alt) = pending.as_mut() {
                    alt.on_cs_interface(d);
                } else if let Some(ac) = current.as_mut() {
                    ac.on_cs_interface(d);
                }
            }
            DT_ENDPOINT => {
                if let Some(alt) = pending.as_mut() {
                    alt.on_endpoint(d);
                }
            }
            DT_CS_ENDPOINT => {
                if let Some(alt) = pending.as_mut() {
                    alt.on_cs_endpoint(d);
                }
            }
            _ => {}
        }
    }
    if let Some(alt) = pending.take() {
        if let Some(ac) = current.as_ref() {
            if let Some(stream) = alt.finish(ac) {
                streams.push(stream);
            }
        }
    }
    streams
}

struct AcFunction {
    version: UacVersion,
    interface: u8,
    /// `(terminal_id, terminal_type, clock_id)`
    input_terminals: Vec<(u8, u16, u8)>,
    /// `(unit_id, source_ids)` 用于反向/正向查找播放路径的 Feature Unit。
    unit_sources: Vec<(u8, u8, Vec<u8>)>,
    /// `CLOCK_SOURCE` ID 列表。
    clock_sources: Vec<u8>,
    /// `(selector_id, input_clock_ids)`
    clock_selectors: Vec<(u8, Vec<u8>)>,
    /// `(multiplier_id, input_clock_id)`
    clock_multipliers: Vec<(u8, u8)>,
}

impl AcFunction {
    fn new(version: UacVersion, interface: u8) -> Self {
        Self {
            version,
            interface,
            input_terminals: Vec::new(),
            unit_sources: Vec::new(),
            clock_sources: Vec::new(),
            clock_selectors: Vec::new(),
            clock_multipliers: Vec::new(),
        }
    }

    fn on_cs_interface(&mut self, d: &[u8]) {
        if d.len() < 4 {
            return;
        }
        let subtype = d[2];
        match subtype {
            AC_INPUT_TERMINAL => {
                if d.len() >= 6 {
                    let id = d[3];
                    let ttype = u16::from_le_bytes([d[4], d[5]]);
                    let clock_id = if self.version == UacVersion::Uac2 && d.len() >= 17 {
                        d[7]
                    } else {
                        0
                    };
                    self.input_terminals.push((id, ttype, clock_id));
                }
            }
            AC_FEATURE_UNIT if d.len() >= 5 => {
                self.unit_sources.push((d[3], AC_FEATURE_UNIT, vec![d[4]]));
            }
            AC_OUTPUT_TERMINAL if d.len() >= 8 => {
                self.unit_sources
                    .push((d[3], AC_OUTPUT_TERMINAL, vec![d[7]]));
            }
            AC_MIXER_UNIT if d.len() >= 6 => {
                let nr = d[4] as usize;
                if d.len() >= 5 + nr {
                    self.unit_sources
                        .push((d[3], AC_MIXER_UNIT, d[5..5 + nr].to_vec()));
                }
            }
            AC_SELECTOR_UNIT if d.len() >= 6 => {
                let nr = d[4] as usize;
                if d.len() >= 5 + nr {
                    self.unit_sources
                        .push((d[3], AC_SELECTOR_UNIT, d[5..5 + nr].to_vec()));
                }
            }
            AC_CLOCK_SOURCE if self.version == UacVersion::Uac2 && d.len() >= 8 => {
                self.clock_sources.push(d[3]);
            }
            AC_CLOCK_SELECTOR if self.version == UacVersion::Uac2 && d.len() >= 6 => {
                let nr = d[4] as usize;
                if d.len() >= 5 + nr {
                    self.clock_selectors.push((d[3], d[5..5 + nr].to_vec()));
                }
            }
            AC_CLOCK_MULTIPLIER if self.version == UacVersion::Uac2 && d.len() >= 7 => {
                self.clock_multipliers.push((d[3], d[4]));
            }
            _ => {}
        }
    }

    fn resolve_clock(&self, terminal_id: u8) -> Option<ClockRef> {
        let raw_clock = self
            .input_terminals
            .iter()
            .find(|(id, _, _)| *id == terminal_id)
            .map(|(_, _, c)| *c)
            .filter(|c| *c != 0)
            .or_else(|| self.clock_sources.first().copied())?;

        let mut selector_id = None;
        let mut sources = Vec::new();
        let mut visited = Vec::new();
        self.walk_clock(raw_clock, &mut selector_id, &mut sources, &mut visited);
        if sources.is_empty() {
            sources.push(raw_clock);
        }
        Some(ClockRef {
            terminal_clock_id: raw_clock,
            selector_id,
            source_ids: sources,
        })
    }

    fn walk_clock(
        &self,
        id: u8,
        selector_id: &mut Option<u8>,
        sources: &mut Vec<u8>,
        visited: &mut Vec<u8>,
    ) {
        if id == 0 || visited.contains(&id) {
            return;
        }
        visited.push(id);
        if self.clock_sources.contains(&id) {
            if !sources.contains(&id) {
                sources.push(id);
            }
            return;
        }
        if let Some((sel, pins)) = self.clock_selectors.iter().find(|(s, _)| *s == id) {
            selector_id.get_or_insert(*sel);
            for &pin in pins {
                self.walk_clock(pin, selector_id, sources, visited);
            }
            return;
        }
        if let Some((_, src)) = self.clock_multipliers.iter().find(|(m, _)| *m == id) {
            self.walk_clock(*src, selector_id, sources, visited);
        }
    }

    /// 沿从 `terminal_id` 出发的下游找到属于该播放流的 Feature Unit。
    fn playback_feature_unit(&self, terminal_id: u8) -> Option<u8> {
        let mut queue = vec![terminal_id];
        let mut visited = vec![terminal_id];
        while let Some(cur) = queue.pop() {
            for (uid, kind, srcs) in &self.unit_sources {
                if !srcs.contains(&cur) || visited.contains(uid) {
                    continue;
                }
                if *kind == AC_FEATURE_UNIT {
                    return Some(*uid);
                }
                visited.push(*uid);
                queue.push(*uid);
            }
        }
        // 只在终端明确是 USB Streaming 且全函数只有一个 Feature Unit 时回退。
        let is_usb_in = self
            .input_terminals
            .iter()
            .any(|(id, tt, _)| *id == terminal_id && *tt == TERMINAL_USB_STREAMING);
        if is_usb_in {
            let fus: Vec<u8> = self
                .unit_sources
                .iter()
                .filter(|(_, k, _)| *k == AC_FEATURE_UNIT)
                .map(|(id, _, _)| *id)
                .collect();
            if fus.len() == 1 {
                return Some(fus[0]);
            }
        }
        None
    }
}

struct PendingAlt {
    version: UacVersion,
    control_interface: u8,
    interface: u8,
    alt_setting: u8,
    terminal_link: Option<u8>,
    is_pcm: bool,
    channels: Option<u8>,
    format: Option<UacFormat>,
    uac1_rates: Option<UacRates>,
    data_endpoint: Option<(EndpointInfo, u8)>,
    in_endpoints: Vec<EndpointInfo>,
    sampling_freq_control: bool,
}

impl PendingAlt {
    fn new(version: UacVersion, control_interface: u8, interface: u8, alt_setting: u8) -> Self {
        Self {
            version,
            control_interface,
            interface,
            alt_setting,
            terminal_link: None,
            is_pcm: false,
            channels: None,
            format: None,
            uac1_rates: None,
            data_endpoint: None,
            in_endpoints: Vec::new(),
            sampling_freq_control: false,
        }
    }

    fn on_cs_interface(&mut self, d: &[u8]) {
        if d.len() < 3 {
            return;
        }
        match d[2] {
            AS_GENERAL => match self.version {
                UacVersion::Uac1 if d.len() >= 7 => {
                    self.terminal_link = Some(d[3]);
                    let format_tag = u16::from_le_bytes([d[5], d[6]]);
                    self.is_pcm = format_tag == UAC1_FORMAT_TAG_PCM;
                }
                UacVersion::Uac2 if d.len() >= 16 => {
                    self.terminal_link = Some(d[3]);
                    let format_type = d[5];
                    let bm_formats = u32::from_le_bytes([d[6], d[7], d[8], d[9]]);
                    // 严格要求 Type I 且 PCM 位为 1，过滤原生 DSD (RAW_DATA 0x8000_0000)。
                    self.is_pcm =
                        format_type == FORMAT_TYPE_I && (bm_formats & UAC2_FORMAT_PCM_BIT) != 0;
                    self.channels = Some(d[10]);
                }
                _ => {}
            },
            AS_FORMAT_TYPE => match self.version {
                UacVersion::Uac1 if d.len() >= 8 && d[3] == FORMAT_TYPE_I => {
                    self.channels = Some(d[4]);
                    self.format = UacFormat::from_descriptor(d[5], d[6]);
                    let freq_type = d[7];
                    if freq_type == 0 && d.len() >= 14 {
                        let min = u24_le(d[8], d[9], d[10]);
                        let max = u24_le(d[11], d[12], d[13]);
                        if min > 0 && max >= min {
                            self.uac1_rates = Some(UacRates::Continuous { min, max });
                        }
                    } else if freq_type > 0 {
                        let mut rates = Vec::new();
                        for i in 0..freq_type as usize {
                            let off = 8 + i * 3;
                            if off + 3 > d.len() {
                                break;
                            }
                            let r = u24_le(d[off], d[off + 1], d[off + 2]);
                            if r > 0 && !rates.contains(&r) {
                                rates.push(r);
                            }
                        }
                        if !rates.is_empty() {
                            self.uac1_rates = Some(UacRates::Discrete(rates));
                        }
                    }
                }
                UacVersion::Uac2 if d.len() >= 6 && d[3] == FORMAT_TYPE_I => {
                    self.format = UacFormat::from_descriptor(d[4], d[5]);
                }
                _ => {}
            },
            _ => {}
        }
    }

    fn on_endpoint(&mut self, d: &[u8]) {
        if d.len() < 7 {
            return;
        }
        let info = EndpointInfo {
            address: d[2],
            attributes: d[3],
            max_packet_size: u16::from_le_bytes([d[4], d[5]]),
            interval: d[6],
        };
        let synch_address = if d.len() >= 9 { d[8] } else { 0 };
        if !info.is_in() && info.transfer_type() == EP_XFER_ISO && self.data_endpoint.is_none() {
            self.data_endpoint = Some((info, synch_address));
        } else if info.is_in()
            && matches!(info.transfer_type(), EP_XFER_ISO | EP_XFER_INTERRUPT)
            && info.interval > 0
            && (info.max_packet_size & 0x07FF) >= 3
        {
            self.in_endpoints.push(info);
        }
    }

    fn on_cs_endpoint(&mut self, d: &[u8]) {
        // UAC1 §4.6.1.2 / UAC2 §4.10.1.2: bmAttributes bit 0 = sampling freq control
        if d.len() >= 4 && d[2] == 0x01 && self.data_endpoint.is_some() {
            self.sampling_freq_control = (d[3] & 0x01) != 0;
        }
    }

    fn finish(self, ac: &AcFunction) -> Option<UacOutputStream> {
        if !self.is_pcm {
            return None;
        }
        let (data_ep, synch_addr) = self.data_endpoint?;
        let channels = self.channels.filter(|&c| c > 0)?;
        let format = self.format?;
        let terminal_link = self.terminal_link?;
        let rates = match self.version {
            UacVersion::Uac1 => self.uac1_rates?,
            UacVersion::Uac2 => UacRates::Clock(ac.resolve_clock(terminal_link)?),
        };
        let feedback_endpoint = select_feedback_endpoint(data_ep, synch_addr, &self.in_endpoints);
        let feature_unit = ac.playback_feature_unit(terminal_link);
        Some(UacOutputStream {
            version: self.version,
            control_interface: self.control_interface,
            interface: self.interface,
            alt_setting: self.alt_setting,
            channels,
            format,
            rates,
            data_endpoint: data_ep,
            feedback_endpoint,
            sampling_freq_control: self.sampling_freq_control,
            terminal_link,
            feature_unit,
        })
    }
}

fn select_feedback_endpoint(
    data_ep: EndpointInfo,
    synch_address: u8,
    in_endpoints: &[EndpointInfo],
) -> Option<FeedbackEndpoint> {
    let to_fb = |ep: EndpointInfo| FeedbackEndpoint {
        address: ep.address,
        interval: ep.interval,
        max_packet_size: ep.max_packet_size & 0x07FF,
        is_interrupt: ep.transfer_type() == EP_XFER_INTERRUPT,
    };
    if synch_address != 0 {
        if let Some(&ep) = in_endpoints.iter().find(|ep| ep.address == synch_address) {
            return Some(to_fb(ep));
        }
    }
    if data_ep.sync_type() != SyncType::Asynchronous {
        return None;
    }
    // 严格区分 UsageType::Feedback (0b01) 与 ImplicitFeedback (0b10)。
    let explicit: Vec<EndpointInfo> = in_endpoints
        .iter()
        .copied()
        .filter(|ep| ep.transfer_type() == EP_XFER_ISO && ep.usage_type() == UsageType::Feedback)
        .collect();
    if explicit.len() == 1 {
        return Some(to_fb(explicit[0]));
    }
    // 若未标 UsageType::Feedback，仅在同 alt 下存在唯一小包（<=8 字节）ISO/INT IN 端点时选用。
    let tiny: Vec<EndpointInfo> = in_endpoints
        .iter()
        .copied()
        .filter(|ep| {
            (ep.max_packet_size & 0x07FF) <= 8 && ep.usage_type() != UsageType::ImplicitFeedback
        })
        .collect();
    if tiny.len() == 1 {
        Some(to_fb(tiny[0]))
    } else {
        None
    }
}

#[inline]
fn u24_le(b0: u8, b1: u8, b2: u8) -> u32 {
    u32::from(b0) | (u32::from(b1) << 8) | (u32::from(b2) << 16)
}

/// 为原生无损比特完美播放挑出最佳 `(stream_index, UacFormat)`。
///
/// 优先级：24-bit 优先 3 字节打包和真 32-bit 容器，最后才是 24-in-32（避开极少数期望右对齐的固件）。
pub fn match_uac_native(
    streams: &[(UacOutputStream, UacRates)],
    speed: BusSpeed,
    requested: PcmFormat,
    native: NativeSampleFormat,
) -> Option<usize> {
    let order: &[UacFormat] = match native {
        NativeSampleFormat::Int { bits: 16 } => &[
            UacFormat::S16Le,
            UacFormat::S24Le3,
            UacFormat::S32Le,
            UacFormat::S24Le4,
        ],
        NativeSampleFormat::Int { bits: 24 } => {
            &[UacFormat::S24Le3, UacFormat::S32Le, UacFormat::S24Le4]
        }
        NativeSampleFormat::Int { bits: 32 } => &[UacFormat::S32Le],
        NativeSampleFormat::Float32 | NativeSampleFormat::Int { .. } => return None,
    };
    let wanted_ch = u8::try_from(requested.channels).ok()?;
    for &fmt in order {
        if let Some((idx, _)) = streams.iter().enumerate().find(|(_, (s, rates))| {
            s.format == fmt
                && s.channels == wanted_ch
                && rates.contains(requested.sample_rate)
                && s.fits_bandwidth(speed, requested.sample_rate)
        }) {
            return Some(idx);
        }
    }
    None
}

/// 为共享重采样（f32）挑出最佳 `(stream_index, target_rate)`：原率 > 最小整数倍 > 最近率，越宽越好。
pub fn match_uac_shared(
    streams: &[(UacOutputStream, UacRates)],
    speed: BusSpeed,
    requested: PcmFormat,
) -> Option<(usize, u32)> {
    const ORDER: &[UacFormat] = &[
        UacFormat::S32Le,
        UacFormat::S24Le3,
        UacFormat::S24Le4,
        UacFormat::S16Le,
    ];
    let wanted_ch = u8::try_from(requested.channels).ok()?;
    let pick_for_rate = |rate: u32| -> Option<usize> {
        for &fmt in ORDER {
            if let Some((idx, _)) = streams.iter().enumerate().find(|(_, (s, rates))| {
                s.format == fmt
                    && s.channels == wanted_ch
                    && rates.contains(rate)
                    && s.fits_bandwidth(speed, rate)
            }) {
                return Some(idx);
            }
        }
        None
    };
    if let Some(idx) = pick_for_rate(requested.sample_rate) {
        return Some((idx, requested.sample_rate));
    }
    let mut rates: Vec<u32> = streams
        .iter()
        .filter(|(s, _)| s.channels == wanted_ch)
        .flat_map(|(_, r)| r.candidate_rates())
        .collect();
    rates.sort_unstable();
    rates.dedup();
    for &r in &rates {
        if r > requested.sample_rate && requested.sample_rate > 0 && r % requested.sample_rate == 0
        {
            if let Some(idx) = pick_for_rate(r) {
                return Some((idx, r));
            }
        }
    }
    rates.sort_by_key(|&r| {
        (
            r.abs_diff(requested.sample_rate),
            if r >= requested.sample_rate { 0 } else { 1 },
        )
    });
    for r in rates {
        if let Some(idx) = pick_for_rate(r) {
            return Some((idx, r));
        }
    }
    None
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    fn push_desc(out: &mut Vec<u8>, body: &[u8]) {
        out.push((body.len() + 1) as u8);
        out.extend_from_slice(body);
    }

    /// 构造典型高端 UAC2 便携解码耳放描述符（类似 Savitech/XMOS + CS43198）：
    /// - AC iface 0：Clock Source 0x29、Clock Selector 0x28、Playback IT 0x01 -> FU 0x0A -> OT 0x03、
    ///   Capture IT 0x02 -> FU 0x0B -> OT 0x04
    /// - AS iface 1 alt 0：无端点
    /// - AS iface 1 alt 1：PCM 32-bit stereo，async OUT 0x01 + explicit feedback IN 0x81
    /// - AS iface 1 alt 2：PCM 24-bit packed stereo，async OUT 0x01 + explicit feedback IN 0x81
    /// - AS iface 1 alt 3：RAW DSD (`bmFormats = 0x8000_0000`) — 必须被过滤！
    fn build_uac2_dongle_blob() -> Vec<u8> {
        let mut b = Vec::new();
        // AC interface 0 (protocol 0x20 = UAC2)
        push_desc(
            &mut b,
            &[
                DT_INTERFACE,
                0,
                0,
                0,
                CLASS_AUDIO,
                SUBCLASS_AUDIOCONTROL,
                PROTOCOL_UAC2,
                0,
            ],
        );
        // Clock Source 0x29
        push_desc(
            &mut b,
            &[DT_CS_INTERFACE, AC_CLOCK_SOURCE, 0x29, 0x03, 0x07, 0, 0],
        );
        // Clock Selector 0x28 -> [0x29]
        push_desc(
            &mut b,
            &[DT_CS_INTERFACE, AC_CLOCK_SELECTOR, 0x28, 1, 0x29, 0x03, 0],
        );
        // Playback Input Terminal 0x01 (USB Streaming 0x0101), bCSourceID = 0x28
        push_desc(
            &mut b,
            &[
                DT_CS_INTERFACE,
                AC_INPUT_TERMINAL,
                0x01,
                0x01,
                0x01,
                0x00,
                0x28,
                2,
                0x03,
                0x00,
                0x00,
                0x00,
                0,
                0,
                0,
                0,
            ],
        );
        // Capture Feature Unit 0x0B placed BEFORE playback FU to ensure topology tracking works!
        push_desc(
            &mut b,
            &[
                DT_CS_INTERFACE,
                AC_FEATURE_UNIT,
                0x0B,
                0x02,
                0x0F,
                0,
                0,
                0,
                0,
            ],
        );
        // Playback Feature Unit 0x0A fed by IT 0x01
        push_desc(
            &mut b,
            &[
                DT_CS_INTERFACE,
                AC_FEATURE_UNIT,
                0x0A,
                0x01,
                0x0F,
                0,
                0,
                0,
                0,
            ],
        );
        // Output Terminal 0x03 fed by FU 0x0A
        push_desc(
            &mut b,
            &[
                DT_CS_INTERFACE,
                AC_OUTPUT_TERMINAL,
                0x03,
                0x02,
                0x03,
                0x00,
                0x0A,
                0x28,
                0,
                0,
                0,
            ],
        );

        // AS iface 1 alt 0
        push_desc(
            &mut b,
            &[
                DT_INTERFACE,
                1,
                0,
                0,
                CLASS_AUDIO,
                SUBCLASS_AUDIOSTREAMING,
                PROTOCOL_UAC2,
                0,
            ],
        );

        // AS iface 1 alt 1: PCM 32-bit stereo
        push_desc(
            &mut b,
            &[
                DT_INTERFACE,
                1,
                1,
                2,
                CLASS_AUDIO,
                SUBCLASS_AUDIOSTREAMING,
                PROTOCOL_UAC2,
                0,
            ],
        );
        push_desc(
            &mut b,
            &[
                DT_CS_INTERFACE,
                AS_GENERAL,
                0x01,
                0x00,
                FORMAT_TYPE_I,
                0x01,
                0x00,
                0x00,
                0x00, // PCM
                2,
                0x03,
                0x00,
                0x00,
                0x00,
                0,
            ],
        );
        push_desc(
            &mut b,
            &[DT_CS_INTERFACE, AS_FORMAT_TYPE, FORMAT_TYPE_I, 4, 32],
        );
        // Async ISO OUT 0x01, wMaxPacketSize = 512 (covers 384kHz * 2ch * 4B / 8000 = 384B), bInterval = 1 (125us)
        push_desc(&mut b, &[DT_ENDPOINT, 0x01, 0x05, 0x00, 0x02, 1]);
        // Explicit Feedback ISO IN 0x81 (usage = Feedback 0x10), wMaxPacketSize = 4, bInterval = 4
        push_desc(&mut b, &[DT_ENDPOINT, 0x81, 0x11, 0x04, 0x00, 4]);

        // AS iface 1 alt 2: PCM 24-bit packed stereo
        push_desc(
            &mut b,
            &[
                DT_INTERFACE,
                1,
                2,
                2,
                CLASS_AUDIO,
                SUBCLASS_AUDIOSTREAMING,
                PROTOCOL_UAC2,
                0,
            ],
        );
        push_desc(
            &mut b,
            &[
                DT_CS_INTERFACE,
                AS_GENERAL,
                0x01,
                0x00,
                FORMAT_TYPE_I,
                0x01,
                0x00,
                0x00,
                0x00, // PCM
                2,
                0x03,
                0x00,
                0x00,
                0x00,
                0,
            ],
        );
        push_desc(
            &mut b,
            &[DT_CS_INTERFACE, AS_FORMAT_TYPE, FORMAT_TYPE_I, 3, 24],
        );
        push_desc(&mut b, &[DT_ENDPOINT, 0x01, 0x05, 0x80, 0x01, 1]); // 384 bytes
        push_desc(&mut b, &[DT_ENDPOINT, 0x81, 0x11, 0x04, 0x00, 4]);

        // AS iface 1 alt 3: RAW DSD (0x8000_0000) — must be ignored!
        push_desc(
            &mut b,
            &[
                DT_INTERFACE,
                1,
                3,
                2,
                CLASS_AUDIO,
                SUBCLASS_AUDIOSTREAMING,
                PROTOCOL_UAC2,
                0,
            ],
        );
        push_desc(
            &mut b,
            &[
                DT_CS_INTERFACE,
                AS_GENERAL,
                0x01,
                0x00,
                FORMAT_TYPE_I,
                0x00,
                0x00,
                0x00,
                0x80, // TYPE_I_RAW_DATA (DSD)
                2,
                0x03,
                0x00,
                0x00,
                0x00,
                0,
            ],
        );
        push_desc(
            &mut b,
            &[DT_CS_INTERFACE, AS_FORMAT_TYPE, FORMAT_TYPE_I, 4, 32],
        );
        push_desc(&mut b, &[DT_ENDPOINT, 0x01, 0x05, 0x00, 0x02, 1]);
        b
    }

    #[test]
    fn parses_uac2_clock_selector_filters_dsd_and_picks_playback_fu() {
        let streams = parse_output_streams(&build_uac2_dongle_blob());
        assert_eq!(streams.len(), 2, "RAW DSD alt 3 must be filtered out");
        let s1 = &streams[0];
        assert_eq!(s1.version, UacVersion::Uac2);
        assert_eq!(s1.control_interface, 0);
        assert_eq!(s1.interface, 1);
        assert_eq!(s1.alt_setting, 1);
        assert_eq!(s1.format, UacFormat::S32Le);
        assert_eq!(s1.feature_unit, Some(0x0A), "must ignore capture FU 0x0B");
        let clk = s1.clock_ref().unwrap();
        assert_eq!(clk.selector_id, Some(0x28));
        assert_eq!(clk.source_ids, vec![0x29]);
        let fb = s1.feedback_endpoint.unwrap();
        assert_eq!(fb.address, 0x81);
        assert_eq!(fb.max_packet_size, 4);
        assert!(!fb.is_interrupt);
    }

    #[test]
    fn parses_uac2_rate_range_response() {
        // 3 discrete subranges: 44100, 48000, 384000
        let mut buf = Vec::new();
        buf.extend_from_slice(&3u16.to_le_bytes());
        for r in [44_100u32, 48_000, 384_000] {
            buf.extend_from_slice(&r.to_le_bytes());
            buf.extend_from_slice(&r.to_le_bytes());
            buf.extend_from_slice(&0u32.to_le_bytes());
        }
        let parsed = parse_uac2_rate_range(&buf).unwrap();
        assert_eq!(parsed, UacRates::Discrete(vec![44_100, 48_000, 384_000]));
        assert!(parsed.contains(44_100));
        assert!(!parsed.contains(96_000));
    }

    #[test]
    fn matches_native_and_shared_streams_accurately() {
        let raw_streams = parse_output_streams(&build_uac2_dongle_blob());
        let resolved = UacRates::Discrete(vec![44_100, 48_000, 88_200, 96_000, 192_000, 384_000]);
        let list: Vec<_> = raw_streams
            .into_iter()
            .map(|s| (s, resolved.clone()))
            .collect();

        // 16-bit / 44.1 kHz fits in S24Le3 (alt 2) cleanly without loss
        let idx16 = match_uac_native(
            &list,
            BusSpeed::High,
            PcmFormat {
                sample_rate: 44_100,
                channels: 2,
            },
            NativeSampleFormat::Int { bits: 16 },
        )
        .unwrap();
        assert_eq!(list[idx16].0.format, UacFormat::S24Le3);

        // 32-bit / 384 kHz selects S32Le (alt 1)
        let idx32 = match_uac_native(
            &list,
            BusSpeed::High,
            PcmFormat {
                sample_rate: 384_000,
                channels: 2,
            },
            NativeSampleFormat::Int { bits: 32 },
        )
        .unwrap();
        assert_eq!(list[idx32].0.format, UacFormat::S32Le);

        // 22.05 kHz shared falls back to integer multiple 44.1 kHz in widest S32Le container
        let (sidx, rate) = match_uac_shared(
            &list,
            BusSpeed::High,
            PcmFormat {
                sample_rate: 22_050,
                channels: 2,
            },
        )
        .unwrap();
        assert_eq!(rate, 44_100);
        assert_eq!(list[sidx].0.format, UacFormat::S32Le);
    }

    #[test]
    fn implicit_feedback_endpoint_is_not_treated_as_explicit_feedback() {
        let data = EndpointInfo {
            address: 0x01,
            attributes: 0x05, // ISO Async
            max_packet_size: 512,
            interval: 1,
        };
        let implicit = EndpointInfo {
            address: 0x81,
            attributes: 0x25, // ISO Async ImplicitFeedback (bits 5:4 = 10)
            max_packet_size: 6,
            interval: 1,
        };
        assert_eq!(select_feedback_endpoint(data, 0, &[implicit]), None);
    }

    #[test]
    fn interval_math_respects_bus_speed() {
        assert_eq!(packet_interval_us(BusSpeed::Full, 1), Some(1_000));
        assert_eq!(packet_interval_us(BusSpeed::Full, 4), Some(8_000));
        assert_eq!(packet_interval_us(BusSpeed::High, 1), Some(125));
        assert_eq!(packet_interval_us(BusSpeed::High, 4), Some(1_000));
        assert_eq!(packet_interval_us(BusSpeed::Low, 1), None);
        assert_eq!(packet_interval_us(BusSpeed::High, 0), None);
    }

    #[test]
    fn stops_parsing_at_second_configuration_descriptor() {
        let mut blob = Vec::new();
        // Config 1 header (9 bytes): active UAC2 config
        push_desc(
            &mut blob,
            &[DT_CONFIGURATION, 0x00, 0x00, 2, 1, 0, 0x80, 50],
        );
        blob.extend_from_slice(&build_uac2_dongle_blob());
        // Config 2 header (9 bytes): inactive fallback UAC1 config that must NOT be mixed in
        push_desc(
            &mut blob,
            &[DT_CONFIGURATION, 0x00, 0x00, 2, 2, 0, 0x80, 50],
        );
        push_desc(
            &mut blob,
            &[
                DT_INTERFACE,
                0,
                0,
                0,
                CLASS_AUDIO,
                SUBCLASS_AUDIOCONTROL,
                0x00,
                0,
            ],
        );
        push_desc(
            &mut blob,
            &[
                DT_INTERFACE,
                1,
                1,
                1,
                CLASS_AUDIO,
                SUBCLASS_AUDIOSTREAMING,
                0x00,
                0,
            ],
        );
        push_desc(
            &mut blob,
            &[DT_CS_INTERFACE, AS_GENERAL, 0x01, 0x01, 0x01, 0x00],
        );
        push_desc(
            &mut blob,
            &[
                DT_CS_INTERFACE,
                AS_FORMAT_TYPE,
                FORMAT_TYPE_I,
                2,
                2,
                16,
                1,
                0x80,
                0xBB,
                0x00,
            ],
        );
        push_desc(&mut blob, &[DT_ENDPOINT, 0x01, 0x09, 0xC0, 0x00, 1]);

        let streams = parse_output_streams(&blob);
        assert_eq!(
            streams.len(),
            2,
            "must ignore inactive 2nd USB configuration"
        );
        assert!(streams.iter().all(|s| s.version == UacVersion::Uac2));
    }
}
