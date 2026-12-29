//! 多设备空间声场渲染与音频分流（Spatial Soundfield DSP）。
//!
//! 职责：
//! 1. 将解码并经过 EQ/限幅后的交错 `f32` PCM 按设备角色（[`SpatialRole`]）或
//!    2D 房间坐标 `(x, y)` 渲染为各台设备的独立声道流；
//! 2. 通过零开销的 [`AudioTap`] 钩子接入 [`crate::session::Session`] 共享链路，
//!    在不开启声场编组时只做一次原子布尔读取，完全不影响正常播放与比特完美路径；
//! 3. 提供设备定位提示音与同步校准节拍音合成，方便用户听音辨位与毫秒级校准。

use std::f32::consts::PI;

/// 房间坐标里的设备声道角色。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default)]
pub enum SpatialRole {
    /// 全频立体声（全屋同步模式）。
    #[default]
    FullStereo,
    /// 前左 / 左声道（L / FL）。
    Left,
    /// 前右 / 右声道（R / FR）。
    Right,
    /// 中置人声 / 居中声像（C）。
    Center,
    /// 低音炮（LFE，120 Hz 二阶低通滤波）。
    Subwoofer,
    /// 后左环绕（SL，去相关环境差值 + 柔和滚降 + 14 ms 哈斯微延迟）。
    SurroundLeft,
    /// 后右环绕（SR，去相关环境差值 + 柔和滚降 + 19 ms 哈斯微延迟）。
    SurroundRight,
    /// 自定义 2D 房间坐标 `(x, y)`，按方位角与距离做连续 VBAP 空间渲染。
    CustomPosition,
}

impl SpatialRole {
    /// 该角色输出给远端设备的声道数（`FullStereo` 为 2，其余单声道为 1）。
    pub const fn output_channels(self) -> u16 {
        match self {
            Self::FullStereo => 2,
            Self::Left
            | Self::Right
            | Self::Center
            | Self::Subwoofer
            | Self::SurroundLeft
            | Self::SurroundRight
            | Self::CustomPosition => 1,
        }
    }

    /// 该角色的推荐默认 2D 房间坐标 `(x, y)`，范围 `-1.0..=1.0`（`+x` 右，`+y` 前）。
    pub const fn default_position(self) -> (f32, f32) {
        match self {
            Self::FullStereo => (0.0, 0.0),
            Self::Left => (-0.72, 0.58),
            Self::Right => (0.72, 0.58),
            Self::Center => (0.0, 0.82),
            Self::Subwoofer => (0.0, 0.50),
            Self::SurroundLeft => (-0.78, -0.56),
            Self::SurroundRight => (0.78, -0.56),
            Self::CustomPosition => (0.0, 0.70),
        }
    }
}

/// 单个声场成员的渲染配置。
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SpatialChannelConfig {
    /// 声道角色。
    pub role: SpatialRole,
    /// 房间 X 坐标（`-1.0` 最左 .. `+1.0` 最右）。
    pub x: f32,
    /// 房间 Y 坐标（`-1.0` 正后 .. `+1.0` 正前）。
    pub y: f32,
    /// 单设备线性增益（`0.0..=2.0`，默认 `1.0`）。
    pub gain: f32,
    /// 是否静音该设备。
    pub muted: bool,
    /// 同组是否存在独立中置设备（存在时左右声道轻微收窄中央重合度，让对白/人声更聚焦）。
    pub has_center_in_group: bool,
}

impl Default for SpatialChannelConfig {
    fn default() -> Self {
        Self {
            role: SpatialRole::FullStereo,
            x: 0.0,
            y: 0.0,
            gain: 1.0,
            muted: false,
            has_center_in_group: false,
        }
    }
}

/// 播放会话的可选实时 PCM 分流钩子。
///
/// 实现者必须保证：
/// - `is_active()` 为无锁原子读取；
/// - `on_pcm()` 绝不长时间阻塞解码线程（网络发送走有界非阻塞通道）。
pub trait AudioTap: Send + Sync {
    /// 当前是否开启了多设备声场编组。
    fn is_active(&self) -> bool;

