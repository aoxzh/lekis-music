//! 无锁 SPSC 环形缓冲：解码线程写、输出回调读（PLY-08 预读缓冲）。
//!
//! **实时线程规则**：回调里只做 `pop_slice` + 补零，不分配、不加锁、不做 IO、不打日志。
//! 环形缓冲区（[`ringbuf`]）的 SPSC 实现由原子索引达成，生产者和消费者各持一半。
//!
//! 除样本本身，[`RingProgress`] 还持有一组原子量用于跨线程观察进度：
//! 已推送/已播放样本数、欠载次数，以及"清空缓冲"的握手序号（seek / 切歌时用）。
//!
//! 用法：
//! ```ignore
//! let (mut writer, source, progress) = ring_source::ring_buffer(rate * channels, channels);
//! // 解码线程：writer.push_blocking(&samples, &stop_flag); progress.add_pushed(n);
//! // 输出后端：source.fill(buf)（在 cpal 回调里）
//! ```

use crate::dsp::{FadeControl, FadeRamp, DEFAULT_FADE_MS};
use crate::meter::{AudioLevelMeter, NativeMeterMode, SpectrumTap};
use crate::output::{NativeSampleSource, SampleSource};
use ringbuf::traits::{Consumer, Observer, Producer, Split};
use ringbuf::{HeapCons, HeapProd, HeapRb};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

/// 哨兵值：尚未收到首次完整音频回调，还没有稳定的声卡播放原点。
const NO_PLAYOUT_ORIGIN: i64 = i64::MIN;

/// 解码侧：往环形缓冲区里写样本。
///
/// 样本类型默认是 f32（共享模式的 DSP 链路）；比特完美链路（PLY-05）用 `i32`
/// （左对齐的整数 PCM，或 f32 的位模式），见 [`crate::output::bitperfect`]。
pub struct RingSourceWriter<T = f32> {
    prod: HeapProd<T>,
}

impl<T: Copy> RingSourceWriter<T> {
    /// 写入尽可能多的样本，返回写入数量（缓冲区满时可能少于 `samples.len()`）。
    pub fn push(&mut self, samples: &[T]) -> usize {
        self.prod.push_slice(samples)
    }

    /// 阻塞写入全部样本。缓冲区满时短暂让出 CPU 等消费者腾地方。
    ///
    /// `stop` 变 `true` 时立即返回已写入的数量，保证停止命令不会卡住解码线程。
    pub fn push_blocking(&mut self, samples: &[T], stop: &AtomicBool) -> usize {
        self.push_blocking_until(samples, stop, || false)
    }

    /// 与 [`Self::push_blocking`] 相同，但在 `abort()` 返回 `true` 时也会提前返回已写入数量
    /// （例如暂停状态下收到新的 `Seek` 命令，避免解码线程卡死在满缓冲写入里无法响应跳转）。
    pub fn push_blocking_until(
        &mut self,
        samples: &[T],
        stop: &AtomicBool,
        mut abort: impl FnMut() -> bool,
    ) -> usize {
        let mut written = 0;
        while written < samples.len() {
            if stop.load(Ordering::Relaxed) || abort() {
                break;
            }
            written += self.prod.push_slice(&samples[written..]);
            if written < samples.len() {
                // 缓冲区满：等一小会儿，别忙等烧 CPU。
                std::thread::sleep(Duration::from_millis(3));
            }
        }
        written
    }

    /// 还能再写多少样本（缓冲区剩余空间）。
    pub fn vacant_len(&self) -> usize {
        self.prod.vacant_len()
    }

    /// 缓冲区里还有多少样本没被消费。
    pub fn occupied_len(&self) -> usize {
        self.prod.occupied_len()
    }
}

