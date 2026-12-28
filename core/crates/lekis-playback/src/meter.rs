//! 实时立体声电平表（VU 表驱动）与无锁 FFT 频谱采集（可视化器驱动）。
//!
//! - [`AudioLevelMeter`]：在输出回调线程里以只读方式计算左右声道 RMS 电平，并通过原子量发布给 UI；
//! - [`SpectrumTap`]：在输出回调线程里将下混单声道样本无锁写入固定大小原子环（零分配、零锁、
//!   零 FFT 运算，比特完美 `i32` 链路只读观测不改写任何样本位）；UI 按帧率调用
//!   [`SpectrumTap::read_spectrum`] 时按需做 2048 点 Hann 窗 FFT 并聚合成 64 段对数频带。

use rustfft::num_complex::Complex32;
use rustfft::{Fft, FftPlanner};
use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};

/// 频谱分析器输出的对数频带数量（供 Flutter 渲染实时柱状 / 曲线频谱）。
pub const SPECTRUM_BANDS: usize = 64;

/// 实时频谱 FFT 窗口长度（2048 点 @ 48 kHz ≈ 42.7 ms，频率分辨率 ~23.4 Hz）。
const SPECTRUM_FFT_SIZE: usize = 2_048;

/// 频谱显示最低 dBFS（低于此值映射到 0.0）。
const SPECTRUM_FLOOR_DB: f32 = -72.0;

/// 频谱显示最低频率（Hz）。
const SPECTRUM_MIN_HZ: f32 = 20.0;

/// 频谱显示最高频率（Hz）。
const SPECTRUM_MAX_HZ: f32 = 20_000.0;

/// 比特完美原生 `i32` 样本流在实时电平表 / FFT 频谱中的解释方式。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum NativeMeterMode {
    /// 左对齐有符号 32 位整数 PCM（`Int16` / `Int24` / `Int32`）。
    #[default]
    Int32,
    /// 样本位模式实际为 `f32::to_bits() as i32`（`NativeSampleFormat::Float32`）。
    Float32Bits,
    /// DSD over PCM（DoP，含 `0x05`/`0xFA` 标记字节，非线性 PCM，跳过观测并复位静音）。
    SkipDop,
}

/// 左右声道归一化 RMS 电平（范围 `0.0..=1.0`）。
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct AudioLevels {
    /// 左声道 RMS 电平（`0.0..=1.0`）。
    pub left: f32,
    /// 右声道 RMS 电平（`0.0..=1.0`）。
    pub right: f32,
}

/// 实时 FFT 对数频谱快照（`SPECTRUM_BANDS` 段归一化幅值 `0.0..=1.0`）。
#[derive(Debug, Clone, PartialEq)]
pub struct AudioSpectrum {
    /// 64 段对数分布频带能量（`20 Hz..20 kHz`，归一化到 `0.0..=1.0`）。
    pub bands: Vec<f32>,
    /// 采集时的输出设备采样率（Hz）。
    pub sample_rate: u32,
}

impl Default for AudioSpectrum {
    fn default() -> Self {
        Self {
            bands: vec![0.0; SPECTRUM_BANDS],
            sample_rate: 48_000,
        }
    }
}

/// 跨线程无锁立体声电平表。
///
/// 实时回调线程每块调用 [`Self::observe_f32`] / [`Self::observe_i32`]，
/// UI 线程按帧率轮询 [`Self::read`] 驱动模拟 VU 表指针。
#[derive(Debug, Default)]
pub struct AudioLevelMeter {
    left: AtomicU32,
    right: AtomicU32,
}

impl AudioLevelMeter {
    /// 创建一个初始静音（`0.0 / 0.0`）的电平表。
    pub fn new() -> Self {
        Self::default()
    }

    /// 读取最近一次实时回调写入的左右声道电平。
    pub fn read(&self) -> AudioLevels {
        AudioLevels {
            left: f32::from_bits(self.left.load(Ordering::Relaxed)),
            right: f32::from_bits(self.right.load(Ordering::Relaxed)),
        }
    }

