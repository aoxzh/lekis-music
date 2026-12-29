// 10 段均衡器页面（PLY-04）。滑杆先本地刷新，短节流后写回核心。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../theme/theme.dart';
import '../../widgets/lekis_glass_controls.dart';
import '../../widgets/lekis_slider.dart';
import '../sources/common.dart';
import 'equalizer_providers.dart';
import 'peq_editor_widgets.dart';
import 'settings_providers.dart';
import 'widgets/settings_widgets.dart';

/// 页面文案。
abstract final class EqualizerStrings {
  /// 页面标题。
  static String get title =>
      L10n.tr('均衡器', 'Equalizer', zhTw: '等化器', ja: 'イコライザー');

  /// 设置页入口说明。
  static String get entryHint => L10n.tr(
    '10 段图形均衡器、preamp 与 AutoEQ 风格耳机预设',
    '10-band graphic EQ, preamp & AutoEQ-style headphone presets',
    zhTw: '10 段圖形等化器、前級增益與 AutoEQ 風格耳機預設',
    ja: '10 バンド GEQ・プリアンプ・AutoEQ 風ヘッドホンプリセット',
  );

  /// 启用开关。
  static String get general =>
      L10n.tr('开关与预设', 'Power & Preset', zhTw: '開關與預設', ja: '電源とプリセット');
  static String get enabled =>
      L10n.tr('启用均衡器', 'Enable Equalizer', zhTw: '啟用等化器', ja: 'イコライザーを有効にする');
  static String get enabledHint => L10n.tr(
    '关闭时完全旁路，不改变任何样本',
    'Completely bypassed when off',
    zhTw: '關閉時完全略過，不改變任何取樣',
    ja: 'オフ時は完全にバイパスされ音声を加工しません',
  );

  /// 预设。
  static String get preset => L10n.tr('预设', 'Preset', zhTw: '預設', ja: 'プリセット');
  static String get aboutPresets =>
      L10n.tr('关于预设', 'About Presets', zhTw: '關於預設', ja: 'プリセットについて');
  static String get custom =>
      L10n.tr('自定义 / 平直', 'Custom / Flat', zhTw: '自訂 / 平直', ja: 'カスタム / フラット');
  static String get currentPreset =>
      L10n.tr('当前预设', 'Current Preset', zhTw: '目前預設', ja: '現在のプリセット');
  static String get presetSource => L10n.tr(
    '预设是 AutoEQ 风格的近似补偿曲线，不是官方测量数据；佩戴方式和固件都会影响实际听感。',
    'Presets are approximate AutoEQ-style curves; fit and firmware affect perceived sound.',
    zhTw: '預設是 AutoEQ 風格的近似補償曲線，並非官方量測資料；配戴方式與韌體都會影響實際聽感。',
    ja: 'プリセットは AutoEQ 風の近似カーブであり公式測定値ではありません。装着状態やファームウェアにより聴感は異なります。',
  );
  static String get presetApplied =>
      L10n.tr('已应用预设', 'Preset applied', zhTw: '已套用預設', ja: 'プリセットを適用しました');

  /// preamp。
  static String get preamp =>
      L10n.tr('前级增益（preamp）', 'Preamp', zhTw: '前級增益（preamp）', ja: 'プリアンプ');
  static String get preampHint => L10n.tr(
    '整体增减音量，给频段提升留出余量，避免削波',
    'Adjust overall gain to leave headroom and avoid clipping',
    zhTw: '整體增減音量，為頻段提升留出餘量，避免削波失真',
    ja: '全体ゲインを調整し、クリッピングを防ぐヘッドルームを確保します',
  );

  /// 频段。
  static String get bands =>
      L10n.tr('频段增益', 'Bands', zhTw: '頻段增益', ja: 'バンドゲイン');
  static const bandRange = '31 Hz – 16 kHz';
  static String get bandsHint => L10n.tr(
    '上下拖动滑杆微调；手动调整后会变为「自定义」',
    'Drag sliders to adjust; manual changes switch to Custom',
    zhTw: '上下拖曳滑桿微調；手動調整後會切換為「自訂」',
    ja: 'スライダーを上下に動かして微調整します。手動変更時はカスタムになります。',
  );

