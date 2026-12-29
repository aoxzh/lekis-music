use super::*;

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

use crate::crossfade::CrossfadeSettings;
use crate::test_support::{nonzero_span, temp_dir, write_wav, NullOutputFactory};
use crate::MediaLocation;
use std::path::Path;
use std::time::Instant;

use crate::output::bitperfect::pack_into;
use crate::output::{NativePacking, NativeSampleSource, OutputDevice};

/// 测试用「原生空输出」：只接受比特完美链路，按真实时间拉走 i32 样本并记录。
struct NativeNullFactory {
    planned: PcmFormat,
    bits: u8,
    packing: NativePacking,
    capture: Arc<std::sync::Mutex<Vec<i32>>>,
}

impl NativeNullFactory {
    fn new(planned: PcmFormat) -> Self {
        Self::with_native(planned, 16, NativePacking::Int16)
    }

    fn with_native(planned: PcmFormat, bits: u8, packing: NativePacking) -> Self {
        Self {
            planned,
            bits,
            packing,
            capture: Arc::new(std::sync::Mutex::new(Vec::new())),
        }
    }

    fn captured(&self) -> Vec<i32> {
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

fn cached_media(track: i64, path: &Path, duration_hint_ms: u64) -> MediaSource {
    cached_media_with_gain(track, path, duration_hint_ms, None)
}

fn cached_media_with_gain(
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
fn steady_mean(samples: &[f32], fade_frames: usize) -> f32 {
    let tail = &samples[fade_frames.min(samples.len())..];
    if tail.is_empty() {
        return 0.0;
    }
    tail.iter().sum::<f32>() / tail.len() as f32
}

/// 最长连续零样本数（真正的断点检测）。
fn longest_zero_run(samples: &[f32]) -> usize {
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
fn write_pcm_wav(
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
fn bit_exact_signal(frames: usize, channels: usize, bits: u32) -> Vec<i32> {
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

/// PLY-01 核心用例：两首同格式 WAV 顺序播放，样本必须一帧不差地接上。
///
/// 第一首全是 +0.25，第二首全是 -0.25；如果中间有任何静音（哪怕一帧），
/// 非零区间里就会出现 0，长度也会多出来。
#[tokio::test]
async fn gapless_splices_two_wav_tracks_without_a_zero_gap() {
    let dir = temp_dir("splice");
    let frames = 3_200usize; // 400 ms @ 8 kHz
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));

    let media_a = cached_media(1, &path_a, 400);
    let mut session = Session::start_with_factory(
        &media_a,
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start first track");
    session.queue_next(cached_media(2, &path_b, 400));

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(session.finished(), "两首应该在超时前播完");
    assert_eq!(session.splice_count(), 1, "必须发生一次样本级拼接");
    session.stop();

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    assert_eq!(
        span.len(),
        frames * 2,
        "输出总帧数必须等于两首之和（{}），实际 {}（含中间静音？）",
        frames * 2,
        span.len()
    );
    let gap_frames = longest_zero_run(span);
    // 设备格式 8 kHz：1 帧 = 0.125 ms。这个数字就是实测的拼接空隙。
    eprintln!(
        "PLY-01 measurement: {} frames total, splice at frame {}, gap {} frames ({:.3} ms)",
        span.len(),
        frames,
        gap_frames,
        gap_frames as f64 / 8.0
    );
    assert_eq!(gap_frames, 0, "拼接点不能有任何零样本");
    // 拼接点必须正好在第一首的最后一帧之后。
    assert!(
        span[..frames].iter().all(|s| *s > 0.0),
        "前 {} 帧必须全部来自第一首",
        frames
    );
    assert!(
        span[frames..].iter().all(|s| *s < 0.0),
        "第 {} 帧开始必须全部来自第二首",
        frames
    );
    // 拼接点两侧必须是原始幅度（淡入淡出不能侵入无缝边界）。
    let level = 8_000.0f32 / 32_768.0;
    assert!(
        (span[frames - 1] - level).abs() < 1e-6,
        "拼接前最后一帧被改动了：{}",
        span[frames - 1]
    );
    assert!(
        (span[frames] + level).abs() < 1e-6,
        "拼接后第一帧被改动了：{}",
        span[frames]
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// 预装之后队列被改：`clear_next` 必须让这一首在 EOF 时结束，不能偷偷接上。
#[tokio::test]
async fn clear_next_cancels_a_pending_splice() {
    let dir = temp_dir("splice-clear");
    let frames = 3_200usize;
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let media_a = cached_media(1, &path_a, 400);
    let mut session = Session::start_with_factory(
        &media_a,
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start first track");
    session.queue_next(cached_media(2, &path_b, 400));
    session.clear_next();

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(session.finished());
    assert_eq!(session.splice_count(), 0, "取消后不能再拼接");
    session.stop();

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    assert_eq!(span.len(), frames, "只应该播出第一首");
    assert!(span.iter().all(|s| *s > 0.0));
    let _ = std::fs::remove_dir_all(&dir);
}

/// 不同采样率 / 声道数：解码线程重采样到设备格式，仍然接在同一条输出流里。
///
/// 第二首 16 kHz 立体声，设备是 8 kHz 单声道：期望 1600 个设备帧，
/// 总输出 3200 + 1600 = 4800 帧，误差只允许重采样器滤波的个位数样本。
#[tokio::test]
async fn gapless_resamples_a_different_format_track_into_the_same_stream() {
    let dir = temp_dir("splice-resample");
    let frames_a = 3_200usize;
    let frames_b = 3_200usize; // 16 kHz → 8 kHz 后是一半
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames_a, 8_000);
    let path_b = write_wav(&dir, "b.wav", 16_000, 2, frames_b, -8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));

    let media_a = cached_media(1, &path_a, 400);
    let mut session = Session::start_with_factory(
        &media_a,
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start first track");
    session.queue_next(cached_media(2, &path_b, 200));

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(session.finished());
    assert_eq!(session.splice_count(), 1);
    session.stop();

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    let expected = frames_a + frames_b / 2;
    assert!(
        span.len().abs_diff(expected) <= 4,
        "重采样后总帧数 {}，期望 {expected}（±4）",
        span.len()
    );
    // 重采样器的初始滤波器可能有 1–2 个接近零的样本，不能要求绝对非零；
    // 但绝不允许出现可听级别的静音断点（> 4 个样本）。
    assert!(
        longest_zero_run(span) <= 4,
        "不同格式拼接后出现了 {} 帧静音",
        longest_zero_run(span)
    );
    // 第二首是负信号。FFT 重采样器在阶跃处会有短暂的滤波振铃（幅值很小），
    // 跳过起始的 256 帧后，绝大多数样本必须已经是第二首的负信号。
    let tail = &span[frames_a + 256..];
    let negative = tail.iter().filter(|s| **s < 0.0).count();
    assert!(
        negative * 100 >= tail.len() * 98,
        "第二首必须已经在播放：负样本 {negative}/{}",
        tail.len()
    );
    let mean = tail.iter().sum::<f32>() / tail.len() as f32;
    assert!(mean < -0.1, "第二首的均值应该接近 -0.244，实际 {mean}");
    let _ = std::fs::remove_dir_all(&dir);
}

/// 比特完美同格式无缝拼接：两首 8 kHz 16-bit 单声道 WAV 在同一条独占流内无空隙逐位拼接。
#[tokio::test]
async fn bit_perfect_gapless_splices_matching_format_tracks() {
    let dir = temp_dir("native-gapless-same");
    let frames = 3_200usize; // 400 ms @ 8 kHz（超过 300 ms 环形缓冲，给预装线程留出真实窗口）
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 7_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -7_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NativeNullFactory::new(format));
    let mut session = Session::start_with_factory(
        &cached_media(1, &path_a, 400),
        None,
        OutputMode::Exclusive,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start native session");
    assert!(session.native_bit_perfect());
    session.queue_next(cached_media(2, &path_b, 400));

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(session.finished(), "两首比特完美曲目应在超时前播完");
    assert_eq!(session.splice_count(), 1, "同格式比特完美应无缝拼接一次");
    session.stop();

    let captured = factory.captured();
    let first = captured.iter().position(|&s| s != 0).expect("非零原生样本");
    let last = captured
        .iter()
        .rposition(|&s| s != 0)
        .expect("尾部非零原生样本");
    let span = &captured[first..=last];
    assert_eq!(span.len(), frames * 2, "总样本数必须正好等于两首之和");
    let exp_a = i32::from(7_000i16) << 16;
    let exp_b = i32::from(-7_000i16) << 16;
    assert!(span[..frames].iter().all(|&s| s == exp_a));
    assert!(span[frames..].iter().all(|&s| s == exp_b));
    let _ = std::fs::remove_dir_all(&dir);
}

/// 比特完美格式不同（8 kHz → 16 kHz）：不在同一独占流中强行拼接，自然结束以便引擎重启。
#[tokio::test]
async fn bit_perfect_does_not_splice_mismatched_format_tracks() {
    let dir = temp_dir("native-gapless-diff");
    let frames = 2_400usize;
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 7_000);
    let path_b = write_wav(&dir, "b.wav", 16_000, 1, frames, -7_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NativeNullFactory::new(format));
    let mut session = Session::start_with_factory(
        &cached_media(1, &path_a, 300),
        None,
        OutputMode::Exclusive,
        1.0,
        Handle::current(),
        factory.clone(),
    )
    .await
    .expect("start native session");
    session.queue_next(cached_media(2, &path_b, 150));

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(session.finished());
    assert_eq!(session.splice_count(), 0, "格式不同时不得在同一独占流拼接");
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);
}

/// 开启 DoP 时，独占比特完美会话应对 DSD 协商 176.4 kHz 24-bit 并输出 0x05/0xFA 帧；
/// 共享模式绝对不能激活 DoP。
#[tokio::test]
async fn dop_activates_only_on_bit_perfect_exclusive_dsd_session() {
    use dsd2pcm::dsf::DsfWriter;
    use dsd2pcm::io::DsdWrite;

    let dir = temp_dir("native-dop");
    std::fs::create_dir_all(&dir).unwrap();
    let dsf_path = dir.join("test.dsf");
    {
        let mut cur = std::io::Cursor::new(Vec::new());
        let mut writer = DsfWriter::new(&mut cur, 2, 2_822_400, None).unwrap();
        let data = vec![vec![0x69u8; 4_096]; 2];
        writer.write_bytes(&data).unwrap();
        writer.finish(4_096 * 8).unwrap();
        std::fs::write(&dsf_path, cur.into_inner()).unwrap();
    }

    let dop_format = PcmFormat {
        sample_rate: 176_400,
        channels: 2,
    };
    let fx = Arc::new(DspFxControl::default());
    fx.set_dop_enabled(true);

    let factory = Arc::new(NativeNullFactory::with_native(
        dop_format,
        24,
        NativePacking::Int24In32,
    ));
    let mut session = Session::start_with_full_controls(
        &cached_media(1, &dsf_path, 12),
        None,
        OutputMode::Exclusive,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        fx,
        None,
        None,
        None,
        factory.clone(),
    )
    .await
    .expect("start DoP session");
    assert!(session.native_bit_perfect());
    assert_eq!(session.device_format(), dop_format);

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    session.stop();

    let captured = factory.captured();
    let first_marker = captured
        .iter()
        .position(|&s| ((s as u32) >> 24) == 0x05)
        .expect("captured DoP frames must contain 0x05 marker");
    assert_eq!(((captured[first_marker] as u32) >> 24) as u8, 0x05);
    assert_eq!(((captured[first_marker + 1] as u32) >> 24) as u8, 0x05);
    assert_eq!(((captured[first_marker + 2] as u32) >> 24) as u8, 0xFA);
    assert_eq!(((captured[first_marker + 3] as u32) >> 24) as u8, 0xFA);

    // 同样的 DSF 在 Shared 模式下即使开启 DoP 也必须走安全 PCM 抽取，不得启用 DoP。
    let shared_fx = Arc::new(DspFxControl::default());
    shared_fx.set_dop_enabled(true);
    let shared_factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 88_200,
        channels: 2,
    }));
    let mut shared_session = Session::start_with_full_controls(
        &cached_media(2, &dsf_path, 12),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        shared_fx,
        None,
        None,
        None,
        shared_factory,
    )
    .await
    .expect("start shared DSD session");
    assert!(!shared_session.native_bit_perfect());
    assert_eq!(shared_session.output_mode(), OutputMode::Shared);
    assert_eq!(shared_session.device_format().sample_rate, 88_200);
    shared_session.stop();

    let _ = std::fs::remove_dir_all(&dir);
}

/// 交叉淡变边界的起始内容时间按设备帧换算。
#[test]
fn crossfade_incoming_frames_convert_to_ms() {
    assert_eq!(frames_to_ms(0, 48_000), 0);
    assert_eq!(frames_to_ms(24_000, 48_000), 500);
    assert_eq!(frames_to_ms(1_600, 8_000), 200);
    // 采样率为 0 不能除零。
    assert_eq!(frames_to_ms(1_000, 0), 1_000_000);
}

/// 旁路时 `run_tempo` 零拷贝原样返回；非旁路时走 WSOLA 并改变长度。
#[test]
fn run_tempo_bypasses_or_stretches() {
    let tempo = TempoControl::default();
    let mut proc = TempoProcessor::new(8_000, 1);
    let mut stretched = Vec::new();
    let mut input = vec![0.25f32; 800];
    let ptr = input.as_ptr();
    let out = run_tempo(&mut input, &mut stretched, &mut proc, &tempo).expect("bypass output");
    assert_eq!(out.as_ptr(), ptr, "旁路必须零拷贝");
    assert_eq!(out.len(), 800);

    tempo.set_speed(2.0);
    let mut produced = 0usize;
    let mut consumed = 0usize;
    for _ in 0..40 {
        let mut chunk = vec![0.25f32; 800];
        consumed += chunk.len();
        if let Some(out) = run_tempo(&mut chunk, &mut stretched, &mut proc, &tempo) {
            produced += out.len();
        }
    }
    let ratio = produced as f64 / consumed as f64;
    assert!(
        (0.4..0.6).contains(&ratio),
        "2.0× 时输出应约为输入的一半，实际比例 {ratio:.3}"
    );
}

/// 两首常数 WAV 之间做交叉淡变的公共装配：返回 (session, factory, 临时目录)。
async fn start_crossfade_session(
    label: &str,
    frames: usize,
    cf_ms: u32,
    tempo: Arc<TempoControl>,
) -> (Session, Arc<NullOutputFactory>, std::path::PathBuf) {
    let dir = temp_dir(label);
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, 4_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let dur_ms = (frames as u64) * 1_000 / 8_000;
    let media_a = cached_media(1, &path_a, dur_ms);
    let crossfade = Arc::new(CrossfadeControl::new(CrossfadeSettings::new(cf_ms, false)));
    let mut session = Session::start_with_all_controls(
        &media_a,
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        crossfade,
        tempo,
        None,
        factory.clone(),
    )
    .await
    .expect("start crossfade session");
    session.queue_next(cached_media(2, &path_b, dur_ms));
    (session, factory, dir)
}

/// Bug #10：交叉淡变到达中点切换 UI 时，下一首的进度必须已经包含过渡里播过的那一半，
/// 而不是从 0:00 开始（否则进度条会落后实际声音 `crossfade_ms / 2`）。
#[tokio::test]
async fn crossfade_boundary_position_includes_elapsed_incoming_audio() {
    let frames = 16_000usize; // 2 s @ 8 kHz
    let cf_ms = 800u32;
    let (mut session, _factory, dir) = start_crossfade_session(
        "xfade-boundary",
        frames,
        cf_ms,
        Arc::new(TempoControl::default()),
    )
    .await;

    let deadline = Instant::now() + Duration::from_secs(25);
    let mut first_pos = None;
    while Instant::now() < deadline && !session.finished() {
        if session
            .audible_track()
            .is_some_and(|t| t.track_id == TrackId(2))
        {
            first_pos = Some(session.position_ms());
            break;
        }
        tokio::time::sleep(Duration::from_millis(2)).await;
    }
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    let pos = first_pos.expect("第二首应在超时前变为可听");
    let half = u64::from(cf_ms / 2);
    assert!(
        pos + 120 >= half && pos <= half + 250,
        "切到第二首时位置应约为过渡的一半（{half} ms），实际 {pos} ms"
    );
}

/// Bug #10：倍速播放时交叉淡变段也必须经过 TempoProcessor，
/// 输出总长 ≈ (A + B - 重叠) / 速度；若过渡段掉回 1.0×，会多出约 `重叠 / 2` 帧。
#[tokio::test]
async fn crossfade_respects_tempo_speed() {
    let frames = 16_000usize; // 2 s @ 8 kHz
    let cf_ms = 800u32; // 6400 帧重叠
    let tempo = Arc::new(TempoControl::default());
    tempo.set_speed(2.0);
    let (mut session, factory, dir) =
        start_crossfade_session("xfade-tempo", frames, cf_ms, tempo).await;

    let deadline = Instant::now() + Duration::from_secs(25);
    while Instant::now() < deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(session.finished(), "两首应在超时前播完");
    session.stop();
    let captured = factory.captured();
    let span = nonzero_span(&captured).len();
    let _ = std::fs::remove_dir_all(&dir);

    let overlap = (cf_ms as usize) * 8;
    let expected = (2 * frames - overlap) / 2; // 12800
    let bypassed_xfade = expected + overlap / 2; // 16000：旧实现
    assert!(
        span.abs_diff(expected) < overlap / 4,
        "2.0× 交叉淡变总输出应约 {expected} 帧（旧实现约 {bypassed_xfade}），实际 {span}"
    );
}

/// Bug #10：交叉淡变后半段（`boundary_pushed == true`、UI 已切到 Track 2 但 `active` 仍是 Track 1）
/// 执行 `Seek` 时，必须先晋升 `active = cf.next` 并跳转到 Track 2，不得退回 Track 1。
#[tokio::test]
async fn crossfade_second_half_seek_targets_incoming_track() {
    let frames = 20_000usize; // 2.5 s @ 8 kHz
    let cf_ms = 1_000u32;
    let (mut session, _factory, dir) = start_crossfade_session(
        "xfade-2nd-seek",
        frames,
        cf_ms,
        Arc::new(TempoControl::default()),
    )
    .await;

    let deadline = Instant::now() + Duration::from_secs(25);
    let mut reached_b = false;
    while Instant::now() < deadline && !session.finished() {
        if session
            .audible_track()
            .is_some_and(|t| t.track_id == TrackId(2))
        {
            reached_b = true;
            break;
        }
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
    assert!(
        reached_b,
        "Track 2 must become audible at crossfade midpoint"
    );

    session
        .seek(1_600)
        .expect("seek during 2nd half of crossfade");
    let seek_deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < seek_deadline {
        if session.position_ms() >= 1_500 {
            break;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let audible = session.audible_track().expect("audible track");
    let active = session.active_track_id();
    let pos = session.position_ms();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(audible.track_id, TrackId(2));
    assert_eq!(active, Some(TrackId(2)));
    assert!(
        pos >= 1_500,
        "expected seek position >= 1500 ms on Track 2, got {pos}"
    );
}

/// Bug #10：交叉淡变后半段执行 `ClearNext`（例如用户修改下一首或切换循环模式）
/// 不得杀掉已可听的 Track 2 并回退到旧歌 Track 1。
#[tokio::test]
async fn crossfade_second_half_clear_next_keeps_incoming_track_playing() {
    let frames = 20_000usize; // 2.5 s @ 8 kHz
    let cf_ms = 1_000u32;
    let (mut session, _factory, dir) = start_crossfade_session(
        "xfade-2nd-clear",
        frames,
        cf_ms,
        Arc::new(TempoControl::default()),
    )
    .await;

    let deadline = Instant::now() + Duration::from_secs(25);
    let mut reached_b = false;
    while Instant::now() < deadline && !session.finished() {
        if session
            .audible_track()
            .is_some_and(|t| t.track_id == TrackId(2))
        {
            reached_b = true;
            break;
        }
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
    assert!(
        reached_b,
        "Track 2 must become audible at crossfade midpoint"
    );

    session.clear_next();
    let finish_deadline = Instant::now() + Duration::from_secs(10);
    while Instant::now() < finish_deadline && !session.finished() {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert!(session.finished(), "Track 2 should finish normally");
    let audible = session.audible_track().expect("audible track");
    let active = session.active_track_id();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(audible.track_id, TrackId(2));
    assert_eq!(active, Some(TrackId(2)));
}

/// Bug #10：交叉淡变 `A (8 kHz) -> B (16 kHz)` 后半段预装 `C (8 kHz)`（设备 16 kHz），
/// `QueueNext` 必须按 `cf.next.format`（16 kHz）而非 `active.format`（8 kHz）规划转换器，
/// 确保 C 正确重采样到 16 kHz 而非错复用 B 的直通转换器（2× 播放）。
#[tokio::test]
async fn crossfade_second_half_queue_next_uses_incoming_format_for_mixed_rates() {
    let dir = temp_dir("xfade-2nd-mixed-rate");
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 20_000, 8_000); // 2.5 s @ 8 kHz
    let path_b = write_wav(&dir, "b.wav", 16_000, 1, 40_000, 6_000); // 2.5 s @ 16 kHz
    let path_c = write_wav(&dir, "c.wav", 8_000, 1, 8_000, 10_000); // 1.0 s @ 8 kHz -> 16_000 device frames

    let device_fmt = PcmFormat {
        sample_rate: 16_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(device_fmt));
    let crossfade = Arc::new(CrossfadeControl::new(CrossfadeSettings::new(1_000, false)));
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 2_500),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        crossfade,
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start mixed-rate crossfade session");
    session.queue_next(cached_media(2, &path_b, 2_500));

    let deadline = Instant::now() + Duration::from_secs(25);
    let mut queued_c = false;
    while Instant::now() < deadline && !session.finished() {
        if !queued_c
            && session
                .audible_track()
                .is_some_and(|t| t.track_id == TrackId(2))
        {
            // 正处于 A -> B 交叉淡变后半段：此时预装与 A 同采样率但与 B 不同采样率的 C。
            session.queue_next(cached_media(3, &path_c, 1_000));
            queued_c = true;
        }
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
    assert!(
        queued_c,
        "should have queued C during 2nd half of crossfade"
    );
    assert!(session.finished(), "A -> B -> C should finish cleanly");
    let audible_c = session.audible_track().expect("audible track C");
    let total_pushed = session.progress.pushed_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(audible_c.track_id, TrackId(3));
    // B (2.5s) -> C 也会触发交叉淡变：C 的总设备样本数 = 边界前已混入样本 (base_ms * 16) + 边界后样本。
    // C 为 1.0 s @ 8 kHz，正确重采样至 16 kHz 后总计约 16_000 样本；若错复用 B 的 Direct 转换器则只有 ~8_000 样本。
    let c_after_boundary = total_pushed.saturating_sub(audible_c.start_sample);
    let c_total_device_samples = c_after_boundary.saturating_add(audible_c.base_ms * 16);
    assert!(
        (14_000..=18_000).contains(&c_total_device_samples),
        "Track C must be resampled 8k->16k (~16000 total device samples), got {c_total_device_samples} (after_boundary={c_after_boundary}, base_ms={})",
        audible_c.base_ms
    );
}

/// Bug #12：暂停状态下 seek 必须等音频回调恢复并确认清空后再推入新样本，
/// 避免恢复瞬间被 `cons.clear()` 截断 seek 后首段音频并导致 `pushed > played` 永久失步。
#[tokio::test]
async fn pause_seek_resume_keeps_pushed_and_played_synced_without_truncation() {
    let dir = temp_dir("pause-seek-sync");
    let frames = 16_000usize; // 2.0 s @ 8 kHz
    let path = write_wav(&dir, "tone.wav", 8_000, 1, frames, 12_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path, 2_000),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start session");

    let play_deadline = Instant::now() + Duration::from_secs(5);
    while session.progress.played_samples() < 1_600 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    session.pause().expect("pause");
    tokio::time::sleep(Duration::from_millis(40)).await;

    // 暂停态 seek 到 1000 ms（剩 1000 ms = 8000 样本）；等待 250 ms flush 超时并重置样本计数，
    // 再多观察 120 ms 确认恢复前解码线程不会往未清空的环形缓冲里预推 post-seek 样本。
    session.seek(1_000).expect("seek while paused");
    let reset_deadline = Instant::now() + Duration::from_secs(2);
    while session.progress.pushed_samples() != 0 && Instant::now() < reset_deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert_eq!(
        session.progress.pushed_samples(),
        0,
        "paused seek must finish resetting pushed samples after flush wait"
    );
    tokio::time::sleep(Duration::from_millis(120)).await;

    // 恢复前解码线程不得往未清空的环形缓冲里预推 post-seek 样本。
    assert_eq!(
        session.progress.pushed_samples(),
        0,
        "decode thread must not push post-seek samples before flush ack"
    );
    let paused_pos = session.position_ms();
    assert!(
        (900..=1_100).contains(&paused_pos),
        "paused position after seek should reflect 1000 ms, got {paused_pos}"
    );

    session.resume().expect("resume");
    let finish_deadline = Instant::now() + Duration::from_secs(10);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(
        pushed, played,
        "pushed and played must match exactly at EOF after pause-seek"
    );
    // 剩余 1.0 s @ 8 kHz ≈ 8000 样本，不能被截断成 < 6000 样本。
    assert!(
        (7_200..=8_800).contains(&played),
        "expected ~8000 post-seek samples played without truncation, got {played}"
    );
}

/// 暂停且环形缓冲完全写满时：
/// 1) 驱逐与当前会话无关的曲目必须零阻塞立刻返回 `NotHeld`（不得因满缓冲超时误判 `HeldByActive`）；
/// 2) 驱逐已预装的下一首必须通过 `evict_epoch` 唤醒解码线程返回 `ClearedNext`，且恢复播放后不丢失任何尾部样本。
#[tokio::test]
async fn evict_track_while_paused_with_full_ring_buffer_does_not_timeout_or_drop_samples() {
    let dir = temp_dir("pause-full-evict");
    // 2.0 s @ 8 kHz 单声道（16_000 样本 >> 300 ms 环形缓冲 2_400 样本，暂停后必写满缓冲）。
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 16_000, 12_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, 8_000, 8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 2_000),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start session");

    // 播一小段后暂停，并等待解码线程把环形缓冲彻底填满并停在 push_blocking_until。
    let play_deadline = Instant::now() + Duration::from_secs(5);
    while session.progress.played_samples() < 1_600 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    session.pause().expect("pause");
    tokio::time::sleep(Duration::from_millis(150)).await;

    // 1) 无关曲目 999：快速短路，立刻返回 NotHeld。
    let t0 = Instant::now();
    let unrelated = session.evict_track_sync(TrackId(999));
    assert_eq!(unrelated, EvictSessionOutcome::NotHeld);
    assert!(
        t0.elapsed() < Duration::from_millis(100),
        "unrelated eviction should short-circuit without waiting: {:?}",
        t0.elapsed()
    );

    // 2) 在暂停满缓冲状态下预装曲目 2，再驱逐曲目 2：必须返回 ClearedNext 而非超时 HeldByActive，
    //    且底层文件句柄释放后可以直接从磁盘删除。
    session.queue_next(cached_media(2, &path_b, 1_000));
    tokio::time::sleep(Duration::from_millis(60)).await;
    let evicted_next = session.evict_track_sync(TrackId(2));
    assert_eq!(evicted_next, EvictSessionOutcome::ClearedNext);
    std::fs::remove_file(&path_b).expect("preloaded track file handle must be released");

    // 3) 恢复播放 Track 1：必须播完剩余全部样本且 pushed == played（无尾部丢样）。
    session.resume().expect("resume");
    let finish_deadline = Instant::now() + Duration::from_secs(10);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(
        pushed, played,
        "no samples may be dropped on EvictNext wake"
    );
    assert!(
        (15_000..=16_500).contains(&played),
        "expected full 16000 samples played, got {played}"
    );
}

/// 回归验证（#24-1）：`PreparingTracker::push` 不得提前 reap 已结束的预装线程，
/// 避免其尚未被读取的 `PreparedResult` 脱离 `tracked_next` 追踪；
/// 只有在 Step 0 显式 `reap_finished()` 后同轮排空 `prepare_rx` 才释放追踪。
#[test]
fn preparing_tracker_push_keeps_finished_thread_until_step0_reap() {
    let (tx, rx) = mpsc::channel::<u32>();
    let mut tracker = PreparingTracker::new(rx, Arc::new(Mutex::new(None)));

    let tx_z = tx.clone();
    let handle_z = std::thread::spawn(move || {
        let _ = tx_z.send(10);
    });
    tracker.push(TrackId(10), handle_z);

    let deadline = Instant::now() + Duration::from_secs(2);
    while !tracker.threads[0].1.is_finished() && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(2));
    }
    assert!(
        tracker.threads[0].1.is_finished(),
        "thread Z should have finished quickly"
    );

    let (gate_tx, gate_rx) = mpsc::channel::<()>();
    let tx_y = tx.clone();
    let handle_y = std::thread::spawn(move || {
        let _ = gate_rx.recv();
        let _ = tx_y.send(20);
    });
    tracker.push(TrackId(20), handle_y);

    // push(Y) 不得把已结束但结果仍在 prepare_rx 中的 Z 提前移除出追踪集合。
    assert!(
        tracker.track_ids().contains(&TrackId(10)),
        "finished thread Z must stay tracked until Step 0 reap + drain"
    );
    assert!(tracker.track_ids().contains(&TrackId(20)));

    // Step 0：先 reap 再同轮排空 prepare_rx。
    assert!(tracker.reap_finished());
    assert_eq!(tracker.try_recv().ok(), Some(10));
    assert!(!tracker.track_ids().contains(&TrackId(10)));
    assert!(tracker.track_ids().contains(&TrackId(20)));

    let _ = gate_tx.send(());
    assert!(tracker.join_track(TrackId(20)));
    assert_eq!(tracker.try_recv().ok(), Some(20));
    assert!(tracker.track_ids().is_empty());
}

/// 回归验证（#24-1）：暂停满缓冲时连续预装 Z 再预装 Y，即使 Z 的预装线程已完成并把结果放入 `prepare_rx`，
/// `evict_track_sync(Z)` 也必须确保释放 Z 的文件句柄（Windows 可立即删文件），且不误报 `HeldByActive`。
#[tokio::test]
async fn evict_next_releases_unread_prepared_result_after_second_queue_next_while_paused() {
    let dir = temp_dir("evict-unread-prepare-rx");
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 16_000, 12_000);
    let path_z = write_wav(&dir, "z.wav", 8_000, 1, 4_000, 8_000);
    let path_y = write_wav(&dir, "y.wav", 8_000, 1, 4_000, 6_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 2_000),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start session");

    let play_deadline = Instant::now() + Duration::from_secs(5);
    while session.progress.played_samples() < 1_600 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    session.pause().expect("pause");
    tokio::time::sleep(Duration::from_millis(120)).await;

    // 预装 Z 并等待其后台预装线程完成，然后立即用 Y 覆盖预装。
    session.queue_next(cached_media(2, &path_z, 500));
    tokio::time::sleep(Duration::from_millis(80)).await;
    session.queue_next(cached_media(3, &path_y, 500));

    let t0 = Instant::now();
    let res_z = session.evict_track_sync(TrackId(2));
    assert_ne!(
        res_z,
        EvictSessionOutcome::HeldByActive,
        "evicting replaced track Z must not time out or claim HeldByActive"
    );
    assert!(
        t0.elapsed() < Duration::from_millis(250),
        "evicting Z took too long: {:?}",
        t0.elapsed()
    );
    std::fs::remove_file(&path_z)
        .expect("track Z file handle must be released even after replacement QueueNext");

    let res_y = session.evict_track_sync(TrackId(3));
    assert_eq!(res_y, EvictSessionOutcome::ClearedNext);
    std::fs::remove_file(&path_y).expect("track Y file handle must be released");

    session.stop();
    let _ = std::fs::remove_dir_all(&dir);
}

/// 回归验证（#24-2）：暂停状态下曲目处于重采样 + 限幅器 EOF 尾音排空阶段且环形缓冲已满时，
/// `evict_track_sync` 必须立即返回而不会死锁到 500 ms 超时；且无论是直接恢复到 EOF 还是暂停态 seek 后恢复，
/// 均能无损完成播放。
#[tokio::test]
async fn evict_next_during_paused_eof_tail_flush_does_not_deadlock_and_supports_resume_or_seek() {
    let dir = temp_dir("pause-eof-evict");
    // 3_200 帧 @ 8 kHz 单声道 -> 重采样至 16 kHz 设备后约 6_400 样本，相对 300 ms 环形缓冲（4_800 样本）
    // + 暂停前已播样本（>= 320）+ 20 ms 淡出（320）留足余量，避免在暂停瞬间被提前排空导致解码线程退出。
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 3_200, 10_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, 2_000, 8_000);
    let device_fmt = PcmFormat {
        sample_rate: 16_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(device_fmt));
    let crossfade = Arc::new(CrossfadeControl::new(CrossfadeSettings::new(0, false)));
    crossfade.set_gapless(false);
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 400),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        crossfade,
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start resampled short session");

