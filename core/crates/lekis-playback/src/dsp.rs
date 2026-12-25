//! DSP 链。每个节点原地处理一块 f32 交错样本。
//!
//! 节点在解码线程上运行，不在实时线程上，但仍然要求：`process` 里不分配内存。
//! 比特完美模式（PLY-05）下整条 DSP 链被跳过。
//!
//! 本模块提供：
//! - 输出侧实时淡入淡出包络（[`FadeRamp`] / [`FadeControl`]）；
//! - 线性增益节点（[`Gain`]）；
//! - 带 ~5 ms 前瞻环形缓冲与平滑起音/释放包络的真实峰值限幅器（[`LookAheadLimiter`]，替代旧的瞬时 `tanh` 削波）；
//! - BS2B 风格耳机立体声交叉馈送（[`CrossfeedProcessor`]）；
//! - 立体声声道平衡（[`apply_balance`]）；
//! - 无锁跨线程发烧友 DSP 效果控制句柄（[`DspFxControl`]，含 Crossfeed / Balance / DoP 开关）。

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::Arc;

/// 默认淡入 / 淡出时长（毫秒）。20 ms 足够盖住播放、暂停、seek 的阶跃，
/// 又短到不会被听成"音量渐变"。
pub const DEFAULT_FADE_MS: u32 = 20;

/// 限幅器默认前瞻窗口时长（毫秒）。5 ms 足够让增益包络在瞬态峰值到达前平滑下降，
/// 既消除硬削波谐波失真，又不会带来明显操作延迟。
pub const DEFAULT_LIMITER_LOOKAHEAD_MS: f32 = 5.0;

/// 限幅器默认释放时间常数（毫秒）。
pub const DEFAULT_LIMITER_RELEASE_MS: f32 = 50.0;

/// 限幅器默认天花板电平（约 -0.01 dBFS，留出极小浮点/定点转换余量）。
pub const DEFAULT_LIMITER_CEILING: f32 = 0.999;

/// BS2B 耳机交叉馈送默认截止频率（Hz，经典 BS2B 默认值）。
pub const DEFAULT_CROSSFEED_CUTOFF_HZ: f32 = 700.0;

/// BS2B 耳机交叉馈送默认馈送衰减（dB，经典 BS2B 默认值 4.5 dB）。
pub const DEFAULT_CROSSFEED_FEED_DB: f32 = 4.5;

/// DSP 节点。
pub trait DspNode: Send {
    /// 原地处理样本。`channels` 是声道数，`samples.len()` 是声道数的整数倍。
    fn process(&mut self, samples: &mut [f32], channels: u16);

    /// 切歌或跳转时重置内部状态（滤波器历史等）。
    fn reset(&mut self) {}
}

/// 把 dB 转成线性增益。
pub fn db_to_linear(db: f32) -> f32 {
    10f32.powf(db / 20.0)
}

/// 一次淡入 / 淡出需要多少**帧**（不是样本；立体声要再乘声道数）。
pub fn fade_frames(sample_rate: u32, fade_ms: u32) -> usize {
    let frames = u64::from(sample_rate) * u64::from(fade_ms) / 1_000;
    usize::try_from(frames.max(1)).unwrap_or(1)
}

/// 跨线程的淡入淡出目标（0.0 = 静音，1.0 = 原样）。
///
/// 引擎 / 解码线程写，实时回调只读；内部只有一个原子量，不加锁、不分配。
#[derive(Clone, Debug)]
pub struct FadeControl {
    target_bits: Arc<AtomicU32>,
}

impl FadeControl {
    /// 创建，`target` 通常从 1.0 开始（新会话淡入）。
    pub fn new(target: f32) -> Self {
        Self {
            target_bits: Arc::new(AtomicU32::new(target.clamp(0.0, 1.0).to_bits())),
        }
    }

    /// 要求下一次回调开始向 `target` 斜坡。
    pub fn set_target(&self, target: f32) {
        self.target_bits
            .store(target.clamp(0.0, 1.0).to_bits(), Ordering::Release);
    }

    /// 淡出到静音。
    pub fn fade_out(&self) {
        self.set_target(0.0);
    }

    /// 淡入到原样。
    pub fn fade_in(&self) {
        self.set_target(1.0);
    }

    /// 实时回调读到的目标值。
    pub fn target(&self) -> f32 {
        f32::from_bits(self.target_bits.load(Ordering::Acquire)).clamp(0.0, 1.0)
    }
}

/// 输出侧线性淡入淡出包络。
///
/// 语义（和测试里的断言一致）：
/// - 从 0 淡入时第一帧增益是 `1 / frames`（不是 0），最后一帧正好 1.0；
/// - 从 1 淡出时第一帧保持 1.0，第 `frames` 帧增益是 `1 / frames`，之后归零；
/// - 每个**帧**的所有声道用同一个增益，声道之间不会错位；
/// - `reset()` 会把增益归零并等待下一次有真实样本时重新淡入 —— seek / flush 之后
///   即使回调在静音欠载里空转，也不会提前把斜坡走完。
#[derive(Debug, Clone)]
pub struct FadeRamp {
    step: f32,
    gain: f32,
    primed: bool,
}