    /// 在解码线程完成 EQ + 软限幅后、写入本机环形缓冲前调用。
    ///
    /// - `samples`：设备格式的交错 `f32` PCM；实现者可原地改写它（例如把主机自身变为
    ///   左声道/中置，或当主机不发声时置零）。
    /// - `sample_rate` / `channels`：设备输出格式。
    /// - `queued_frames`：当前本机环形缓冲里已排队待播的帧数，用于精确换算本块样本的
    ///   主时钟目标播放时刻 `play_at_master_us`。
    fn on_pcm(&self, samples: &mut [f32], sample_rate: u32, channels: u16, queued_frames: u64);

    /// 播放暂停 / 恢复通知。
    fn on_pause(&self, paused: bool);

    /// 跳转 / 换曲清空通知。
    fn on_seek(&self);

    /// 会话停止通知。
    fn on_stop(&self);
}

/// 二阶 Butterworth 低通滤波器（用于 LFE 120 Hz 分频）。
#[derive(Debug, Clone)]
struct BiquadLowPass {
    b0: f32,
    b1: f32,
    b2: f32,
    a1: f32,
    a2: f32,
    z1: f32,
    z2: f32,
}

impl BiquadLowPass {
    fn new(sample_rate: u32, cutoff_hz: f32) -> Self {
        let fs = sample_rate.max(8_000) as f32;
        let fc = cutoff_hz.clamp(20.0, fs * 0.45);
        let w0 = 2.0 * PI * fc / fs;
        let cos_w0 = w0.cos();
        let alpha = w0.sin() / std::f32::consts::SQRT_2; // Q = 0.7071 (Butterworth)
        let a0 = 1.0 + alpha;
        Self {
            b0: ((1.0 - cos_w0) * 0.5) / a0,
            b1: (1.0 - cos_w0) / a0,
            b2: ((1.0 - cos_w0) * 0.5) / a0,
            a1: (-2.0 * cos_w0) / a0,
            a2: (1.0 - alpha) / a0,
            z1: 0.0,
            z2: 0.0,
        }
    }

    #[inline]
    fn process(&mut self, x: f32) -> f32 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }

    fn reset(&mut self) {
        self.z1 = 0.0;
        self.z2 = 0.0;
    }
}

/// 简易定长环形延迟线（用于环绕声道哈斯微延迟与去相关）。
#[derive(Debug, Clone)]
struct DelayLine {
    buf: Vec<f32>,
    cursor: usize,
}

impl DelayLine {
    fn new(delay_samples: usize) -> Self {
        Self {
            buf: vec![0.0; delay_samples.max(1)],
            cursor: 0,
        }
    }

    #[inline]
    fn process(&mut self, input: f32) -> f32 {
        let out = self.buf[self.cursor];
        self.buf[self.cursor] = input;
        self.cursor += 1;
        if self.cursor >= self.buf.len() {
            self.cursor = 0;
        }
        out
    }

    fn reset(&mut self) {
        self.buf.fill(0.0);
        self.cursor = 0;
    }
}

/// 一阶低通滤波器（环绕声道 6.5 kHz 柔和空气感滚降）。
#[derive(Debug, Clone)]
struct OnePoleLowPass {
    alpha: f32,
    state: f32,
}

impl OnePoleLowPass {
    fn new(sample_rate: u32, cutoff_hz: f32) -> Self {
        let fs = sample_rate.max(8_000) as f32;
        let rc = 1.0 / (2.0 * PI * cutoff_hz.clamp(200.0, fs * 0.45));
        let dt = 1.0 / fs;
        Self {
            alpha: dt / (rc + dt),
            state: 0.0,
        }
    }

    #[inline]
    fn process(&mut self, x: f32) -> f32 {
        self.state += self.alpha * (x - self.state);
        self.state
    }

    fn reset(&mut self) {
        self.state = 0.0;
    }
}

/// 每个设备独享的有状态空间声道渲染器。
#[derive(Debug, Clone)]
pub struct SpatialChannelExtractor {
    sample_rate: u32,
    config: SpatialChannelConfig,
    lfe_lpf: BiquadLowPass,
    surround_lpf_l: OnePoleLowPass,
    surround_lpf_r: OnePoleLowPass,
    surround_delay_l: DelayLine,
    surround_delay_r: DelayLine,
}