/// 跨线程进度与握手（原子量，不加锁）。
#[derive(Clone)]
pub struct RingProgress {
    played: Arc<AtomicU64>,
    pushed: Arc<AtomicU64>,
    flush: Arc<AtomicU64>,
    flush_ack: Arc<AtomicU64>,
    underruns: Arc<AtomicU64>,
    /// 最近一次满帧音频回调测得的「第 0 号样本播放时刻」（单调微秒，`NO_PLAYOUT_ORIGIN` 表示未就绪）。
    ///
    /// 声卡回调按设备块大小（Windows 10–20 ms、Android deep-buffer 可达 40–80 ms）成批拉取，
    /// 直接用 `now + (pushed - played)` 会产生与块时长相等的锯齿抖动；用此原点加 `pushed_us`
    /// 可消除回调块大小带来的锯齿，实时线程里只需一次无锁原子写。
    playout_origin_us: Arc<AtomicI64>,
}

impl RingProgress {
    /// 已被输出回调消费的样本数（干净地跟着播放进度走）。
    pub fn played_samples(&self) -> u64 {
        self.played.load(Ordering::Acquire)
    }

    /// 解码线程已推送的样本数。
    pub fn pushed_samples(&self) -> u64 {
        self.pushed.load(Ordering::Acquire)
    }

    /// 解码线程记录本次推送的样本数。
    pub fn add_pushed(&self, n: u64) {
        if n > 0 {
            self.pushed.fetch_add(n, Ordering::AcqRel);
        }
    }

    /// 欠载次数（缓冲没数据就轮到回调了 —— 说明解码跟不上或刚开始播）。
    pub fn underruns(&self) -> u64 {
        self.underruns.load(Ordering::Relaxed)
    }

    /// 缓冲是否已被播空（配合 `eof` 判断"这首放完了"）。
    pub fn drained(&self) -> bool {
        self.played_samples() >= self.pushed_samples()
    }

    /// 清零进度计数（seek / 换曲后调用）。
    pub fn reset_samples(&self) {
        self.played.store(0, Ordering::Release);
        self.pushed.store(0, Ordering::Release);
        self.clear_playout_origin();
    }

    /// 返回最近一次满帧音频回调锁定的「第 0 号样本播放时刻」（单调微秒）。
    pub fn playout_origin_us(&self) -> Option<i64> {
        let v = self.playout_origin_us.load(Ordering::Acquire);
        (v != NO_PLAYOUT_ORIGIN).then_some(v)
    }

    fn set_playout_origin_us(&self, origin_us: i64) {
        self.playout_origin_us.store(origin_us, Ordering::Release);
    }

    fn clear_playout_origin(&self) {
        self.playout_origin_us
            .store(NO_PLAYOUT_ORIGIN, Ordering::Release);
    }

    /// 请求消费者丢弃缓冲里的旧数据（seek / 换曲），返回握手序号。
    ///
    /// 调用方应随后 [`Self::wait_flush_ack`] 等消费者确认，避免新数据被这次清空带走。
    pub fn request_flush(&self) -> u64 {
        self.flush.fetch_add(1, Ordering::AcqRel) + 1
    }

    /// 等待消费者确认清空（最多 `timeout`）。返回是否收到确认。
    ///
    /// 超时意味着没有消费者在跑（设备没起来 / 流已停），调用方照常继续即可。
    pub fn wait_flush_ack(&self, seq: u64, stop: &AtomicBool, timeout: Duration) -> bool {
        let deadline = Instant::now() + timeout;
        loop {
            if self.flush_ack.load(Ordering::Acquire) >= seq {
                return true;
            }
            if stop.load(Ordering::Relaxed) || Instant::now() >= deadline {
                return false;
            }
            std::thread::sleep(Duration::from_millis(1));
        }
    }

    /// 检查指定的清空握手序号是否已被消费者确认。
    pub fn is_flush_acked(&self, seq: u64) -> bool {
        self.flush_ack.load(Ordering::Acquire) >= seq
    }

    fn on_flushed(&self, seq: u64) {
        self.flush_ack.store(seq, Ordering::Release);
    }

    fn add_played(&self, n: usize) {
        self.played.fetch_add(n as u64, Ordering::AcqRel);
    }

    fn note_underrun(&self) {
        self.underruns.fetch_add(1, Ordering::Relaxed);
    }
}