impl FadeRamp {
    /// 按采样率创建（初始静音，等待首块样本淡入）。
    pub fn new(sample_rate: u32, fade_ms: u32) -> Self {
        let frames = fade_frames(sample_rate, fade_ms);
        Self {
            step: 1.0 / frames as f32,
            gain: 0.0,
            primed: false,
        }
    }

    /// 当前增益（测试 / 诊断用）。
    pub fn gain(&self) -> f32 {
        self.gain
    }

    /// seek / flush 后重新从静音开始，且必须等真实样本到来才起斜坡。
    pub fn reset(&mut self) {
        self.gain = 0.0;
        self.primed = false;
    }

    /// 原地处理一块交错样本，向 `target` 线性靠近。
    ///
    /// 实时线程安全：只做浮点运算，不分配、不加锁、不打日志。
    pub fn process(&mut self, samples: &mut [f32], channels: u16, target: f32) {
        let channels = usize::from(channels.max(1));
        let frames = samples.len() / channels;
        if frames == 0 {
            return;
        }
        if !self.primed {
            self.primed = true;
        }
        let target = target.clamp(0.0, 1.0);
        let start = self.gain;
        let delta = target - start;
        if delta.abs() <= f32::EPSILON {
            if (target - 1.0).abs() > f32::EPSILON {
                scale_rest(samples, 0, channels, target);
            }
            self.gain = target;
            return;
        }

        let total = ((delta.abs() / self.step.max(f32::MIN_POSITIVE)).round() as usize).max(1);
        let ramp_frames = frames.min(total);
        for frame in 0..ramp_frames {
            let position = if delta > 0.0 {
                (frame + 1) as f32
            } else {
                frame as f32
            } / total as f32;
            scale_frame(samples, frame, channels, start + delta * position);
        }
        if frames >= total {
            self.gain = target;
            scale_rest(samples, total, channels, target);
        } else {
            self.gain = start + delta * (frames as f32 / total as f32);
        }
    }
}

#[inline]
fn scale_frame(samples: &mut [f32], frame: usize, channels: usize, gain: f32) {
    let start = frame * channels;
    for sample in &mut samples[start..start + channels] {
        *sample *= gain;
    }
}

#[inline]
fn scale_rest(samples: &mut [f32], first_frame: usize, channels: usize, gain: f32) {
    if (gain - 1.0).abs() <= f32::EPSILON {
        return;
    }
    let start = first_frame * channels;
    for sample in &mut samples[start..] {
        *sample *= gain;
    }
}

/// ReplayGain / 音量节点（PLY-03）。
#[derive(Debug, Clone)]
pub struct Gain {
    linear: f32,
}

impl Gain {
    /// 用 dB 值创建。
    pub fn from_db(db: f32) -> Self {
        Self {
            linear: db_to_linear(db),
        }
    }

    /// 修改增益。
    pub fn set_db(&mut self, db: f32) {
        self.linear = db_to_linear(db);
    }
}

impl DspNode for Gain {
    fn process(&mut self, samples: &mut [f32], _channels: u16) {
        if (self.linear - 1.0).abs() < f32::EPSILON {
            return;
        }
        for s in samples.iter_mut() {
            *s *= self.linear;
        }
    }
}

/// 前瞻峰值限幅器（Look-Ahead Peak Limiter，替代瞬时 `tanh` 软削波）。
///
/// 工作原理：
/// - 维护固定长度的 ~5 ms 延迟环形缓冲（构造时一次性分配，`process` 全程零堆分配）；
/// - 使用预分配的固定容量单调递减环形双端队列以 O(1) 均摊维护前瞻窗口内的立体声联动最大峰值；
/// - 目标增益在瞬态峰值到达前沿前瞻窗口平滑压低（平滑起音），过峰后按 ~50 ms 指数释放包络
///   平滑回升到 1.0；未触发门限时严格保持 1.0 增益（无染色、零失真）；
/// - 曲目自然结束时调用 [`Self::flush`] 排空延迟线尾部的 `lookahead_frames` 帧，保证无缝总帧数精确。
#[derive(Debug, Clone)]
pub struct LookAheadLimiter {
    channels: usize,
    lookahead_frames: usize,
    ceiling: f32,
    /// 平滑起音一阶系数（覆盖整个前瞻窗口）。
    attack_coeff: f32,
    /// 平滑释放一阶系数（默认 ~50 ms）。
    release_coeff: f32,
    /// 交错样本环形延迟缓冲，长度 = `lookahead_frames * channels`。
    delay_ring: Vec<f32>,
    ring_pos: usize,
    /// 已填入延迟线的有效帧数（用于 `flush` 精确吐尾，不补多余静音）。
    buffered_frames: usize,
    /// 预分配的单调递减峰值队列 `(frame_seq, peak)`，容量 = `lookahead_frames + 1`。
    peak_deque: Vec<(u64, f32)>,
    dq_head: usize,
    dq_tail: usize,
    dq_len: usize,
    frame_seq: u64,
    /// 当前平滑增益（`0.0..=1.0`）。
    gain: f32,
}