impl SpatialChannelExtractor {
    /// 按采样率与成员配置创建渲染器。
    pub fn new(sample_rate: u32, config: SpatialChannelConfig) -> Self {
        let sr = sample_rate.max(8_000);
        let delay_l = ((sr as f32) * 0.014).round() as usize; // 14 ms
        let delay_r = ((sr as f32) * 0.019).round() as usize; // 19 ms（左右不对称避免梳状滤波）
        Self {
            sample_rate: sr,
            config,
            lfe_lpf: BiquadLowPass::new(sr, 120.0),
            surround_lpf_l: OnePoleLowPass::new(sr, 6_500.0),
            surround_lpf_r: OnePoleLowPass::new(sr, 6_500.0),
            surround_delay_l: DelayLine::new(delay_l),
            surround_delay_r: DelayLine::new(delay_r),
        }
    }

    /// 当前渲染配置。
    pub fn config(&self) -> SpatialChannelConfig {
        self.config
    }

    /// 热更新配置（不中断播放）。
    pub fn set_config(&mut self, config: SpatialChannelConfig) {
        self.config = config;
    }

    /// 采样率变化时重建内部滤波器。
    pub fn ensure_sample_rate(&mut self, sample_rate: u32) {
        let sr = sample_rate.max(8_000);
        if sr != self.sample_rate {
            *self = Self::new(sr, self.config);
        }
    }

    /// 跳转 / 切歌时重置滤波器与延迟线历史。
    pub fn reset(&mut self) {
        self.lfe_lpf.reset();
        self.surround_lpf_l.reset();
        self.surround_lpf_r.reset();
        self.surround_delay_l.reset();
        self.surround_delay_r.reset();
    }

    /// 把交错输入样本渲染到 `out` 中，返回输出声道数（`1` 或 `2`）。
    pub fn extract_into(&mut self, input: &[f32], in_channels: u16, out: &mut Vec<f32>) -> u16 {
        let in_ch = usize::from(in_channels.max(1));
        let frames = input.len() / in_ch;
        let out_ch = self.config.role.output_channels();
        out.clear();
        out.reserve(frames * usize::from(out_ch));

        let gain = sanitize_gain(self.config.gain);
        if self.config.muted || gain <= 0.0001 {
            out.resize(frames * usize::from(out_ch), 0.0);
            return out_ch;
        }
        for f in 0..frames {
            let base = f * in_ch;
            let (l, r, c_native, lfe_native, sl_native, sr_native) =
                unpack_frame(&input[base..base + in_ch]);
            match self.config.role {
                SpatialRole::FullStereo => {
                    out.push(soft_limit(l * gain));
                    out.push(soft_limit(r * gain));
                }
                SpatialRole::Left => {
                    let s = if self.config.has_center_in_group {
                        l - 0.18 * (l + r) * 0.5
                    } else {
                        l
                    };
                    out.push(soft_limit(s * gain));
                }
                SpatialRole::Right => {
                    let s = if self.config.has_center_in_group {
                        r - 0.18 * (l + r) * 0.5
                    } else {
                        r
                    };
                    out.push(soft_limit(s * gain));
                }
                SpatialRole::Center => {
                    let s = c_native.unwrap_or_else(|| extract_center_mid(l, r));
                    out.push(soft_limit(s * gain));
                }
                SpatialRole::Subwoofer => {
                    let raw = lfe_native.unwrap_or((l + r) * 0.5);
                    let low = self.lfe_lpf.process(raw) * 1.15;
                    out.push(soft_limit(low * gain));
                }
                SpatialRole::SurroundLeft => {
                    let raw = sl_native.unwrap_or_else(|| {
                        let diff = (l - r) * 0.65 + l * 0.20;
                        let filtered = self.surround_lpf_l.process(diff);
                        self.surround_delay_l.process(filtered)
                    });
                    out.push(soft_limit(raw * gain));
                }
                SpatialRole::SurroundRight => {
                    let raw = sr_native.unwrap_or_else(|| {
                        let diff = (r - l) * 0.65 + r * 0.20;
                        let filtered = self.surround_lpf_r.process(diff);
                        self.surround_delay_r.process(filtered)
                    });
                    out.push(soft_limit(raw * gain));
                }
                SpatialRole::CustomPosition => {
                    let s = self.render_custom_2d(l, r, c_native, sl_native, sr_native);
                    out.push(soft_limit(s * gain));
                }
            }
        }
        out_ch
    }