  /// 按钮。
  static String get reset =>
      L10n.tr('重置为平直', 'Reset Flat', zhTw: '重設為平直', ja: 'フラットに戻す');
  static String get retry => L10n.tr('重试', 'Retry', zhTw: '重試', ja: '再試行');

  /// 说明。
  static String get sharedOnly => L10n.tr(
    '均衡器仅在共享输出模式生效',
    'EQ applies in Shared output mode only',
    zhTw: '等化器僅於共用輸出模式生效',
    ja: 'イコライザーは共有出力モード時のみ有効です',
  );
  static String get sharedOnlyHint => L10n.tr(
    '独占 / 比特完美模式会跳过 DSP，以保持源码位模式；需要 EQ 时请切换到共享模式',
    'Exclusive / bit-perfect mode bypasses DSP; switch to Shared mode to use EQ',
    zhTw: '獨佔 / 位元完美模式會略過 DSP 以維持原始訊號；需使用 EQ 請切回共用模式',
    ja: '排他・ビットパーフェクトモードは DSP をバイパスします。EQ を使うには共有モードへ切り替えてください。',
  );
  static String get exclusiveActive => L10n.tr(
    '当前是独占输出模式，均衡器不会生效。切回共享模式后会自动应用。',
    'Exclusive output mode is active, so EQ is bypassed until you switch back to Shared.',
    zhTw: '目前為獨佔輸出模式，等化器不會生效；切回共用模式後將自動套用。',
    ja: '現在排他出力モードのため EQ はバイパスされています。共有モードに戻すと自動適用されます。',
  );

  /// 错误。
  static String get loadFailed => L10n.tr(
    '读取均衡器设置失败',
    'Failed to load EQ',
    zhTw: '讀取等化器設定失敗',
    ja: 'イコライザー設定の読み込みに失敗しました',
  );
  static String get saveFailed => L10n.tr(
    '保存均衡器设置失败',
    'Failed to save EQ',
    zhTw: '儲存等化器設定失敗',
    ja: 'イコライザー設定の保存に失敗しました',
  );
  static String get unavailable => L10n.tr(
    '均衡器设置暂不可用',
    'EQ unavailable',
    zhTw: '等化器設定暫時無法使用',
    ja: 'イコライザー設定は利用できません',
  );
}

/// 均衡器页面。
class EqualizerPage extends ConsumerWidget {
  /// 创建页面。
  const EqualizerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(equalizerProvider);
    return SettingsScaffold(
      title: EqualizerStrings.title,
      body: asyncState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _LoadError(error: error),
        data: (state) => _EqualizerBody(state: state),
      ),
    );
  }
}

class _LoadError extends ConsumerWidget {
  const _LoadError({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: Padding(
      padding: const EdgeInsets.all(LekisSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${EqualizerStrings.loadFailed}：${describeCoreError(error)}',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: LekisSpacing.lg),
          FilledButton(
            onPressed: () => ref.read(equalizerProvider.notifier).reload(),
            child: Text(EqualizerStrings.retry),
          ),
        ],
      ),
    ),
  );
}

String _presetDisplayName(BuildContext context, EqualizerPresetDto preset) {
  final arb = context.l10n.arb;
  return switch (preset.id) {
    'style-pop' => arb.eqPresetPop,
    'style-rock' => arb.eqPresetRock,
    'style-jazz' => arb.eqPresetJazz,
    'style-electronic' => arb.eqPresetElectronic,
    'style-vocal' => arb.eqPresetVocal,
    'style-bass-boost' => arb.eqPresetBassBoost,
    'style-classical' => arb.eqPresetClassical,
    'style-acoustic' => arb.eqPresetAcoustic,
    'style-late-night' => arb.eqPresetLateNight,
    _ => preset.name,
  };
}