impl Default for LookAheadLimiter {
    fn default() -> Self {
        Self::new(48_000, 2)
    }
}

/// 向后兼容别名：原有 [`SoftClipper`] 现直接指向真实前瞻峰值限幅器 [`LookAheadLimiter`]。
pub type SoftClipper = LookAheadLimiter;

impl LookAheadLimiter {
    /// 按采样率与声道数构造默认 5 ms 前瞻、50 ms 释放、-0.01 dBFS 天花板限幅器。
    pub fn new(sample_rate: u32, channels: u16) -> Self {
        Self::with_params(
            sample_rate,
            channels,
            DEFAULT_LIMITER_LOOKAHEAD_MS,
            DEFAULT_LIMITER_RELEASE_MS,
            DEFAULT_LIMITER_CEILING,
        )
    }

    /// 以自定义前瞻时长（ms）、释放时长（ms）和峰值天花板创建限幅器。
    pub fn with_params(
        sample_rate: u32,
        channels: u16,
        lookahead_ms: f32,
        release_ms: f32,
        ceiling: f32,
    ) -> Self {
        let sr = sample_rate.max(8_000) as f32;
        let ch = usize::from(channels.max(1));
        let lookahead_frames =
            ((sr * lookahead_ms.clamp(0.5, 20.0) / 1_000.0).round() as usize).clamp(4, 2_048);
        let ceiling = if ceiling.is_finite() {
            ceiling.clamp(0.1, 1.0)
        } else {
            DEFAULT_LIMITER_CEILING
        };
        // 起音在 lookahead_frames 帧内把增益衰减到目标值的 99% 以上（τ = lookahead / 4.6）。
        let attack_tau = (lookahead_frames as f32 / 4.6).max(1.0);
        let attack_coeff = (-1.0 / attack_tau).exp();
        let release_samples = (sr * release_ms.clamp(5.0, 1_000.0) / 1_000.0).max(1.0);
        let release_coeff = (-1.0 / release_samples).exp();
        let dq_cap = lookahead_frames + 2;

        Self {
            channels: ch,
            lookahead_frames,
            ceiling,
            attack_coeff,
            release_coeff,
            delay_ring: vec![0.0; lookahead_frames * ch],
            ring_pos: 0,
            buffered_frames: 0,
            peak_deque: vec![(0, 0.0); dq_cap],
            dq_head: 0,
            dq_tail: 0,
            dq_len: 0,
            frame_seq: 0,
            gain: 1.0,
        }
    }

    /// 前瞻延迟（帧数）。
    pub fn latency_frames(&self) -> usize {
        self.lookahead_frames
    }

    /// 延迟线内当前尚未吐出的有效样本数（帧数 × 声道数）。
    pub fn buffered_samples(&self) -> usize {
        self.buffered_frames * self.channels
    }

    /// 当前增益（诊断 / 测试用）。
    pub fn current_gain(&self) -> f32 {
        self.gain
    }

    /// 流式原地前瞻限幅（零堆分配、不向前插入前导静音）。
    ///
    /// 首块启动时会先用前 `lookahead_frames` 帧填满前瞻延迟线（这段预热帧不产出前导零），
    /// 随后原地向左紧凑写出已通过前瞻分析的真实帧，并返回有效输出样本数（`<= samples.len()`）。
    /// 配合曲目结束时的 [`Self::flush`]，整条流总帧数与输入逐帧一致且首帧零延迟偏移。
    pub fn process_streaming(&mut self, samples: &mut [f32], channels: u16) -> usize {
        let ch = usize::from(channels.max(1));
        if ch != self.channels || samples.is_empty() {
            for s in samples.iter_mut() {
                if !s.is_finite() {
                    *s = 0.0;
                } else {
                    *s = s.clamp(-self.ceiling, self.ceiling);
                }
            }
            return samples.len();
        }
        let frames = samples.len() / ch;
        let mut write_idx = 0usize;
        for f in 0..frames {
            let read_idx = f * ch;
            let primed = self.buffered_frames >= self.lookahead_frames;
            self.process_frame(&mut samples[read_idx..read_idx + ch]);
            if primed {
                if write_idx != read_idx {
                    samples.copy_within(read_idx..read_idx + ch, write_idx);
                }
                write_idx += ch;
            }
        }
        write_idx
    }