    /// 复位为静音（暂停、停止、清空缓冲或欠载时调用）。
    pub fn reset(&self) {
        let zero = 0.0f32.to_bits();
        self.left.store(zero, Ordering::Relaxed);
        self.right.store(zero, Ordering::Relaxed);
    }

    /// 观测交错 `f32` 样本块并更新左右声道 RMS 电平。
    ///
    /// 单声道自动镜像到左右声道；多声道（≥ 2）取前两个声道（L / R）。
    pub fn observe_f32(&self, samples: &[f32], channels: u16) {
        let ch = usize::from(channels.max(1));
        let frames = samples.len() / ch;
        if frames == 0 {
            self.reset();
            return;
        }
        let (mut sum_l, mut sum_r) = (0.0f64, 0.0f64);
        if ch == 1 {
            for &s in &samples[..frames] {
                let v = f64::from(s);
                sum_l += v * v;
            }
            let rms = ((sum_l / frames as f64).sqrt() as f32).clamp(0.0, 1.0);
            self.store(rms, rms);
        } else {
            for frame in samples.chunks_exact(ch) {
                let l = f64::from(frame[0]);
                let r = f64::from(frame[1]);
                sum_l += l * l;
                sum_r += r * r;
            }
            let inv = 1.0 / frames as f64;
            let left = ((sum_l * inv).sqrt() as f32).clamp(0.0, 1.0);
            let right = ((sum_r * inv).sqrt() as f32).clamp(0.0, 1.0);
            self.store(left, right);
        }
    }

    /// 只读观测比特完美链路中的左对齐 `i32` 交错样本块，绝不修改任何样本位。
    pub fn observe_i32(&self, samples: &[i32], channels: u16) {
        const SCALE: f64 = 1.0 / 2_147_483_648.0;
        let ch = usize::from(channels.max(1));
        let frames = samples.len() / ch;
        if frames == 0 {
            self.reset();
            return;
        }
        let (mut sum_l, mut sum_r) = (0.0f64, 0.0f64);
        if ch == 1 {
            for &s in &samples[..frames] {
                let v = f64::from(s) * SCALE;
                sum_l += v * v;
            }
            let rms = ((sum_l / frames as f64).sqrt() as f32).clamp(0.0, 1.0);
            self.store(rms, rms);
        } else {
            for frame in samples.chunks_exact(ch) {
                let l = f64::from(frame[0]) * SCALE;
                let r = f64::from(frame[1]) * SCALE;
                sum_l += l * l;
                sum_r += r * r;
            }
            let inv = 1.0 / frames as f64;
            let left = ((sum_l * inv).sqrt() as f32).clamp(0.0, 1.0);
            let right = ((sum_r * inv).sqrt() as f32).clamp(0.0, 1.0);
            self.store(left, right);
        }
    }

    /// 只读观测以 `f32::to_bits() as i32` 形式存储在 `i32` 槽位中的原生浮点样本块，绝不修改原位模式。
    pub fn observe_f32_bits(&self, samples: &[i32], channels: u16) {
        let ch = usize::from(channels.max(1));
        let frames = samples.len() / ch;
        if frames == 0 {
            self.reset();
            return;
        }
        let (mut sum_l, mut sum_r) = (0.0f64, 0.0f64);
        if ch == 1 {
            for &raw in &samples[..frames] {
                let s = f32::from_bits(raw as u32);
                let v = if s.is_finite() { f64::from(s) } else { 0.0 };
                sum_l += v * v;
            }
            let rms = ((sum_l / frames as f64).sqrt() as f32).clamp(0.0, 1.0);
            self.store(rms, rms);
        } else {
            for frame in samples.chunks_exact(ch) {
                let sl = f32::from_bits(frame[0] as u32);
                let sr = f32::from_bits(frame[1] as u32);
                let l = if sl.is_finite() { f64::from(sl) } else { 0.0 };
                let r = if sr.is_finite() { f64::from(sr) } else { 0.0 };
                sum_l += l * l;
                sum_r += r * r;
            }
            let inv = 1.0 / frames as f64;
            let left = ((sum_l * inv).sqrt() as f32).clamp(0.0, 1.0);
            let right = ((sum_r * inv).sqrt() as f32).clamp(0.0, 1.0);
            self.store(left, right);
        }
    }

