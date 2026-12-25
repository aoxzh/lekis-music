import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:material_ui/material_ui.dart';

Color _parseHexColor(String hex) {
  final cleaned = hex.startsWith('#') ? hex.substring(1) : hex;
  if (cleaned.length == 6) {
    return Color(int.parse('FF$cleaned', radix: 16));
  }
  if (cleaned.length == 8) {
    return Color(int.parse(cleaned, radix: 16));
  }
  throw FormatException('Unsupported hex color format: $hex');
}

double _dampingRatioOf(SpringDescription spring) =>
    spring.damping / (2 * math.sqrt(spring.stiffness * spring.mass));

void _expectTypeToken(
  Map<String, Object?> raw,
  LekisTypeToken actual,
  String name,
) {
  expect(
    actual.size,
    (raw['size']! as num).toDouble(),
    reason: '$name.size drifted',
  );
  expect(
    actual.weight.value,
    (raw['weight']! as num).toInt(),
    reason: '$name.weight drifted',
  );
  expect(
    actual.lineHeight,
    (raw['lineHeight']! as num).toDouble(),
    reason: '$name.lineHeight drifted',
  );
  final expectedSpacing = (raw['letterSpacing'] as num?)?.toDouble() ?? 0.0;
  expect(
    actual.letterSpacing,
    closeTo(expectedSpacing, 1e-6),
    reason: '$name.letterSpacing drifted',
  );
}