    /// 原地改写主机本地输出样本（用于主机自己也作为声场成员发声时）。
    ///
    /// 单声道角色会镜像写到本机立体声的左右声道，让主机外放/音箱以正常响度发声。
    pub fn apply_in_place(&mut self, samples: &mut [f32], channels: u16) {
        let ch = usize::from(channels.max(1));
        let frames = samples.len() / ch;
        let gain = sanitize_gain(self.config.gain);
        if self.config.muted || gain <= 0.0001 {
            samples.fill(0.0);
            return;
        }
        for f in 0..frames {
            let base = f * ch;
            let frame = &mut samples[base..base + ch];
            let (l, r, c_native, lfe_native, sl_native, sr_native) = unpack_frame(frame);
            match self.config.role {
                SpatialRole::FullStereo => {
                    if ch >= 2 {
                        frame[0] = soft_limit(l * gain);
                        frame[1] = soft_limit(r * gain);
                        for s in &mut frame[2..] {
                            *s = soft_limit(*s * gain);
                        }
                    } else {
                        frame[0] = soft_limit((l + r) * 0.5 * gain);
                    }
                }
                _ => {
                    let mono = match self.config.role {
                        SpatialRole::Left => {
                            if self.config.has_center_in_group {
                                l - 0.18 * (l + r) * 0.5
                            } else {
                                l
                            }
                        }
                        SpatialRole::Right => {
                            if self.config.has_center_in_group {
                                r - 0.18 * (l + r) * 0.5
                            } else {
                                r
                            }
                        }
                        SpatialRole::Center => c_native.unwrap_or_else(|| extract_center_mid(l, r)),
                        SpatialRole::Subwoofer => {
                            let raw = lfe_native.unwrap_or((l + r) * 0.5);
                            self.lfe_lpf.process(raw) * 1.15
                        }
                        SpatialRole::SurroundLeft => sl_native.unwrap_or_else(|| {
                            let diff = (l - r) * 0.65 + l * 0.20;
                            let filtered = self.surround_lpf_l.process(diff);
                            self.surround_delay_l.process(filtered)
                        }),
                        SpatialRole::SurroundRight => sr_native.unwrap_or_else(|| {
                            let diff = (r - l) * 0.65 + r * 0.20;
                            let filtered = self.surround_lpf_r.process(diff);
                            self.surround_delay_r.process(filtered)
                        }),
                        SpatialRole::CustomPosition => {
                            self.render_custom_2d(l, r, c_native, sl_native, sr_native)
                        }
                        SpatialRole::FullStereo => unreachable!(),
                    };
                    let limited = soft_limit(mono * gain);
                    for s in frame.iter_mut() {
                        *s = limited;
                    }
                }
            }
        }
    }