    /// 按 [`NativeMeterMode`] 分发比特完美原生 `i32` 样本观测（`Int32` / `Float32Bits` / `SkipDop`）。
    pub fn observe_native_i32(&self, samples: &[i32], channels: u16, mode: NativeMeterMode) {
        match mode {
            NativeMeterMode::Int32 => self.observe_i32(samples, channels),
            NativeMeterMode::Float32Bits => self.observe_f32_bits(samples, channels),
            NativeMeterMode::SkipDop => self.reset(),
        }
    }

    #[inline]
    fn store(&self, left: f32, right: f32) {
        let l = if left.is_finite() { left } else { 0.0 };
        let r = if right.is_finite() { right } else { 0.0 };
        self.left.store(l.to_bits(), Ordering::Relaxed);
        self.right.store(r.to_bits(), Ordering::Relaxed);
    }
}

struct FftWorkspace {
    fft: Arc<dyn Fft<f32>>,
    hann: Vec<f32>,
    buf: Vec<Complex32>,
    scratch: Vec<Complex32>,
}

/// 跨线程无锁 FFT 频谱采集器（64 段对数频带）。
///
/// - **实时音频回调线程**（[`Self::observe_f32`] / [`Self::observe_i32`]）：
///   仅做单声道下混与原子写环形槽，无锁、无堆分配、不运行 FFT；
/// - **UI / 读取线程**（[`Self::read_spectrum`]）：
///   抓取最近 2048 帧样本做 Hann 窗 FFT 并更新原子频带快照，未开启可视化器时零 FFT 开销。
pub struct SpectrumTap {
    /// 固定 2048 槽原子采样环（存 `f32::to_bits`）。
    ring: Box<[AtomicU32; SPECTRUM_FFT_SIZE]>,
    write_pos: AtomicUsize,
    sample_rate: AtomicU32,
    /// 最近一次计算发布的 64 段对数频带原子快照。
    bands: [AtomicU32; SPECTRUM_BANDS],
    /// 仅由 UI 读取线程使用的 FFT 复用缓冲（实时音频线程永不触碰此锁）。
    workspace: Mutex<FftWorkspace>,
}

impl std::fmt::Debug for SpectrumTap {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SpectrumTap")
            .field("sample_rate", &self.sample_rate.load(Ordering::Relaxed))
            .field("bands", &SPECTRUM_BANDS)
            .finish()
    }
}

impl Default for SpectrumTap {
    fn default() -> Self {
        Self::new()
    }
}

impl SpectrumTap {
    /// 创建一个初始全零的 FFT 频谱采集器。
    pub fn new() -> Self {
        let mut planner = FftPlanner::<f32>::new();
        let fft = planner.plan_fft_forward(SPECTRUM_FFT_SIZE);
        let scratch_len = fft.get_inplace_scratch_len();
        let mut hann = Vec::with_capacity(SPECTRUM_FFT_SIZE);
        let denom = (SPECTRUM_FFT_SIZE - 1) as f32;
        for i in 0..SPECTRUM_FFT_SIZE {
            let phase = 2.0 * std::f32::consts::PI * (i as f32) / denom;
            hann.push(0.5 * (1.0 - phase.cos()));
        }
        let ring_vec: Vec<AtomicU32> = (0..SPECTRUM_FFT_SIZE)
            .map(|_| AtomicU32::new(0.0f32.to_bits()))
            .collect();
        let ring: Box<[AtomicU32; SPECTRUM_FFT_SIZE]> = ring_vec
            .into_boxed_slice()
            .try_into()
            .unwrap_or_else(|_| Box::new(std::array::from_fn(|_| AtomicU32::new(0))));

        Self {
            ring,
            write_pos: AtomicUsize::new(0),
            sample_rate: AtomicU32::new(48_000),
            bands: std::array::from_fn(|_| AtomicU32::new(0.0f32.to_bits())),
            workspace: Mutex::new(FftWorkspace {
                fft,
                hann,
                buf: vec![Complex32::new(0.0, 0.0); SPECTRUM_FFT_SIZE],
                scratch: vec![Complex32::new(0.0, 0.0); scratch_len],
            }),
        }
    }

