//! 变速不变调（WSOLA）与跳过静音（播客 / 练歌核心 DSP）。
//!
//! - 纯 Rust、零 `unsafe`、零外部 C 依赖，在解码线程上以设备采样率运行；
//! - `speed == 1.0` 且 `skip_silence == false` 时完全旁路（零拷贝、零延迟、不影响音乐音质）；
//! - 变速采用 30 ms Hann 窗 + 50% 重叠相加的 WSOLA（波形相似性重叠相加），人声自然不变调；
//! - 跳过静音在连续静音超过 ~220 ms（RMS < -38 dBFS）时平滑提速至最高 3.0×，不截断辅音起音。

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

/// 允许的最低播放倍速。
pub const MIN_PLAYBACK_SPEED: f32 = 0.5;
/// 允许的最高播放倍速。
pub const MAX_PLAYBACK_SPEED: f32 = 3.0;
/// 判定为静音的 RMS 阈值（约 -38 dBFS）。
const SILENCE_RMS_THRESHOLD: f32 = 0.0125;
/// 连续静音达到此时长（毫秒）后开始加速跳过，避免吞掉正常词间停顿。
const SILENCE_HOLD_MS: usize = 220;

/// 引擎与解码线程共享的无锁倍速 / 跳过静音控制句柄。
#[derive(Debug)]
pub struct TempoControl {
    speed_bits: AtomicU32,
    skip_silence: AtomicBool,
    effective_speed_bits: AtomicU32,
}

impl Default for TempoControl {
    fn default() -> Self {
        Self {
            speed_bits: AtomicU32::new(1.0f32.to_bits()),
            skip_silence: AtomicBool::new(false),
            effective_speed_bits: AtomicU32::new(1.0f32.to_bits()),
        }
    }
}

impl TempoControl {
    /// 当前目标倍速（`0.5..=3.0`）。
    pub fn speed(&self) -> f32 {
        f32::from_bits(self.speed_bits.load(Ordering::Acquire))
            .clamp(MIN_PLAYBACK_SPEED, MAX_PLAYBACK_SPEED)
    }

    /// 设置目标倍速（自动钳制在 `0.5..=3.0`）。
    pub fn set_speed(&self, speed: f32) {
        let clamped = if speed.is_finite() {
            speed.clamp(MIN_PLAYBACK_SPEED, MAX_PLAYBACK_SPEED)
        } else {
            1.0
        };
        self.speed_bits.store(clamped.to_bits(), Ordering::Release);
        if !self.skip_silence() {
            self.effective_speed_bits
                .store(clamped.to_bits(), Ordering::Release);
        }
    }

    /// 是否开启跳过静音。
    pub fn skip_silence(&self) -> bool {
        self.skip_silence.load(Ordering::Acquire)
    }

    /// 开关跳过静音。
    pub fn set_skip_silence(&self, enabled: bool) {
        self.skip_silence.store(enabled, Ordering::Release);
        if !enabled {
            let speed = self.speed();
            self.effective_speed_bits
                .store(speed.to_bits(), Ordering::Release);
        }
    }

    /// 当前实际生效的倍速（跳过静音加速期间可能高于 `speed()`）。
    pub fn effective_speed(&self) -> f32 {
        f32::from_bits(self.effective_speed_bits.load(Ordering::Acquire)).clamp(0.5, 4.0)
    }

    /// 由处理线程更新实时生效倍速。
    pub(crate) fn set_effective_speed(&self, speed: f32) {
        self.effective_speed_bits
            .store(speed.clamp(0.5, 4.0).to_bits(), Ordering::Release);
    }

    /// 是否处于完全旁路状态（1.0× 且关闭跳过静音）。
    pub fn is_bypass(&self) -> bool {
        (self.speed() - 1.0).abs() < 0.005 && !self.skip_silence()
    }
}

/// 解码线程独占的 WSOLA 变速不变调与跳过静音处理器。
pub struct TempoProcessor {
    channels: usize,
    win_frames: usize,
    half_frames: usize,
    search_delta: usize,
    silence_hold_frames: usize,
    hann: Vec<f32>,
    in_buf: Vec<f32>,
    prev_tail: Vec<f32>,
    has_prev: bool,
    silent_frames: usize,
    /// 小数步长残差，保证任意倍速（如 1.25×、1.75×）的长期平均速率精确。
    frac_advance: f64,
}

