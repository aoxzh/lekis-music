use super::worker::*;
use super::*;
use crate::dsp::{db_to_linear, DspNode, LookAheadLimiter};
use lekis_types::LekisError;
use std::sync::atomic::Ordering;

/// 增益与限幅的组合不能把样本推出 [-1, 1]。
#[test]
fn gain_and_clip_stays_in_range() {
    let mut samples = vec![0.5f32, -0.5, 0.99, -0.99];
    apply_gain(&mut samples, db_to_linear(6.0), 1.0f32.to_bits(), 2);
    let mut limiter = LookAheadLimiter::new(48_000, 2);
    limiter.process(&mut samples, 2);
    let mut tail = Vec::new();
    limiter.flush(&mut tail);
    assert!(samples.iter().all(|s| s.abs() <= 1.0), "越界: {samples:?}");
    assert!(tail.iter().all(|s| s.abs() <= 1.0), "尾音越界: {tail:?}");
}

/// 音量 0 时输出必须静音（静音不是"跳过处理"）。
#[test]
fn zero_volume_is_silent() {
    let mut samples = vec![0.8f32, -0.8];
    apply_gain(&mut samples, 1.0, 0.0f32.to_bits(), 2);
    assert!(samples.iter().all(|s| *s == 0.0));
}

/// 进度换算必须按设备格式算：44.1 kHz 内容 + 48 kHz 设备时，
/// 用内容格式算会让进度条快 8.8%（PLY-07 的关键点）。
#[test]
fn progress_uses_device_format_not_content_format() {
    let content = PcmFormat {
        sample_rate: 44_100,
        channels: 2,
    };
    let device = PcmFormat {
        sample_rate: 48_000,
        channels: 2,
    };
    // 设备每秒取走 48000 帧 = 96000 样本 → 1000 ms。
    assert!((samples_per_ms(device) * 1_000.0 - 96_000.0).abs() < 1e-6);
    assert!((samples_per_ms(content) * 1_000.0 - 88_200.0).abs() < 1e-6);
    // 两者相差 96000/88200 ≈ 8.8%：一小时内容会差出 5 分钟以上，所以必须用设备格式。
    let ratio = samples_per_ms(device) / samples_per_ms(content);
    assert!((ratio - 48_000.0 / 44_100.0).abs() < 1e-9);
    assert!(ratio > 1.08 && ratio < 1.09);
}

/// 单声道设备格式的每毫秒样本数也要对。
#[test]
fn samples_per_ms_handles_mono() {
    let mono = PcmFormat {
        sample_rate: 48_000,
        channels: 1,
    };
    assert!((samples_per_ms(mono) * 1_000.0 - 48_000.0).abs() < 1e-6);
}

use crate::test_support::{nonzero_span, temp_dir, write_wav, NullOutputFactory};
use crate::MediaLocation;
use std::path::Path;
use std::time::Instant;

use crate::output::bitperfect::pack_into;
use crate::output::{NativePacking, NativeSampleSource, OutputDevice};

/// 测试用「原生空输出」：只接受比特完美链路，按真实时间拉走 i32 样本并记录。
pub(super) struct NativeNullFactory {
    planned: PcmFormat,
    bits: u8,
    packing: NativePacking,
    capture: Arc<std::sync::Mutex<Vec<i32>>>,
}

impl NativeNullFactory {
    pub(super) fn new(planned: PcmFormat) -> Self {
        Self::with_native(planned, 16, NativePacking::Int16)
    }

    pub(super) fn with_native(planned: PcmFormat, bits: u8, packing: NativePacking) -> Self {
        Self {
            planned,
            bits,
            packing,
            capture: Arc::new(std::sync::Mutex::new(Vec::new())),
        }
    }

    pub(super) fn captured(&self) -> Vec<i32> {
        self.capture
            .lock()
            .map(|samples| samples.clone())
            .unwrap_or_default()
    }
}

impl OutputFactory for NativeNullFactory {
    fn plan_format(&self, _device_id: Option<&str>, _requested: PcmFormat) -> Result<PcmFormat> {
        Ok(self.planned)
    }