void main() {
  final tokensFile = File('../design/tokens.json');
  late Map<String, Object?> tokens;

  setUpAll(() {
    expect(
      tokensFile.existsSync(),
      isTrue,
      reason: 'Expected ../design/tokens.json relative to app/.',
    );
    tokens = jsonDecode(tokensFile.readAsStringSync()) as Map<String, Object?>;
  });

  test('design/tokens.json metadata has no stale native-app references', () {
    final description = tokens[r'$description']! as String;
    expect(description, isNot(contains('Tokens.kt')));
    expect(description, isNot(contains('Tokens.xaml')));
    expect(description, contains('tokens.dart'));
  });

  test('color palette tokens match LekisPalette and LekisColors', () {
    final color = tokens['color']! as Map<String, Object?>;
    final light = color['light']! as Map<String, Object?>;
    final dark = color['dark']! as Map<String, Object?>;
    final oled = color['oledBlack']! as Map<String, Object?>;

    final lightMap = <String, Color>{
      'background': LekisPalette.lightBackground,
      'surface': LekisPalette.lightSurface,
      'surfaceVariant': LekisPalette.lightSurfaceVariant,
      'surfaceElevated': LekisPalette.lightSurfaceElevated,
      'onBackground': LekisPalette.lightOnBackground,
      'onSurface': LekisPalette.lightOnSurface,
      'onSurfaceVariant': LekisPalette.lightOnSurfaceVariant,
      'outline': LekisPalette.lightOutline,
      'accent': LekisPalette.lightAccent,
      'onAccent': LekisPalette.lightOnAccent,
      'accentSoft': LekisPalette.lightAccentSoft,
      'moon': LekisPalette.lightMoon,
      'aurora': LekisPalette.lightAurora,
      'danger': LekisPalette.lightDanger,
      'scrim': LekisPalette.lightScrim,
    };
    expect(light.keys.toSet(), lightMap.keys.toSet());
    for (final entry in lightMap.entries) {
      expect(
        entry.value,
        _parseHexColor(light[entry.key]! as String),
        reason: 'color.light.${entry.key} drifted',
      );
    }

    final darkMap = <String, Color>{
      'background': LekisPalette.darkBackground,
      'surface': LekisPalette.darkSurface,
      'surfaceVariant': LekisPalette.darkSurfaceVariant,
      'surfaceElevated': LekisPalette.darkSurfaceElevated,
      'onBackground': LekisPalette.darkOnBackground,
      'onSurface': LekisPalette.darkOnSurface,
      'onSurfaceVariant': LekisPalette.darkOnSurfaceVariant,
      'outline': LekisPalette.darkOutline,
      'accent': LekisPalette.darkAccent,
      'onAccent': LekisPalette.darkOnAccent,
      'accentSoft': LekisPalette.darkAccentSoft,
      'moon': LekisPalette.darkMoon,
      'aurora': LekisPalette.darkAurora,
      'danger': LekisPalette.darkDanger,
      'scrim': LekisPalette.darkScrim,
    };
    expect(dark.keys.toSet(), darkMap.keys.toSet());
    for (final entry in darkMap.entries) {
      expect(
        entry.value,
        _parseHexColor(dark[entry.key]! as String),
        reason: 'color.dark.${entry.key} drifted',
      );
    }

    final oledMap = <String, Color>{
      'background': LekisPalette.oledBackground,
      'surface': LekisPalette.oledSurface,
      'surfaceVariant': LekisPalette.oledSurfaceVariant,
      'surfaceElevated': LekisPalette.oledSurfaceElevated,
    };
    final oledKeys = oled.keys.where((k) => !k.startsWith(r'$')).toSet();
    expect(oledKeys, oledMap.keys.toSet());
    for (final entry in oledMap.entries) {
      expect(
        entry.value,
        _parseHexColor(oled[entry.key]! as String),
        reason: 'color.oledBlack.${entry.key} drifted',
      );
    }

    expect(LekisColors.light.accent, LekisPalette.lightAccent);
    expect(LekisColors.dark.accent, LekisPalette.darkAccent);
  });

  test('radius, spacing, size, and tabBar tokens match tokens.dart', () {
    final radius = tokens['radius']! as Map<String, Object?>;
    final radiusMap = <String, double>{
      'xs': LekisRadius.xs,
      'sm': LekisRadius.sm,
      'md': LekisRadius.md,
      'lg': LekisRadius.lg,
      'xl': LekisRadius.xl,
      'artworkList': LekisRadius.artworkList,
      'artworkGrid': LekisRadius.artworkGrid,
      'artworkNowPlaying': LekisRadius.artworkNowPlaying,
      'pill': LekisRadius.pill,
      'button': LekisRadius.button,
      'panel': LekisRadius.panel,
      'miniPlayer': LekisRadius.miniPlayer,
      'artworkFraction': LekisRadius.artworkFraction,
    };
    expect(radius.keys.toSet(), radiusMap.keys.toSet());
    for (final e in radiusMap.entries) {
      expect(
        e.value,
        closeTo((radius[e.key]! as num).toDouble(), 1e-6),
        reason: 'radius.${e.key} drifted',
      );
    }

    final spacing = tokens['spacing']! as Map<String, Object?>;
    final spacingMap = <String, double>{
      'xxs': LekisSpacing.xxs,
      'xs': LekisSpacing.xs,
      'sm': LekisSpacing.sm,
      'md': LekisSpacing.md,
      'lg': LekisSpacing.lg,
      'xl': LekisSpacing.xl,
      'xxl': LekisSpacing.xxl,
      'xxxl': LekisSpacing.xxxl,
      'pageGutter': LekisSpacing.pageGutter,
      'pageGutterDesktop': LekisSpacing.pageGutterDesktop,
    };
    expect(spacing.keys.toSet(), spacingMap.keys.toSet());
    for (final e in spacingMap.entries) {
      expect(
        e.value,
        closeTo((spacing[e.key]! as num).toDouble(), 1e-6),
        reason: 'spacing.${e.key} drifted',
      );
    }

    final size = tokens['size']! as Map<String, Object?>;
    final sizeMap = <String, double>{
      'listArtwork': LekisSizes.listArtwork,
      'gridArtworkMin': LekisSizes.gridArtworkMin,
      'miniPlayerHeight': LekisSizes.miniPlayerHeight,
      'miniPlayerMargin': LekisSizes.miniPlayerMargin,
      'floatingMiniPlayerMaxWidth': LekisSizes.floatingMiniPlayerMaxWidth,
      'desktopPlayerBarHeight': LekisSizes.desktopPlayerBarHeight,
      'desktopSidebarWidth': LekisSizes.desktopSidebarWidth,
      'desktopQueuePanelWidth': LekisSizes.desktopQueuePanelWidth,
      'coverWallTileMin': LekisSizes.coverWallTileMin,
      'touchTargetMin': LekisSizes.touchTargetMin,
      'buttonHeight': LekisSizes.buttonHeight,
      'buttonHeightDesktop': LekisSizes.buttonHeightDesktop,
      'segmentedHeight': LekisSizes.segmentedHeight,
      'badgeHeight': LekisSizes.badgeHeight,
      'contentMaxForm': LekisSizes.contentMaxForm,
      'contentMaxBrowse': LekisSizes.contentMaxBrowse,
    };
    expect(size.keys.toSet(), sizeMap.keys.toSet());
    for (final e in sizeMap.entries) {
      expect(
        e.value,
        closeTo((size[e.key]! as num).toDouble(), 1e-6),
        reason: 'size.${e.key} drifted',
      );
    }

    final tabBar = tokens['tabBar']! as Map<String, Object?>;
    final tabBarMap = <String, double>{
      'height': LekisTabBarTokens.height,
      'iconSize': LekisTabBarTokens.iconSize,
      'iconGap': LekisTabBarTokens.iconGap,
      'labelHeight': LekisTabBarTokens.labelHeight,
      'innerInset': LekisTabBarTokens.innerInset,
      'lensInset': LekisTabBarTokens.lensInset,
      'lensOverhang': LekisTabBarTokens.lensOverhang,
      'selectionTintLight': LekisTabBarTokens.selectionTintLight,
      'selectionTintDark': LekisTabBarTokens.selectionTintDark,
      'blurSigma': LekisTabBarTokens.blurSigma,
      'lensBlurSigma': LekisTabBarTokens.lensBlurSigma,
      'refractionHeight': LekisTabBarTokens.refractionHeight,
      'refractionAmount': LekisTabBarTokens.refractionAmount,
      'dispersionAmount': LekisTabBarTokens.dispersionAmount,
      'maxSlotWidth': LekisTabBarTokens.maxSlotWidth,
      'verticalSlot': LekisTabBarTokens.verticalSlot,
      'glassTintDark': LekisTabBarTokens.glassTintDark,
      'glassTintLight': LekisTabBarTokens.glassTintLight,
      'glassSaturation': LekisTabBarTokens.glassSaturation,
      'noiseOpacity': LekisTabBarTokens.noiseOpacity,
    };
    expect(tabBar.keys.toSet(), tabBarMap.keys.toSet());
    for (final e in tabBarMap.entries) {
      expect(
        e.value,
        closeTo((tabBar[e.key]! as num).toDouble(), 1e-6),
        reason: 'tabBar.${e.key} drifted',
      );
    }
  });

  test('typography, motion, and nowPlaying tokens match tokens.dart', () {
    final typography = tokens['typography']! as Map<String, Object?>;
    _expectTypeToken(
      typography['display']! as Map<String, Object?>,
      LekisType.display,
      'typography.display',
    );
    _expectTypeToken(
      typography['title1']! as Map<String, Object?>,
      LekisType.title1,
      'typography.title1',
    );
    _expectTypeToken(
      typography['title2']! as Map<String, Object?>,
      LekisType.title2,
      'typography.title2',
    );
    _expectTypeToken(
      typography['headline']! as Map<String, Object?>,
      LekisType.headline,
      'typography.headline',
    );
    _expectTypeToken(
      typography['body']! as Map<String, Object?>,
      LekisType.body,
      'typography.body',
    );
    _expectTypeToken(
      typography['callout']! as Map<String, Object?>,
      LekisType.callout,
      'typography.callout',
    );
    _expectTypeToken(
      typography['caption']! as Map<String, Object?>,
      LekisType.caption,
      'typography.caption',
    );
    _expectTypeToken(
      typography['lyricsActive']! as Map<String, Object?>,
      LekisType.lyrics,
      'typography.lyricsActive',
    );
    final lyricsInactive =
        typography['lyricsInactive']! as Map<String, Object?>;
    expect(
      LekisType.lyricsInactiveOpacity,
      closeTo((lyricsInactive['opacity']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisType.lyricsInactiveBlur,
      closeTo((lyricsInactive['blurRadius']! as num).toDouble(), 1e-6),
    );

    final desktop = typography['desktop']! as Map<String, Object?>;
    _expectTypeToken(
      desktop['pageTitle']! as Map<String, Object?>,
      LekisDesktopType.pageTitle,
      'typography.desktop.pageTitle',
    );
    final paneTitle = desktop['paneTitle']! as Map<String, Object?>;
    _expectTypeToken(
      paneTitle,
      LekisDesktopType.paneTitle,
      'typography.desktop.paneTitle',
    );
    expect(
      LekisDesktopType.paneTitleOpacity,
      closeTo((paneTitle['opacity']! as num).toDouble(), 1e-6),
    );
    final item = desktop['item']! as Map<String, Object?>;
    _expectTypeToken(item, LekisDesktopType.item, 'typography.desktop.item');
    expect(
      LekisDesktopType.itemSelectedWeight.value,
      (item['selectedWeight']! as num).toInt(),
    );
    expect(
      LekisDesktopType.itemOpacity,
      closeTo((item['opacity']! as num).toDouble(), 1e-6),
    );
    _expectTypeToken(
      desktop['sectionHeader']! as Map<String, Object?>,
      LekisDesktopType.sectionHeader,
      'typography.desktop.sectionHeader',
    );
    _expectTypeToken(
      desktop['secondary']! as Map<String, Object?>,
      LekisDesktopType.secondary,
      'typography.desktop.secondary',
    );

    final motion = tokens['motion']! as Map<String, Object?>;
    final springs = motion['spring']! as Map<String, Object?>;
    final springMap = <String, SpringDescription>{
      'standard': LekisMotion.springStandard,
      'emphasized': LekisMotion.springEmphasized,
      'gentle': LekisMotion.springGentle,
      'lyricsScroll': LekisMotion.springLyricsScroll,
    };
    expect(springs.keys.toSet(), springMap.keys.toSet());
    for (final e in springMap.entries) {
      final raw = springs[e.key]! as Map<String, Object?>;
      expect(
        e.value.stiffness,
        closeTo((raw['stiffness']! as num).toDouble(), 1e-6),
        reason: 'motion.spring.${e.key}.stiffness drifted',
      );
      expect(
        _dampingRatioOf(e.value),
        closeTo((raw['dampingRatio']! as num).toDouble(), 1e-6),
        reason: 'motion.spring.${e.key}.dampingRatio drifted',
      );
    }

    final durations = motion['durationMs']! as Map<String, Object?>;
    final durationMap = <String, Duration>{
      'fast': LekisMotion.fast,
      'normal': LekisMotion.normal,
      'slow': LekisMotion.slow,
      'backgroundCrossfade': LekisMotion.backgroundCrossfade,
      'navBounce': LekisMotion.navBounce,
      'navFlat': LekisMotion.navFlat,
      'navSelection': LekisMotion.navSelection,
      'shimmerPeriod': LekisMotion.shimmerPeriod,
      'skeletonDelay': LekisMotion.skeletonDelay,
      'contentFade': LekisMotion.contentFade,
    };
    expect(durations.keys.toSet(), durationMap.keys.toSet());
    for (final e in durationMap.entries) {
      expect(
        e.value.inMilliseconds,
        (durations[e.key]! as num).toInt(),
        reason: 'motion.durationMs.${e.key} drifted',
      );
    }

    final np = tokens['nowPlaying']! as Map<String, Object?>;
    expect(
      LekisNowPlaying.gradientColors,
      (np['gradientColors']! as num).toInt(),
    );
    expect(
      LekisNowPlaying.gradientCycle.inMilliseconds,
      (np['gradientCycleMs']! as num).toInt(),
    );
    expect(
      LekisNowPlaying.blurRadius,
      closeTo((np['blurRadius']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.protectionOpacity,
      closeTo((np['protectionOpacity']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.protectionOpacityMax,
      closeTo((np['protectionOpacityMax']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.topBarProtectionOpacity,
      closeTo((np['topBarProtectionOpacity']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.topBarProtectionHeight,
      closeTo((np['topBarProtectionHeight']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.gradientOpacity,
      closeTo((np['gradientOpacity']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.noiseOpacity,
      closeTo((np['noiseOpacity']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.dragCommitFraction,
      closeTo((np['dragCommitFraction']! as num).toDouble(), 1e-6),
    );
    expect(
      LekisNowPlaying.dragCommitVelocity,
      closeTo((np['dragCommitVelocity']! as num).toDouble(), 1e-6),
    );
  });
}