/// 输出侧：[`SampleSource`] 实现，在实时回调里被调用。
pub struct RingSource<T = f32> {
    cons: HeapCons<T>,
    progress: RingProgress,
    /// 已观察到的最新清空序号。
    seen_flush: u64,
    /// 声道数，用于把欠载的尾部补成整帧静音。
    channels: u16,
    /// 设备采样率（用于记录无锯齿的声卡播放原点；0 表示未配置）。
    sample_rate: u32,
    /// 共享模式的淡入淡出包络；比特完美 i32 链路永远是 `None`。
    fade: Option<SourceFade>,
    /// 可选的实时立体声电平表（只读观测，不改写样本）。
    meter: Option<Arc<AudioLevelMeter>>,
    /// 可选的无锁 FFT 频谱采集器（只读观测，不改写样本）。
    spectrum: Option<Arc<SpectrumTap>>,
    /// 比特完美 `i32` 链路的电平表/频谱观测模式（共享 `f32` 链路忽略）。
    native_meter_mode: NativeMeterMode,
}

/// 输出回调侧的淡入淡出状态（包络 + 跨线程目标）。
struct SourceFade {
    ramp: FadeRamp,
    control: FadeControl,
    fade_ms: u32,
}

/// 让 f32 链路应用淡入淡出；i32 比特完美链路保持空实现（逐位不变）。
trait FadeSamples: Copy + Default {
    fn apply_fade(samples: &mut [Self], fade: &mut Option<SourceFade>, channels: u16);
}

impl FadeSamples for f32 {
    fn apply_fade(samples: &mut [Self], fade: &mut Option<SourceFade>, channels: u16) {
        if let Some(fade) = fade.as_mut() {
            if !samples.is_empty() {
                fade.ramp.process(samples, channels, fade.control.target());
            }
        }
    }
}

impl FadeSamples for i32 {
    fn apply_fade(_samples: &mut [Self], _fade: &mut Option<SourceFade>, _channels: u16) {}
}

/// 实时电平表与频谱采集只读观测特征：共享 `f32` 与比特完美 `i32` 均不改写样本。
trait MeterSamples: Sized {
    fn observe_meter(
        samples: &[Self],
        meter: &AudioLevelMeter,
        channels: u16,
        mode: NativeMeterMode,
    );
    fn observe_spectrum(
        samples: &[Self],
        spectrum: &SpectrumTap,
        channels: u16,
        sample_rate: u32,
        mode: NativeMeterMode,
    );
}

impl MeterSamples for f32 {
    fn observe_meter(
        samples: &[Self],
        meter: &AudioLevelMeter,
        channels: u16,
        _mode: NativeMeterMode,
    ) {
        meter.observe_f32(samples, channels);
    }

    fn observe_spectrum(
        samples: &[Self],
        spectrum: &SpectrumTap,
        channels: u16,
        sample_rate: u32,
        _mode: NativeMeterMode,
    ) {
        spectrum.observe_f32(samples, channels, sample_rate);
    }
}

impl MeterSamples for i32 {
    fn observe_meter(
        samples: &[Self],
        meter: &AudioLevelMeter,
        channels: u16,
        mode: NativeMeterMode,
    ) {
        meter.observe_native_i32(samples, channels, mode);
    }

    fn observe_spectrum(
        samples: &[Self],
        spectrum: &SpectrumTap,
        channels: u16,
        sample_rate: u32,
        mode: NativeMeterMode,
    ) {
        spectrum.observe_native_i32(samples, channels, sample_rate, mode);
    }
}

#[allow(private_bounds)]
impl<T: Copy + Default + FadeSamples> RingSource<T> {
    /// 当前淡入淡出目标（测试 / 诊断用）；比特完美链路恒为 1.0。
    pub fn fade_target(&self) -> f32 {
        self.fade
            .as_ref()
            .map(|fade| fade.control.target())
            .unwrap_or(1.0)
    }
}

#[allow(private_bounds)]
impl<T: Copy + Default + FadeSamples + MeterSamples> RingSource<T> {
    /// 挂接实时立体声电平表，在回调拉取样本后只读更新左右声道 RMS。
    pub fn with_meter(mut self, meter: Arc<AudioLevelMeter>) -> Self {
        self.meter = Some(meter);
        self
    }