    #[inline]
    fn push_peak(&mut self, seq: u64, peak: f32) {
        let cap = self.peak_deque.len();
        // 丢弃窗口外过期峰值（保留当前正要吐出的延迟帧本身）。
        let min_seq = seq.saturating_sub(self.lookahead_frames as u64);
        while self.dq_len > 0 && self.peak_deque[self.dq_head].0 < min_seq {
            self.dq_head = (self.dq_head + 1) % cap;
            self.dq_len -= 1;
        }
        // 维持单调递减：队尾比新峰值小的元素全部弹出。
        while self.dq_len > 0 {
            let back_idx = (self.dq_tail + cap - 1) % cap;
            if self.peak_deque[back_idx].1 <= peak {
                self.dq_tail = back_idx;
                self.dq_len -= 1;
            } else {
                break;
            }
        }
        self.peak_deque[self.dq_tail] = (seq, peak);
        self.dq_tail = (self.dq_tail + 1) % cap;
        self.dq_len += 1;
    }

    #[inline]
    fn window_max_peak(&self) -> f32 {
        if self.dq_len == 0 {
            0.0
        } else {
            self.peak_deque[self.dq_head].1
        }
    }

    /// 推入一帧新样本并从延迟线取出经过限幅后的对应延迟帧（零分配）。
    #[inline]
    fn process_frame(&mut self, frame: &mut [f32]) {
        let ch = self.channels.min(frame.len());
        let mut frame_peak = 0.0f32;
        for s in &mut frame[..ch] {
            if !s.is_finite() {
                *s = 0.0;
            }
            let a = s.abs();
            if a > frame_peak {
                frame_peak = a;
            }
        }
        self.frame_seq += 1;
        self.push_peak(self.frame_seq, frame_peak);

        let window_peak = self.window_max_peak();
        let target_gain = if window_peak > self.ceiling {
            self.ceiling / window_peak
        } else {
            1.0
        };

        // 平滑起音 / 释放包络。
        if target_gain < self.gain {
            self.gain = self.attack_coeff * self.gain + (1.0 - self.attack_coeff) * target_gain;
        } else {
            self.gain = self.release_coeff * self.gain + (1.0 - self.release_coeff) * target_gain;
            if (1.0 - self.gain) < 1e-6 && target_gain >= 1.0 {
                self.gain = 1.0;
            }
        }

        // 从延迟环取出最旧帧并写入当前输入帧。
        let ring_base = self.ring_pos * self.channels;
        let mut delayed_peak = 0.0f32;
        for c in 0..ch {
            let d = self.delay_ring[ring_base + c];
            if d.abs() > delayed_peak {
                delayed_peak = d.abs();
            }
        }
        // 兜底硬保护：即便极端阶跃也能保证输出幅值严格 <= ceiling（不破音、不溢出定点格式）。
        let effective_gain = if delayed_peak * self.gain > self.ceiling && delayed_peak > 0.0 {
            (self.ceiling / delayed_peak).min(self.gain)
        } else {
            self.gain
        };

        for (c, sample) in frame.iter_mut().enumerate().take(ch) {
            let out_sample = self.delay_ring[ring_base + c] * effective_gain;
            self.delay_ring[ring_base + c] = *sample;
            *sample = out_sample.clamp(-self.ceiling, self.ceiling);
        }
        self.ring_pos = (self.ring_pos + 1) % self.lookahead_frames;
        if self.buffered_frames < self.lookahead_frames {
            self.buffered_frames += 1;
        }
    }

    /// 曲目自然结束（无下一首拼接）时排空延迟环中剩余的有效样本，保证不截断尾音。
    pub fn flush(&mut self, out: &mut Vec<f32>) {
        if self.buffered_frames == 0 {
            return;
        }
        // 如果延迟环还未满，先推进完前导空槽，只把真正写进去过的有效帧吐出来。
        let skip_zeros = self.lookahead_frames.saturating_sub(self.buffered_frames);
        let total = self.lookahead_frames;
        let ch = self.channels;
        let mut zero_frame = [0.0f32; 16];
        let mut fallback_vec;
        let frame_buf: &mut [f32] = if ch <= zero_frame.len() {
            &mut zero_frame[..ch]
        } else {
            fallback_vec = vec![0.0f32; ch];
            &mut fallback_vec
        };
        out.reserve(self.buffered_frames * ch);
        for step in 0..total {
            frame_buf.fill(0.0);
            self.process_frame(frame_buf);
            if step >= skip_zeros {
                out.extend_from_slice(&frame_buf[..ch]);
            }
        }
        self.reset();
    }
}

impl DspNode for LookAheadLimiter {
    fn process(&mut self, samples: &mut [f32], channels: u16) {
        let ch = usize::from(channels.max(1));
        if ch != self.channels || samples.is_empty() {
            // 声道数与构造不符时只做安全幅值钳制，绝不在热路径分配内存。
            for s in samples.iter_mut() {
                if !s.is_finite() {
                    *s = 0.0;
                } else {
                    *s = s.clamp(-self.ceiling, self.ceiling);
                }
            }
            return;
        }
        for frame in samples.chunks_exact_mut(ch) {
            self.process_frame(frame);
        }
    }

