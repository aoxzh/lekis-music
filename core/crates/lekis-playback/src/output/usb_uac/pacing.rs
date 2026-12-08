//! USB 等时发包节拍器、异步显式反馈解析与无损线缆打包（零 `unsafe`）。
//!
//! 关键约束：
//! - 44.1 / 88.2 / 176.4 / 352.8 kHz 在 125 µs 微帧或 1 ms 帧下不是整数帧/包；
//!   用分数累加器逐包规划帧数，长期平均精确无漂移，且绝不在流中途发截短包（避免 `decent-player`
//!   xHCI 抓包定位到的周期性爆音）。
//! - 异步 DAC（绝大多数 UAC2 便携解码器）通过 IN 反馈端点上报真实时钟：
//!   High/SuperSpeed 为 4 字节 Q16.16（每 125 µs 微帧帧数），Full-Speed 为 3 字节 Q10.14
//!   （每 1 ms 帧帧数）。内置 ±2% 合理性护栏与 2 的幂次移位自校准（兼容非标准固件格式）。

use super::descriptor::{BusSpeed, UacFormat};

/// 反馈值相对标称采样率允许的最大偏差（±2%）。超出则视为异常包直接忽略。
const FEEDBACK_TOLERANCE: f64 = 0.02;
/// 反馈平滑系数（指数滑动平均）：既能迅速跟踪晶振温漂，又不会被单包抖动带偏。
const FEEDBACK_EMA_ALPHA: f64 = 0.25;

/// 解析来自显式异步反馈端点的 3 或 4 字节定点速率报告，返回「每个数据端点服务间隔的帧数」。
///
/// 返回 `None` 表示包太短、值为 0 或在合理移位后仍超出标称值 ±2%。
pub fn parse_feedback_packet(
    bytes: &[u8],
    speed: BusSpeed,
    data_interval_us: u32,
    sample_rate: u32,
) -> Option<f64> {
    if sample_rate == 0 || data_interval_us == 0 {
        return None;
    }
    let nominal_per_interval = f64::from(sample_rate) * f64::from(data_interval_us) / 1_000_000.0;
    let base = if speed.is_high_speed_or_faster() && bytes.len() >= 4 {
        // UAC2 High-Speed 规范 §5.12.4.2：32-bit LE Q16.16，单位为 frames / 125 µs 微帧。
        let raw = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
        if raw == 0 {
            return None;
        }
        let per_uframe = f64::from(raw) / 65_536.0;
        per_uframe * (f64::from(data_interval_us) / 125.0)
    } else if bytes.len() >= 3 {
        // UAC1/UAC2 Full-Speed：24-bit LE Q10.14，单位为 frames / 1 ms 帧。
        let raw = u32::from(bytes[0]) | (u32::from(bytes[1]) << 8) | (u32::from(bytes[2]) << 16);
        if raw == 0 {
            return None;
        }
        let per_frame = f64::from(raw) / 16_384.0;
        per_frame * (f64::from(data_interval_us) / 1_000.0)
    } else {
        return None;
    };

    let lo = nominal_per_interval * (1.0 - FEEDBACK_TOLERANCE);
    let hi = nominal_per_interval * (1.0 + FEEDBACK_TOLERANCE);
    if base >= lo && base <= hi {
        return Some(base);
    }
    // 兼容部分将 High-Speed 报成 Q10.14 / Q12.13 或 per-ms 的 USB 桥片固件（±4 档 2 的幂次）。
    for shift in [-3i32, -2, -1, 1, 2, 3] {
        let scaled = base * 2.0f64.powi(shift);
        if scaled >= lo && scaled <= hi {
            return Some(scaled);
        }
    }
    None
}

/// 等时 OUT 逐包帧数节拍器（实时线程零分配）。
#[derive(Debug, Clone)]
pub struct RatePacer {
    sample_rate: u32,
    interval_us: u32,
    speed: BusSpeed,
    max_frames_per_packet: usize,
    /// 无反馈时使用精确有理数累加器（分子/分母），避免任何浮点舍入漂移。
    rational_rem: u64,
    /// 收到有效显式反馈后切换为定点平滑速率（frames / data_interval）。
    feedback_fpi: Option<f64>,
    feedback_acc: f64,
    feedback_updates: u64,
}