    // 播放一小段后立刻暂停，使解码线程把正文塞满缓冲并进入 EOF 尾音排空阻塞点。
    let play_deadline = Instant::now() + Duration::from_secs(3);
    while session.progress.played_samples() < 320 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(2)).await;
    }
    session.pause().expect("pause near EOF");
    session.queue_next(cached_media(2, &path_b, 250));
    tokio::time::sleep(Duration::from_millis(80)).await;

    let t0 = Instant::now();
    let evicted = session.evict_track_sync(TrackId(2));
    assert_ne!(
        evicted,
        EvictSessionOutcome::HeldByActive,
        "EvictNext during paused EOF flush must not block until 500ms timeout"
    );
    assert!(
        t0.elapsed() < Duration::from_millis(250),
        "EvictNext during paused EOF flush took {:?}",
        t0.elapsed()
    );
    std::fs::remove_file(&path_b).expect("track B file handle must be released");

    // 先验证暂停态 seek(0) 能重置 `eof_flushed` 并按需重建重采样转换器，恢复后仍完整播完约 5_200 设备样本。
    session.seek(0).expect("seek back to 0 while paused at EOF");
    tokio::time::sleep(Duration::from_millis(40)).await;
    session.resume().expect("resume after seek");
    let finish_deadline = Instant::now() + Duration::from_secs(5);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(pushed, played, "pushed and played must match at EOF");
    assert!(
        (5_800..=7_000).contains(&played),
        "expected ~6400 resampled 8k->16k samples after seek(0), got {played}"
    );
}