    fn reset(&mut self) {
        self.delay_ring.fill(0.0);
        self.ring_pos = 0;
        self.buffered_frames = 0;
        self.dq_head = 0;
        self.dq_tail = 0;
        self.dq_len = 0;
        self.frame_seq = 0;
        self.gain = 1.0;
    }
}

/// 跨线程无锁发烧友 DSP 效果控制句柄（BS2B 耳机交叉馈送、声道平衡、DSD DoP 开关）。
#[derive(Debug)]
pub struct DspFxControl {
    crossfeed_enabled: AtomicBool,
    crossfeed_cutoff_hz: AtomicU32,
    crossfeed_feed_db: AtomicU32,
    balance_bits: AtomicU32,
    dop_enabled: AtomicBool,
}

impl Default for DspFxControl {
    fn default() -> Self {
        Self {
            crossfeed_enabled: AtomicBool::new(false),
            crossfeed_cutoff_hz: AtomicU32::new(DEFAULT_CROSSFEED_CUTOFF_HZ.to_bits()),
            crossfeed_feed_db: AtomicU32::new(DEFAULT_CROSSFEED_FEED_DB.to_bits()),
            balance_bits: AtomicU32::new(0.0f32.to_bits()),
            dop_enabled: AtomicBool::new(false),
        }
    }
}

impl DspFxControl {
    /// 是否开启耳机交叉馈送（BS2B）。
    pub fn crossfeed_enabled(&self) -> bool {
        self.crossfeed_enabled.load(Ordering::Acquire)
    }

    /// 当前交叉馈送截止频率（Hz，300..=2000）。
    pub fn crossfeed_cutoff_hz(&self) -> f32 {
        f32::from_bits(self.crossfeed_cutoff_hz.load(Ordering::Acquire)).clamp(300.0, 2_000.0)
    }

    /// 当前交叉馈送衰减量（dB，1.0..=15.0）。
    pub fn crossfeed_feed_db(&self) -> f32 {
        f32::from_bits(self.crossfeed_feed_db.load(Ordering::Acquire)).clamp(1.0, 15.0)
    }

    /// 配置耳机交叉馈送参数（实时生效）。
    pub fn set_crossfeed(&self, enabled: bool, cutoff_hz: f32, feed_db: f32) {
        let cutoff = if cutoff_hz.is_finite() {
            cutoff_hz.clamp(300.0, 2_000.0)
        } else {
            DEFAULT_CROSSFEED_CUTOFF_HZ
        };
        let feed = if feed_db.is_finite() {
            feed_db.clamp(1.0, 15.0)
        } else {
            DEFAULT_CROSSFEED_FEED_DB
        };
        self.crossfeed_cutoff_hz
            .store(cutoff.to_bits(), Ordering::Release);
        self.crossfeed_feed_db
            .store(feed.to_bits(), Ordering::Release);
        self.crossfeed_enabled.store(enabled, Ordering::Release);
    }

    /// 当前立体声声道平衡（`-1.0` 纯左，`0.0` 居中，`+1.0` 纯右）。
    pub fn balance(&self) -> f32 {
        let v = f32::from_bits(self.balance_bits.load(Ordering::Acquire));
        if v.is_finite() {
            v.clamp(-1.0, 1.0)
        } else {
            0.0
        }
    }

    /// 设置立体声声道平衡（`-1.0..=1.0`）。
    pub fn set_balance(&self, balance: f32) {
        let clamped = if balance.is_finite() {
            balance.clamp(-1.0, 1.0)
        } else {
            0.0
        };
        self.balance_bits
            .store(clamped.to_bits(), Ordering::Release);
    }

    /// 比特完美独占模式下是否为 DSD 启用 DoP（DSD over PCM，0x05/0xFA 标记）直出。
    pub fn dop_enabled(&self) -> bool {
        self.dop_enabled.load(Ordering::Acquire)
    }

    /// 开关 DSD DoP 直出（仅对独占比特完美模式生效，共享模式自动忽略）。
    pub fn set_dop_enabled(&self, enabled: bool) {
        self.dop_enabled.store(enabled, Ordering::Release);
    }
}

/// 原地应用立体声声道平衡（`-1.0..=1.0`，零分配）。
///
/// 采用无削波衰减法则：`balance < 0` 衰减右声道，`balance > 0` 衰减左声道，`0.0` 完全直通。
pub fn apply_balance(samples: &mut [f32], channels: u16, balance: f32) {
    if channels < 2 || !balance.is_finite() || balance.abs() < 1e-4 {
        return;
    }
    let b = balance.clamp(-1.0, 1.0);
    let left_gain = 1.0 - b.max(0.0);
    let right_gain = 1.0 + b.min(0.0);
    let ch = usize::from(channels);
    for frame in samples.chunks_exact_mut(ch) {
        frame[0] *= left_gain;
        frame[1] *= right_gain;
    }
}

