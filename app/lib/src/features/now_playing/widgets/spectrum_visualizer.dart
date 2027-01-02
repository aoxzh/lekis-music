// 实时音频可视化组件：支持 32 频段对数 FFT 频谱（柱状 / 波形）与上沿实时音量信号包络。
//
// - `VisualizerMode.fft`：优先读取 Rust 无锁 64 段对数 FFT 频谱 (`core.getAudioSpectrum`)，
//   聚合为 32 段平滑能量与重力峰值帽；FFI 未初始化时自动退回到 RMS 电平合成。
// - `VisualizerMode.volume`：以固定长度环形缓冲轮询 Rust 无锁立体声 RMS 电平
//   (`core.audioLevels`)，绘制底部基线起算的上沿平滑信号包络与峰值轮廓线（每帧零堆分配）。
// - 暂停 / 空闲时平滑衰减至零并停表，减少动效 / 低功耗模式下零帧调度。

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bridge/core_api.dart' as core;
import '../../../l10n/app_l10n.dart';
import '../../player/player_providers.dart';
import '../visualizer_mode.dart';

export '../visualizer_mode.dart'
    show
        VisualizerMode,
        VisualizerModeNotifier,
        VisualizerSettingReader,
        VisualizerSettingWriter,
        SpectrumVisualizerEnabledNotifier,
        spectrumVisualizerEnabledProvider,
        visualizerModeProvider,
        visualizerSettingReaderProvider,
        visualizerSettingWriterProvider;

/// FFT 频谱显示子风格。
enum SpectrumVisualizerMode { bars, wave }

/// 实时立体声归一化 RMS 电平样本（`0.0..=1.0`）。
typedef AudioLevelSample = ({double left, double right});

/// 实时立体声 RMS 电平读取钩子（返回 `null` 表示桥接不可用）。
typedef AudioLevelsReader = AudioLevelSample? Function();

/// 默认从 Rust 无锁电平表 FFI (`core.audioLevels`) 读取实时立体声 RMS 电平。
final audioLevelsReaderProvider = Provider<AudioLevelsReader>((ref) {
  return () {
    try {
      final levels = core.audioLevels();
      final left = levels.left.isFinite ? levels.left.clamp(0.0, 1.0) : 0.0;
      final right = levels.right.isFinite ? levels.right.clamp(0.0, 1.0) : 0.0;
      return (left: left, right: right);
    } catch (_) {
      return null;
    }
  };
});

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

/// FFT 频谱显示风格状态（柱状 / 波形）。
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

/// 固定长度零分配滚动音量包络环形缓冲。
class _EnvelopeRing {
  _EnvelopeRing(int length)
    : samples = Float32List(length),
      peaks = Float32List(length);

  final Float32List samples;
  final Float32List peaks;
  int head = 0;

  int get length => samples.length;

  void push(double value, double peak) {
    samples[head] = value;
    peaks[head] = peak;
    head = (head + 1) % samples.length;
  }

  bool decay(double factor) {
    var anyActive = false;
    for (var i = 0; i < samples.length; i++) {
      final s = samples[i] * factor;
      final p = peaks[i] * factor;
      samples[i] = s < 0.002 ? 0.0 : s;
      peaks[i] = p < 0.002 ? 0.0 : p;
      if (samples[i] > 0.004 || peaks[i] > 0.004) {
        anyActive = true;
      }
    }
    return anyActive;
  }

  bool get hasResidualEnergy {
    for (var i = 0; i < samples.length; i++) {
      if (samples[i] > 0.004 || peaks[i] > 0.004) return true;
    }
    return false;
  }

  void fillStatic(bool playing) {
    head = 0;
    final n = samples.length;
    for (var i = 0; i < n; i++) {
      final norm = i / (n - 1);
      final v = playing
          ? (0.14 +
                0.18 * math.sin(norm * math.pi) +
                0.08 * math.sin(norm * math.pi * 3.0).abs())
          : 0.0;
      samples[i] = v.clamp(0.0, 1.0);
      peaks[i] = (playing ? (v + 0.04) : 0.0).clamp(0.0, 1.0);
    }
  }
}

