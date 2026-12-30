import 'package:material_ui/material_ui.dart';

/// 博朗工业设计风便携 CD 机（M-701）的两套实体桌面与机身材质方案：
/// * [warmOak]：经典的浅橡木桌面 + 暖奶油白哑光机身 + 博朗信号橙按键；
/// * [darkWalnut]：深胡桃木夜间桌面 + 烟熏炭灰机身 + 暖橙点缀。
@immutable
class CdPlayerPalette {
  const CdPlayerPalette({
    required this.isDarkDesk,
    required this.deskBase,
    required this.deskLight,
    required this.deskDark,
    required this.deskGrain,
    required this.deskVignette,
    required this.chassisTop,
    required this.chassisBottom,
    required this.chassisRailTop,
    required this.chassisRailBottom,
    required this.chassisRimHighlight,
    required this.chassisAoShadow,
    required this.seamDark,
    required this.seamLight,
    required this.trayBase,
    required this.trayInnerDark,
    required this.trayRimHighlight,
    required this.inkPrimary,
    required this.inkMuted,
    required this.accentOrange,
    required this.accentOrangeDeep,
    required this.keyDarkTop,
    required this.keyDarkBottom,
    required this.slotWell,
    required this.lidTint,
    required this.lidOpenGlaze,
    required this.lcdBg,
    required this.lcdGlow,
    required this.lcdSegmentOn,
    required this.lcdSegmentOff,
    required this.coinTop,
    required this.coinBottom,
    required this.coinIcon,
    required this.deskText,
    required this.lyricsVeilCenter,
    required this.lyricsVeilEdge,
    required this.lyricsScene,
    required this.lyricsInk,
    required this.lyricsAccent,
    required this.lyricsOnAccent,
    required this.lyricsDivider,
  });

  final bool isDarkDesk;
  final Color deskBase;
  final Color deskLight;
  final Color deskDark;
  final Color deskGrain;
  final Color deskVignette;

  final Color chassisTop;
  final Color chassisBottom;
  final Color chassisRailTop;
  final Color chassisRailBottom;
  final Color chassisRimHighlight;
  final Color chassisAoShadow;
  final Color seamDark;
  final Color seamLight;

  final Color trayBase;
  final Color trayInnerDark;
  final Color trayRimHighlight;

  final Color inkPrimary;
  final Color inkMuted;
  final Color accentOrange;
  final Color accentOrangeDeep;

  final Color keyDarkTop;
  final Color keyDarkBottom;
  final Color slotWell;

  final Color lidTint;
  final Color lidOpenGlaze;

  final Color lcdBg;
  final Color lcdGlow;
  final Color lcdSegmentOn;
  final Color lcdSegmentOff;

  final Color coinTop;
  final Color coinBottom;
  final Color coinIcon;
  final Color deskText;

  /// Full-bleed / feathered atmospheric veil tint over the wood desk when
  /// lyrics are displayed (borderless, grain-preserving).
  final Color lyricsVeilCenter;
  final Color lyricsVeilEdge;

  /// On-media theme tokens for `LyricsView` and its optional toolbar controls
  /// in CD Player mode (WCAG AA contrast verified on both oak and walnut).
  final Color lyricsScene;
  final Color lyricsInk;
  final Color lyricsAccent;
  final Color lyricsOnAccent;
  final Color lyricsDivider;