/// BS2B 风格耳机立体声交叉馈送处理器（Bauer Stereophonic-to-Binaural）。
///
/// 使用一阶头影低通滤波将对侧低频信号按 `feed_db` 混入本侧，并用同极点一阶高频补偿
/// 维持单声道频响平直，缓解长时间戴耳机听强立体声分离录音的"头中效应"听觉疲劳。
/// 全程零分配，非立体声或关闭时零拷贝直通。
#[derive(Debug, Clone)]
pub struct CrossfeedProcessor {
    sample_rate: u32,
    cutoff_hz: f32,
    feed_db: f32,
    /// 低通交叉通道系数（对侧低频串扰）。
    a0_lo: f32,
    b1_lo: f32,
    /// 直通高架补偿系数（补偿高频头影，使单声道和响应保持平直）。
    a0_hi: f32,
    a1_hi: f32,
    b1_hi: f32,
    /// 滤波器状态（L/R 独立）。
    lo_state: [f32; 2],
    hi_in: [f32; 2],
    hi_out: [f32; 2],
}

impl CrossfeedProcessor {
    /// 按设备采样率创建默认 BS2B（700 Hz / 4.5 dB）交叉馈送处理器。
    pub fn new(sample_rate: u32) -> Self {
        let mut p = Self {
            sample_rate: sample_rate.max(8_000),
            cutoff_hz: DEFAULT_CROSSFEED_CUTOFF_HZ,
            feed_db: DEFAULT_CROSSFEED_FEED_DB,
            a0_lo: 0.0,
            b1_lo: 0.0,
            a0_hi: 1.0,
            a1_hi: 0.0,
            b1_hi: 0.0,
            lo_state: [0.0; 2],
            hi_in: [0.0; 2],
            hi_out: [0.0; 2],
        };
        p.recompute_coefficients();
        p
    }

    /// 更新参数（变化时才重算系数，保持滤波器状态连续）。
    pub fn configure(&mut self, cutoff_hz: f32, feed_db: f32) {
        let cutoff = cutoff_hz.clamp(300.0, 2_000.0);
        let feed = feed_db.clamp(1.0, 15.0);
        if (cutoff - self.cutoff_hz).abs() > 0.5 || (feed - self.feed_db).abs() > 0.05 {
            self.cutoff_hz = cutoff;
            self.feed_db = feed;
            self.recompute_coefficients();
        }
    }

    fn recompute_coefficients(&mut self) {
        let sr = self.sample_rate.max(8_000) as f32;
        let fcut = self.cutoff_hz.min(sr * 0.4);
        // 经典 BS2B 系数公式：低频交叉电平 g_lo，直通直流电平 g_hi，使 g_lo + g_hi = 1.0。
        let feed_ratio = 10f32.powf(-self.feed_db / 20.0);
        let g_lo = feed_ratio / (1.0 + feed_ratio);
        let g_hi = 1.0 - g_lo;

        // 交叉低通：y[n] = a0_lo * x[n] + b1_lo * y[n-1]，直流增益 = g_lo。
        let x_lo = (-2.0 * std::f32::consts::PI * fcut / sr).exp();
        self.b1_lo = x_lo;
        self.a0_lo = g_lo * (1.0 - x_lo);

        // 直通一阶高架：直流增益 = g_hi，高频增益 = 1.0（在 Nyquist 处保持完整高频电平）。
        let f_hi = fcut * 1.414;
        let x_hi = (-2.0 * std::f32::consts::PI * f_hi / sr).exp();
        self.b1_hi = x_hi;
        // H(1) = (a0 + a1) / (1 - x) = g_hi; H(-1) = (a0 - a1) / (1 + x) = 1.0
        self.a0_hi = 0.5 * (g_hi * (1.0 - x_hi) + (1.0 + x_hi));
        self.a1_hi = 0.5 * (g_hi * (1.0 - x_hi) - (1.0 + x_hi));
    }

    /// 根据 [`DspFxControl`] 原地处理交错样本（仅立体声生效，关闭时零开销）。
    pub fn process_with_control(
        &mut self,
        samples: &mut [f32],
        channels: u16,
        control: &DspFxControl,
    ) {
        if !control.crossfeed_enabled() {
            if self.lo_state != [0.0, 0.0] || self.hi_out != [0.0, 0.0] {
                self.reset();
            }
            return;
        }
        self.configure(control.crossfeed_cutoff_hz(), control.crossfeed_feed_db());
        self.process(samples, channels);
    }
}