/// 回归验证（#24-2）：暂停状态下处于重采样 + 限幅器 EOF 尾音排空阶段且环形缓冲已满时，
/// `evict_track_sync` 必须立即返回而不死锁，随后直接 `resume()` 必须无损排空 `pending_pcm`
/// 并触发 `finished()` 且 `pushed == played`。
#[tokio::test]
async fn evict_next_during_paused_eof_tail_flush_resumes_cleanly_to_eof() {
    let dir = temp_dir("pause-eof-evict-resume");
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 3_200, 10_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, 2_000, 8_000);
    let device_fmt = PcmFormat {
        sample_rate: 16_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(device_fmt));
    let crossfade = Arc::new(CrossfadeControl::new(CrossfadeSettings::new(0, false)));
    crossfade.set_gapless(false);
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 400),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        crossfade,
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start resampled short session");

    let play_deadline = Instant::now() + Duration::from_secs(3);
    while session.progress.played_samples() < 320 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(2)).await;
    }
    session.pause().expect("pause near EOF");
    session.queue_next(cached_media(2, &path_b, 250));
    tokio::time::sleep(Duration::from_millis(80)).await;

    let t0 = Instant::now();
    let evicted = session.evict_track_sync(TrackId(2));
    assert_ne!(
        evicted,
        EvictSessionOutcome::HeldByActive,
        "EvictNext during paused EOF flush must not block until 500ms timeout"
    );
    assert!(
        t0.elapsed() < Duration::from_millis(250),
        "EvictNext during paused EOF flush took {:?}",
        t0.elapsed()
    );
    std::fs::remove_file(&path_b).expect("track B file handle must be released");

    session.resume().expect("resume directly to EOF");
    let finish_deadline = Instant::now() + Duration::from_secs(5);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(pushed, played, "pushed and played must match at EOF");
    assert!(
        (5_800..=7_000).contains(&played),
        "expected ~6400 resampled 8k->16k samples played losslessly, got {played}"
    );
}

