import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// 随身听卡座机芯传输状态。
enum WalkmanTransport {
  stopped,
  playing,
  paused,
  rewinding,
  fastForwarding;

  bool get isMoving =>
      this == playing || this == rewinding || this == fastForwarding;
}

/// 真实卡带机芯的物理运动模型（致敬并移植自 Foldman `ReelMotion.kt`，Apache-2.0）。
///
/// 标准紧凑型磁带以恒定线速度（47.6 mm/s）走带，因此卷轴角速度满足 `ω = v / r`：
/// 空卷轴转得快、满卷轴转得慢，随曲目推进自然交换；启动和停机带有电机惯性，
/// 3 位机械计数器按收带轮齿比同步递增。
class ReelMotion extends ChangeNotifier {
  /// 标准 Compact Cassette 走带线速度（mm/s，即 4.76 cm/s）。
  static const double playSpeedMmPerSec = 47.6;

  /// 快进 / 快退视觉倍率。
  static const double windVisualMultiplier = 12.0;

  /// 卷轴轮毂半径（mm）。
  static const double hubRadiusMm = 10.6;

  /// 满带卷半径（mm）。
  static const double maxPackRadiusMm = 21.8;

  static const double _radToDeg = 180.0 / math.pi;

  /// 左右卷轴当前角度（度，顺时针为正；正常前进走带为逆时针旋转）。
  double leftAngle = 0.0;
  double rightAngle = 0.0;

  /// 上一帧两轮各自转过的角度（度），用于快进/快退时的动态模糊拖影。
  double leftDelta = 0.0;
  double rightDelta = 0.0;

  /// 磁带盘视觉进度（0..1），切歌或 seek 时平滑过渡而非突跳。
  double shownProgress = 0.0;

  /// 3 位机械里程表读数（与收带轮联动）。
  double counter = 0.0;

  /// 当前瞬时走带线速度（mm/s，正值为向右收带）。
  double tapeSpeed = 0.0;

  double get leftRadius => packRadius(1.0 - shownProgress);
  double get rightRadius => packRadius(shownProgress);

  /// 面积守恒的带卷半径公式：`r(f) = sqrt(r_hub² + (r_max² - r_hub²) * f)`。
  static double packRadius(double fraction) {
    final f = fraction.clamp(0.0, 1.0);
    const r0Sq = hubRadiusMm * hubRadiusMm;
    const r1Sq = maxPackRadiusMm * maxPackRadiusMm;
    return math.sqrt(r0Sq + (r1Sq - r0Sq) * f);
  }

  /// 复位 3 位机械计数器到 `000`。
  void resetCounter() {
    if (counter == 0.0) return;
    counter = 0.0;
    notifyListeners();
  }

  /// 推进物理状态一帧（`dt` 单位为秒，建议限制在 `<= 0.05`）。
  void step(double dt, WalkmanTransport transport, double progress) {
    if (dt <= 0) return;
    final clampedDt = dt.clamp(0.0, 0.05);
    final clampedProgress = progress.clamp(0.0, 1.0);

    final target = switch (transport) {
      WalkmanTransport.playing => playSpeedMmPerSec,
      WalkmanTransport.fastForwarding =>
        playSpeedMmPerSec * windVisualMultiplier,
      WalkmanTransport.rewinding => -playSpeedMmPerSec * windVisualMultiplier,
      WalkmanTransport.paused || WalkmanTransport.stopped => 0.0,
    };

    // 电机起振快，快进/快退惯性更大；停带时干脆刹住。
    final double tau;
    if (target.abs() > tapeSpeed.abs()) {
      tau = target.abs() > playSpeedMmPerSec ? 0.45 : 0.09;
    } else if (tapeSpeed.abs() > playSpeedMmPerSec * 1.5) {
      tau = 0.28;
    } else {
      tau = 0.05;
    }

    tapeSpeed += (target - tapeSpeed) * (1.0 - math.exp(-clampedDt / tau));
    if (target == 0.0 && tapeSpeed.abs() < 0.4) {
      tapeSpeed = 0.0;
    }

    final gap = clampedProgress - shownProgress;
    if (gap.abs() < 0.004) {
      shownProgress = clampedProgress;
    } else {
      shownProgress += gap * (1.0 - math.exp(-clampedDt / 0.35));
    }

    // ω = v / r（度/秒）；向前走带时两轮逆时针旋转。
    final dl = -tapeSpeed / leftRadius * _radToDeg * clampedDt;
    final dr = -tapeSpeed / rightRadius * _radToDeg * clampedDt;
    leftDelta = dl;
    rightDelta = dr;
    leftAngle = (leftAngle + dl) % 360.0;
    rightAngle = (rightAngle + dr) % 360.0;

    // 机械计数器按收带轮齿比驱动（约每转 1/4 圈走 1 格）。
    counter = (counter - dr / 180.0) % 1000.0;
    if (counter < 0) counter += 1000.0;

    notifyListeners();
  }
}

/// 模拟双指针 VU 表欠阻尼弹簧物理模型（ω ≈ 12 rad/s，ζ ≈ 0.6）。
class VuNeedlePhysics {
  double left = 0.0;
  double right = 0.0;
  double _vl = 0.0;
  double _vr = 0.0;

  static const double _stiffness = 140.0;
  static const double _damping = 14.0;

  /// 将归一化 RMS 电平（0..1）映射到指针偏转（0 = -20 VU，~0.87 = 0 VU，1.0 = +3 VU）。
  static double deflection(double rms) {
    if (rms <= 0.0005 || !rms.isFinite) return 0.0;
    final vu = 20.0 * (math.log(rms * 3.2) / math.ln10);
    return ((vu + 20.0) / 23.0).clamp(0.0, 1.08);
  }

  /// dB 刻度反算对应的归一化 RMS，用于绘制刻度线位置。
  static double dbToRms(double db) => math.pow(10.0, db / 20.0) / 3.2;

  /// 是否已完全回落到静止位置。
  bool get isAtRest =>
      left < 0.002 &&
      right < 0.002 &&
      _vl.abs() < 0.01 &&
      _vr.abs() < 0.01;

  /// 按当前左右声道目标偏转（0..1.08）步进弹簧状态。
  void step(double dt, double targetLeft, double targetRight) {
    final clampedDt = dt.clamp(0.0, 0.05);
    _vl += (_stiffness * (targetLeft - left) - _damping * _vl) * clampedDt;
    _vr += (_stiffness * (targetRight - right) - _damping * _vr) * clampedDt;
    left = (left + _vl * clampedDt).clamp(0.0, 1.08);
    right = (right + _vr * clampedDt).clamp(0.0, 1.08);
  }

  void snapToZero() {
    left = 0.0;
    right = 0.0;
    _vl = 0.0;
    _vr = 0.0;
  }
}
