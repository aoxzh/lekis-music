//! 纯 Rust FFT 频谱高频截断分析器（LIB-11 假无损核验）。

use super::SpectralAnalysis;
use lekis_types::{ErrorCode, LekisError, Result};
use std::path::{Component, Path, PathBuf};

/// FFT 窗长（44.1 kHz 下每 bin 约 10.77 Hz 分辨率，足以分辨 16/18/19.5 kHz 砖墙滤波）。
pub(super) const SPECTRUM_FFT_SIZE: usize = 4096;
/// 最多分析的活跃（非静音）重叠帧数（50% 重叠下约 2.2 秒有效音乐片段）。
const MAX_SPECTRUM_FRAMES: usize = 48;
/// 单帧有效信号 RMS 门槛（低于 -55 dBFS 视为静音 / 淡入段，不纳入统计）。
const MIN_ACTIVE_FRAME_RMS: f32 = 0.001_778; // 10^(-55/20)
/// 解码读取的最大单声道采样数上限（约 8 秒 @ 44.1 kHz，避免整首 10 分钟曲目耗尽时间）。
const MAX_DECODE_SAMPLES: usize = 44_100 * 8;
/// 功率对数换算底噪下限（-120 dBFS）。
const POWER_FLOOR: f64 = 1e-12;

pub(super) fn safe_join_local(root: &str, relative: &str) -> Option<PathBuf> {
    if root.trim().is_empty() {
        return None;
    }
    let rel = Path::new(relative);
    if rel.is_absolute()
        || rel.components().any(|c| {
            matches!(
                c,
                Component::ParentDir | Component::RootDir | Component::Prefix(_)
            )
        })
    {
        return None;
    }
    Some(Path::new(root).join(rel))
}

/// 解码本地无损音频文件并运行 FFT 高频截止分析（LIB-11）。
pub fn analyze_lossless_file(path: &Path) -> Result<SpectralAnalysis> {
    use symphonia::core::codecs::audio::AudioDecoderOptions;
    use symphonia::core::errors::Error as SymphoniaError;
    use symphonia::core::formats::probe::Hint;
    use symphonia::core::formats::{FormatOptions, TrackType};
    use symphonia::core::io::{MediaSourceStream, MediaSourceStreamOptions};
    use symphonia::core::meta::MetadataOptions;

    let file = std::fs::File::open(path).map_err(|e| {
        LekisError::new(
            ErrorCode::Io,
            format!("无法打开音频文件进行频谱分析（{}）：{e}", path.display()),
        )
    })?;
    let mss = MediaSourceStream::new(Box::new(file), MediaSourceStreamOptions::default());
    let mut hint = Hint::new();
    if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(ext);
    }

    let mut format = symphonia::default::get_probe()
        .probe(
            &hint,
            mss,
            FormatOptions::default(),
            MetadataOptions::default(),
        )
        .map_err(|e| {
            LekisError::new(
                ErrorCode::Decode,
                format!("频谱分析探测音频格式失败（{}）：{e}", path.display()),
            )
        })?;
    let (track_id, codec_params) = {
        let track = format
            .default_track(TrackType::Audio)
            .ok_or_else(|| LekisError::new(ErrorCode::Decode, "音频文件没有可解码音轨"))?;
        let params = track
            .codec_params
            .as_ref()
            .and_then(|p| p.audio())
            .ok_or_else(|| LekisError::new(ErrorCode::Decode, "音频轨缺少编码参数"))?
            .clone();
        (track.id, params)
    };
    let mut decoder = symphonia::default::get_codecs()
        .make_audio_decoder(&codec_params, &AudioDecoderOptions::default())
        .map_err(|e| LekisError::new(ErrorCode::Decode, format!("创建频谱解码器失败：{e}")))?;

    let mut actual_rate = decoder
        .codec_params()
        .sample_rate
        .or(codec_params.sample_rate)
        .unwrap_or(0);
    let mut mono = Vec::with_capacity(SPECTRUM_FFT_SIZE * 8);
    let mut scratch: Vec<f32> = Vec::new();
    let mut active_samples = 0usize;
    let needed_active = SPECTRUM_FFT_SIZE * (MAX_SPECTRUM_FRAMES / 2 + 2);

    while mono.len() < MAX_DECODE_SAMPLES && active_samples < needed_active {
        let packet = match format.next_packet() {
            Ok(Some(pkt)) => pkt,
            Ok(None) => break,
            Err(SymphoniaError::ResetRequired) => {
                decoder.reset();
                continue;
            }
            Err(_) => break,
        };
        if packet.track_id != track_id {
            continue;
        }
        let decoded = match decoder.decode(&packet) {
            Ok(buf) => buf,
            Err(SymphoniaError::DecodeError(_)) => continue,
            Err(_) => break,
        };
        if decoded.frames() == 0 {
            continue;
        }
        let spec_rate = decoded.spec().rate();
        if actual_rate == 0 && spec_rate > 0 {
            actual_rate = spec_rate;
        }
        let channels = decoded.spec().channels().count().max(1);
        let total = decoded.samples_interleaved();
        scratch.resize(total, 0.0);
        decoded.copy_to_slice_interleaved(scratch.as_mut_slice());
        let frames = total / channels;
        for f in 0..frames {
            let mut sum = 0.0f32;
            for ch in 0..channels {
                sum += scratch[f * channels + ch];
            }
            let sample = sum / (channels as f32);
            if sample.abs() >= MIN_ACTIVE_FRAME_RMS {
                active_samples += 1;
            }
            mono.push(sample);
            if mono.len() >= MAX_DECODE_SAMPLES {
                break;
            }
        }
    }

    if actual_rate == 0 {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "无法确定音频采样率，跳过频谱分析",
        ));
    }
    Ok(analyze_pcm_spectrum(&mono, actual_rate))
}