/// 回归验证（#24-3）：`EvictNext` 唤醒满缓冲写入产生 `pending_pcm` 时，
/// `pushed_samples() + pending_pcm_len()` 精确等于已发射总样本数（确保时间轴边界不提前偏移），
/// 且恢复后 `drain_pending_pcm` 无损按原序推完所有样本。
#[test]
fn worker_ctx_pending_pcm_preserves_samples_and_boundary_math() {
    use crate::output::SampleSource;
    let (writer, mut reader, progress) = ring_buffer_of::<f32>(1_024, 1);
    let stop = Arc::new(AtomicBool::new(false));
    let evict_epoch = Arc::new(AtomicU64::new(0));
    let mut ctx = WorkerCtx {
        writer,
        progress: progress.clone(),
        stop,
        volume: Arc::new(AtomicU32::new(1.0f32.to_bits())),
        eof: Arc::new(AtomicBool::new(false)),
        timeline: TrackTimeline::new(
            TrackId(1),
            None,
            PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            },
        ),
        splices: Arc::new(AtomicU64::new(0)),
        next_token: Arc::new(AtomicU64::new(0)),
        seek_epoch: Arc::new(AtomicU64::new(0)),
        seen_seek_epoch: 0,
        evict_epoch: evict_epoch.clone(),
        seen_evict_epoch: 0,
        releasing_track: Arc::new(Mutex::new(None)),
        tracked_next: Arc::new(Mutex::new(TrackedNextTracks::default())),
        pending_pcm: Vec::new(),
        pending_pcm_offset: 0,
    };

    // 先填 1_016 样本，留出 8 个空槽（容量下限为 channels * 1024 = 1_024）。
    let first: Vec<f32> = (0..1_016).map(|i| i as f32).collect();
    ctx.push_samples(&first);
    assert_eq!(ctx.progress.pushed_samples(), 1_016);
    assert_eq!(ctx.pending_pcm_len(), 0);
    assert!(!ctx.has_pending_pcm());

    // 推入 20 个样本：先写满剩余 8 个槽位后阻塞，15 ms 后由模拟 `EvictNext` 线程递增 `evict_epoch` 唤醒，
    // 剩余 12 个样本必须无损存入 `pending_pcm`。
    let wake_epoch = evict_epoch.clone();
    let waker = std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(15));
        wake_epoch.fetch_add(1, Ordering::AcqRel);
    });
    let second: Vec<f32> = (2_000..2_020).map(|i| i as f32).collect();
    ctx.push_samples(&second);
    let _ = waker.join();

    assert_eq!(ctx.progress.pushed_samples(), 1_024);
    assert!(ctx.has_pending_pcm());
    assert_eq!(ctx.pending_pcm_len(), 12);
    assert_eq!(
        ctx.progress
            .pushed_samples()
            .saturating_add(ctx.pending_pcm_len() as u64),
        1_036,
        "boundary position must account for pending_pcm_len()"
    );

    // 再次发射尾部块必须追加到 pending_pcm 末尾，保持样本严格有序。
    let third: Vec<f32> = (3_000..3_006).map(|i| i as f32).collect();
    ctx.push_samples(&third);
    assert_eq!(ctx.pending_pcm_len(), 18);
    assert_eq!(
        ctx.progress
            .pushed_samples()
            .saturating_add(ctx.pending_pcm_len() as u64),
        1_042
    );

    // 缓冲仍满时 drain_pending_pcm 非阻塞返回 false。
    ctx.seen_evict_epoch = 1;
    assert!(!ctx.drain_pending_pcm());

    // 消费者取走前 1_024 样本后，drain_pending_pcm 无损推入剩余 18 样本。
    let mut collected = vec![0.0f32; 1_024];
    assert_eq!(reader.fill(&mut collected), 1_024);
    assert!(ctx.drain_pending_pcm());
    assert!(!ctx.has_pending_pcm());
    assert_eq!(ctx.pending_pcm_len(), 0);
    assert_eq!(ctx.progress.pushed_samples(), 1_042);

    let mut rest = vec![0.0f32; 18];
    assert_eq!(reader.fill(&mut rest), 18);
    collected.extend_from_slice(&rest);

    let mut expected = Vec::new();
    expected.extend_from_slice(&first);
    expected.extend_from_slice(&second);
    expected.extend_from_slice(&third);
    assert_eq!(collected, expected);
}
