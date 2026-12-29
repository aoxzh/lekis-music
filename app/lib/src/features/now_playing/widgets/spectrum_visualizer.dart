// 实时 32 频段对数音频频谱可视化组件（柱状 / 波形双模式）。
//
// Wave 2 接入 Rust FFT 频谱 FFI 后只需通过 [spectrumFftReaderProvider] 覆盖
// 读取函数即可实时驱动真实 32 段对数 FFT 能量；当前版本在播放时自动以单
// Ticker 轮询 `core.audioLevels()` 立体声 RMS 电平，合成平滑自然、带重力峰
// 值保持帽（peak-hold）的 32 段谐波响应，并在减少动效 / 暂停时自动停表节能。

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bridge/core_api.dart' as core;
import '../../../l10n/app_l10n.dart';
import '../../player/player_providers.dart';
import '../../settings/settings_providers.dart';

/// 频谱显示风格。
enum SpectrumVisualizerMode { bars, wave }

/// 实时 FFT 频谱读取钩子：返回 `[0.0, 1.0]` 归一化对数频段能量（默认 64 段）。
/// 返回 `null` 时自动退回到实时 RMS 电平驱动的平滑频谱合成。
typedef SpectrumFftReader = List<double>? Function();

/// 默认从 Rust 无锁 64 段对数 FFT 频谱 FFI (`core.getAudioSpectrum`) 读取；
/// 复用固定浮点缓冲避免每帧分配新列表，测试环境或未初始化 FFI 时自动退回 `null`。
final spectrumFftReaderProvider = Provider<SpectrumFftReader>((ref) {
  Float64List? scratch;
  return () {
    try {
      final snapshot = core.getAudioSpectrum();
      final bands = snapshot.bands;
      if (bands.isEmpty) return null;
      var buf = scratch;
      if (buf == null || buf.length != bands.length) {
        buf = Float64List(bands.length);
        scratch = buf;
      }
      for (var i = 0; i < bands.length; i++) {
        final v = bands[i];
        buf[i] = v.isFinite ? v.clamp(0.0, 1.0) : 0.0;
      }
      return buf;
    } catch (_) {
      return null;
    }
  };
});

/// 播放页 / 全屏舞台频谱可视化显示开关（持久化至核心设置，默认关闭）。
final spectrumVisualizerEnabledProvider =
    NotifierProvider<SpectrumVisualizerEnabledNotifier, bool>(
      SpectrumVisualizerEnabledNotifier.new,
    );

class SpectrumVisualizerEnabledNotifier extends Notifier<bool> {
  bool _loaded = false;

  @override
  bool build() {
    if (!_loaded) {
      _loaded = true;
      unawaited(_restore());
    }
    return false;
  }

  Future<void> _restore() async {
    try {
      final raw = await core.getSetting(key: SettingKeys.spectrumVisualizer);
      if (ref.mounted && raw == 'true') state = true;
    } catch (_) {
      // 测试环境未初始化核心时保持默认关闭。
    }
  }

  Future<void> toggle() => setEnabled(!state);

  Future<void> setEnabled(bool value) async {
    if (state == value) return;
    state = value;
    try {
      await core.setSetting(
        key: SettingKeys.spectrumVisualizer,
        value: value ? 'true' : 'false',
      );
    } catch (_) {}
  }
}

/// 频谱显示风格状态（柱状 / 波形）。
final spectrumVisualizerModeProvider =
    NotifierProvider<SpectrumVisualizerModeNotifier, SpectrumVisualizerMode>(
      SpectrumVisualizerModeNotifier.new,
    );

class SpectrumVisualizerModeNotifier extends Notifier<SpectrumVisualizerMode> {
  @override
  SpectrumVisualizerMode build() => SpectrumVisualizerMode.bars;

  void toggle() {
    state = state == SpectrumVisualizerMode.bars
        ? SpectrumVisualizerMode.wave
        : SpectrumVisualizerMode.bars;
  }
}

/// 32 频段对数音频频谱可视化组件。
class SpectrumVisualizer extends ConsumerStatefulWidget {
  const SpectrumVisualizer({
    super.key,
    this.height = 56,
    this.lowPower = false,
    this.accentColor,
    this.interactive = true,
  });