    /// 实时回调线程：观测交错 `f32` 样本（无锁、无分配）。
    pub fn observe_f32(&self, samples: &[f32], channels: u16, sample_rate: u32) {
        let ch = usize::from(channels.max(1));
        let frames = samples.len() / ch;
        if frames == 0 {
            return;
        }
        if sample_rate > 0 {
            self.sample_rate.store(sample_rate, Ordering::Relaxed);
        }
        let mut pos = self.write_pos.load(Ordering::Relaxed);
        const MASK: usize = SPECTRUM_FFT_SIZE - 1;
        if ch == 1 {
            for &s in &samples[..frames] {
                let v = if s.is_finite() { s } else { 0.0 };
                self.ring[pos & MASK].store(v.to_bits(), Ordering::Relaxed);
                pos = pos.wrapping_add(1);
            }
        } else {
            for frame in samples.chunks_exact(ch) {
                let m = 0.5 * (frame[0] + frame[1]);
                let v = if m.is_finite() { m } else { 0.0 };
                self.ring[pos & MASK].store(v.to_bits(), Ordering::Relaxed);
                pos = pos.wrapping_add(1);
            }
        }
        self.write_pos.store(pos, Ordering::Release);
    }

    /// 实时回调线程：只读观测比特完美左对齐 `i32` 样本（无锁、无分配、不修改原样本）。
    pub fn observe_i32(&self, samples: &[i32], channels: u16, sample_rate: u32) {
        const SCALE: f32 = 1.0 / 2_147_483_648.0;
        let ch = usize::from(channels.max(1));
        let frames = samples.len() / ch;
        if frames == 0 {
            return;
        }
        if sample_rate > 0 {
            self.sample_rate.store(sample_rate, Ordering::Relaxed);
        }
        let mut pos = self.write_pos.load(Ordering::Relaxed);
        const MASK: usize = SPECTRUM_FFT_SIZE - 1;
        if ch == 1 {
            for &s in &samples[..frames] {
                let v = (s as f32) * SCALE;
                self.ring[pos & MASK].store(v.to_bits(), Ordering::Relaxed);
                pos = pos.wrapping_add(1);
            }
        } else {
            for frame in samples.chunks_exact(ch) {
                let v = 0.5 * ((frame[0] as f32) + (frame[1] as f32)) * SCALE;
                self.ring[pos & MASK].store(v.to_bits(), Ordering::Relaxed);
                pos = pos.wrapping_add(1);
            }
        }
        self.write_pos.store(pos, Ordering::Release);
    }

    /// 实时回调线程：只读观测以 `f32::to_bits() as i32` 存储的原生浮点样本（无锁、无分配）。
    pub fn observe_f32_bits(&self, samples: &[i32], channels: u16, sample_rate: u32) {
        let ch = usize::from(channels.max(1));
        let frames = samples.len() / ch;
        if frames == 0 {
            return;
        }
        if sample_rate > 0 {
            self.sample_rate.store(sample_rate, Ordering::Relaxed);
        }
        let mut pos = self.write_pos.load(Ordering::Relaxed);
        const MASK: usize = SPECTRUM_FFT_SIZE - 1;
        if ch == 1 {
            for &raw in &samples[..frames] {
                let s = f32::from_bits(raw as u32);
                let v = if s.is_finite() { s } else { 0.0 };
                self.ring[pos & MASK].store(v.to_bits(), Ordering::Relaxed);
                pos = pos.wrapping_add(1);
            }
        } else {
            for frame in samples.chunks_exact(ch) {
                let l = f32::from_bits(frame[0] as u32);
                let r = f32::from_bits(frame[1] as u32);
                let m = 0.5 * (l + r);
                let v = if m.is_finite() { m } else { 0.0 };
                self.ring[pos & MASK].store(v.to_bits(), Ordering::Relaxed);
                pos = pos.wrapping_add(1);
            }
        }
        self.write_pos.store(pos, Ordering::Release);
    }