    /// 挂接无锁 FFT 频谱采集器，在回调拉取样本后只读写入原子采样环。
    pub fn with_spectrum(mut self, spectrum: Arc<SpectrumTap>) -> Self {
        self.spectrum = Some(spectrum);
        self
    }

    /// 设置输出设备采样率（用于播放原点记录与频谱横轴换算）。
    pub fn with_sample_rate(mut self, sample_rate: u32) -> Self {
        self.sample_rate = sample_rate;
        self
    }

    /// 设置比特完美 `i32` 链路电平表与频谱的样本解释方式（`Int32` / `Float32Bits` / `SkipDop`）。
    pub fn with_native_meter_mode(mut self, mode: NativeMeterMode) -> Self {
        self.native_meter_mode = mode;
        self
    }

    /// 欠载次数。
    pub fn underruns(&self) -> u64 {
        self.progress.underruns()
    }

    /// 填满 `out`；数据不够时补"零值"（`T::default()`，即静音），返回实际取到的样本数。
    ///
    /// 与 [`SampleSource::fill`] 语义相同，只是样本类型泛化了（比特完美链路用 `i32`）。
    /// 实时线程安全：不分配、不加锁、不做 IO。
    pub fn fill_samples(&mut self, out: &mut [T]) -> usize {
        // seek / 切歌后第一次回调：丢弃旧数据，并向上游确认。
        let current_flush = self.progress.flush.load(Ordering::Acquire);
        if current_flush != self.seen_flush {
            self.seen_flush = current_flush;
            self.cons.clear();
            self.progress.clear_playout_origin();
            // seek / 切歌：旧斜坡作废，等新数据到了再从静音淡入。
            if let Some(fade) = self.fade.as_mut() {
                fade.ramp.reset();
            }
            if let Some(meter) = self.meter.as_ref() {
                meter.reset();
            }
            if let Some(spectrum) = self.spectrum.as_ref() {
                spectrum.reset();
            }
            self.progress.on_flushed(current_flush);
        }
        let played_before = self.progress.played_samples();
        let n = self.cons.pop_slice(out);
        if n == out.len() && n > 0 && self.sample_rate > 0 {
            let ch = u64::from(self.channels.max(1));
            let played_before_frames = played_before / ch;
            let played_before_us = (played_before_frames.saturating_mul(1_000_000)
                / u64::from(self.sample_rate)) as i64;
            let cb_now_us = crate::sync_sink::monotonic_us();
            self.progress
                .set_playout_origin_us(cb_now_us.saturating_sub(played_before_us));
        }
        // 淡入淡出只作用于真实取到的样本；欠载补的静音不消耗斜坡。
        if n > 0 {
            T::apply_fade(&mut out[..n], &mut self.fade, self.channels);
        }
        if n < out.len() {
            self.progress.note_underrun();
            // 不够就补静音；补齐到整帧，避免左右声道错位。
            let ch = usize::from(self.channels.max(1));
            let mut end = out.len();
            if end % ch != 0 {
                end -= end % ch;
            }
            for s in &mut out[n..end.max(n)] {
                *s = T::default();
            }
        }
        if let Some(meter) = self.meter.as_ref() {
            if n > 0 {
                T::observe_meter(&out[..n], meter, self.channels, self.native_meter_mode);
            } else {
                meter.reset();
            }
        }
        if let Some(spectrum) = self.spectrum.as_ref() {
            if n > 0 {
                T::observe_spectrum(
                    &out[..n],
                    spectrum,
                    self.channels,
                    self.sample_rate,
                    self.native_meter_mode,
                );
            } else {
                spectrum.reset();
            }
        }
        self.progress.add_played(n);
        n
    }
}

impl SampleSource for RingSource<f32> {
    fn fill(&mut self, out: &mut [f32]) -> usize {
        self.fill_samples(out)
    }

    fn update_format(&mut self, actual: crate::decode::PcmFormat) {
        if actual.sample_rate > 0 && self.sample_rate != actual.sample_rate {
            self.sample_rate = actual.sample_rate;
            if let Some(fade) = self.fade.as_mut() {
                fade.ramp = FadeRamp::new(actual.sample_rate, fade.fade_ms);
            }
        }
        if actual.channels > 0 {
            self.channels = actual.channels;
        }
    }
}