    fn plan_native(
        &self,
        _device_id: Option<&str>,
        requested: PcmFormat,
        native: NativeSampleFormat,
    ) -> Result<Option<NativePlan>> {
        assert_eq!(requested, self.planned);
        assert_eq!(native, NativeSampleFormat::Int { bits: self.bits });
        Ok(Some(NativePlan {
            format: self.planned,
            packing: self.packing,
        }))
    }

    fn create(&self) -> Box<dyn AudioOutput> {
        Box::new(NativeNullOutput {
            planned: self.planned,
            capture: self.capture.clone(),
            stop: Arc::new(AtomicBool::new(false)),
            thread: None,
        })
    }
}

struct NativeNullOutput {
    planned: PcmFormat,
    capture: Arc<std::sync::Mutex<Vec<i32>>>,
    stop: Arc<AtomicBool>,
    thread: Option<std::thread::JoinHandle<()>>,
}

impl AudioOutput for NativeNullOutput {
    fn devices(&self) -> Result<Vec<OutputDevice>> {
        Ok(Vec::new())
    }

    fn start(
        &mut self,
        _device_id: Option<&str>,
        _requested: PcmFormat,
        _mode: OutputMode,
        _source: Box<dyn crate::output::SampleSource>,
    ) -> Result<PcmFormat> {
        Err(LekisError::invalid(
            "shared output must not be used by the native session test",
        ))
    }

    fn start_native(
        &mut self,
        _device_id: Option<&str>,
        _requested: PcmFormat,
        _native: NativeSampleFormat,
        mut source: Box<dyn NativeSampleSource>,
    ) -> Result<PcmFormat> {
        let stop = self.stop.clone();
        let capture = self.capture.clone();
        let format = self.planned;
        let frames = 800usize;
        let channels = usize::from(format.channels.max(1));
        let rate = u64::from(format.sample_rate.max(1));
        let period = Duration::from_nanos(frames as u64 * 1_000_000_000 / rate);
        self.thread = Some(
            std::thread::Builder::new()
                .name("lekis-native-null-output".to_string())
                .spawn(move || {
                    // 给解码线程一点时间先把环形缓冲填起来。
                    std::thread::sleep(Duration::from_millis(50));
                    let mut block = vec![0i32; frames * channels];
                    while !stop.load(Ordering::Relaxed) {
                        let _ = source.fill(&mut block);
                        if let Ok(mut out) = capture.lock() {
                            out.extend_from_slice(&block);
                        }
                        std::thread::sleep(period);
                    }
                })
                .expect("spawn native null output thread"),
        );
        Ok(format)
    }

    fn output_mode(&self) -> OutputMode {
        OutputMode::Exclusive
    }

    fn pause(&mut self) -> Result<()> {
        Ok(())
    }

    fn resume(&mut self) -> Result<()> {
        Ok(())
    }

    fn stop(&mut self) -> Result<()> {
        self.stop.store(true, Ordering::Release);
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
        Ok(())
    }
}

pub(super) fn cached_media(track: i64, path: &Path, duration_hint_ms: u64) -> MediaSource {
    cached_media_with_gain(track, path, duration_hint_ms, None)
}

pub(super) fn cached_media_with_gain(
    track: i64,
    path: &Path,
    duration_hint_ms: u64,
    gain_db: Option<f32>,
) -> MediaSource {
    MediaSource {
        track_id: TrackId(track),
        location: MediaLocation::CachedFile {
            path: path.to_string_lossy().into_owned(),
        },
        duration_hint_ms,
        gain_db,
        range_ms: None,
    }
}

/// 找一个 20 ms 淡入的稳定段：跳过前 `fade_frames` 帧再取均值。
pub(super) fn steady_mean(samples: &[f32], fade_frames: usize) -> f32 {
    let tail = &samples[fade_frames.min(samples.len())..];
    if tail.is_empty() {
        return 0.0;
    }
    tail.iter().sum::<f32>() / tail.len() as f32
}

/// 最长连续零样本数（真正的断点检测）。
pub(super) fn longest_zero_run(samples: &[f32]) -> usize {
    let mut run = 0usize;
    let mut longest = 0usize;
    for sample in samples {
        if *sample == 0.0 {
            run += 1;
            longest = longest.max(run);
        } else {
            run = 0;
        }
    }
    longest
}