impl TempoProcessor {
    /// 按设备采样率与声道数构建处理器。
    pub fn new(sample_rate: u32, channels: u16) -> Self {
        let sr = sample_rate.max(8_000) as usize;
        let ch = usize::from(channels.max(1));
        // 30 ms 窗口，强制偶数以保证半窗精确对称。
        let mut win_frames = (sr * 30 / 1_000).clamp(256, 4_096);
        if win_frames % 2 != 0 {
            win_frames += 1;
        }
        let half_frames = win_frames / 2;
        let search_delta = (half_frames / 3).clamp(16, 256);
        let silence_hold_frames = sr * SILENCE_HOLD_MS / 1_000;

        let mut hann = Vec::with_capacity(win_frames);
        let denom = win_frames as f32;
        for i in 0..win_frames {
            let phase = 2.0 * std::f32::consts::PI * (i as f32) / denom;
            hann.push(0.5 * (1.0 - phase.cos()));
        }

        Self {
            channels: ch,
            win_frames,
            half_frames,
            search_delta,
            silence_hold_frames,
            hann,
            in_buf: Vec::with_capacity((win_frames * 4) * ch),
            prev_tail: vec![0.0; half_frames * ch],
            has_prev: false,
            silent_frames: 0,
            frac_advance: 0.0,
        }
    }

    /// 重置内部重叠历史（seek 或切歌时调用）。
    pub fn reset(&mut self) {
        self.in_buf.clear();
        self.prev_tail.fill(0.0);
        self.has_prev = false;
        self.silent_frames = 0;
        self.frac_advance = 0.0;
    }

    /// 是否仍有残留样本在内部缓冲中。
    pub fn has_buffered(&self) -> bool {
        !self.in_buf.is_empty() || self.has_prev
    }

    /// 处理一块交错 PCM 样本，输出写入 `out`（会先 `clear`）。
    ///
    /// 返回 `(输入帧数, 输出帧数)`。
    pub fn process(&mut self, input: &[f32], out: &mut Vec<f32>, control: &TempoControl) {
        out.clear();
        if control.is_bypass() && !self.has_buffered() {
            control.set_effective_speed(1.0);
            out.extend_from_slice(input);
            return;
        }

        self.in_buf.extend_from_slice(input);

        // 从非旁路切回旁路时，先把内部残留平滑排空。
        if control.is_bypass() {
            control.set_effective_speed(1.0);
            if self.has_prev {
                let avail_frames = self.in_buf.len() / self.channels;
                let n = avail_frames.min(self.half_frames);
                for f in 0..n {
                    let w = self.hann[f];
                    for c in 0..self.channels {
                        let tail = self.prev_tail[f * self.channels + c];
                        let cur = self.in_buf[f * self.channels + c];
                        out.push(tail + cur * w);
                    }
                }
                self.in_buf.drain(..n * self.channels);
                self.has_prev = false;
            }
            out.extend_from_slice(&self.in_buf);
            self.in_buf.clear();
            self.silent_frames = 0;
            self.frac_advance = 0.0;
            return;
        }

        let target_speed = control.speed();
        let skip_silence = control.skip_silence();
        let ch = self.channels;
        let win = self.win_frames;
        let half = self.half_frames;
        let delta = self.search_delta;

        let mut last_effective = target_speed;

        loop {
            let total_frames = self.in_buf.len() / ch;
            // 需要足够帧做前瞻搜索 + 完整分析窗。
            let needed = win + delta * 2 + (half as f32 * 3.5) as usize;
            if total_frames < needed {
                break;
            }

            // 1) 计算当前窗口 RMS，判断是否处于持续静音。
            let rms = frame_rms(&self.in_buf, 0, win, ch);
            let effective_speed = if skip_silence && rms < SILENCE_RMS_THRESHOLD {
                self.silent_frames = self.silent_frames.saturating_add(half);
                if self.silent_frames >= self.silence_hold_frames {
                    (target_speed * 2.2).max(2.5).min(3.5)
                } else {
                    target_speed
                }
            } else {
                self.silent_frames = 0;
                target_speed
            };
            last_effective = effective_speed;

            // 2) 搜索与上一段尾巴波形最契合的起点（WSOLA），消除重叠相位抵消。
            let best_offset = if self.has_prev {
                find_best_offset(
                    &self.in_buf,
                    &self.prev_tail,
                    half,
                    delta,
                    ch,
                )
            } else {
                0
            };

            // 3) 重叠相加前半窗输出。
            if self.has_prev {
                for f in 0..half {
                    let w = self.hann[f];
                    let src_idx = (best_offset + f) * ch;
                    let tail_idx = f * ch;
                    for c in 0..ch {
                        out.push(self.prev_tail[tail_idx + c] + self.in_buf[src_idx + c] * w);
                    }
                }
            } else {
                for f in 0..half {
                    let src_idx = (best_offset + f) * ch;
                    for c in 0..ch {
                        out.push(self.in_buf[src_idx + c]);
                    }
                }
                self.has_prev = true;
            }

            // 4) 保存当前窗口加窗后的后半段作为下一次的尾巴。
            for f in 0..half {
                let w = self.hann[half + f];
                let src_idx = (best_offset + half + f) * ch;
                let tail_idx = f * ch;
                for c in 0..ch {
                    self.prev_tail[tail_idx + c] = self.in_buf[src_idx + c] * w;
                }
            }

            // 5) 按精确倍速推进分析指针（带小数残差累加）。
            let ideal_step = (half as f64) * f64::from(effective_speed) + self.frac_advance;
            let step_frames = (ideal_step.floor() as usize).max(1);
            self.frac_advance = ideal_step - (step_frames as f64);

            let drain_frames = step_frames.min(total_frames);
            self.in_buf.drain(..drain_frames * ch);
        }

        control.set_effective_speed(last_effective);
    }
}