    /// 连续 2D 房间坐标 `(x, y)` 空间声场渲染（VBAP 方位加权 + 前后声场解耦）。
    ///
    /// 听音位位于 `(0, 0)`，`+y` 为正前，`-y` 为正后，`+x` 为正右，`-x` 为正左：
    /// - 靠左 (`x < 0`) 偏向 `L`，靠右 (`x > 0`) 偏向 `R`，居中 (`x ≈ 0, y > 0`) 偏向 `Center`；
    /// - 位于后半球 (`y < 0`) 时平滑切入去相关环境环绕声，营造真实空间包围感。
    fn render_custom_2d(
        &mut self,
        l: f32,
        r: f32,
        c_native: Option<f32>,
        sl_native: Option<f32>,
        sr_native: Option<f32>,
    ) -> f32 {
        let x = if self.config.x.is_finite() {
            self.config.x.clamp(-1.0, 1.0)
        } else {
            0.0
        };
        let y = if self.config.y.is_finite() {
            self.config.y.clamp(-1.0, 1.0)
        } else {
            0.0
        };
        let dist = (x * x + y * y).sqrt();
        if dist < 0.08 {
            // 贴近听音中心时给均衡混合声。
            return (l + r) * 0.5;
        }
        let nx = x / dist;
        let ny = y / dist;

        // 水平恒功率声像（pan ∈ [-1, 1] -> angle ∈ [0, π/2]）。
        let pan = ((nx + 1.0) * 0.5).clamp(0.0, 1.0);
        let angle = pan * (PI * 0.5);
        let w_l = angle.cos();
        let w_r = angle.sin();
        let front_lr = l * w_l + r * w_r;

        // 正前方扇区增加人声/居中声像聚焦。
        let center_sig = c_native.unwrap_or_else(|| extract_center_mid(l, r));
        let front_focus = ny.max(0.0) * (1.0 - nx.abs()).clamp(0.0, 1.0);
        let front_mix = front_lr * (1.0 - 0.35 * front_focus) + center_sig * (0.45 * front_focus);

        // 后半球平滑切入去相关环绕信号。
        let rear_amount = (-ny).clamp(0.0, 1.0);
        if rear_amount <= 0.001 {
            return front_mix;
        }
        let sl = sl_native.unwrap_or_else(|| {
            let diff = (l - r) * 0.65 + l * 0.20;
            let filtered = self.surround_lpf_l.process(diff);
            self.surround_delay_l.process(filtered)
        });
        let sr = sr_native.unwrap_or_else(|| {
            let diff = (r - l) * 0.65 + r * 0.20;
            let filtered = self.surround_lpf_r.process(diff);
            self.surround_delay_r.process(filtered)
        });
        let rear_mix = sl * w_l + sr * w_r;
        // 轻微等功率前后过渡。
        let rear_angle = rear_amount * (PI * 0.5);
        front_mix * rear_angle.cos() + rear_mix * rear_angle.sin()
    }
}

#[inline]
fn finite_or_zero(x: f32) -> f32 {
    if x.is_finite() {
        x
    } else {
        0.0
    }
}

#[inline]
fn sanitize_gain(gain: f32) -> f32 {
    if gain.is_finite() {
        gain.clamp(0.0, 2.0)
    } else {
        0.0
    }
}

/// 从交错帧解包最多 6 声道（按 WAV/FLAC/SMPTE 标准序：`FL, FR, C, LFE, SL, SR`）。
#[inline]
fn unpack_frame(frame: &[f32]) -> (f32, f32, Option<f32>, Option<f32>, Option<f32>, Option<f32>) {
    match frame.len() {
        0 => (0.0, 0.0, None, None, None, None),
        1 => {
            let s = finite_or_zero(frame[0]);
            (s, s, None, None, None, None)
        }
        2 => (
            finite_or_zero(frame[0]),
            finite_or_zero(frame[1]),
            None,
            None,
            None,
            None,
        ),
        3 => (
            finite_or_zero(frame[0]),
            finite_or_zero(frame[1]),
            Some(finite_or_zero(frame[2])),
            None,
            None,
            None,
        ),
        4 => (
            finite_or_zero(frame[0]),
            finite_or_zero(frame[1]),
            None,
            None,
            Some(finite_or_zero(frame[2])),
            Some(finite_or_zero(frame[3])),
        ),
        5 => (
            finite_or_zero(frame[0]),
            finite_or_zero(frame[1]),
            Some(finite_or_zero(frame[2])),
            None,
            Some(finite_or_zero(frame[3])),
            Some(finite_or_zero(frame[4])),
        ),
        _ => (
            finite_or_zero(frame[0]),
            finite_or_zero(frame[1]),
            Some(finite_or_zero(frame[2])),
            Some(finite_or_zero(frame[3])),
            Some(finite_or_zero(frame[4])),
            Some(finite_or_zero(frame[5])),
        ),
    }
}

/// 基于双声道相关性提取稳定居中声像（保留人声与居中乐器，削弱反相环境声）。
#[inline]
fn extract_center_mid(l: f32, r: f32) -> f32 {
    let mid = (l + r) * 0.5;
    // 同相时强化居中提取，反相（纯环绕/宽声场）时柔和衰减。
    let same_sign = if (l >= 0.0 && r >= 0.0) || (l <= 0.0 && r <= 0.0) {
        1.0
    } else {
        0.35
    };
    mid * same_sign
}