/// PLY-05 集成用例：独占会话必须走 i32 原生链路，样本位模式一字节不改；
/// 同时 `queue_next` 在比特完美会话里必须是无操作（独占暂不无缝）。
#[tokio::test]
async fn exclusive_session_uses_native_i32_path_and_ignores_gapless_queue() {
    let dir = temp_dir("native");
    let frames = 3_200usize; // 400 ms @ 8 kHz
    let path = write_wav(&dir, "native.wav", 8_000, 1, frames, -8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NativeNullFactory::new(format));
    let media = cached_media(1, &path, 400);

    let mut session = Session::start_with_factory(
        &media,
        None,
        OutputMode::Exclusive,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start native session");

    assert!(session.native_bit_perfect(), "必须走原生比特完美链路");
    assert_eq!(session.output_mode(), OutputMode::Exclusive);
    assert_eq!(session.format(), format);
    assert_eq!(session.duration_ms(), Some(400));

    // 独占链路暂不拼接下一首：预装必须被忽略，不能假装成功。
    session.queue_next(cached_media(2, &path, 400));
    session.clear_next();

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(session.finished(), "独占会话应该在超时前播完");
    assert_eq!(session.splice_count(), 0, "独占会话不能发生无缝拼接");
    session.stop();

    let captured = factory.captured();
    let first = captured
        .iter()
        .position(|sample| *sample != 0)
        .expect("必须录到原生样本");
    let span = &captured[first..];
    assert!(span.len() >= frames, "录到的样本不足：{}", span.len());
    let expected = i32::from(-8_000i16) << 16;
    assert!(
        span[..frames].iter().all(|sample| *sample == expected),
        "16 bit 原生样本必须保持左对齐 i32 位模式"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// 写一个任意位深（16 / 24）的整数 PCM WAV，返回路径和 data 块原始字节。
pub(super) fn write_pcm_wav(
    dir: &Path,
    name: &str,
    rate: u32,
    channels: u16,
    bits: u16,
    samples: &[i32],
) -> (std::path::PathBuf, Vec<u8>) {
    let bytes_per = usize::from(bits / 8);
    let mut data = Vec::with_capacity(samples.len() * bytes_per);
    for v in samples {
        data.extend_from_slice(&v.to_le_bytes()[..bytes_per]);
    }
    let block_align = channels * bits / 8;
    let mut buf = Vec::new();
    buf.extend_from_slice(b"RIFF");
    buf.extend_from_slice(&(36 + data.len() as u32).to_le_bytes());
    buf.extend_from_slice(b"WAVEfmt ");
    buf.extend_from_slice(&16u32.to_le_bytes());
    buf.extend_from_slice(&1u16.to_le_bytes());
    buf.extend_from_slice(&channels.to_le_bytes());
    buf.extend_from_slice(&rate.to_le_bytes());
    buf.extend_from_slice(&(rate * u32::from(block_align)).to_le_bytes());
    buf.extend_from_slice(&block_align.to_le_bytes());
    buf.extend_from_slice(&bits.to_le_bytes());
    buf.extend_from_slice(b"data");
    buf.extend_from_slice(&(data.len() as u32).to_le_bytes());
    buf.extend_from_slice(&data);
    std::fs::create_dir_all(dir).expect("create temp dir");
    let path = dir.join(name);
    std::fs::write(&path, &buf).expect("write wav");
    (path, data)
}

/// 可复现的"音乐"：伪随机满量程样本，夹着正负满幅、±1 和 0，左右声道不同。
pub(super) fn bit_exact_signal(frames: usize, channels: usize, bits: u32) -> Vec<i32> {
    let max = (1i64 << (bits - 1)) - 1;
    let min = -(1i64 << (bits - 1));
    let mut state = 0x2545_f491_4f6c_dd1du64;
    let mut out = Vec::with_capacity(frames * channels);
    for i in 0..frames * channels {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        let v = match i % 97 {
            0 if i > 0 => max,
            13 => min,
            29 => 1,
            41 => -1,
            53 if i > 0 => 0,
            _ => ((state >> 11) as i64 % (max - min + 1)) + min,
        };
        out.push(v as i32);
    }
    // 第一个样本必须非零：用它在录到的流里定位起点（前面可能有静音预填充）。
    if out[0] == 0 {
        out[0] = 1;
    }
    out
}

/// PLY-05 逐位验证：16 / 24 bit 立体声 WAV 经独占链路送到输出端，
/// 每个样本的位模式都和源文件一致，按设备格式打包后的字节和文件 data 块逐字节相同。
#[tokio::test]
async fn exclusive_output_is_bit_identical_to_the_source() {
    for (bits, packing) in [
        (16u16, NativePacking::Int16),
        (24u16, NativePacking::Int24Packed),
    ] {
        let dir = temp_dir(&format!("bit-exact-{bits}"));
        let rate = 8_000u32;
        let channels = 2u16;
        let frames = 4_000usize; // 500 ms
        let source = bit_exact_signal(frames, usize::from(channels), u32::from(bits));
        let (path, data) = write_pcm_wav(&dir, "src.wav", rate, channels, bits, &source);
        let format = PcmFormat {
            sample_rate: rate,
            channels,
        };
        let factory = Arc::new(NativeNullFactory::with_native(format, bits as u8, packing));
        let mut session = Session::start_with_factory(
            &cached_media(1, &path, 500),
            None,
            OutputMode::Exclusive,
            1.0,
            Handle::current(),
            factory.clone(),
        )
        .await
        .expect("start native session");
        assert!(session.native_bit_perfect(), "{bits} bit 必须走原生链路");
        let deadline = Instant::now() + Duration::from_secs(25);
        while Instant::now() < deadline && !session.finished() {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert!(session.finished(), "{bits} bit 会话应该播完");
        session.stop();

        let captured = factory.captured();
        let shift = 32 - u32::from(bits);
        let first = captured.iter().position(|s| *s != 0).expect("必须录到样本");
        let got = &captured[first..];
        assert!(
            got.len() >= source.len(),
            "{bits} bit 录到的样本不够：{}",
            got.len()
        );
        for (i, (g, s)) in got.iter().zip(&source).enumerate() {
            assert_eq!(*g, s << shift, "{bits} bit 第 {i} 个样本位模式不同");
        }
        let mut packed = vec![0u8; data.len()];
        let written = pack_into(&got[..source.len()], packing, &mut packed);
        assert_eq!(written, data.len());
        assert!(
            packed == data,
            "{bits} bit 打包后的字节必须和源文件 data 块一致"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }
}

/// 共享模式开播必须淡入：第一帧接近静音，20 ms 后回到原幅度。
#[tokio::test]
async fn shared_session_fades_in_at_start() {
    let dir = temp_dir("fade-in");
    let frames = 3_200usize; // 400 ms @ 8 kHz
    let path = write_wav(&dir, "fade.wav", 8_000, 1, frames, 8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let mut session = Session::start_with_factory(
        &cached_media(1, &path, 400),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start shared session");

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    session.stop();

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    let fade = crate::dsp::fade_frames(8_000, crate::dsp::DEFAULT_FADE_MS);
    assert_eq!(fade, 160, "8 kHz 下 20 ms 应为 160 帧");
    let level = 8_000.0f32 / 32_768.0;
    let first = span[0];
    let step = 1.0 / fade as f32;
    assert!(
        (first - level * step).abs() < 1e-5,
        "首帧应约为 {:.6}，实际 {first:.6}",
        level * step
    );
    assert!(
        span[..fade].windows(2).all(|w| w[1] >= w[0]),
        "淡入不能回头"
    );
    assert!(
        (span[fade - 1] - level).abs() < 1e-5,
        "第 {fade} 帧应回到原幅度，实际 {:.6}",
        span[fade - 1]
    );
    let steady = steady_mean(span, fade);
    assert!(
        (steady - level).abs() < 1e-5,
        "稳定段必须是原始幅度，实际 {steady}"
    );
    eprintln!(
        "fade measurement: {} frames ramp ({:.3} ms) @ 8 kHz; first {:.6}, steady {:.6}, captured {} frames",
        fade,
        fade as f64 / 8.0,
        first,
        steady,
        span.len()
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// ReplayGain 必须在共享链路里生效，而且只乘一次（不是淡入淡出再乘一次）。
#[tokio::test]
async fn shared_session_applies_replaygain_exactly_once() {
    let dir = temp_dir("replaygain");
    let frames = 3_200usize;
    let path = write_wav(&dir, "rg.wav", 8_000, 1, frames, 8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    // -6.0206 dB ≈ 0.5 线性增益。
    let gain_db = -6.020_6f32;
    let mut session = Session::start_with_factory(
        &cached_media_with_gain(1, &path, 400, Some(gain_db)),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start shared session");

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    session.stop();

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    let fade = crate::dsp::fade_frames(8_000, crate::dsp::DEFAULT_FADE_MS);
    let steady = steady_mean(span, fade);
    let level = 8_000.0f32 / 32_768.0;
    let expected = level * db_to_linear(gain_db);
    assert!(
        (steady - expected).abs() < 1e-4,
        "ReplayGain 应只乘一次：期望 {expected:.6}，实际 {steady:.6}（双倍增益会是 {:.6}）",
        level * db_to_linear(gain_db) * db_to_linear(gain_db)
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// PLY-04：共享链路里的 EQ 在格式转换之后生效，preamp 改变实际输出幅度。
#[tokio::test]
async fn shared_session_applies_equalizer_preamp() {
    let dir = temp_dir("eq-preamp");
    let frames = 3_200usize;
    let path = write_wav(&dir, "eq.wav", 8_000, 1, frames, 8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let eq = Arc::new(EqControl::new(crate::eq::EqSettings::new(
        true,
        6.0,
        &[0.0; crate::eq::BAND_COUNT],
    )));
    let mut session = Session::start_with_factory_and_eq(
        &cached_media(1, &path, 400),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        eq,
        factory.clone(),
    )
    .await
    .expect("start shared session with EQ");

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    session.stop();

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    let fade = crate::dsp::fade_frames(8_000, crate::dsp::DEFAULT_FADE_MS);
    let steady = steady_mean(span, fade);
    let level = 8_000.0f32 / 32_768.0;
    let expected = level * db_to_linear(6.0);
    assert!(
        (steady - expected).abs() < 1e-4,
        "EQ preamp 应生效：期望 {expected:.6}，实际 {steady:.6}"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// PLY-04 / PLY-05：比特完美独占链路必须跳过 EQ，样本逐位不变。
#[tokio::test]
async fn native_session_ignores_equalizer() {
    let dir = temp_dir("native-eq");
    let frames = 3_200usize;
    let path = write_wav(&dir, "native-eq.wav", 8_000, 1, frames, -8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NativeNullFactory::new(format));
    let eq = Arc::new(EqControl::new(crate::eq::EqSettings::new(
        true,
        12.0,
        &[12.0; crate::eq::BAND_COUNT],
    )));
    let mut session = Session::start_with_factory_and_eq(
        &cached_media(1, &path, 400),
        None,
        OutputMode::Exclusive,
        1.0,
        Handle::current(),
        eq,
        factory.clone(),
    )
    .await
    .expect("start native session");
    assert!(session.native_bit_perfect());

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    session.stop();

    let captured = factory.captured();
    let first = captured
        .iter()
        .position(|sample| *sample != 0)
        .expect("必须录到原生样本");
    let expected = i32::from(-8_000i16) << 16;
    assert!(
        captured[first..first + frames]
            .iter()
            .all(|sample| *sample == expected),
        "比特完美链路不能被 EQ 改动"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// 比特完美链路即使带 ReplayGain 也必须逐位原样输出（淡入淡出同样跳过）。
#[tokio::test]
async fn native_session_ignores_replaygain_and_fades() {
    let dir = temp_dir("native-rg");
    let frames = 3_200usize;
    let path = write_wav(&dir, "native-rg.wav", 8_000, 1, frames, -8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NativeNullFactory::new(format));
    let mut session = Session::start_with_factory(
        &cached_media_with_gain(1, &path, 400, Some(-6.020_6)),
        None,
        OutputMode::Exclusive,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start native session");
    assert!(session.native_bit_perfect());

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    session.stop();

    let captured = factory.captured();
    let first = captured
        .iter()
        .position(|sample| *sample != 0)
        .expect("必须录到原生样本");
    let span = &captured[first..];
    let expected = i32::from(-8_000i16) << 16;
    assert!(
        span[..frames].iter().all(|sample| *sample == expected),
        "比特完美链路不能套 ReplayGain / 淡入淡出"
    );
    let _ = std::fs::remove_dir_all(&dir);
}