  final double height;
  final bool lowPower;
  final Color? accentColor;
  final bool interactive;

  static const int bandCount = 32;

  @override
  ConsumerState<SpectrumVisualizer> createState() => _SpectrumVisualizerState();
}

class _SpectrumVisualizerState extends ConsumerState<SpectrumVisualizer>
    with SingleTickerProviderStateMixin {
  static const double _ffiPollIntervalSec = 1.0 / 60.0;

  final Float32List _bands = Float32List(SpectrumVisualizer.bandCount);
  final Float32List _peaks = Float32List(SpectrumVisualizer.bandCount);
  final Float32List _targets = Float32List(SpectrumVisualizer.bandCount);
  final _SpectrumShaderCache _shaderCache = _SpectrumShaderCache();
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;
  double _ffiPollAccum = _ffiPollIntervalSec;
  double _phase = 0;

  bool get _reducedMotion =>
      widget.lowPower || MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    ref.listenManual<bool>(
      playbackProvider.select((s) => s.isPlaying),
      (_, _) => _syncTicker(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant SpectrumVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lowPower != widget.lowPower) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    if (!mounted) return;
    final playing = ref.read(playbackProvider.select((s) => s.isPlaying));
    if (_reducedMotion) {
      _ticker.stop();
      _lastElapsed = Duration.zero;
      _setStaticRestingLevels(playing);
      return;
    }
    if (playing) {
      if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _ticker.start();
      }
    } else if (!_ticker.isActive && _hasResidualEnergy()) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  bool _hasResidualEnergy() {
    for (var i = 0; i < _bands.length; i++) {
      if (_bands[i] > 0.004 || _peaks[i] > 0.004) return true;
    }
    return false;
  }

  void _setStaticRestingLevels(bool playing) {
    for (var i = 0; i < _bands.length; i++) {
      final norm = i / (_bands.length - 1);
      final v = playing ? (0.14 + 0.16 * math.sin(norm * math.pi)) : 0.04;
      _bands[i] = v;
      _peaks[i] = v;
    }
    _paintTick.value++;
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastElapsed = elapsed;

    final playing = ref.read(playbackProvider.select((s) => s.isPlaying));
    _phase += dt * (playing ? 5.2 : 1.0);
    _ffiPollAccum += dt;

    // 限制 FFI 频谱 / 电平轮询至 ~60Hz，120/144Hz 高刷屏仍保持逐帧平滑插值而不增加桥接开销。
    if (!playing) {
      for (var i = 0; i < SpectrumVisualizer.bandCount; i++) {
        _targets[i] = 0.0;
      }
      _ffiPollAccum = _ffiPollIntervalSec;
    } else if (_ffiPollAccum >= _ffiPollIntervalSec) {
      _ffiPollAccum %= _ffiPollIntervalSec;
      final fft = ref.read(spectrumFftReaderProvider)();
      if (fft != null && fft.isNotEmpty) {
        for (var i = 0; i < SpectrumVisualizer.bandCount; i++) {
          final start = (i * fft.length ~/ SpectrumVisualizer.bandCount).clamp(
            0,
            fft.length - 1,
          );
          final end = math
              .max(
                start + 1,
                ((i + 1) * fft.length) ~/ SpectrumVisualizer.bandCount,
              )
              .clamp(start + 1, fft.length);
          var acc = 0.0;
          for (var j = start; j < end; j++) {
            acc += fft[j].clamp(0.0, 1.0);
          }
          _targets[i] = (acc / (end - start)).clamp(0.0, 1.0);
        }
      } else {
        var rmsLeft = 0.0;
        var rmsRight = 0.0;
        try {
          final levels = core.audioLevels();
          rmsLeft = levels.left.clamp(0.0, 1.0);
          rmsRight = levels.right.clamp(0.0, 1.0);
        } catch (_) {}
        for (var i = 0; i < SpectrumVisualizer.bandCount; i++) {
          _targets[i] = _synthesizeBand(i, rmsLeft, rmsRight);
        }
      }
    }

    final attack = 1.0 - math.exp(-dt * 24.0);
    final release = 1.0 - math.exp(-dt * 7.5);
    final peakFall = dt * 0.52;

    var anyActive = false;
    for (var i = 0; i < SpectrumVisualizer.bandCount; i++) {
      final target = _targets[i];
      final prev = _bands[i];
      final alpha = target > prev ? attack : release;
      final next = (prev + (target - prev) * alpha).clamp(0.0, 1.0);
      _bands[i] = next;

      final nextPeak = next >= _peaks[i]
          ? next
          : math.max(next, _peaks[i] - peakFall);
      _peaks[i] = nextPeak;

      if (next > 0.004 || nextPeak > 0.004) anyActive = true;
    }

    _paintTick.value++;
    if (!playing && !anyActive) {
      _ticker.stop();
      _lastElapsed = Duration.zero;
    }
  }

  /// 对数频率映射下的平滑 RMS 谐波包络（供 Wave 2 FFT 接入前提供细腻视觉反馈）。
  double _synthesizeBand(int index, double left, double right) {
    final norm = index / (SpectrumVisualizer.bandCount - 1);
    // 左声道偏重低中频，右声道偏重中高频，能量随声道变化自然呼吸。
    final stereoMix = left * (1.0 - norm * 0.65) + right * (0.35 + norm * 0.65);
    final baseEnergy = math.pow(stereoMix.clamp(0.0, 1.0), 0.72).toDouble();
    if (baseEnergy < 0.01) {
      // 播放中极轻电平（例如弱音段或无 FFI 模拟测试）保持柔和微动
      return 0.04 + 0.03 * (0.5 + 0.5 * math.sin(_phase + index * 0.45));
    }
    // 典型音乐频谱对数滚降：低中频较饱满、极高频略收敛。
    final logShape = 1.05 - 0.52 * norm + 0.18 * math.sin(norm * math.pi * 2.1);
    final mod1 = 0.72 + 0.28 * math.sin(_phase * 1.15 + index * 0.58);
    final mod2 = 0.82 + 0.18 * math.cos(_phase * 1.9 - index * 0.91);
    return (baseEnergy * logShape * mod1 * mod2).clamp(0.03, 1.0);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mode = ref.watch(spectrumVisualizerModeProvider);
    final scheme = Theme.of(context).colorScheme;
    final primary = widget.accentColor ?? scheme.primary;
    final secondary = Color.lerp(primary, scheme.onSurface, 0.35) ?? primary;

    final canvas = RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _SpectrumPainter(
            bands: _bands,
            peaks: _peaks,
            mode: mode,
            primary: primary,
            secondary: secondary,
            shaderCache: _shaderCache,
            repaint: _paintTick,
          ),
        ),
      ),
    );

    final modeText = mode == SpectrumVisualizerMode.bars
        ? l10n.pick('柱状频谱', 'Bars spectrum', zhTw: '柱狀頻譜', ja: 'バースペクトラム')
        : l10n.pick('波形频谱', 'Wave spectrum', zhTw: '波形頻譜', ja: 'ウェーブスペクトラム');

    if (!widget.interactive) {
      return Semantics(label: modeText, excludeSemantics: true, child: canvas);
    }

    return Semantics(
      button: true,
      label: modeText,
      hint: l10n.pick(
        '点击在柱状与波形频谱间切换',
        'Tap to switch between bar and wave visualizer',
        zhTw: '點擊在柱狀與波形頻譜間切換',
        ja: 'タップしてバー表示とウェーブ表示を切り替え',
      ),
      onTap: () => ref.read(spectrumVisualizerModeProvider.notifier).toggle(),
      excludeSemantics: true,
      child: Tooltip(
        message: l10n.pick(
          '点击切换频谱样式（柱状 / 波形）',
          'Tap to switch visualizer mode (Bars / Wave)',
          zhTw: '點擊切換頻譜樣式（柱狀 / 波形）',
          ja: 'タップして表示モード切替（バー / ウェーブ）',
        ),
        child: GestureDetector(
          key: const ValueKey('now-playing.spectrum-visualizer'),
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              ref.read(spectrumVisualizerModeProvider.notifier).toggle(),
          child: canvas,
        ),
      ),
    );
  }
}