impl RatePacer {
    /// 创建节拍器。`max_frames_per_packet` 是端点单间隔最大负载除以帧字节数。
    pub fn new(
        sample_rate: u32,
        interval_us: u32,
        speed: BusSpeed,
        max_frames_per_packet: usize,
    ) -> Self {
        Self {
            sample_rate,
            interval_us,
            speed,
            max_frames_per_packet: max_frames_per_packet.max(1),
            rational_rem: 0,
            feedback_fpi: None,
            feedback_acc: 0.0,
            feedback_updates: 0,
        }
    }

    /// 喂入一条显式反馈包；有效时更新平滑速率并返回 `Some(estimated_hz)`。
    pub fn on_feedback(&mut self, bytes: &[u8]) -> Option<f64> {
        let measured =
            parse_feedback_packet(bytes, self.speed, self.interval_us, self.sample_rate)?;
        let next = match self.feedback_fpi {
            Some(prev) => prev * (1.0 - FEEDBACK_EMA_ALPHA) + measured * FEEDBACK_EMA_ALPHA,
            None => {
                // 把有理数余数平滑衔接到浮点累加器，避免切入反馈瞬间跳一帧。
                self.feedback_acc = self.rational_rem as f64 / 1_000_000.0;
                measured
            }
        };
        self.feedback_fpi = Some(next);
        self.feedback_updates = self.feedback_updates.saturating_add(1);
        Some(next * 1_000_000.0 / f64::from(self.interval_us))
    }

    /// 已接受的有效反馈包总数。
    pub fn feedback_updates(&self) -> u64 {
        self.feedback_updates
    }

    /// 规划下一个等时包应承载的音频帧数（保证不超过端点最大包长）。
    #[inline]
    pub fn next_packet_frames(&mut self) -> usize {
        let raw = if let Some(fpi) = self.feedback_fpi {
            self.feedback_acc += fpi;
            let n = self.feedback_acc.floor() as usize;
            self.feedback_acc -= n as f64;
            n
        } else {
            let num = u64::from(self.sample_rate) * u64::from(self.interval_us) + self.rational_rem;
            let n = (num / 1_000_000) as usize;
            self.rational_rem = num % 1_000_000;
            n
        };
        raw.min(self.max_frames_per_packet)
    }

    /// 填充一个 URB 内所有包的帧数计划，返回该 URB 的总帧数。
    pub fn fill_urb_plan(&mut self, packet_frames: &mut [usize]) -> usize {
        let mut total = 0usize;
        for slot in packet_frames.iter_mut() {
            let n = self.next_packet_frames();
            *slot = n;
            total += n;
        }
        total
    }
}

/// 把左对齐 `i32` 原生样本无损打包到 USB 线缆字节缓冲（零浮点、零算术）。
///
/// `S24Le4` 显式清零最低 8 位，符合 USB-IF Audio Data Formats 2.0 §2.2。
pub fn pack_native_uac(samples: &[i32], format: UacFormat, out: &mut [u8]) -> usize {
    let width = format.bytes_per_sample();
    let Some(total) = samples.len().checked_mul(width) else {
        return 0;
    };
    if out.len() < total {
        return 0;
    }
    for (&sample, chunk) in samples.iter().zip(out[..total].chunks_exact_mut(width)) {
        match format {
            UacFormat::S16Le => {
                let v = (sample >> 16) as i16;
                chunk.copy_from_slice(&v.to_le_bytes());
            }
            UacFormat::S24Le3 => {
                let v = sample >> 8;
                chunk.copy_from_slice(&v.to_le_bytes()[..3]);
            }
            UacFormat::S24Le4 => {
                let v = sample & !0xFF;
                chunk.copy_from_slice(&v.to_le_bytes());
            }
            UacFormat::S32Le => {
                chunk.copy_from_slice(&sample.to_le_bytes());
            }
        }
    }
    total
}