/// 软限幅，防止增益叠加强削波；同时拦截 `NaN`/`Inf` 防止毒化下游音频总线。
#[inline]
fn soft_limit(x: f32) -> f32 {
    if !x.is_finite() {
        return 0.0;
    }
    if x.abs() <= 0.92 {
        x
    } else {
        x.signum() * (0.92 + 0.08 * ((x.abs() - 0.92) / 0.08).tanh())
    }
}

/// 把 `f32` PCM 量化成小端 `s16le` 字节流（用于局域网实时流传输）。
pub fn encode_s16le(samples: &[f32], out: &mut Vec<u8>) {
    out.clear();
    out.reserve(samples.len() * 2);
    for &s in samples {
        let clamped = if s.is_finite() {
            s.clamp(-1.0, 1.0)
        } else {
            0.0
        };
        let q = (clamped * 32767.0).round() as i16;
        out.extend_from_slice(&q.to_le_bytes());
    }
}

/// 把小端 `s16le` 字节流解码回 `f32` PCM。
pub fn decode_s16le(bytes: &[u8], out: &mut Vec<f32>) {
    out.clear();
    let count = bytes.len() / 2;
    out.reserve(count);
    for chunk in bytes.chunks_exact(2) {
        let v = i16::from_le_bytes([chunk[0], chunk[1]]);
        out.push(f32::from(v) / 32768.0);
    }
}

/// 合成柔和双谐波定位提示音（约 280 ms，用于点选设备时听音辨位）。
pub fn synthesize_locate_chime(sample_rate: u32, channels: u16) -> Vec<f32> {
    let sr = sample_rate.max(8_000) as f32;
    let ch = usize::from(channels.max(1));
    let total_frames = (sr * 0.28) as usize;
    let mut out = Vec::with_capacity(total_frames * ch);
    for i in 0..total_frames {
        let t = i as f32 / sr;
        let attack = (t / 0.008).min(1.0);
        let decay = (-t * 10.5).exp();
        let env = attack * decay * 0.42;
        let tone = (2.0 * PI * 587.33 * t).sin() * 0.65 + (2.0 * PI * 880.0 * t).sin() * 0.35;
        let s = tone * env;
        for _ in 0..ch {
            out.push(s);
        }
    }
    out
}