class _SpectrumShaderCache {
  Size? _size;
  Color? _primary;
  Color? _secondary;
  SpectrumVisualizerMode? _mode;
  Shader? _shader;

  Shader resolve({
    required Size size,
    required Color primary,
    required Color secondary,
    required SpectrumVisualizerMode mode,
  }) {
    if (_shader != null &&
        _size == size &&
        _primary == primary &&
        _secondary == secondary &&
        _mode == mode) {
      return _shader!;
    }
    _size = size;
    _primary = primary;
    _secondary = secondary;
    _mode = mode;
    final gradient = mode == SpectrumVisualizerMode.bars
        ? LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [primary.withValues(alpha: 0.42), primary, secondary],
            stops: const [0.0, 0.72, 1.0],
          )
        : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              primary.withValues(alpha: 0.45),
              primary.withValues(alpha: 0.04),
            ],
          );
    return _shader = gradient.createShader(Offset.zero & size);
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.bands,
    required this.peaks,
    required this.mode,
    required this.primary,
    required this.secondary,
    required this.shaderCache,
    required super.repaint,
  });

  final Float32List bands;
  final Float32List peaks;
  final SpectrumVisualizerMode mode;
  final Color primary;
  final Color secondary;
  final _SpectrumShaderCache shaderCache;
  final Paint _barPaint = Paint();
  final Paint _peakPaint = Paint();
  final Paint _waveFillPaint = Paint();
  final Paint _waveStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    if (mode == SpectrumVisualizerMode.bars) {
      _paintBars(canvas, size);
    } else {
      _paintWave(canvas, size);
    }
  }

  void _paintBars(Canvas canvas, Size size) {
    final n = bands.length;
    final slotW = size.width / n;
    final barW = math.max(2.0, slotW * 0.62);
    final gap = (slotW - barW) * 0.5;
    final maxH = size.height - 4.0;
    final radius = Radius.circular(math.min(barW * 0.45, 3.0));

    _barPaint.shader = shaderCache.resolve(
      size: size,
      primary: primary,
      secondary: secondary,
      mode: mode,
    );
    _peakPaint.color = secondary.withValues(alpha: 0.9);

    for (var i = 0; i < n; i++) {
      final level = bands[i].clamp(0.0, 1.0);
      final h = math.max(2.5, level * maxH);
      final left = i * slotW + gap;
      final top = size.height - h;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(left, top, barW, h),
          topLeft: radius,
          topRight: radius,
        ),
        _barPaint,
      );

      final peak = peaks[i].clamp(0.0, 1.0);
      if (peak > 0.06) {
        final peakY = (size.height - peak * maxH - 2.5).clamp(
          0.0,
          size.height - 2.0,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, peakY, barW, 2.0),
            const Radius.circular(1.0),
          ),
          _peakPaint,
        );
      }
    }
  }

  void _paintWave(Canvas canvas, Size size) {
    final n = bands.length;
    final midY = size.height * 0.55;
    final maxAmp = size.height * 0.44;
    final stepX = size.width / (n - 1);

    final fillPath = Path()..moveTo(0, size.height);
    final strokePath = Path();

    for (var i = 0; i < n; i++) {
      final x = i * stepX;
      final y = midY - bands[i].clamp(0.0, 1.0) * maxAmp;
      if (i == 0) {
        fillPath.lineTo(x, y);
        strokePath.moveTo(x, y);
      } else {
        final prevX = (i - 1) * stepX;
        final prevY = midY - bands[i - 1].clamp(0.0, 1.0) * maxAmp;
        final ctrlX = (prevX + x) * 0.5;
        fillPath.quadraticBezierTo(prevX, prevY, ctrlX, (prevY + y) * 0.5);
        strokePath.quadraticBezierTo(prevX, prevY, ctrlX, (prevY + y) * 0.5);
      }
    }
    final lastY = midY - bands[n - 1].clamp(0.0, 1.0) * maxAmp;
    fillPath
      ..lineTo(size.width, lastY)
      ..lineTo(size.width, size.height)
      ..close();
    strokePath.lineTo(size.width, lastY);

    _waveFillPaint.shader = shaderCache.resolve(
      size: size,
      primary: primary,
      secondary: secondary,
      mode: mode,
    );
    _waveStrokePaint.color = secondary;

    canvas.drawPath(fillPath, _waveFillPaint);
    canvas.drawPath(strokePath, _waveStrokePaint);
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.mode != mode || old.primary != primary || old.secondary != secondary;
}