impl NativeSampleSource for RingSource<i32> {
    fn fill(&mut self, out: &mut [i32]) -> usize {
        self.fill_samples(out)
    }
}

/// 创建一对（写端, 读端）和一个进度句柄。`capacity` 是**样本数**（帧数 × 声道）。
///
/// 不带淡入淡出：给需要逐样本原样通过的测试 / 内部工具用。共享播放链路请用
/// [`ring_buffer_faded`]，它额外返回一个 [`FadeControl`]。
pub fn ring_buffer(capacity: usize, channels: u16) -> (RingSourceWriter, RingSource, RingProgress) {
    ring_buffer_of::<f32>(capacity, channels)
}

/// 创建共享模式的 f32 环形缓冲 + 默认 20 ms 淡入淡出包络。
///
/// 返回的 [`FadeControl`] 交给 [`crate::session::Session`]：暂停前淡出、恢复 / seek
/// 后淡入。包络在实时回调里运行，不改变解码线程的 ReplayGain / 音量计算。
pub fn ring_buffer_faded(
    capacity: usize,
    channels: u16,
    sample_rate: u32,
) -> (RingSourceWriter, RingSource, RingProgress, FadeControl) {
    ring_buffer_faded_with(capacity, channels, sample_rate, DEFAULT_FADE_MS)
}

/// 和 [`ring_buffer_faded`] 一样，但淡入淡出时长可调（测试用更短的斜坡）。
pub fn ring_buffer_faded_with(
    capacity: usize,
    channels: u16,
    sample_rate: u32,
    fade_ms: u32,
) -> (RingSourceWriter, RingSource, RingProgress, FadeControl) {
    let (writer, mut source, progress) = ring_buffer_of::<f32>(capacity, channels);
    source.sample_rate = sample_rate;
    let control = FadeControl::new(1.0);
    source.fade = Some(SourceFade {
        ramp: FadeRamp::new(sample_rate, fade_ms),
        control: control.clone(),
        fade_ms,
    });
    (writer, source, progress, control)
}