/// 合成清脆的同步校准节拍音（约 18 ms 瞬态木鱼脉冲，便于人耳微调毫秒延迟对齐）。
pub fn synthesize_sync_click(sample_rate: u32, channels: u16) -> Vec<f32> {
    let sr = sample_rate.max(8_000) as f32;
    let ch = usize::from(channels.max(1));
    let total_frames = (sr * 0.025) as usize;
    let mut out = Vec::with_capacity(total_frames * ch);
    for i in 0..total_frames {
        let t = i as f32 / sr;
        let attack = (t / 0.0008).min(1.0);
        let decay = (-t * 180.0).exp();
        let env = attack * decay * 0.65;
        let tone = (2.0 * PI * 1_850.0 * t).sin() * 0.7 + (2.0 * PI * 3_200.0 * t).sin() * 0.3;
        let s = tone * env;
        for _ in 0..ch {
            out.push(s);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn left_and_right_extract_clean_channels() {
        let input = vec![0.8, -0.4, 0.2, 0.9, -0.5, 0.1];
        let mut left = SpatialChannelExtractor::new(
            48_000,
            SpatialChannelConfig {
                role: SpatialRole::Left,
                ..Default::default()
            },
        );
        let mut right = SpatialChannelExtractor::new(
            48_000,
            SpatialChannelConfig {
                role: SpatialRole::Right,
                ..Default::default()
            },
        );
        let mut out_l = Vec::new();
        let mut out_r = Vec::new();
        assert_eq!(left.extract_into(&input, 2, &mut out_l), 1);
        assert_eq!(right.extract_into(&input, 2, &mut out_r), 1);
        assert_eq!(out_l.len(), 3);
        assert_eq!(out_r.len(), 3);
        assert!((out_l[0] - 0.8).abs() < 1e-4);
        assert!((out_r[0] - (-0.4)).abs() < 1e-4);
        assert!((out_l[1] - 0.2).abs() < 1e-4);
        assert!((out_r[1] - 0.9).abs() < 1e-4);
    }

    #[test]
    fn subwoofer_attenuates_high_frequencies_and_preserves_bass() {
        let sr = 48_000u32;
        let frames = 4_800usize;
        let make_sine = |freq: f32| -> Vec<f32> {
            (0..frames)
                .flat_map(|i| {
                    let s = (2.0 * PI * freq * (i as f32) / sr as f32).sin() * 0.5;
                    [s, s]
                })
                .collect()
        };
        let mut sub_low = SpatialChannelExtractor::new(
            sr,
            SpatialChannelConfig {
                role: SpatialRole::Subwoofer,
                ..Default::default()
            },
        );
        let mut sub_high = sub_low.clone();
        let mut out_low = Vec::new();
        let mut out_high = Vec::new();
        sub_low.extract_into(&make_sine(60.0), 2, &mut out_low);
        sub_high.extract_into(&make_sine(2_000.0), 2, &mut out_high);
        let rms = |xs: &[f32]| -> f32 {
            let tail = &xs[xs.len() / 2..];
            (tail.iter().map(|v| v * v).sum::<f32>() / tail.len() as f32).sqrt()
        };
        assert!(rms(&out_low) > 0.30, "60Hz bass should pass subwoofer LPF");
        assert!(
            rms(&out_high) < 0.01,
            "2kHz tone should be strongly attenuated by subwoofer LPF"
        );
    }

    #[test]
    fn custom_2d_position_pans_left_right_and_rear() {
        let mut left_only = Vec::new();
        for i in 0..2_000 {
            let s = (2.0 * PI * 440.0 * i as f32 / 48_000.0).sin() * 0.6;
            left_only.push(s);
            left_only.push(0.0);
        }
        let mut pos_l = SpatialChannelExtractor::new(
            48_000,
            SpatialChannelConfig {
                role: SpatialRole::CustomPosition,
                x: -0.9,
                y: 0.4,
                ..Default::default()
            },
        );
        let mut pos_r = SpatialChannelExtractor::new(
            48_000,
            SpatialChannelConfig {
                role: SpatialRole::CustomPosition,
                x: 0.9,
                y: 0.4,
                ..Default::default()
            },
        );
        let mut out_l = Vec::new();
        let mut out_r = Vec::new();
        pos_l.extract_into(&left_only, 2, &mut out_l);
        pos_r.extract_into(&left_only, 2, &mut out_r);
        let energy = |xs: &[f32]| xs.iter().map(|v| v * v).sum::<f32>();
        assert!(
            energy(&out_l) > energy(&out_r) * 10.0,
            "left speaker should dominate left-only signal"
        );
    }

    #[test]
    fn s16le_roundtrip_preserves_signal() {
        let src = vec![-1.0, -0.5, 0.0, 0.25, 0.99];
        let mut bytes = Vec::new();
        let mut dst = Vec::new();
        encode_s16le(&src, &mut bytes);
        decode_s16le(&bytes, &mut dst);
        assert_eq!(dst.len(), src.len());
        for (a, b) in src.iter().zip(dst.iter()) {
            assert!((a - b).abs() < 0.001, "mismatch {a} vs {b}");
        }
    }

    #[test]
    fn locate_and_sync_tones_are_non_silent_and_bounded() {
        let chime = synthesize_locate_chime(48_000, 2);
        let click = synthesize_sync_click(48_000, 1);
        assert!(!chime.is_empty());
        assert!(!click.is_empty());
        assert!(chime.iter().any(|v| v.abs() > 0.1));
        assert!(click.iter().any(|v| v.abs() > 0.2));
        assert!(chime.iter().all(|v| v.abs() <= 1.0));
        assert!(click.iter().all(|v| v.abs() <= 1.0));
    }

    /// Bug #30d：后半球 2D 渲染的左右环绕低通滤波器必须各自独立，
    /// 避免反相 `(l - r)` / `(r - l)` 共用同一状态相互抵消。
    #[test]
    fn custom_2d_rear_uses_independent_left_and_right_surround_lpfs() {
        let sr = 48_000u32;
        let frames = 4_000usize;
        // 构造反相低频立体声信号 (l = +s, r = -s)：
        // 左环绕输入 diff_l = +1.5 * s，右环绕输入 diff_r = -1.5 * s。
        let mut antiphase = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * PI * 300.0 * (i as f32) / sr as f32).sin() * 0.4;
            antiphase.push(s);
            antiphase.push(-s);
        }

        // 正后偏左（x = -0.7, y = -0.7）与独立 SurroundLeft 的低通特性应保持一致（不会因共享 LPF 衰减过半）。
        let mut rear_left = SpatialChannelExtractor::new(
            sr,
            SpatialChannelConfig {
                role: SpatialRole::CustomPosition,
                x: -0.99,
                y: -0.99,
                ..Default::default()
            },
        );
        // 用独立 SurroundLeft 做参照（x = -1, y = -1 时 rear_amount ≈ 0.707, w_l 偏左）。
        let mut ref_sl = SpatialChannelExtractor::new(
            sr,
            SpatialChannelConfig {
                role: SpatialRole::SurroundLeft,
                ..Default::default()
            },
        );
        // 校验纯后方（x = 0, y = -1，w_l == w_r == cos(π/4)）时，
        // 只要 L/R LPF 独立，sl 与 sr 经 14ms/19ms 不对称延迟不会抵消，且能量显著大于共享单 LPF。
        let mut pure_rear = SpatialChannelExtractor::new(
            sr,
            SpatialChannelConfig {
                role: SpatialRole::CustomPosition,
                x: -0.2,
                y: -0.98,
                ..Default::default()
            },
        );
        let mut out_rear = Vec::new();
        let mut out_sl = Vec::new();
        let mut out_pure = Vec::new();
        rear_left.extract_into(&antiphase, 2, &mut out_rear);
        ref_sl.extract_into(&antiphase, 2, &mut out_sl);
        pure_rear.extract_into(&antiphase, 2, &mut out_pure);

        let rms = |xs: &[f32]| -> f32 {
            let tail = &xs[xs.len() / 2..];
            (tail.iter().map(|v| v * v).sum::<f32>() / tail.len() as f32).sqrt()
        };
        assert!(
            rms(&out_rear) > 0.20,
            "rear-left custom_2d energy too low: {}",
            rms(&out_rear)
        );
        assert!(
            rms(&out_pure) > rms(&out_sl) * 0.45,
            "rear custom_2d should preserve ambient L-R signal without cross-channel LPF cancellation: pure={}, sl={}",
            rms(&out_pure),
            rms(&out_sl)
        );
    }

    #[test]
    fn non_finite_gain_coords_and_samples_never_propagate_nan() {
        let mut ext = SpatialChannelExtractor::new(
            48_000,
            SpatialChannelConfig {
                role: SpatialRole::CustomPosition,
                gain: f32::NAN,
                x: f32::NAN,
                y: f32::INFINITY,
                ..Default::default()
            },
        );
        let mut out = Vec::new();
        ext.extract_into(&[0.5, -0.5, f32::NAN, f32::INFINITY], 2, &mut out);
        assert!(out.iter().all(|s| s.is_finite() && *s == 0.0));

        // Finite gain with NaN coords & NaN input samples must stay finite.
        ext.set_config(SpatialChannelConfig {
            role: SpatialRole::CustomPosition,
            gain: 1.0,
            x: f32::NAN,
            y: f32::NEG_INFINITY,
            ..Default::default()
        });
        let mut buf = vec![f32::NAN, 0.5, f32::INFINITY, -0.5];
        ext.apply_in_place(&mut buf, 2);
        assert!(buf.iter().all(|s| s.is_finite()));

        let mut encoded = Vec::new();
        encode_s16le(&[f32::NAN, f32::INFINITY, f32::NEG_INFINITY], &mut encoded);
        assert_eq!(encoded, vec![0u8; 6]);
    }
}