/// 将立体声归一化 RMS 电平映射为视觉响应更自然的包络高度（`0.0..=1.0`）。
double shapeVolumeEnvelopeLevel(double left, double right) {
  final l = left.isFinite ? left.clamp(0.0, 1.0) : 0.0;
  final r = right.isFinite ? right.clamp(0.0, 1.0) : 0.0;
  final combined = math.max(l, r) * 0.65 + (l + r) * 0.5 * 0.35;
  if (combined <= 1e-4) return 0.0;
  return math.pow(combined, 0.58).toDouble().clamp(0.0, 1.0);
}

/// 实时音频可视化组件：支持 FFT 频谱与上沿音量包络双模式。
class SpectrumVisualizer extends ConsumerStatefulWidget {
  const SpectrumVisualizer({
    super.key,
    this.height = 56,
    this.lowPower = false,
    this.accentColor,
    this.interactive = true,
    this.mode,
  });

  final double height;
  final bool lowPower;
  final Color? accentColor;
  final bool interactive;

  /// 可选显式模式覆盖；为 `null` 时自动监听 [visualizerModeProvider]。
  final VisualizerMode? mode;

  static const int bandCount = 32;
  static const int envelopeSampleCount = 72;

  @override
  ConsumerState<SpectrumVisualizer> createState() => _SpectrumVisualizerState();
}