    /// 按 [`NativeMeterMode`] 分发比特完美原生 `i32` 频谱观测（`Int32` / `Float32Bits` / `SkipDop`）。
    pub fn observe_native_i32(
        &self,
        samples: &[i32],
        channels: u16,
        sample_rate: u32,
        mode: NativeMeterMode,
    ) {
        match mode {
            NativeMeterMode::Int32 => self.observe_i32(samples, channels, sample_rate),
            NativeMeterMode::Float32Bits => self.observe_f32_bits(samples, channels, sample_rate),
            NativeMeterMode::SkipDop => self.reset(),
        }
    }

    /// 清空采样环和频谱快照（暂停 / 停止 / flush 时调用，无锁）。
    pub fn reset(&self) {
        let zero = 0.0f32.to_bits();
        for slot in self.ring.iter() {
            slot.store(zero, Ordering::Relaxed);
        }
        for band in &self.bands {
            band.store(zero, Ordering::Relaxed);
        }
    }

    /// 读取最近一次已发布的原子频带快照（不触发 FFT 计算）。
    pub fn cached_snapshot(&self) -> AudioSpectrum {
        AudioSpectrum {
            bands: self
                .bands
                .iter()
                .map(|b| f32::from_bits(b.load(Ordering::Relaxed)))
                .collect(),
            sample_rate: self.sample_rate.load(Ordering::Relaxed).max(8_000),
        }
    }