String _presetDisplayDescription(
  BuildContext context,
  EqualizerPresetDto preset,
) {
  final arb = context.l10n.arb;
  return switch (preset.id) {
    'style-pop' => arb.eqStylePopDesc,
    'style-rock' => arb.eqStyleRockDesc,
    'style-jazz' => arb.eqStyleJazzDesc,
    'style-electronic' => arb.eqStyleElectronicDesc,
    'style-vocal' => arb.eqStyleVocalDesc,
    'style-bass-boost' => arb.eqStyleBassBoostDesc,
    'style-classical' => arb.eqStyleClassicalDesc,
    'style-acoustic' => arb.eqStyleAcousticDesc,
    'style-late-night' => arb.eqStyleLateNightDesc,
    _ => preset.description,
  };
}

class _EqualizerBody extends ConsumerStatefulWidget {
  const _EqualizerBody({required this.state});

  final EqualizerState state;

  @override
  ConsumerState<_EqualizerBody> createState() => _EqualizerBodyState();
}

class _EqualizerBodyState extends ConsumerState<_EqualizerBody> {
  EqPresetCategoryDto? _selectedCategory;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final notifier = ref.read(equalizerProvider.notifier);
    final output = ref.watch(playbackOutputProvider);
    final exclusive = output.mode == OutputModeDto.exclusive;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final arb = context.l10n.arb;
    final preset = state.currentPreset;
    final eqMode = ref.watch(peqConfigProvider.select((c) => c.mode));

    final stylePresets = [
      for (final item in state.presets)
        if (item.category == EqPresetCategoryDto.style) item,
    ];
    final headphonePresets = [
      for (final item in state.presets)
        if (item.category == EqPresetCategoryDto.headphone) item,
    ];
    final hasBothCategories =
        stylePresets.isNotEmpty && headphonePresets.isNotEmpty;
    final activeCategory =
        _selectedCategory ??
        preset?.category ??
        (stylePresets.isNotEmpty
            ? EqPresetCategoryDto.style
            : EqPresetCategoryDto.headphone);
    final activeHeadphoneId = preset?.category == EqPresetCategoryDto.headphone
        ? preset!.id
        : '';

