// The base layer of Now Playing: an Apple Music-inspired fluid album-artwork
// mesh background rendered from compact baked textures.
//
// Under Impeller (the default renderer on Windows and Android), live full-size
// BackdropFilter / blur / gradient shaders allocate device-sized GPU targets
// (flutter#196198). To keep memory tiny while achieving a lush, silky liquid
// aesthetic with zero film-grain noise:
//
//   cover     saturation-boosted (1.45x) & heavily Gaussian-blurred album art
//             baked once into a compact 192 px texture, then composited as
//             three oversized, compositionally offset & rotated layers that
//             slowly breathe/orbit while playing;
//   ambient   smooth multi-layer saturated palette bloom used when a track has
//             no album cover;
//   vignette  smooth vertical contrast scrim + radial edge vignette ensuring
//             effortless white text & frosted-glass control legibility even
//             over pure-white album covers.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Source pixels of the baked saturation-boosted blurred cover.
const int _coverPx = 192;

/// Source pixels of the baked no-cover ambient bloom texture.
const int _ambientPx = 256;

/// Source pixels of the baked smooth dark contrast scrim + radial vignette.
const int _vignettePx = 256;

/// Luminance-preserving saturation boost matrix (Rec.709 coefficients) so
/// album covers produce vibrant, luminous Apple Music color fields instead of
/// flat muddy tones while keeping neutral whites/greys faithful.
List<double> _saturationMatrix(double saturation) {
  final inv = 1.0 - saturation;
  const lr = 0.2126;
  const lg = 0.7152;
  const lb = 0.0722;
  return <double>[
    lr * inv + saturation,
    lg * inv,
    lb * inv,
    0,
    0,
    lr * inv,
    lg * inv + saturation,
    lb * inv,
    0,
    0,
    lr * inv,
    lg * inv,
    lb * inv + saturation,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ];
}

/// Now Playing's fluid background: three oversized, saturation-boosted,
/// heavily blurred album-cover layers (or a smooth ambient gradient fallback
/// when the track has no cover) under an adaptive dark contrast scrim + radial
/// vignette, cross-fading smoothly when track artwork changes.
class NowPlayingBackdrop extends StatefulWidget {
  const NowPlayingBackdrop({
    super.key,
    required this.hash,
    required this.colors,
    required this.scrim,
    required this.cycle,
    this.protectionOpacity = LekisNowPlaying.protectionOpacity,
    this.crossfade = Duration.zero,
  });

  /// Drops cached baked backdrop textures (for example when minimizing to tray
  /// or clearing caches) so idle RAM returns to the OS.
  static void clearCache() => _Bakery.clear();

  @visibleForTesting
  static Future<ui.Image> rememberInCacheForTest(
    String key,
    Future<ui.Image> Function() bake,
  ) => _Bakery._remember(key, bake);

  @visibleForTesting
  static int get cacheLengthForTest => _Bakery._cache.length;

  /// Artwork hash of the current track; null when there is no cover.
  final String? hash;

  /// Fallback palette colours when the track has no cover.
  final List<Color> colors;

  /// Scene tint colour used to harmonize the base fill under the artwork.
  final Color scrim;

  /// Adaptive protection intensity (`protectionOpacity..protectionOpacityMax`),
  /// mapped into a smooth dark contrast scrim (`~0.34..0.50` black alpha) so
  /// white text & controls remain crisp even on bright white covers.
  final double protectionOpacity;

  /// Drives the subtle breathing drift while playing. Stopped when paused or
  /// in low-power / reduced-motion mode.
  final Animation<double> cycle;

  /// Length of the cross-fade between two track backdrops.
  final Duration crossfade;

  @override
  State<NowPlayingBackdrop> createState() => _NowPlayingBackdropState();
}