class _SpectrumVisualizerState extends ConsumerState<SpectrumVisualizer>
    with SingleTickerProviderStateMixin {
  static const double _ffiPollIntervalSec = 1.0 / 60.0;
  static const double _envelopeStepIntervalSec = 1.0 / 24.0;

  final Float32List _bands = Float32List(SpectrumVisualizer.bandCount);
  final Float32List _peaks = Float32List(SpectrumVisualizer.bandCount);
  final Float32List _targets = Float32List(SpectrumVisualizer.bandCount);
  final _EnvelopeRing _envelope = _EnvelopeRing(
    SpectrumVisualizer.envelopeSampleCount,
  );
  final _SpectrumShaderCache _shaderCache = _SpectrumShaderCache();
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;
  double _ffiPollAccum = _ffiPollIntervalSec;
  double _envelopeStepAccum = _envelopeStepIntervalSec;
  double _envelopeCurrent = 0.0;
  double _envelopeCurrentPeak = 0.0;
  double _pendingEnvelopeMax = 0.0;
  double _phase = 0;

  bool get _reducedMotion =>
      widget.lowPower || MediaQuery.disableAnimationsOf(context);

  VisualizerMode get _effectiveMode {
    final VisualizerMode m = widget.mode ?? ref.read(visualizerModeProvider);
    return m == VisualizerMode.off ? VisualizerMode.fft : m;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    ref.listenManual<bool>(
      playbackProvider.select((s) => s.isPlaying),
      (_, _) => _syncTicker(),
    );
    ref.listenManual<VisualizerMode>(
      visualizerModeProvider,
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
    if (oldWidget.lowPower != widget.lowPower ||
        oldWidget.mode != widget.mode) {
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
        _ffiPollAccum = _ffiPollIntervalSec;
        _envelopeStepAccum = _envelopeStepIntervalSec;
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
    return _envelope.hasResidualEnergy ||
        _envelopeCurrent > 0.004 ||
        _envelopeCurrentPeak > 0.004;
  }

  void _setStaticRestingLevels(bool playing) {
    for (var i = 0; i < _bands.length; i++) {
      final norm = i / (_bands.length - 1);
      final v = playing ? (0.14 + 0.16 * math.sin(norm * math.pi)) : 0.04;
      _bands[i] = v;
      _peaks[i] = v;
    }
    _envelope.fillStatic(playing);
    _envelopeCurrent = playing ? 0.22 : 0.0;
    _envelopeCurrentPeak = playing ? 0.26 : 0.0;
    _pendingEnvelopeMax = 0.0;
    _paintTick.value++;
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.001, 0.05);
    _lastElapsed = elapsed;

    final playing = ref.read(playbackProvider.select((s) => s.isPlaying));
    final activeMode = _effectiveMode;
    final anyActive = activeMode == VisualizerMode.volume
        ? _tickVolumeEnvelope(dt, playing)
        : _tickFftSpectrum(dt, playing);

    _paintTick.value++;
    if (!playing && !anyActive) {
      _ticker.stop();
      _lastElapsed = Duration.zero;
    }
  }

  bool _tickVolumeEnvelope(double dt, bool playing) {
    _ffiPollAccum += dt;
    if (!playing) {
      _pendingEnvelopeMax = 0.0;
      _ffiPollAccum = _ffiPollIntervalSec;
      _envelopeStepAccum = _envelopeStepIntervalSec;
      final decay = math.exp(-dt * 8.0);
      _envelopeCurrent *= decay;
      _envelopeCurrentPeak *= decay;
      if (_envelopeCurrent < 0.002) _envelopeCurrent = 0.0;
      if (_envelopeCurrentPeak < 0.002) _envelopeCurrentPeak = 0.0;
      final ringActive = _envelope.decay(decay);
      return ringActive ||
          _envelopeCurrent > 0.004 ||
          _envelopeCurrentPeak > 0.004;
    }

    if (_ffiPollAccum >= _ffiPollIntervalSec) {
      _ffiPollAccum %= _ffiPollIntervalSec;
      final levels = ref.read(audioLevelsReaderProvider)();
      if (levels != null) {
        final shaped = shapeVolumeEnvelopeLevel(levels.left, levels.right);
        if (shaped > _pendingEnvelopeMax) {
          _pendingEnvelopeMax = shaped;
        }
      }
    }

    _envelopeStepAccum += dt;
    final target = _pendingEnvelopeMax;
    var steps = 0;
    while (_envelopeStepAccum >= _envelopeStepIntervalSec && steps < 3) {
      _envelopeStepAccum -= _envelopeStepIntervalSec;
      steps++;
      final alpha = target > _envelopeCurrent ? 0.62 : 0.26;
      _envelopeCurrent =
          (_envelopeCurrent + (target - _envelopeCurrent) * alpha).clamp(
            0.0,
            1.0,
          );
      _envelopeCurrentPeak = _envelopeCurrent >= _envelopeCurrentPeak
          ? _envelopeCurrent
          : math.max(_envelopeCurrent, _envelopeCurrentPeak - 0.032);
      _envelope.push(_envelopeCurrent, _envelopeCurrentPeak);
    }
    if (steps > 0) {
      _pendingEnvelopeMax = 0.0;
    }
    return true;
  }

  bool _tickFftSpectrum(double dt, bool playing) {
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
        final levels = ref.read(audioLevelsReaderProvider)();
        final rmsLeft = levels?.left ?? 0.0;
        final rmsRight = levels?.right ?? 0.0;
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
    return anyActive;
  }

  /// 对数频率映射下的平滑 RMS 谐波包络（供 FFT 尚未就绪时提供细腻视觉反馈）。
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
    final VisualizerMode activeMode =
        widget.mode ?? ref.watch(visualizerModeProvider);
    final effectiveMode = activeMode == VisualizerMode.off
        ? VisualizerMode.fft
        : activeMode;
    final fftStyle = ref.watch(spectrumVisualizerModeProvider);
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
            envelope: _envelope,
            visualizerMode: effectiveMode,
            fftStyle: fftStyle,
            primary: primary,
            secondary: secondary,
            shaderCache: _shaderCache,
            repaint: _paintTick,
          ),
        ),
      ),
    );

    if (effectiveMode == VisualizerMode.volume) {
      final volumeLabel = l10n.pick(
        '音量信号包络',
        'Volume signal envelope',
        zhTw: '音量訊號包絡',
        ja: '音量シグナルエンベロープ',
      );
      return Semantics(
        label: volumeLabel,
        excludeSemantics: true,
        child: SizedBox(
          key: const ValueKey('now-playing.spectrum-visualizer'),
          child: canvas,
        ),
      );
    }

    final modeText = fftStyle == SpectrumVisualizerMode.bars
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
  VisualizerMode? _visualizerMode;
  SpectrumVisualizerMode? _fftStyle;
  Shader? _shader;

  Shader resolve({
    required Size size,
    required Color primary,
    required Color secondary,
    required VisualizerMode visualizerMode,
    required SpectrumVisualizerMode fftStyle,
  }) {
    if (_shader != null &&
        _size == size &&
        _primary == primary &&
        _secondary == secondary &&
        _visualizerMode == visualizerMode &&
        _fftStyle == fftStyle) {
      return _shader!;
    }
    _size = size;
    _primary = primary;
    _secondary = secondary;
    _visualizerMode = visualizerMode;
    _fftStyle = fftStyle;
    final LinearGradient gradient;
    if (visualizerMode == VisualizerMode.volume) {
      gradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          primary.withValues(alpha: 0.50),
          primary.withValues(alpha: 0.18),
          primary.withValues(alpha: 0.04),
        ],
        stops: const [0.0, 0.65, 1.0],
      );
    } else if (fftStyle == SpectrumVisualizerMode.bars) {
      gradient = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [primary.withValues(alpha: 0.42), primary, secondary],
        stops: const [0.0, 0.72, 1.0],
      );
    } else {
      gradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          primary.withValues(alpha: 0.45),
          primary.withValues(alpha: 0.04),
        ],
      );
    }
    return _shader = gradient.createShader(Offset.zero & size);
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.bands,
    required this.peaks,
    required this.envelope,
    required this.visualizerMode,
    required this.fftStyle,
    required this.primary,
    required this.secondary,
    required this.shaderCache,
    required super.repaint,
  });

  final Float32List bands;
  final Float32List peaks;
  final _EnvelopeRing envelope;
  final VisualizerMode visualizerMode;
  final SpectrumVisualizerMode fftStyle;
  final Color primary;
  final Color secondary;
  final _SpectrumShaderCache shaderCache;
  final Paint _barPaint = Paint();
  final Paint _peakPaint = Paint();
  final Paint _waveFillPaint = Paint();
  final Paint _waveStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Paint _envelopePeakStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.0
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Paint _baselinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.0;

  // 复用 Path 实例，确保 60/120Hz 渲染零每帧堆分配。
  final Path _fillPath = Path();
  final Path _strokePath = Path();
  final Path _peakPath = Path();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    if (visualizerMode == VisualizerMode.volume) {
      _paintVolumeEnvelope(canvas, size);
    } else if (fftStyle == SpectrumVisualizerMode.bars) {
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
      visualizerMode: visualizerMode,
      fftStyle: fftStyle,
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

    _fillPath
      ..reset()
      ..moveTo(0, size.height);
    _strokePath.reset();

    for (var i = 0; i < n; i++) {
      final x = i * stepX;
      final y = midY - bands[i].clamp(0.0, 1.0) * maxAmp;
      if (i == 0) {
        _fillPath.lineTo(x, y);
        _strokePath.moveTo(x, y);
      } else {
        final prevX = (i - 1) * stepX;
        final prevY = midY - bands[i - 1].clamp(0.0, 1.0) * maxAmp;
        final ctrlX = (prevX + x) * 0.5;
        _fillPath.quadraticBezierTo(prevX, prevY, ctrlX, (prevY + y) * 0.5);
        _strokePath.quadraticBezierTo(prevX, prevY, ctrlX, (prevY + y) * 0.5);
      }
    }
    final lastY = midY - bands[n - 1].clamp(0.0, 1.0) * maxAmp;
    _fillPath
      ..lineTo(size.width, lastY)
      ..lineTo(size.width, size.height)
      ..close();
    _strokePath.lineTo(size.width, lastY);

    _waveFillPaint.shader = shaderCache.resolve(
      size: size,
      primary: primary,
      secondary: secondary,
      visualizerMode: visualizerMode,
      fftStyle: fftStyle,
    );
    _waveStrokePaint
      ..color = secondary
      ..strokeWidth = 2.0;

    canvas.drawPath(_fillPath, _waveFillPaint);
    canvas.drawPath(_strokePath, _waveStrokePaint);
  }

  /// 绘制底部基线起算的上沿音量信号包络（填充曲线 + 柔和峰值轮廓线）。
  void _paintVolumeEnvelope(Canvas canvas, Size size) {
    final samples = envelope.samples;
    final peakSamples = envelope.peaks;
    final n = samples.length;
    if (n < 2) return;

    final head = envelope.head;
    final bottomY = size.height - 1.0;
    final topPad = math.min(3.0, size.height * 0.12);
    final maxH = math.max(1.0, bottomY - topPad);
    final stepX = size.width / (n - 1);

    _baselinePaint.color = primary.withValues(alpha: 0.24);
    canvas.drawLine(
      Offset(0, bottomY),
      Offset(size.width, bottomY),
      _baselinePaint,
    );

    _fillPath
      ..reset()
      ..moveTo(0, bottomY);
    _strokePath.reset();
    _peakPath.reset();

    var hasSignal = false;
    var hasPeakContour = false;
    var prevX = 0.0;
    var prevY = bottomY;
    var prevPeakY = bottomY;

    for (var i = 0; i < n; i++) {
      final ringIdx = (head + i) % n;
      final amp = samples[ringIdx].clamp(0.0, 1.0);
      final peakAmp = math.max(amp, peakSamples[ringIdx].clamp(0.0, 1.0));
      if (amp > 0.004) hasSignal = true;
      if (peakAmp - amp > 0.012) hasPeakContour = true;

      final x = i * stepX;
      final y = bottomY - amp * maxH;
      final peakY = bottomY - peakAmp * maxH;
      if (i == 0) {
        _fillPath.lineTo(x, y);
        _strokePath.moveTo(x, y);
        _peakPath.moveTo(x, peakY);
      } else {
        final midX = (prevX + x) * 0.5;
        final midY = (prevY + y) * 0.5;
        final midPeakY = (prevPeakY + peakY) * 0.5;
        _fillPath.quadraticBezierTo(prevX, prevY, midX, midY);
        _strokePath.quadraticBezierTo(prevX, prevY, midX, midY);
        _peakPath.quadraticBezierTo(prevX, prevPeakY, midX, midPeakY);
      }
      prevX = x;
      prevY = y;
      prevPeakY = peakY;
    }

    _fillPath
      ..lineTo(size.width, prevY)
      ..lineTo(size.width, bottomY)
      ..close();
    _strokePath.lineTo(size.width, prevY);
    _peakPath.lineTo(size.width, prevPeakY);

    if (!hasSignal && !hasPeakContour) return;

    _waveFillPaint.shader = shaderCache.resolve(
      size: size,
      primary: primary,
      secondary: secondary,
      visualizerMode: visualizerMode,
      fftStyle: fftStyle,
    );
    canvas.drawPath(_fillPath, _waveFillPaint);

    if (hasPeakContour) {
      _envelopePeakStrokePaint.color = secondary.withValues(alpha: 0.42);
      canvas.drawPath(_peakPath, _envelopePeakStrokePaint);
    }

    _waveStrokePaint
      ..color = secondary.withValues(alpha: 0.92)
      ..strokeWidth = 1.75;
    canvas.drawPath(_strokePath, _waveStrokePaint);
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.visualizerMode != visualizerMode ||
      old.fftStyle != fftStyle ||
      old.primary != primary ||
      old.secondary != secondary;
}
