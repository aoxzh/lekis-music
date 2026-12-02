//! 实时立体声电平表（VU 表驱动用）。
//!
//! 在输出回调线程里以只读方式计算左右声道 RMS 电平，并通过原子量发布给 UI：
//! - 零分配、零锁、零 IO，满足实时音频线程约束；
//! - 比特完美 `i32` 链路只做只读观测，不改写任何一个样本位。

use std::sync::atomic::{AtomicU32, Ordering};

/// 左右声道归一化 RMS 电平（范围 `0.0..=1.0`）。
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct AudioLevels {
    /// 左声道 RMS 电平（`0.0..=1.0`）。
    pub left: f32,
    /// 右声道 RMS 电平（`0.0..=1.0`）。
    pub right: f32,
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

    #[inline]
    fn store(&self, left: f32, right: f32) {
        let l = if left.is_finite() { left } else { 0.0 };
        let r = if right.is_finite() { right } else { 0.0 };
        self.left.store(l.to_bits(), Ordering::Relaxed);
        self.right.store(r.to_bits(), Ordering::Relaxed);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stereo_f32_separates_left_and_right() {
        let meter = AudioLevelMeter::new();
        // Left = 0.5 constant, Right = 0.25 constant.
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
}