    /// 从原子采样环抓取最近 2048 帧，计算 64 段对数 FFT 频谱并更新快照。
    pub fn read_spectrum(&self) -> AudioSpectrum {
        let sr = self.sample_rate.load(Ordering::Relaxed).max(8_000);
        let Ok(mut ws) = self.workspace.lock() else {
            return self.cached_snapshot();
        };
        let end = self.write_pos.load(Ordering::Acquire);
        const MASK: usize = SPECTRUM_FFT_SIZE - 1;
        let start = end.wrapping_sub(SPECTRUM_FFT_SIZE);

        for i in 0..SPECTRUM_FFT_SIZE {
            let sample =
                f32::from_bits(self.ring[start.wrapping_add(i) & MASK].load(Ordering::Relaxed));
            let windowed = if sample.is_finite() {
                sample * ws.hann[i]
            } else {
                0.0
            };
            ws.buf[i] = Complex32::new(windowed, 0.0);
        }

        let FftWorkspace {
            fft, buf, scratch, ..
        } = &mut *ws;
        fft.process_with_scratch(buf, scratch);

        // Hann 窗相干增益补偿：sum(hann) ≈ N / 2，单边谱再乘 2 → 除以 (N / 4)。
        let norm = (SPECTRUM_FFT_SIZE as f32) * 0.25;
        let nyquist = (sr as f32) * 0.5;
        let f_min = SPECTRUM_MIN_HZ.min(nyquist * 0.25).max(1.0);
        let f_max = SPECTRUM_MAX_HZ.min(nyquist).max(f_min + 1.0);
        let ratio = f_max / f_min;
        let half_bins = SPECTRUM_FFT_SIZE / 2;
        let bin_hz = (sr as f32) / (SPECTRUM_FFT_SIZE as f32);

        let mut out = vec![0.0f32; SPECTRUM_BANDS];
        for (band_idx, slot) in out.iter_mut().enumerate() {
            let t0 = band_idx as f32 / SPECTRUM_BANDS as f32;
            let t1 = (band_idx + 1) as f32 / SPECTRUM_BANDS as f32;
            let lo_hz = f_min * ratio.powf(t0);
            let hi_hz = f_min * ratio.powf(t1);
            let lo_bin = ((lo_hz / bin_hz).floor() as usize).clamp(1, half_bins - 1);
            let hi_bin = ((hi_hz / bin_hz).ceil() as usize).clamp(lo_bin, half_bins - 1);

            let mut max_mag = 0.0f32;
            for c in &buf[lo_bin..=hi_bin] {
                let mag = c.norm() / norm;
                if mag > max_mag {
                    max_mag = mag;
                }
            }
            let level = if max_mag <= 1e-6 {
                0.0
            } else {
                let db = 20.0 * max_mag.log10();
                ((db - SPECTRUM_FLOOR_DB) / -SPECTRUM_FLOOR_DB).clamp(0.0, 1.0)
            };
            *slot = level;
            self.bands[band_idx].store(level.to_bits(), Ordering::Relaxed);
        }

        AudioSpectrum {
            bands: out,
            sample_rate: sr,
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn stereo_f32_separates_left_and_right() {
        let meter = AudioLevelMeter::new();
        let samples = [0.5f32, 0.25, -0.5, -0.25, 0.5, 0.25, -0.5, -0.25];
        meter.observe_f32(&samples, 2);
        let levels = meter.read();
        assert!((levels.left - 0.5).abs() < 1e-5);
        assert!((levels.right - 0.25).abs() < 1e-5);
    }

    #[test]
    fn mono_mirrors_to_both_channels() {
        let meter = AudioLevelMeter::new();
        let samples = [0.4f32, -0.4, 0.4, -0.4];
        meter.observe_f32(&samples, 1);
        let levels = meter.read();
        assert!((levels.left - 0.4).abs() < 1e-5);
        assert!((levels.right - 0.4).abs() < 1e-5);
    }

    #[test]
    fn native_i32_observes_without_mutating() {
        let meter = AudioLevelMeter::new();
        let half = i32::MAX / 2;
        let quarter = i32::MAX / 4;
        let samples = [half, quarter, -half, -quarter];
        meter.observe_i32(&samples, 2);
        let levels = meter.read();
        assert!((levels.left - 0.5).abs() < 1e-3);
        assert!((levels.right - 0.25).abs() < 1e-3);

        meter.reset();
        assert_eq!(meter.read(), AudioLevels::default());
    }

    #[test]
    fn spectrum_tap_locates_1khz_sine_peak_in_logarithmic_band() {
        let tap = SpectrumTap::new();
        let sr = 48_000u32;
        let frames = 4_096usize;
        let mut stereo = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * std::f32::consts::PI * 1_000.0 * i as f32 / sr as f32).sin() * 0.8;
            stereo.push(s);
            stereo.push(s);
        }
        tap.observe_f32(&stereo, 2, sr);
        let spec = tap.read_spectrum();
        assert_eq!(spec.bands.len(), SPECTRUM_BANDS);
        assert_eq!(spec.sample_rate, sr);

        let (peak_idx, &peak_val) = spec
            .bands
            .iter()
            .enumerate()
            .max_by(|a, b| a.1.total_cmp(b.1))
            .unwrap();
        // 1 kHz 在 [20, 20000] 对数区间中的理论位置：log(1000/20) / log(20000/20) = log(50)/log(1000) ≈ 0.5663
        let expected_idx = (0.5663 * SPECTRUM_BANDS as f32).round() as usize;
        assert!(
            peak_idx.abs_diff(expected_idx) <= 2,
            "1 kHz peak band expected ~{expected_idx}, got {peak_idx} (val={peak_val})"
        );
        assert!(
            peak_val > 0.7,
            "peak magnitude should be strong: {peak_val}"
        );

        tap.reset();
        let cleared = tap.read_spectrum();
        assert!(cleared.bands.iter().all(|&v| v == 0.0));
    }