  /// 经典博朗 / 无印暖奶油白 + 原木桌面。
  static const CdPlayerPalette warmOak = CdPlayerPalette(
    isDarkDesk: false,
    deskBase: Color(0xFFC59B76),
    deskLight: Color(0xFFD8B591),
    deskDark: Color(0xFF9C724E),
    deskGrain: Color(0xFF8C603D),
    deskVignette: Color(0xFF5D3E24),
    chassisTop: Color(0xFFF6F2E7),
    chassisBottom: Color(0xFFE7E0CE),
    chassisRailTop: Color(0xFFF8F5EC),
    chassisRailBottom: Color(0xFFE9E2D1),
    chassisRimHighlight: Color(0xCCFFFFFF),
    chassisAoShadow: Color(0x5232291B),
    seamDark: Color(0x5A3F3527),
    seamLight: Color(0xB8FFFFFF),
    trayBase: Color(0xFFDED7C7),
    trayInnerDark: Color(0xFFA9A08E),
    trayRimHighlight: Color(0xBFFFFFFF),
    inkPrimary: Color(0xFF2B2823),
    inkMuted: Color(0xFF6B6458),
    accentOrange: Color(0xFFFF781C),
    accentOrangeDeep: Color(0xFFD8570A),
    keyDarkTop: Color(0xFF3A3936),
    keyDarkBottom: Color(0xFF1A1917),
    slotWell: Color(0xFF171512),
    lidTint: Color(0x5255361B),
    lidOpenGlaze: Color(0xB86F553C),
    lcdBg: Color(0xFF14181A),
    lcdGlow: Color(0x66DBF3F8),
    lcdSegmentOn: Color(0xFFE7F7FA),
    lcdSegmentOff: Color(0x16DBF3F8),
    coinTop: Color(0xFFD0AA86),
    coinBottom: Color(0xFFB38862),
    coinIcon: Color(0xFF5B3F28),
    deskText: Color(0xFF4F3621),
    lyricsVeilCenter: Color(0xC8F5ECE1),
    lyricsVeilEdge: Color(0x9EEBDCC9),
    lyricsScene: Color(0xFFF3E9DC),
    lyricsInk: Color(0xFF2A1D13),
    lyricsAccent: Color(0xFFB84504),
    lyricsOnAccent: Color(0xFFFFFFFF),
    lyricsDivider: Color(0x2E4F3621),
  );

  /// 夜间深胡桃木桌面 + 哑光石墨炭灰机身。
  static const CdPlayerPalette darkWalnut = CdPlayerPalette(
    isDarkDesk: true,
    deskBase: Color(0xFF3A291F),
    deskLight: Color(0xFF4E382A),
    deskDark: Color(0xFF211610),
    deskGrain: Color(0xFF1A100B),
    deskVignette: Color(0xFF0E0805),
    chassisTop: Color(0xFF34322E),
    chassisBottom: Color(0xFF252320),
    chassisRailTop: Color(0xFF3A3833),
    chassisRailBottom: Color(0xFF292723),
    chassisRimHighlight: Color(0x2EFFFFFF),
    chassisAoShadow: Color(0x88000000),
    seamDark: Color(0x990D0C0A),
    seamLight: Color(0x26FFFFFF),
    trayBase: Color(0xFF201E1B),
    trayInnerDark: Color(0xFF11100E),
    trayRimHighlight: Color(0x24FFFFFF),
    inkPrimary: Color(0xFFE7E2D7),
    inkMuted: Color(0xFF9C9588),
    accentOrange: Color(0xFFFF7A22),
    accentOrangeDeep: Color(0xFFD45208),
    keyDarkTop: Color(0xFF242321),
    keyDarkBottom: Color(0xFF121110),
    slotWell: Color(0xFF0B0A09),
    lidTint: Color(0x5C2B1D12),
    lidOpenGlaze: Color(0xAA4A3625),
    lcdBg: Color(0xFF0C1012),
    lcdGlow: Color(0x70DBF3F8),
    lcdSegmentOn: Color(0xFFE7F7FA),
    lcdSegmentOff: Color(0x16DBF3F8),
    coinTop: Color(0xFF473326),
    coinBottom: Color(0xFF302118),
    coinIcon: Color(0xFFD5B99E),
    deskText: Color(0xFFD9C3AD),
    lyricsVeilCenter: Color(0x99140D09),
    lyricsVeilEdge: Color(0xCC0D0805),
    lyricsScene: Color(0xFF17100B),
    lyricsInk: Color(0xFFFAF5EE),
    lyricsAccent: Color(0xFFFF7A22),
    lyricsOnAccent: Color(0xFF17100B),
    lyricsDivider: Color(0x28D9C3AD),
  );
}