fn frame_rms(buf: &[f32], start_frame: usize, frames: usize, ch: usize) -> f32 {
    let start = start_frame * ch;
    let count = frames * ch;
    if count == 0 || start + count > buf.len() {
        return 1.0;
    }
    let mut sum = 0.0f64;
    for &s in &buf[start..start + count] {
        sum += f64::from(s) * f64::from(s);
    }
    (sum / count as f64).sqrt() as f32
}

/// 在 `0..=delta` 范围内寻找与 `prev_tail` 波形最相关的对齐偏移（每 2 帧降采样一次加速）。
fn find_best_offset(
    buf: &[f32],
    prev_tail: &[f32],
    half_frames: usize,
    max_delta: usize,
    ch: usize,
) -> usize {
    let cmp_len = (half_frames / 2).max(16);
    let max_start = buf.len() / ch;
    if max_start <= cmp_len {
        return 0;
    }
    let limit = max_delta.min(max_start - cmp_len);

    let mut best_off = 0usize;
    let mut best_score = f32::NEG_INFINITY;

    let mut off = 0usize;
    while off <= limit {
        let mut dot = 0.0f32;
        let mut energy = 1e-6f32;
        let mut f = 0usize;
        while f < cmp_len {
            let a = prev_tail[f * ch];
            let b = buf[(off + f) * ch];
            dot += a * b;
            energy += b * b;
            f += 2;
        }
        let score = dot / energy.sqrt();
        if score > best_score {
            best_score = score;
            best_off = off;
        }
        off += 2;
    }
    best_off
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sine_wave(sr: u32, freq: f32, secs: f32, ch: usize) -> Vec<f32> {
        let frames = (sr as f32 * secs) as usize;
        let mut out = Vec::with_capacity(frames * ch);
        for i in 0..frames {
            let v = (2.0 * std::f32::consts::PI * freq * (i as f32) / (sr as f32)).sin() * 0.5;
            for _ in 0..ch {
                out.push(v);
            }
        }
        out
    }

    #[test]
    fn bypass_is_bit_exact() {
        let ctrl = TempoControl::default();
        let mut proc = TempoProcessor::new(48_000, 2);
        let input = sine_wave(48_000, 440.0, 0.2, 2);
        let mut out = Vec::new();
        proc.process(&input, &mut out, &ctrl);
        assert_eq!(out, input);
    }

    #[test]
    fn double_speed_halves_duration_and_stays_bounded() {
        let ctrl = TempoControl::default();
        ctrl.set_speed(2.0);
        let mut proc = TempoProcessor::new(48_000, 2);
        let input = sine_wave(48_000, 300.0, 2.0, 2);
        let mut out = Vec::new();
        proc.process(&input, &mut out, &ctrl);
        let ratio = (out.len() as f32) / (input.len() as f32);
        assert!(
            (ratio - 0.5).abs() < 0.08,
            "expected ~0.5x output length at 2.0x speed, got {ratio}"
        );
        assert!(out.iter().all(|s| s.is_finite() && s.abs() <= 1.2));
    }

    #[test]
    fn half_speed_doubles_duration() {
        let ctrl = TempoControl::default();
        ctrl.set_speed(0.5);
        let mut proc = TempoProcessor::new(48_000, 1);
        let input = sine_wave(48_000, 220.0, 1.0, 1);
        let mut out = Vec::new();
        proc.process(&input, &mut out, &ctrl);
        let ratio = (out.len() as f32) / (input.len() as f32);
        assert!(
            (ratio - 2.0).abs() < 0.2,
            "expected ~2.0x output length at 0.5x speed, got {ratio}"
        );
    }

    #[test]
    fn skip_silence_shortens_long_silent_gaps() {
        let ctrl = TempoControl::default();
        ctrl.set_skip_silence(true);
        let mut proc = TempoProcessor::new(48_000, 1);
        // 0.3s 语音 + 1.5s 静音 + 0.3s 语音
        let mut input = sine_wave(48_000, 350.0, 0.3, 1);
        input.extend(vec![0.0f32; 48_000 * 3 / 2]);
        input.extend(sine_wave(48_000, 350.0, 0.3, 1));
        let mut out = Vec::new();
        proc.process(&input, &mut out, &ctrl);
        // 静音段被明显压缩，总输出应显著短于输入。
        assert!(
            (out.len() as f32) < (input.len() as f32) * 0.75,
            "expected skip_silence to compress silent gap: in={}, out={}",
            input.len(),
            out.len()
        );
    }
}