    /// Bug #30c：比特完美独占模式下的 `Float32Bits`（如 MP3/AAC/Opus/Float WAV）与
    /// `SkipDop`（DSD DoP）不得把浮点位模式或 `0x05`/`0xFA` 标记当成有符号 `i32` 整数 PCM。
    #[test]
    fn native_float32_bits_and_dop_meter_modes_avoid_garbage() {
        let meter = AudioLevelMeter::new();
        let tap = SpectrumTap::new();
        let sr = 48_000u32;

        // 1) Float32Bits 近静音 ±1e-4f32：若误当 i32 会算出 ~0.44 满屏噪声；正确模式应接近 1e-4。
        let near_silent: Vec<i32> = (0..1024)
            .flat_map(|i| {
                let v = if i % 2 == 0 { 1e-4f32 } else { -1e-4f32 };
                let bits = v.to_bits() as i32;
                [bits, bits]
            })
            .collect();
        meter.observe_native_i32(&near_silent, 2, NativeMeterMode::Float32Bits);
        let quiet = meter.read();
        assert!(
            quiet.left < 0.001 && quiet.right < 0.001,
            "near-silent Float32Bits must not peg VU meter: {quiet:?}"
        );

        // 2) Float32Bits 1 kHz 正弦：VU 与 FFT 频谱必须准确识别幅值与峰值频带。
        let frames = 4_096usize;
        let mut sine_bits = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let s = (2.0 * std::f32::consts::PI * 1_000.0 * i as f32 / sr as f32).sin() * 0.8;
            let bits = s.to_bits() as i32;
            sine_bits.push(bits);
            sine_bits.push(bits);
        }
        meter.observe_native_i32(&sine_bits, 2, NativeMeterMode::Float32Bits);
        let levels = meter.read();
        let expected_rms = 0.8 / std::f32::consts::SQRT_2;
        assert!((levels.left - expected_rms).abs() < 0.02);
        assert!((levels.right - expected_rms).abs() < 0.02);

        tap.observe_native_i32(&sine_bits, 2, sr, NativeMeterMode::Float32Bits);
        let spec = tap.read_spectrum();
        let (peak_idx, &peak_val) = spec
            .bands
            .iter()
            .enumerate()
            .max_by(|a, b| a.1.total_cmp(b.1))
            .unwrap();
        let expected_idx = (0.5663 * SPECTRUM_BANDS as f32).round() as usize;
        assert!(
            peak_idx.abs_diff(expected_idx) <= 2 && peak_val > 0.7,
            "Float32Bits 1kHz peak expected ~{expected_idx}, got {peak_idx} ({peak_val})"
        );

        // 3) SkipDop：DoP 0x05/0xFA 帧通过 RingSource<i32> 必须保持输出位完全不变，同时 VU/FFT 清零。
        let dop_frames: Vec<i32> = (0..128)
            .flat_map(|i| {
                let marker: u32 = if i % 2 == 0 { 0x05 } else { 0xFA };
                let word = ((marker << 24) | 0x00AA_5500) as i32;
                [word, word]
            })
            .collect();
        let meter_arc = Arc::new(meter);
        let tap_arc = Arc::new(tap);
        let (mut writer, mut source, _progress) =
            crate::output::ring_source::ring_buffer_of::<i32>(2048, 2);
        source = source
            .with_sample_rate(176_400)
            .with_native_meter_mode(NativeMeterMode::SkipDop)
            .with_meter(meter_arc.clone())
            .with_spectrum(tap_arc.clone());
        assert_eq!(writer.push(&dop_frames), dop_frames.len());
        let mut out = vec![0i32; dop_frames.len()];
        assert_eq!(source.fill_samples(&mut out), dop_frames.len());
        assert_eq!(out, dop_frames, "DoP samples must remain bit-exact");
        assert_eq!(meter_arc.read(), AudioLevels::default());
        assert!(tap_arc.read_spectrum().bands.iter().all(|&b| b == 0.0));
    }

    #[test]
    fn read_spectrum_before_full_fft_window_does_not_overflow() {
        let tap = SpectrumTap::new();
        // 1..=2047 帧阶段 `end.wrapping_sub(2048)` 接近 `usize::MAX`，不得在 debug 模式下溢出 panic。
        for count in [1usize, 64, 512, 2047] {
            let tap = SpectrumTap::new();
            let samples = vec![0.25f32; count * 2];
            tap.observe_f32(&samples, 2, 48_000);
            let spec = tap.read_spectrum();
            assert_eq!(spec.bands.len(), SPECTRUM_BANDS);
            assert!(spec.bands.iter().all(|b| b.is_finite()));
        }
        let empty = tap.read_spectrum();
        assert_eq!(empty.bands.len(), SPECTRUM_BANDS);
    }
}