/// 对单声道归一化 PCM 样本（`[-1.0, 1.0]`）运行 Welch 平均功率谱与高频砖墙截断检测。
pub fn analyze_pcm_spectrum(samples: &[f32], sample_rate: u32) -> SpectralAnalysis {
    let nyquist = sample_rate / 2;
    if sample_rate < 44_100 || samples.len() < SPECTRUM_FFT_SIZE {
        return SpectralAnalysis {
            sample_rate,
            frames_analyzed: 0,
            estimated_cutoff_hz: nyquist,
            mid_band_db: -120.0,
            upper_mid_db: -120.0,
            high_band_db: -120.0,
            shelf_drop_db: 0.0,
            likely_fake_lossless: false,
            summary: format!("采样率 {sample_rate} Hz 或有效长度不足，未触发频谱截断判定"),
        };
    }

    let mut window = vec![0.0f64; SPECTRUM_FFT_SIZE];
    let mut win_energy = 0.0f64;
    let denom = (SPECTRUM_FFT_SIZE - 1) as f64;
    for (i, w) in window.iter_mut().enumerate() {
        let val = 0.5 * (1.0 - (2.0 * std::f64::consts::PI * (i as f64) / denom).cos());
        *w = val;
        win_energy += val * val;
    }

    let half_bins = SPECTRUM_FFT_SIZE / 2 + 1;
    let mut avg_power = vec![0.0f64; half_bins];
    let mut re = vec![0.0f64; SPECTRUM_FFT_SIZE];
    let mut im = vec![0.0f64; SPECTRUM_FFT_SIZE];

    let hop = SPECTRUM_FFT_SIZE / 2;
    let mut frames_analyzed = 0usize;
    let mut pos = 0usize;
    while pos + SPECTRUM_FFT_SIZE <= samples.len() && frames_analyzed < MAX_SPECTRUM_FRAMES {
        let frame = &samples[pos..pos + SPECTRUM_FFT_SIZE];
        pos += hop;

        let mut rms_acc = 0.0f64;
        for &s in frame {
            let v = f64::from(s);
            rms_acc += v * v;
        }
        let rms = (rms_acc / (SPECTRUM_FFT_SIZE as f64)).sqrt() as f32;
        if rms < MIN_ACTIVE_FRAME_RMS {
            continue;
        }

        for i in 0..SPECTRUM_FFT_SIZE {
            re[i] = f64::from(frame[i]) * window[i];
            im[i] = 0.0;
        }
        fft_radix2_in_place(&mut re, &mut im);

        let scale = 2.0 / (win_energy * (SPECTRUM_FFT_SIZE as f64));
        for k in 0..half_bins {
            let p = (re[k] * re[k] + im[k] * im[k]) * scale;
            avg_power[k] += p;
        }
        frames_analyzed += 1;
    }

    if frames_analyzed == 0 {
        return SpectralAnalysis {
            sample_rate,
            frames_analyzed: 0,
            estimated_cutoff_hz: nyquist,
            mid_band_db: -120.0,
            upper_mid_db: -120.0,
            high_band_db: -120.0,
            shelf_drop_db: 0.0,
            likely_fake_lossless: false,
            summary: "音轨有效信号过弱，未触发频谱截断判定".to_string(),
        };
    }

    for p in &mut avg_power {
        *p /= frames_analyzed as f64;
    }

    let bin_hz = (sample_rate as f64) / (SPECTRUM_FFT_SIZE as f64);
    let band_db = |lo_hz: f64, hi_hz: f64| -> f32 {
        let lo = ((lo_hz / bin_hz).floor() as usize).clamp(1, half_bins - 1);
        let hi = ((hi_hz / bin_hz).ceil() as usize).clamp(lo + 1, half_bins);
        let sum: f64 = avg_power[lo..hi].iter().sum();
        let mean = (sum / ((hi - lo) as f64)).max(POWER_FLOOR);
        (10.0 * mean.log10()) as f32
    };

    let mid_band_db = band_db(2_000.0, 10_000.0);
    let upper_mid_db = band_db(10_000.0, 15_000.0);
    let high_hi = f64::from(nyquist.saturating_sub(500).min(20_500));
    let high_band_db = band_db(16_500.0, high_hi.max(17_000.0));
    let shelf_drop_db = upper_mid_db - high_band_db;

    let cutoff_threshold = (upper_mid_db - 26.0).max(-85.0);
    let scan_top = nyquist.saturating_sub(500).min(22_000);
    let mut estimated_cutoff_hz = 12_000u32;
    let mut f = 12_000u32;
    while f + 500 <= scan_top {
        let b_db = band_db(f64::from(f), f64::from(f + 500));
        if b_db >= cutoff_threshold {
            estimated_cutoff_hz = f + 500;
        }
        f += 500;
    }

    let has_upper_mid_content = upper_mid_db > -65.0 && upper_mid_db > mid_band_db - 28.0;
    let likely_fake_lossless = has_upper_mid_content
        && shelf_drop_db >= 24.0
        && high_band_db <= -68.0
        && estimated_cutoff_hz <= 19_500;

    let summary = if likely_fake_lossless {
        format!(
            "频谱核验：高频在约 {:.1} kHz 处存在砖墙截断（跌落 {:.1} dB），疑似有损转码假无损",
            f64::from(estimated_cutoff_hz) / 1000.0,
            shelf_drop_db
        )
    } else {
        format!(
            "频谱核验：高频延伸至约 {:.1} kHz（10-15k vs 16.5-20.5k 差值 {:.1} dB）",
            f64::from(estimated_cutoff_hz) / 1000.0,
            shelf_drop_db
        )
    };

    SpectralAnalysis {
        sample_rate,
        frames_analyzed,
        estimated_cutoff_hz,
        mid_band_db,
        upper_mid_db,
        high_band_db,
        shelf_drop_db,
        likely_fake_lossless,
        summary,
    }
}