/// 和 [`ring_buffer`] 一样，但样本类型可选（比特完美链路用 `i32`）。
///
/// 这条路径**没有**淡入淡出包络：比特完美要求样本位模式一字节不改。
pub fn ring_buffer_of<T: Copy>(
    capacity: usize,
    channels: u16,
) -> (RingSourceWriter<T>, RingSource<T>, RingProgress) {
    let capacity = capacity.max(usize::from(channels.max(1)) * 1024);
    let rb = HeapRb::<T>::new(capacity);
    let (prod, cons) = rb.split();
    let progress = RingProgress {
        played: Arc::new(AtomicU64::new(0)),
        pushed: Arc::new(AtomicU64::new(0)),
        flush: Arc::new(AtomicU64::new(0)),
        flush_ack: Arc::new(AtomicU64::new(0)),
        underruns: Arc::new(AtomicU64::new(0)),
        playout_origin_us: Arc::new(AtomicI64::new(NO_PLAYOUT_ORIGIN)),
    };
    (
        RingSourceWriter { prod },
        RingSource {
            cons,
            progress: progress.clone(),
            seen_flush: 0,
            channels,
            sample_rate: 0,
            fade: None,
            meter: None,
            spectrum: None,
            native_meter_mode: NativeMeterMode::Int32,
        },
        progress,
    )
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn push_and_fill_roundtrip() {
        let (mut writer, mut source, progress) = ring_buffer(64 * 2, 2);
        assert_eq!(writer.push(&[0.1, -0.1, 0.2, -0.2]), 4);
        progress.add_pushed(4);

        let mut out = [0.0f32; 8];
        let n = source.fill(&mut out);
        assert_eq!(n, 4);
        assert_eq!(&out[..4], &[0.1, -0.1, 0.2, -0.2]);
        // 不够的部分必须补静音，且返回的是真实写入数。
        assert!(out[4..].iter().all(|s| *s == 0.0));
        assert!(source.underruns() >= 1);
        // 进度计数跟着走。
        assert_eq!(progress.played_samples(), 4);
        assert_eq!(progress.pushed_samples(), 4);
        assert!(progress.drained());
    }

    #[test]
    fn fill_is_bounded_by_capacity_and_drains_in_order() {
        // 请求容量会被抬到下限 channels * 1024，这里故意传 1 验证下限生效。
        let (mut writer, mut source, _progress) = ring_buffer(1, 1);
        let seq: Vec<f32> = (0..1500).map(|i| i as f32).collect();
        assert_eq!(writer.push(&seq), 1024, "容量下限是 channels * 1024");
        assert!(writer.vacant_len() == 0);
        let mut out = vec![0.0f32; 1024];
        assert_eq!(source.fill(&mut out), 1024);
        // 顺序必须严格保持先进先出。
        assert!(out.iter().enumerate().all(|(i, s)| *s == i as f32));
        // 腾出空间后能继续写剩下那部分。
        assert_eq!(writer.push(&seq[1024..]), 476);
        let mut tail = vec![0.0f32; 512];
        assert_eq!(source.fill(&mut tail), 476);
        assert!(tail[..476]
            .iter()
            .enumerate()
            .all(|(i, s)| *s == (1024 + i) as f32));
    }

    #[test]
    fn flush_discards_stale_samples_and_acks() {
        let (mut writer, mut source, progress) = ring_buffer(32, 1);
        writer.push(&[1.0, 2.0, 3.0, 4.0]);
        let mut out = [0.0f32; 4];
        assert_eq!(source.fill(&mut out), 4);
        assert_eq!(out, [1.0, 2.0, 3.0, 4.0]);

        // 重新灌一批"旧位置"的数据，然后请求清空（模拟 seek）。
        writer.push(&[5.0, 6.0, 7.0, 8.0]);
        let seq = progress.request_flush();
        assert_eq!(seq, 1);
        // 还没回调：确认不到。
        assert_eq!(progress.flush_ack.load(Ordering::Acquire), 0);

        // 回调看到 flush 标记后清空旧数据，这一次拿不到任何样本。
        let n = source.fill(&mut out);
        assert_eq!(n, 0, "seek 后的旧缓冲必须被丢弃");
        assert_eq!(out, [0.0f32; 4]);
        // 握手完成。
        assert_eq!(progress.flush_ack.load(Ordering::Acquire), 1);
        let stop = AtomicBool::new(false);
        assert!(progress.wait_flush_ack(1, &stop, Duration::from_millis(10)));

        // 清空确认之后写入的样本（seek 之后的新位置）必须正常播出。
        writer.push(&[9.0]);
        let n = source.fill(&mut out);
        assert_eq!(n, 1);
        assert_eq!(out[0], 9.0);
        assert_eq!(out[1], 0.0);
    }

    #[test]
    fn flush_wait_times_out_without_consumer() {
        let (_writer, _source, progress) = ring_buffer(32, 2);
        let seq = progress.request_flush();
        let stop = AtomicBool::new(false);
        let acked = progress.wait_flush_ack(seq, &stop, Duration::from_millis(20));
        assert!(!acked, "没有消费者时握手必须超时返回，不能卡死");
    }

    /// 共享链路：首个真实样本必须从斜坡开始，不是原样跳出来；flush 后重新淡入。
    #[test]
    fn faded_ring_ramps_in_and_resets_on_flush() {
        let frames = crate::dsp::fade_frames(8_000, DEFAULT_FADE_MS);
        let (mut writer, mut source, progress, fade) = ring_buffer_faded(8_000, 1, 8_000);
        assert_eq!(fade.target(), 1.0);

        writer.push(&vec![1.0f32; frames]);
        progress.add_pushed(frames as u64);
        let mut out = vec![0.0f32; frames];
        assert_eq!(source.fill(&mut out), frames);
        assert!(
            (out[0] - 1.0 / frames as f32).abs() < 1e-6,
            "首样本应约为 step，实际 {}",
            out[0]
        );
        assert!((out[frames - 1] - 1.0).abs() < 1e-6);

        // seek：flush 丢掉旧样本，增益回到 0；随后的第一块新样本重新淡入。
        let seq = progress.request_flush();
        let n = source.fill(&mut out);
        assert_eq!(n, 0);
        assert_eq!(progress.flush_ack.load(Ordering::Acquire), seq);

        writer.push(&vec![1.0f32; frames]);
        progress.add_pushed(frames as u64);
        let n = source.fill(&mut out);
        assert_eq!(n, frames);
        assert!(
            (out[0] - 1.0 / frames as f32).abs() < 1e-6,
            "flush 后必须从静音重新淡入，实际 {}",
            out[0]
        );
    }

    /// 暂停前的淡出目标必须由实时回调看到；再次 fade_in 后斜坡从 0 开始。
    #[test]
    fn fade_control_drives_the_ring_ramp() {
        let frames = crate::dsp::fade_frames(8_000, DEFAULT_FADE_MS);
        let (mut writer, mut source, progress, fade) = ring_buffer_faded(8_000, 1, 8_000);
        writer.push(&vec![1.0f32; frames]);
        progress.add_pushed(frames as u64);
        let mut out = vec![0.0f32; frames];
        source.fill(&mut out);
        assert!((out[frames - 1] - 1.0).abs() < 1e-6);

        fade.fade_out();
        writer.push(&vec![1.0f32; frames]);
        progress.add_pushed(frames as u64);
        source.fill(&mut out);
        assert!((out[0] - 1.0).abs() < 1e-6, "淡出第一帧保持 1.0");
        assert!(
            (out[frames - 1] - 1.0 / frames as f32).abs() < 1e-6,
            "淡出最后一帧应为 step"
        );

        // 再淡入：从 0 重新起斜坡。
        fade.fade_in();
        writer.push(&vec![1.0f32; frames]);
        progress.add_pushed(frames as u64);
        source.fill(&mut out);
        assert!((out[0] - 1.0 / frames as f32).abs() < 1e-6);
    }

    /// 比特完美链路用 i32 环形缓冲：样本必须逐位保持，不能经过任何转换。
    #[test]
    fn i32_ring_preserves_bit_patterns() {
        let (mut writer, mut source, progress) = ring_buffer_of::<i32>(1024, 2);
        let samples = [0x7f_ff_ff_ff, -0x80_00_00_00, 0x00_00_00_01, -1];
        assert_eq!(writer.push(&samples), 4);
        progress.add_pushed(4);

        let mut out = [0i32; 4];
        assert_eq!(NativeSampleSource::fill(&mut source, &mut out), 4);
        assert_eq!(out, samples);
        assert!(progress.drained());
    }

    #[test]
    fn meter_observes_f32_and_i32_without_mutating_bits() {
        let meter = Arc::new(AudioLevelMeter::new());
        let (mut writer, source, progress) = ring_buffer(64 * 2, 2);
        let mut source = source.with_meter(meter.clone());

        assert_eq!(writer.push(&[0.5, 0.25, -0.5, -0.25]), 4);
        progress.add_pushed(4);
        let mut out = [0.0f32; 4];
        assert_eq!(source.fill(&mut out), 4);
        let levels = meter.read();
        assert!((levels.left - 0.5).abs() < 1e-5);
        assert!((levels.right - 0.25).abs() < 1e-5);

        // 欠载空缓冲时复位电平为静音。
        assert_eq!(source.fill(&mut out), 0);
        assert_eq!(meter.read(), crate::meter::AudioLevels::default());

        // 比特完美 i32 链路：观测电平但绝不改写任何一位。
        let (mut w_i32, s_i32, p_i32) = ring_buffer_of::<i32>(1024, 2);
        let mut s_i32 = s_i32.with_meter(meter.clone());
        let raw = [0x40_00_00_00, 0x20_00_00_00, -0x40_00_00_00, -0x20_00_00_00];
        assert_eq!(w_i32.push(&raw), 4);
        p_i32.add_pushed(4);
        let mut out_i32 = [0i32; 4];
        assert_eq!(NativeSampleSource::fill(&mut s_i32, &mut out_i32), 4);
        assert_eq!(out_i32, raw);
        let lv = meter.read();
        assert!((lv.left - 0.5).abs() < 1e-3);
        assert!((lv.right - 0.25).abs() < 1e-3);
    }
}