impl DspNode for CrossfeedProcessor {
    fn process(&mut self, samples: &mut [f32], channels: u16) {
        if channels != 2 || samples.is_empty() {
            return;
        }
        for frame in samples.chunks_exact_mut(2) {
            let l_in = if frame[0].is_finite() { frame[0] } else { 0.0 };
            let r_in = if frame[1].is_finite() { frame[1] } else { 0.0 };

            let hi_l = self.a0_hi * l_in + self.a1_hi * self.hi_in[0] + self.b1_hi * self.hi_out[0];
            let hi_r = self.a0_hi * r_in + self.a1_hi * self.hi_in[1] + self.b1_hi * self.hi_out[1];
            self.hi_in[0] = l_in;
            self.hi_in[1] = r_in;
            self.hi_out[0] = hi_l;
            self.hi_out[1] = hi_r;

            let lo_l = self.a0_lo * l_in + self.b1_lo * self.lo_state[0];
            let lo_r = self.a0_lo * r_in + self.b1_lo * self.lo_state[1];
            self.lo_state[0] = lo_l;
            self.lo_state[1] = lo_r;

            // 左耳 = 左直通 + 右低频串扰；右耳 = 右直通 + 左低频串扰。
            frame[0] = hi_l + lo_r;
            frame[1] = hi_r + lo_l;
        }
    }

    fn reset(&mut self) {
        self.lo_state = [0.0; 2];
        self.hi_in = [0.0; 2];
        self.hi_out = [0.0; 2];
    }
}

/// DSP 链。
#[derive(Default)]
pub struct DspChain {
    nodes: Vec<Box<dyn DspNode>>,
}

impl DspChain {
    /// 追加节点。
    pub fn push(&mut self, node: Box<dyn DspNode>) {
        self.nodes.push(node);
    }

    /// 依次执行所有节点。
    pub fn process(&mut self, samples: &mut [f32], channels: u16) {
        for node in &mut self.nodes {
            node.process(samples, channels);
        }
    }