/// 纯 Rust 原地基-2 Cooley-Tukey 迭代 FFT（要求 `re.len() == im.len()` 且为 2 的幂）。
fn fft_radix2_in_place(re: &mut [f64], im: &mut [f64]) {
    let n = re.len();
    if n <= 1 || !n.is_power_of_two() || n != im.len() {
        return;
    }
    let mut j = 0usize;
    for i in 1..n {
        let mut bit = n >> 1;
        while j & bit != 0 {
            j ^= bit;
            bit >>= 1;
        }
        j ^= bit;
        if i < j {
            re.swap(i, j);
            im.swap(i, j);
        }
    }
    let mut len = 2usize;
    while len <= n {
        let half = len >> 1;
        let angle = -2.0 * std::f64::consts::PI / (len as f64);
        let wlen_re = angle.cos();
        let wlen_im = angle.sin();
        let mut start = 0usize;
        while start < n {
            let mut w_re = 1.0f64;
            let mut w_im = 0.0f64;
            for k in 0..half {
                let u_idx = start + k;
                let v_idx = u_idx + half;
                let t_re = re[v_idx] * w_re - im[v_idx] * w_im;
                let t_im = re[v_idx] * w_im + im[v_idx] * w_re;
                re[v_idx] = re[u_idx] - t_re;
                im[v_idx] = im[u_idx] - t_im;
                re[u_idx] += t_re;
                im[u_idx] += t_im;
                let next_w_re = w_re * wlen_re - w_im * wlen_im;
                let next_w_im = w_re * wlen_im + w_im * wlen_re;
                w_re = next_w_re;
                w_im = next_w_im;
            }
            start += len;
        }
        len <<= 1;
    }
}
