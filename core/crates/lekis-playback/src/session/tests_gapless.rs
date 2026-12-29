use super::tests::*;
use super::worker::*;
use super::*;
use crate::crossfade::CrossfadeSettings;
use crate::output::NativePacking;
use crate::tempo::TempoProcessor;
use crate::test_support::{nonzero_span, temp_dir, write_wav, NullOutputFactory};
use lekis_types::TrackId;
use std::sync::Arc;
use std::time::{Duration, Instant};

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