    return SettingsListView(
      children: [
        SettingsSection(
          title: EqualizerStrings.general,
          children: [
            SettingsSwitchTile(
              icon: Icons.graphic_eq_rounded,
              title: EqualizerStrings.enabled,
              subtitle: EqualizerStrings.enabledHint,
              value: state.enabled,
              // setEnabled 会按当前模式互斥地同步 GEQ / PEQ 到核心。
              onChanged: (value) =>
                  _guard(context, () => notifier.setEnabled(value)),
            ),
            const EqModeSwitchTile(),
            SettingsBlockTile(
              icon: activeCategory == EqPresetCategoryDto.style
                  ? Icons.music_note_rounded
                  : Icons.headphones_outlined,
              title: EqualizerStrings.preset,
              hint: preset == null
                  ? '${EqualizerStrings.currentPreset}：${EqualizerStrings.custom}'
                  : '${EqualizerStrings.currentPreset}：${_presetDisplayName(context, preset)} — ${_presetDisplayDescription(context, preset)}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasBothCategories) ...[
                    LekisSegmentedControl<EqPresetCategoryDto>(
                      key: const Key('equalizer-preset-category'),
                      segments: [
                        LekisSegmentItem(
                          value: EqPresetCategoryDto.style,
                          icon: Icons.music_note_rounded,
                          label: arb.eqCategoryStyles,
                        ),
                        LekisSegmentItem(
                          value: EqPresetCategoryDto.headphone,
                          icon: Icons.headphones_outlined,
                          label: arb.eqCategoryHeadphones,
                        ),
                      ],
                      selected: activeCategory,
                      onSelected: (category) =>
                          setState(() => _selectedCategory = category),
                    ),
                    const SizedBox(height: LekisSpacing.sm),
                  ],
                  if (activeCategory == EqPresetCategoryDto.style &&
                      stylePresets.isNotEmpty)
                    Wrap(
                      spacing: LekisSpacing.sm,
                      runSpacing: LekisSpacing.xs,
                      children: [
                        LekisChoiceChip(
                          key: const Key('equalizer-style-flat'),
                          label: arb.eqPresetFlat,
                          selected: state.presetId == null && state.isFlat,
                          onSelected: (_) =>
                              _guard(context, notifier.resetFlat),
                        ),
                        for (final item in stylePresets)
                          LekisChoiceChip(
                            key: Key('equalizer-style-${item.id}'),
                            label: _presetDisplayName(context, item),
                            selected: state.presetId == item.id,
                            onSelected: (_) => _guard(
                              context,
                              () => notifier.applyPreset(item.id),
                            ),
                          ),
                      ],
                    )
                  else
                    SettingsSelectField<String>(
                      key: const Key('equalizer-preset-dropdown'),
                      title: EqualizerStrings.preset,
                      icon: Icons.headphones_outlined,
                      value: activeHeadphoneId,
                      choices: [
                        SettingsChoice('', EqualizerStrings.custom),
                        for (final item in headphonePresets)
                          SettingsChoice(item.id, item.name),
                      ],
                      onChanged: (id) {
                        if (id.isEmpty) {
                          _guard(context, notifier.resetFlat);
                        } else {
                          _guard(context, () => notifier.applyPreset(id));
                        }
                      },
                    ),
                ],
              ),
            ),
            SettingsBlockTile(
              icon: Icons.volume_up_outlined,
              title: EqualizerStrings.preamp,
              hint: EqualizerStrings.preampHint,
              trailing: Text(
                _dbLabel(state.preampDb),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.accent,
                  fontFeatures: LekisText.tabularFigures,
                ),
              ),
              child: LekisSlider(
                key: const Key('equalizer-preamp-slider'),
                value: state.preampDb,
                min: equalizerMinGainDb,
                max: equalizerMaxGainDb,
                divisions: 48,
                label: _dbLabel(state.preampDb),
                onChanged: notifier.setPreamp,
                onChangeEnd: (_) => notifier.saveNow(),
              ),
            ),
          ],
        ),
        if (eqMode == EqEditorMode.graphic)
          SettingsSection(
            title: EqualizerStrings.bands,
            children: [
              SettingsBlockTile(
                icon: Icons.tune_rounded,
                title: EqualizerStrings.bandRange,
                hint: EqualizerStrings.bandsHint,
                trailing: TextButton.icon(
                  onPressed: state.isFlat
                      ? null
                      : () => _guard(context, notifier.resetFlat),
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: Text(EqualizerStrings.reset),
                ),
                child: SizedBox(
                  height: 246,
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (
                              var index = 0;
                              index < equalizerBandCount;
                              index++
                            )
                              _BandSlider(
                                index: index,
                                value: state.bandsDb[index],
                                onChanged: (value) =>
                                    notifier.setBand(index, value),
                                onChangeEnd: (_) => notifier.saveNow(),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          )
        else
          const PeqEditorSection(),
        DeviceEqProfileSection(eqState: state),
        SettingsGroup(
          children: [
            if (state.saveError != null)
              SettingsTile(
                icon: Icons.error_outline_rounded,
                title: EqualizerStrings.saveFailed,
                subtitle: Text(
                  describeCoreError(state.saveError!),
                  style: TextStyle(color: colors.danger),
                ),
              ),
            SettingsTile(
              icon: exclusive
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline_rounded,
              title: EqualizerStrings.sharedOnly,
              subtitle: Text(
                exclusive
                    ? EqualizerStrings.exclusiveActive
                    : EqualizerStrings.sharedOnlyHint,
                style: exclusive ? TextStyle(color: colors.danger) : null,
              ),
            ),
            SettingsTile(
              icon: Icons.science_outlined,
              title: EqualizerStrings.aboutPresets,
              subtitle: Text(EqualizerStrings.presetSource),
            ),
          ],
        ),
      ],
    );
  }
}