class _NowPlayingBackdropState extends State<NowPlayingBackdrop> {
  @override
  Widget build(BuildContext context) {
    final signature = [
      widget.hash ?? '-',
      for (final c in widget.colors) c.toARGB32(),
      widget.scrim.toARGB32(),
      (widget.protectionOpacity * 100).round(),
    ].join('|');

    return AnimatedSwitcher(
      duration: widget.crossfade,
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: _BakedScene(
        key: ValueKey(signature),
        hash: widget.hash,
        colors: widget.colors,
        scrim: widget.scrim,
        protectionOpacity: widget.protectionOpacity,
        cycle: widget.cycle,
      ),
    );
  }
}

class _BakedScene extends StatefulWidget {
  const _BakedScene({
    super.key,
    required this.hash,
    required this.colors,
    required this.scrim,
    required this.protectionOpacity,
    required this.cycle,
  });

  final String? hash;
  final List<Color> colors;
  final Color scrim;
  final double protectionOpacity;
  final Animation<double> cycle;

  @override
  State<_BakedScene> createState() => _BakedSceneState();
}

class _BakedSceneState extends State<_BakedScene> {
  ui.Image? _cover;
  ui.Image? _ambient;
  ui.Image? _vignette;

  Size? _px;
  double? _sigma;
  Timer? _resize;

  double get _scrimStrength {
    final span =
        LekisNowPlaying.protectionOpacityMax -
        LekisNowPlaying.protectionOpacity;
    final t = span > 0
        ? ((widget.protectionOpacity - LekisNowPlaying.protectionOpacity) /
                  span)
              .clamp(0.0, 1.0)
        : 0.0;
    // Calibrated smooth dark contrast scrim: ~0.34 on dark/mid covers up to
    // ~0.50 on bright white covers.
    return 0.34 + 0.16 * t;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = Size(size.width * dpr, size.height * dpr);
    // Express an ~80 px display Gaussian blur in the 192 px baked canvas so
    // the liquid softness looks uniform across phone and 4K desktop windows.
    final longest = math.max(size.longestSide, 1.0);
    final sigma = (80.0 * _coverPx / longest).clamp(14.0, 28.0).toDouble();
    if (_px == px && _sigma == sigma) return;
    _sigma = sigma;
    _resize?.cancel();
    if (_px == null) {
      _px = px;
      _bake(sigma);
    } else {
      _resize = Timer(const Duration(milliseconds: 200), () {
        if (!mounted) return;
        _px = px;
        _bake(sigma);
      });
    }
  }

  @override
  void dispose() {
    _resize?.cancel();
    super.dispose();
  }

  void _bake(double sigma) {
    final hash = widget.hash;
    if (hash != null) {
      _load(_Bakery.cover(hash, sigma), (image) => _cover = image);
    }
    _load(_Bakery.ambient(widget.colors), (image) => _ambient = image);
    _load(_Bakery.vignette(_scrimStrength), (image) => _vignette = image);
  }