/// 把共享模式 `f32`（`[-1.0, 1.0]`）样本转成左对齐 `i32` 再打包为 USB 线缆格式。
pub fn pack_f32_uac(
    samples: &[f32],
    format: UacFormat,
    scratch: &mut [i32],
    out: &mut [u8],
) -> usize {
    let n = samples.len().min(scratch.len());
    for (dst, &s) in scratch[..n].iter_mut().zip(&samples[..n]) {
        *dst = if !s.is_finite() {
            0
        } else {
            let x = s.clamp(-1.0, 1.0);
            if x >= 1.0 {
                i32::MAX
            } else {
                (x * 2_147_483_648.0) as i32
            }
        };
    }
    pack_native_uac(&scratch[..n], format, out)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    #[test]
    fn rational_pacing_is_exact_for_44100_on_high_and_full_speed() {
        // High-Speed 125 us: 8000 packets = 1 second = exactly 44100 frames
        let mut hs = RatePacer::new(44_100, 125, BusSpeed::High, 8);
        let sum_hs: usize = (0..8_000).map(|_| hs.next_packet_frames()).sum();
        assert_eq!(sum_hs, 44_100);

        // Full-Speed 1000 us: 1000 packets = 1 second = exactly 44100 frames
        let mut fs = RatePacer::new(44_100, 1_000, BusSpeed::Full, 48);
        let sum_fs: usize = (0..1_000).map(|_| fs.next_packet_frames()).sum();
        assert_eq!(sum_fs, 44_100);
    }

    #[test]
    fn high_speed_q16_16_feedback_tracks_clock_and_rejects_garbage() {
        // 44100 * 1.0005 Hz / 8000 uframes = 5.51525625 -> Q16.16 = 361448
        let q16 = (44_122.05_f64 / 8_000.0 * 65_536.0).round() as u32;
        let bytes = q16.to_le_bytes();
        let mut pacer = RatePacer::new(44_100, 125, BusSpeed::High, 8);
        let hz = pacer.on_feedback(&bytes).unwrap();
        assert!((hz - 44_122.05).abs() < 1.0, "got {hz}");
        assert_eq!(pacer.feedback_updates(), 1);

        // Zero and wild out-of-range feedback must be rejected
        assert!(pacer.on_feedback(&[0, 0, 0, 0]).is_none());
        let bogus = (50_000.0 / 8_000.0 * 65_536.0) as u32;
        assert!(pacer.on_feedback(&bogus.to_le_bytes()).is_none());
        assert_eq!(pacer.feedback_updates(), 1);
    }

    #[test]
    fn full_speed_q10_14_feedback_works() {
        let q14 = (48_012.0_f64 / 1_000.0 * 16_384.0).round() as u32;
        let bytes = [
            (q14 & 0xFF) as u8,
            ((q14 >> 8) & 0xFF) as u8,
            ((q14 >> 16) & 0xFF) as u8,
        ];
        let fpi = parse_feedback_packet(&bytes, BusSpeed::Full, 1_000, 48_000).unwrap();
        assert!((fpi * 1_000.0 - 48_012.0).abs() < 1.0);
    }

    #[test]
    fn feedback_shift_handles_per_ms_quirk_on_high_speed() {
        // Some HS dongles report frames/ms (8x larger than frames/125us) in Q16.16
        let q16_per_ms = (96_000.0 / 1_000.0 * 65_536.0) as u32;
        let fpi =
            parse_feedback_packet(&q16_per_ms.to_le_bytes(), BusSpeed::High, 125, 96_000).unwrap();
        assert!((fpi * 8_000.0 - 96_000.0).abs() < 1.0);
    }

    #[test]
    fn packs_s24le3_and_s24le4_losslessly_with_zero_lsb() {
        let sample: i32 = 0x1234_5678;
        let mut out3 = [0u8; 3];
        assert_eq!(pack_native_uac(&[sample], UacFormat::S24Le3, &mut out3), 3);
        assert_eq!(out3, [0x56, 0x34, 0x12]);

        let mut out4 = [0u8; 4];
        assert_eq!(pack_native_uac(&[sample], UacFormat::S24Le4, &mut out4), 4);
        assert_eq!(out4, [0x00, 0x56, 0x34, 0x12]);

        let mut out32 = [0u8; 4];
        assert_eq!(pack_native_uac(&[sample], UacFormat::S32Le, &mut out32), 4);
        assert_eq!(out32, [0x78, 0x56, 0x34, 0x12]);
    }
}