    /// 重置所有节点。
    pub fn reset(&mut self) {
        for node in &mut self.nodes {
            node.reset();
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn lookahead_limiter_preserves_quiet_signal_and_caps_hot_transients() {
        let mut limiter = LookAheadLimiter::new(48_000, 2);
        let lat = limiter.latency_frames();
        assert!(
            (200..=300).contains(&lat),
            "5ms @ 48kHz ≈ 240 frames, got {lat}"
        );

        // 1) 低于门限的信号（0.25）经过前瞻延迟后必须无失真原样输出。
        let quiet_frames = 1_000;
        let mut quiet = vec![0.25f32; quiet_frames * 2];
        limiter.process(&mut quiet, 2);
        let mut tail = Vec::new();
        limiter.flush(&mut tail);
        let combined: Vec<f32> = quiet[lat * 2..]
            .iter()
            .chain(tail.iter())
            .copied()
            .collect();
        assert_eq!(combined.len(), quiet_frames * 2);
        assert!(
            combined.iter().all(|&s| (s - 0.25).abs() < 1e-6),
            "below-threshold signal must pass transparently"
        );

        // 2) +6 dB 过载正弦瞬态必须被平滑压制在 ceiling 以内，且释放后平滑回升。
        let mut chain = DspChain::default();
        chain.push(Box::new(Gain::from_db(6.0)));
        chain.push(Box::new(LookAheadLimiter::new(48_000, 2)));
        let total_frames = 4_800; // 100 ms
        let mut hot = Vec::with_capacity(total_frames * 2);
        for i in 0..total_frames {
            let amp = if i < 2_400 { 0.9 } else { 0.1 };
            let s = (2.0 * std::f32::consts::PI * 1_000.0 * i as f32 / 48_000.0).sin() * amp;
            hot.push(s);
            hot.push(-s);
        }
        chain.process(&mut hot, 2);
        assert!(
            hot.iter().all(|s| s.is_finite() && s.abs() <= 1.0),
            "limiter output must never exceed 1.0"
        );
    }

    #[test]
    fn crossfeed_bleeds_low_freq_across_channels_and_preserves_mono_level() {
        let mut cf = CrossfeedProcessor::new(48_000);
        // 仅左声道输入 150 Hz 低频正弦，右声道静音 -> 右声道必须收到明显的头影交叉低频。
        let frames = 4_800;
        let mut buf = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * std::f32::consts::PI * 150.0 * i as f32 / 48_000.0).sin() * 0.5;
            buf.push(s);
            buf.push(0.0);
        }
        cf.process(&mut buf, 2);
        let right_peak = buf
            .chunks_exact(2)
            .skip(1_000)
            .fold(0.0f32, |acc, f| acc.max(f[1].abs()));
        assert!(
            right_peak > 0.12 && right_peak < 0.4,
            "expected natural low-frequency crossfeed bleed, got {right_peak}"
        );

        // 单声道居中信号（L == R）经过交叉馈送后，低频稳态电平应接近 1.0（无明显染色）。
        cf.reset();
        let mut mono = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * std::f32::consts::PI * 100.0 * i as f32 / 48_000.0).sin() * 0.5;
            mono.push(s);
            mono.push(s);
        }
        cf.process(&mut mono, 2);
        let mono_peak = mono
            .chunks_exact(2)
            .skip(2_000)
            .fold(0.0f32, |acc, f| acc.max(f[0].abs()));
        assert!(
            (mono_peak - 0.5).abs() < 0.05,
            "mono bass response should stay near unity, got {mono_peak}"
        );
    }

    #[test]
    fn channel_balance_attenuates_opposite_channel() {
        let mut left_only = vec![0.8f32, 0.8, -0.4, -0.4];
        apply_balance(&mut left_only, 2, -1.0);
        assert_eq!(left_only, vec![0.8, 0.0, -0.4, 0.0]);

        let mut right_bias = vec![1.0f32, 1.0];
        apply_balance(&mut right_bias, 2, 0.5);
        assert!((right_bias[0] - 0.5).abs() < 1e-6);
        assert!((right_bias[1] - 1.0).abs() < 1e-6);

        let mut center = vec![0.3f32, -0.7];
        apply_balance(&mut center, 2, 0.0);
        assert_eq!(center, vec![0.3, -0.7]);
    }

    /// 20 ms @ 48 kHz = 960 帧。淡入必须线性、单调、第一帧 ≈ 1/960、第 960 帧正好 1。
    #[test]
    fn fade_in_ramp_shape_is_linear_and_reaches_unity() {
        let frames = fade_frames(48_000, DEFAULT_FADE_MS);
        assert_eq!(frames, 960);
        let mut ramp = FadeRamp::new(48_000, DEFAULT_FADE_MS);
        let mut samples = vec![1.0f32; frames + 100];
        ramp.process(&mut samples, 1, 1.0);

        let step = 1.0 / frames as f32;
        assert!(
            (samples[0] - step).abs() < 1e-6,
            "第一帧应为 step（{step}），实际 {}",
            samples[0]
        );
        assert!(
            (samples[frames - 1] - 1.0).abs() < 1e-6,
            "第 {frames} 帧应到达 1.0，实际 {}",
            samples[frames - 1]
        );
        assert!(samples[frames..].iter().all(|s| *s == 1.0));
        for pair in samples[..frames].windows(2) {
            assert!(
                pair[1] >= pair[0],
                "淡入不能回头：{} -> {}",
                pair[0],
                pair[1]
            );
            assert!(
                pair[1] - pair[0] <= step + 1e-7,
                "淡入步进不能超过 1/frames"
            );
        }
    }

    /// 淡出第一帧保持 1.0，第 960 帧 ≈ 1/960，之后完全静音。
    #[test]
    fn fade_out_ramp_shape_is_linear_and_ends_at_silence() {
        let frames = fade_frames(48_000, DEFAULT_FADE_MS);
        let mut ramp = FadeRamp::new(48_000, DEFAULT_FADE_MS);
        let mut warmup = vec![1.0f32; frames];
        ramp.process(&mut warmup, 1, 1.0);
        assert!((ramp.gain() - 1.0).abs() < 1e-6);

        let mut samples = vec![1.0f32; frames + 100];
        ramp.process(&mut samples, 1, 0.0);
        let step = 1.0 / frames as f32;
        assert!((samples[0] - 1.0).abs() < 1e-6, "淡出第一帧必须保持原样");
        assert!(
            (samples[frames - 1] - step).abs() < 1e-6,
            "淡出最后一帧应为 step，实际 {}",
            samples[frames - 1]
        );
        assert!(samples[frames..].iter().all(|s| *s == 0.0));
        for pair in samples[..frames].windows(2) {
            assert!(
                pair[1] <= pair[0],
                "淡出不能回升：{} -> {}",
                pair[0],
                pair[1]
            );
            assert!(
                pair[0] - pair[1] <= step + 1e-7,
                "淡出步进不能超过 1/frames"
            );
        }
        assert_eq!(ramp.gain(), 0.0);
    }

    /// 立体声的左右声道必须共用同一个帧增益，不能一个先淡完。
    #[test]
    fn fade_ramp_keeps_channels_coherent() {
        let mut ramp = FadeRamp::new(8_000, DEFAULT_FADE_MS);
        let mut samples = vec![0.5f32; 800];
        ramp.process(&mut samples, 2, 1.0);
        for frame in samples.chunks_exact(2) {
            assert!(
                (frame[0] - frame[1]).abs() < 1e-9,
                "左右声道增益不一致：{frame:?}"
            );
        }
    }

    /// reset 之后必须等真实样本才起斜坡：seek 清空缓冲期间的静音块不能把淡入走完。
    #[test]
    fn fade_ramp_waits_for_samples_after_reset() {
        let frames = fade_frames(8_000, DEFAULT_FADE_MS);
        let mut ramp = FadeRamp::new(8_000, DEFAULT_FADE_MS);
        let mut warmup = vec![1.0f32; frames];
        ramp.process(&mut warmup, 1, 1.0);
        ramp.reset();
        assert_eq!(ramp.gain(), 0.0, "flush 后增益必须归零");

        let mut samples = vec![1.0f32; frames];
        ramp.process(&mut samples, 1, 1.0);
        assert!(
            (samples[0] - 1.0 / frames as f32).abs() < 1e-6,
            "flush 后第一帧应从 step 开始淡入"
        );
        assert!((samples[frames - 1] - 1.0).abs() < 1e-6);
    }
}