  void _load(Future<ui.Image> future, void Function(ui.Image) assign) {
    future.then(
      (image) {
        if (!mounted) return;
        setState(() => assign(image));
      },
      onError: (Object _) {
        // A missing artwork file falls back cleanly to the ambient gradient.
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = Color.alphaBlend(
      const Color(0xBA09090D),
      widget.colors.isNotEmpty ? widget.colors.first : widget.scrim,
    );
    return RepaintBoundary(
      child: CustomPaint(
        painter: _FluidBackdropPainter(
          baseColor: baseColor,
          cover: _cover,
          ambient: _ambient,
          vignette: _vignette,
          cycle: widget.cycle,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _FluidBackdropPainter extends CustomPainter {
  _FluidBackdropPainter({
    required this.baseColor,
    required this.cover,
    required this.ambient,
    required this.vignette,
    required this.cycle,
  }) : super(repaint: cycle);

  final Color baseColor;
  final ui.Image? cover;
  final ui.Image? ambient;
  final ui.Image? vignette;
  final Animation<double> cycle;

  static final Paint _baseFillPaint = Paint();
  static final Paint _layer1Paint = Paint()
    ..filterQuality = FilterQuality.medium;
  static final Paint _layer2Paint = Paint()
    ..filterQuality = FilterQuality.medium
    ..color = const Color(0x96FFFFFF); // ~0.59 alpha
  static final Paint _layer3Paint = Paint()
    ..filterQuality = FilterQuality.medium
    ..color = const Color(0x85FFFFFF); // ~0.52 alpha
  static final Paint _vignettePaint = Paint()
    ..filterQuality = FilterQuality.medium;

  static Rect _src(ui.Image image) =>
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());

  void _drawRotatedLayer(
    Canvas canvas,
    ui.Image image,
    Rect src, {
    required Offset center,
    required double side,
    required double angle,
    required Paint paint,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    final half = side * 0.5;
    canvas.drawImageRect(
      image,
      src,
      Rect.fromLTRB(-half, -half, half, half),
      paint,
    );
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    _baseFillPaint.color = baseColor;
    canvas.drawRect(Offset.zero & size, _baseFillPaint);

    final t = cycle.value * 2 * math.pi;
    final longest = math.max(size.width, size.height);
    final mid = size.center(Offset.zero);

    final texture = cover ?? ambient;
    if (texture != null) {
      final src = _src(texture);
      // Layer 1: full-bleed base artwork field with gentle breathing drift.
      _drawRotatedLayer(
        canvas,
        texture,
        src,
        center: Offset(
          mid.dx + math.sin(t) * size.width * 0.035,
          mid.dy + math.cos(t) * size.height * 0.03,
        ),
        side: longest * (1.42 + 0.04 * math.sin(t)),
        angle: 0.14 * math.sin(t),
        paint: _layer1Paint,
      );

      // Layer 2: oversized upper-left offset & rotated luminous bloom.
      _drawRotatedLayer(
        canvas,
        texture,
        src,
        center: Offset(
          mid.dx + size.width * (-0.18 + 0.09 * math.sin(t + 1.15)),
          mid.dy + size.height * (-0.16 + 0.08 * math.cos(t + 0.45)),
        ),
        side: longest * (1.54 + 0.05 * math.cos(t + 0.8)),
        angle: 2.04 + 0.22 * math.sin(t + 0.5),
        paint: _layer2Paint,
      );

      // Layer 3: oversized lower-right counter-rotated deep colour bloom.
      _drawRotatedLayer(
        canvas,
        texture,
        src,
        center: Offset(
          mid.dx + size.width * (0.20 + 0.09 * math.cos(t + 2.3)),
          mid.dy + size.height * (0.18 + 0.08 * math.sin(t + 1.7)),
        ),
        side: longest * (1.48 + 0.04 * math.sin(t + 2.1)),
        angle: -2.28 - 0.18 * math.cos(t + 0.9),
        paint: _layer3Paint,
      );
    }

    final v = vignette;
    if (v != null) {
      canvas.drawImageRect(v, _src(v), Offset.zero & size, _vignettePaint);
    }
  }

  @override
  bool shouldRepaint(_FluidBackdropPainter old) =>
      old.baseColor != baseColor ||
      old.cover != cover ||
      old.ambient != ambient ||
      old.vignette != vignette;
}

/// Compact LRU cache of baked offscreen textures so track transitions and
/// resizes never bloat Impeller GPU memory.
abstract final class _Bakery {
  static const int _cacheLimit = 8;

  static final Map<String, Future<ui.Image>> _cache = {};

  static void clear() {
    _cache.clear();
  }

  static Future<ui.Image> cover(String hash, double sigma) {
    final key = 'cover:$hash@$_coverPx:${sigma.toStringAsFixed(1)}';
    return _remember(key, () => _bakeCover(hash, sigma));
  }

  static Future<ui.Image> ambient(List<Color> colors) {
    final key =
        'ambient:${colors.map((c) => c.toARGB32()).join(',')}@$_ambientPx';
    return _remember(key, () => _bakeAmbient(colors));
  }

  static Future<ui.Image> vignette(double strength) {
    final bucket = (strength * 100).round();
    final key = 'vignette:$bucket@$_vignettePx';
    return _remember(key, () => _bakeVignette(bucket / 100.0));
  }

  static Future<ui.Image> _remember(
    String key,
    Future<ui.Image> Function() bake,
  ) {
    final cached = _cache[key];
    if (cached != null) {
      _cache
        ..remove(key)
        ..[key] = cached;
      return cached;
    }
    final future = bake();
    _cache[key] = future;
    future.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_cache[key], future)) {
          _cache.remove(key);
        }
      },
    );
    while (_cache.length > _cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
    return future;
  }

  static Future<ui.Image> _bakeCover(String hash, double sigma) async {
    final bytes = await _coverBytes(hash);
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: _coverPx,
      targetHeight: _coverPx,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final bounds = Rect.fromLTWH(
      0,
      0,
      _coverPx.toDouble(),
      _coverPx.toDouble(),
    );
    // Boost colour saturation (~1.45x) and apply a silky heavy Gaussian blur
    // inside the compact offscreen canvas (zero live full-screen GPU cost).
    canvas.saveLayer(
      bounds,
      Paint()
        ..colorFilter = ColorFilter.matrix(_saturationMatrix(1.45))
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
    );
    canvas.drawImageRect(
      frame.image,
      Rect.fromLTWH(
        0,
        0,
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      ),
      bounds,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(_coverPx, _coverPx);
    } finally {
      picture.dispose();
      frame.image.dispose();
    }
  }

  static Future<Uint8List> _coverBytes(String hash) async {
    for (final bucket in artworkWidthBuckets) {
      final file = File(artworkFilePath(hash, bucket));
      if (await file.exists()) return file.readAsBytes();
    }
    throw FileSystemException('no artwork bucket for $hash');
  }

  /// Smooth saturated ambient mesh fallback when a track has no cover image.
  static Future<ui.Image> _bakeAmbient(List<Color> colors) async {
    final size = Size(_ambientPx.toDouble(), _ambientPx.toDouble());
    final rect = Offset.zero & size;
    final palette = colors.isEmpty
        ? const [
            Color(0xFF1A162B),
            Color(0xFF2B2246),
            Color(0xFF121524),
            Color(0xFF332652),
          ]
        : colors;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.saveLayer(
      rect,
      Paint()..colorFilter = ColorFilter.matrix(_saturationMatrix(1.35)),
    );
    canvas.drawRect(rect, Paint()..color = palette.first);
    const centers = <Offset>[
      Offset(0.22, 0.24),
      Offset(0.80, 0.30),
      Offset(0.32, 0.78),
      Offset(0.76, 0.76),
    ];
    final radius = size.longestSide * 0.78;
    for (var i = 0; i < centers.length; i++) {
      final c = palette[(i + 1) % palette.length];
      final center = Offset(
        size.width * centers[i].dx,
        size.height * centers[i].dy,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [
              c.withValues(alpha: 0.88),
              c.withValues(alpha: 0.28),
              c.withValues(alpha: 0.0),
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(_ambientPx, _ambientPx);
    } finally {
      picture.dispose();
    }
  }

  /// Smooth linear contrast scrim + radial dark vignette. Guarantees crisp
  /// contrast for white lyrics and translucent controls without muddy patches
  /// or coarse grain.
  static Future<ui.Image> _bakeVignette(double strength) async {
    final size = Size(_vignettePx.toDouble(), _vignettePx.toDouble());
    final rect = Offset.zero & size;
    final topAlpha = (strength + 0.04).clamp(0.0, 0.78);
    final midAlpha = (strength - 0.04).clamp(0.0, 0.72);
    final bottomAlpha = (strength + 0.08).clamp(0.0, 0.82);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: topAlpha),
            Colors.black.withValues(alpha: midAlpha),
            Colors.black.withValues(alpha: bottomAlpha),
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.88,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.10),
            Colors.black.withValues(alpha: 0.26),
          ],
          stops: const [0.0, 0.62, 1.0],
        ).createShader(rect),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(_vignettePx, _vignettePx);
    } finally {
      picture.dispose();
    }
  }
}