class _BandSlider extends StatelessWidget {
  const _BandSlider({
    required this.index,
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final int index;
  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final label = equalizerBandLabel(index);
    final active = value.abs() >= 0.05;
    return SizedBox(
      width: 64,
      // The band graph is a fixed-height drawing (dB readout + 172 dp fader +
      // frequency label). Cap the system text scale so the labels never push
      // the fader out of its box at the largest accessibility sizes.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Column(
          children: [
            SizedBox(
              height: 22,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.xs,
                    vertical: 1,
                  ),
                  decoration: active
                      ? BoxDecoration(
                          color: colors.accentSoft.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(LekisRadius.pill),
                        )
                      : null,
                  child: Text(
                    _dbLabel(value),
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: active ? colors.accent : colors.onSurfaceVariant,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 172,
              width: 40,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Subtle 0 dB centerline reference mark behind the fader.
                  IgnorePointer(
                    child: Container(
                      width: 18,
                      height: 1,
                      color: colors.outline.withValues(alpha: 0.6),
                    ),
                  ),
                  RotatedBox(
                    quarterTurns: 3,
                    child: LekisSlider(
                      key: Key('equalizer-band-$index'),
                      value: value,
                      min: equalizerMinGainDb,
                      max: equalizerMaxGainDb,
                      divisions: 48,
                      label: '$label Hz ${_dbLabel(value)}',
                      semanticFormatterCallback: (value) =>
                          '$label Hz ${_dbLabel(value)}',
                      onChanged: onChanged,
                      onChangeEnd: onChangeEnd,
                      trackHeight: LekisSliderGeometry.track,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: LekisSpacing.xs),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: theme.textTheme.labelSmall?.copyWith(
                color: active
                    ? theme.colorScheme.onSurface
                    : colors.onSurfaceVariant,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _dbLabel(double value) {
  final sign = value > 0.05 ? '+' : '';
  return '$sign${value.toStringAsFixed(1)} dB';
}

Future<void> _guard(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) {
      showFeatureSnack(
        context,
        '${EqualizerStrings.saveFailed}：${describeCoreError(e)}',
      );
    }
  }
}

const _kCrossfeedOnKey = 'playback.crossfeed.enabled';
const _kCrossfeedPresetKey = 'playback.crossfeed.preset';
const _kBalanceKey = 'playback.balance';
const _kDopKey = 'playback.dop_enabled';

enum _CrossfeedPreset {
  defaultBs2b('default', 700.0, 4.5),
  chuMoy('cmoy', 700.0, 6.0),
  janMeier('jmeier', 650.0, 9.5);

  const _CrossfeedPreset(this.id, this.cutoffHz, this.feedDb);
  final String id;
  final double cutoffHz;
  final double feedDb;

  static _CrossfeedPreset fromId(String? raw) =>
      values.firstWhere((p) => p.id == raw, orElse: () => defaultBs2b);
}

/// 发烧级音频输出 DSP 控制项（BS2B 耳机交叉馈送、左右声道平衡、DSD DoP 直出）。
class AudiophileDspTiles extends ConsumerStatefulWidget {
  const AudiophileDspTiles({super.key});

  @override
  ConsumerState<AudiophileDspTiles> createState() => _AudiophileDspTilesState();
}

class _AudiophileDspTilesState extends ConsumerState<AudiophileDspTiles> {
  bool _crossfeedOn = false;
  _CrossfeedPreset _preset = _CrossfeedPreset.defaultBs2b;
  double _balance = 0.0;
  bool _dopOn = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final res = await Future.wait([
        core.getSetting(key: _kCrossfeedOnKey),
        core.getSetting(key: _kCrossfeedPresetKey),
        core.getSetting(key: _kBalanceKey),
        core.getSetting(key: _kDopKey),
      ]);
      if (!mounted) return;
      final cfOn = res[0] == 'true';
      final preset = _CrossfeedPreset.fromId(res[1]);
      final bal = (double.tryParse((res[2] ?? '').trim()) ?? 0.0).clamp(
        -1.0,
        1.0,
      );
      final dop = res[3] == 'true';
      setState(() {
        _crossfeedOn = cfOn;
        _preset = preset;
        _balance = bal;
        _dopOn = dop;
      });
      core.setCrossfeed(
        enabled: cfOn,
        cutoffHz: preset.cutoffHz,
        feedDb: preset.feedDb,
      );
      core.setBalance(balance: bal);
      core.setDopEnabled(enabled: dop);
    } catch (_) {}
  }

  Future<void> _setCrossfeed(bool on, _CrossfeedPreset p) async {
    setState(() {
      _crossfeedOn = on;
      _preset = p;
    });
    try {
      core.setCrossfeed(enabled: on, cutoffHz: p.cutoffHz, feedDb: p.feedDb);
      await core.setSetting(key: _kCrossfeedOnKey, value: '$on');
      await core.setSetting(key: _kCrossfeedPresetKey, value: p.id);
    } catch (_) {}
  }

  Future<void> _setBalance(double v, {required bool persist}) async {
    final bal = v.abs() < 0.04 ? 0.0 : v.clamp(-1.0, 1.0);
    setState(() => _balance = bal);
    try {
      core.setBalance(balance: bal);
      if (persist) {
        await core.setSetting(key: _kBalanceKey, value: bal.toStringAsFixed(2));
      }
    } catch (_) {}
  }

  Future<void> _setDop(bool on) async {
    setState(() => _dopOn = on);
    try {
      core.setDopEnabled(enabled: on);
      await core.setSetting(key: _kDopKey, value: '$on');
    } catch (_) {}
  }

  String _balLabel(L10n l10n) {
    if (_balance.abs() < 0.04) {
      return l10n.pick('居中', 'Center', zhTw: '置中', ja: '中央');
    }
    final pct = (_balance.abs() * 100).round();
    return _balance < 0 ? 'L $pct%' : 'R $pct%';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final exclusive =
        ref.watch(playbackOutputProvider).mode == OutputModeDto.exclusive;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsSwitchTile(
          key: const ValueKey('audio.crossfeed'),
          icon: Icons.headphones_rounded,
          title: l10n.pick(
            '耳机交叉馈送 (BS2B)',
            'Headphone Crossfeed (BS2B)',
            zhTw: '耳機交叉饋送 (BS2B)',
            ja: 'クロスフィード (BS2B)',
          ),
          subtitle: l10n.pick(
            '模拟音箱自然声场减少听觉疲劳（独占模式自动旁路）',
            'Simulates natural speaker staging (bypassed in Exclusive mode)',
            zhTw: '模擬喇叭自然音場減少聽覺疲勞（獨佔模式自動略過）',
            ja: '自然な音場を再現し聴き疲れを軽減（排他モード時はバイパス）',
          ),
          value: _crossfeedOn,
          onChanged: (on) => _setCrossfeed(on, _preset),
        ),
        if (_crossfeedOn)
          SettingsDropdownTile<_CrossfeedPreset>(
            key: const ValueKey('audio.crossfeed-preset'),
            icon: Icons.tune_rounded,
            title: l10n.pick(
              '交叉馈送档位',
              'Crossfeed Profile',
              zhTw: '交叉饋送檔位',
              ja: 'クロスフィード設定',
            ),
            subtitle:
                '${_preset.cutoffHz.round()} Hz · ${_preset.feedDb.toStringAsFixed(1)} dB',
            value: _preset,
            choices: [
              for (final p in _CrossfeedPreset.values)
                SettingsChoice(p, switch (p) {
                  _CrossfeedPreset.defaultBs2b => l10n.pick(
                    '标准 BS2B (700Hz / 4.5dB)',
                    'Default BS2B (700Hz / 4.5dB)',
                    zhTw: '標準 BS2B (700Hz / 4.5dB)',
                    ja: '標準 BS2B (700Hz / 4.5dB)',
                  ),
                  _CrossfeedPreset.chuMoy => l10n.pick(
                    'Chu Moy 温和 (700Hz / 6.0dB)',
                    'Chu Moy Gentle (700Hz / 6.0dB)',
                    zhTw: 'Chu Moy 溫和 (700Hz / 6.0dB)',
                    ja: 'Chu Moy マイルド (700Hz / 6.0dB)',
                  ),
                  _CrossfeedPreset.janMeier => l10n.pick(
                    'Jan Meier 轻度 (650Hz / 9.5dB)',
                    'Jan Meier Subtle (650Hz / 9.5dB)',
                    zhTw: 'Jan Meier 輕度 (650Hz / 9.5dB)',
                    ja: 'Jan Meier ナチュラル (650Hz / 9.5dB)',
                  ),
                }),
            ],
            onChanged: (p) => _setCrossfeed(true, p),
          ),
        SettingsBlockTile(
          key: const ValueKey('audio.balance'),
          icon: Icons.balance_rounded,
          title: l10n.pick(
            '左右声道平衡',
            'Channel Balance (L/R)',
            zhTw: '左右聲道平衡',
            ja: '左右チャンネルバランス',
          ),
          hint: l10n.pick(
            '微调立体声左右声道增益（独占模式旁路）',
            'Fine-tune stereo L/R balance (bypassed in Exclusive mode)',
            zhTw: '微調立體聲左右聲道增益（獨佔模式略過）',
            ja: '左右の音量バランスを調整（排他モード時はバイパス）',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _balLabel(l10n),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: context.lekisColors.onSurfaceVariant,
                  fontFeatures: LekisText.tabularFigures,
                ),
              ),
              if (_balance.abs() >= 0.04)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: LekisSpacing.sm,
                    ),
                  ),
                  onPressed: () => _setBalance(0.0, persist: true),
                  child: Text(l10n.pick('归中', 'Center', zhTw: '歸中', ja: '中央')),
                ),
            ],
          ),
          child: LekisSlider(
            key: const ValueKey('audio.balance-slider'),
            value: _balance.clamp(-1.0, 1.0),
            min: -1.0,
            max: 1.0,
            divisions: 40,
            label: _balLabel(l10n),
            semanticLabel: l10n.pick(
              '左右声道平衡',
              'Channel Balance (L/R)',
              zhTw: '左右聲道平衡',
              ja: '左右チャンネルバランス',
            ),
            semanticFormatterCallback: (_) => _balLabel(l10n),
            onChanged: (v) => _setBalance(v, persist: false),
            onChangeEnd: (v) => _setBalance(v, persist: true),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('audio.dop'),
          icon: Icons.surround_sound_outlined,
          title: l10n.pick(
            'DSD over PCM (DoP) 直出',
            'DSD over PCM (DoP) Output',
            zhTw: 'DSD over PCM (DoP) 直出',
            ja: 'DSD over PCM (DoP) 出力',
          ),
          subtitle: exclusive
              ? l10n.pick(
                  '独占模式下以 0x05/0xFA 标记直传 DSD64/128 至外接 DAC',
                  'Packs native DSD64/128 with 0x05/0xFA markers for DoP DACs',
                  zhTw: '獨佔模式下以 0x05/0xFA 標記直傳 DSD64/128 至外接 DAC',
                  ja: '排他モードで DSD64/128 を DoP として対応 DAC へ直出力',
                )
              : l10n.pick(
                  '仅在独占比特完美模式生效；共享模式自动转高精度 PCM',
                  'Applies in Exclusive mode only; Shared mode decodes to PCM',
                  zhTw: '僅在獨佔位元完美模式生效；共用模式自動轉高精度 PCM',
                  ja: '排他モード専用。共有モードでは高精度 PCM に変換されます',
                ),
          value: _dopOn,
          onChanged: _setDop,
        ),
      ],
    );
  }
}
