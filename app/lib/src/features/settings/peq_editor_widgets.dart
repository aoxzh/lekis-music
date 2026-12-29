// 参数均衡器（PEQ）编辑组件、AutoEQ 导入弹层与按输出设备 EQ 配置选择器。

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import '../../theme/theme.dart';
import '../../widgets/adaptive_panel.dart';
import '../../widgets/lekis_glass_controls.dart';
import 'equalizer_providers.dart';
import 'peq_models.dart';
import 'settings_providers.dart';
import 'widgets/settings_widgets.dart';

export 'peq_models.dart';

/// 图形 10 段 / 参数均衡（PEQ）切换栏。
class EqModeSwitchTile extends ConsumerWidget {
  const EqModeSwitchTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mode = ref.watch(peqConfigProvider.select((c) => c.mode));
    return SettingsBlockTile(
      key: const ValueKey('equalizer.mode-switch'),
      icon: Icons.tune_rounded,
      title: l10n.pick(
        '均衡器模式',
        'Equalizer Mode',
        zhTw: '等化器模式',
        ja: 'イコライザーモード',
      ),
      hint: l10n.pick(
        '切换经典 10 段图形均衡或专业参数均衡（支持 AutoEQ 导入）',
        'Switch between 10-band graphic EQ and parametric EQ (with AutoEQ import)',
        zhTw: '切換經典 10 段圖形等化或專業參數等化（支援 AutoEQ 匯入）',
        ja: '10 バンドグラフィック EQ とパラメトリック EQ（AutoEQ 読込対応）を切替',
      ),
      child: LekisSegmentedControl<EqEditorMode>(
        segments: [
          LekisSegmentItem(
            value: EqEditorMode.graphic,
            label: l10n.pick(
              '10 段图形',
              '10-Band Graphic',
              zhTw: '10 段圖形',
              ja: '10 バンド',
            ),
          ),
          LekisSegmentItem(
            value: EqEditorMode.parametric,
            label: l10n.pick(
              '参数均衡 (PEQ)',
              'Parametric (PEQ)',
              zhTw: '參數等化 (PEQ)',
              ja: 'パラメトリック',
            ),
          ),
        ],
        selected: mode,
        onSelected: (next) => unawaited(() async {
          final container = ProviderScope.containerOf(context, listen: false);
          await container.read(peqConfigProvider.notifier).setMode(next);
          // GEQ 与 PEQ 互斥：切到 PEQ 时关闭核心 GEQ，切回图形时关闭 PEQ。
          await container.read(equalizerProvider.notifier).syncModeToCore();
        }()),
      ),
    );
  }
}

/// 按输出设备绑定 EQ 配置栏。
class DeviceEqProfileSection extends ConsumerWidget {
  const DeviceEqProfileSection({super.key, required this.eqState});

  final EqualizerState eqState;

  static const String _defaultDeviceKey = '__system_default__';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final output = ref.watch(playbackOutputProvider);
    final profiles = ref.watch(deviceEqProfilesProvider);
    final peq = ref.watch(peqConfigProvider);
    final currentId = output.selectedDeviceId ?? _defaultDeviceKey;
    final currentName =
        output.effectiveDevice?.name ??
        l10n.pick(
          '系统默认输出',
          'System Default Output',
          zhTw: '系統預設輸出',
          ja: 'システム既定出力',
        );
    final saved = profiles[currentId];

    return SettingsSection(
      title: l10n.pick(
        '按输出设备配置',
        'Per-Output-Device Profiles',
        zhTw: '依輸出裝置配置',
        ja: '出力デバイス別プロファイル',
      ),
      children: [
        SettingsBlockTile(
          key: const ValueKey('equalizer.device-profiles'),
          icon: Icons.speaker_group_outlined,
          title: currentName,
          hint: saved == null
              ? l10n.pick(
                  '尚未为此输出设备保存专属 EQ 配置',
                  'No dedicated EQ profile saved for this output device yet',
                  zhTw: '尚未為此輸出裝置儲存專屬 EQ 配置',
                  ja: 'この出力デバイス専用の EQ プロファイルはまだ保存されていません',
                )
              : l10n.pick(
                  '已保存专属配置（${saved.mode == EqEditorMode.parametric ? 'PEQ ${saved.peqBands.length} 段' : '10 段图形'}，前级 ${saved.preampDb.toStringAsFixed(1)} dB）',
                  'Saved profile (${saved.mode == EqEditorMode.parametric ? 'PEQ ${saved.peqBands.length} bands' : '10-band graphic'}, preamp ${saved.preampDb.toStringAsFixed(1)} dB)',
                  zhTw:
                      '已儲存專屬配置（${saved.mode == EqEditorMode.parametric ? 'PEQ ${saved.peqBands.length} 段' : '10 段圖形'}，前級 ${saved.preampDb.toStringAsFixed(1)} dB）',
                  ja: '保存済みプロファイル（${saved.mode == EqEditorMode.parametric ? 'PEQ ${saved.peqBands.length} バンド' : '10 バンド'}、プリアンプ ${saved.preampDb.toStringAsFixed(1)} dB）',
                ),
          child: Wrap(
            spacing: LekisSpacing.sm,
            runSpacing: LekisSpacing.xs,
            children: [
              FilledButton.tonalIcon(
                icon: const Icon(Icons.save_outlined, size: 18),
                onPressed: () {
                  final container = ProviderScope.containerOf(
                    context,
                    listen: false,
                  );
                  final profile = DeviceEqProfile(
                    deviceId: currentId,
                    deviceName: currentName,
                    mode: peq.mode,
                    preampDb: eqState.preampDb,
                    graphicBandsDb: eqState.bandsDb,
                    peqBands: peq.bands,
                    presetId: eqState.presetId,
                  );
                  unawaited(() async {
                    await container
                        .read(deviceEqProfilesProvider.notifier)
                        .saveProfile(profile);
                    await saveDeviceEqProfileToCore(
                      profile,
                      eqEnabled: eqState.enabled,
                    );
                  }());
                },
                label: Text(
                  l10n.pick(
                    '保存到当前设备',
                    'Save for Device',
                    zhTw: '儲存到目前裝置',
                    ja: '現在のデバイスに保存',
                  ),
                ),
              ),
              if (saved != null) ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.download_done_rounded, size: 18),
                  onPressed: () async {
                    final container = ProviderScope.containerOf(
                      context,
                      listen: false,
                    );
                    final eqNotifier = container.read(
                      equalizerProvider.notifier,
                    );
                    eqNotifier.setPreamp(saved.preampDb);
                    for (var i = 0; i < equalizerBandCount; i++) {
                      eqNotifier.setBand(i, saved.graphicBandsDb[i]);
                    }
                    await container
                        .read(peqConfigProvider.notifier)
                        .setMode(saved.mode);
                    if (saved.peqBands.isNotEmpty) {
                      await container
                          .read(peqConfigProvider.notifier)
                          .setBands(saved.peqBands, preampDb: saved.preampDb);
                    }
                    await eqNotifier.syncModeToCore();
                    await applyDeviceEqProfileInCore(output.selectedDeviceId);
                  },
                  label: Text(
                    l10n.pick(
                      '载入此设备配置',
                      'Load Profile',
                      zhTw: '載入此裝置配置',
                      ja: 'プロファイル読込',
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    final container = ProviderScope.containerOf(
                      context,
                      listen: false,
                    );
                    unawaited(() async {
                      await container
                          .read(deviceEqProfilesProvider.notifier)
                          .removeProfile(currentId);
                      await removeDeviceEqProfileFromCore(currentId);
                    }());
                  },
                  child: Text(l10n.pick('删除', 'Delete', zhTw: '刪除', ja: '削除')),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// 参数均衡器编辑面板（频响曲线预览 + AutoEQ `.txt` 导入 + 可编辑频段列表）。
class PeqEditorSection extends ConsumerWidget {
  const PeqEditorSection({super.key});

  Future<void> _openAutoEqImport(BuildContext context, WidgetRef ref) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final imported =
        await showLekisPanel<({String rawText, AutoEqParseResult parsed})>(
          context,
          builder: (_) => const _AutoEqImportPanel(),
        );
    if (imported == null || !imported.parsed.isValid) return;

    final profileName = 'AutoEQ (${imported.parsed.bands.length} bands)';
    await container
        .read(equalizerProvider.notifier)
        .applyAutoEqImport(
          rawText: imported.rawText,
          parsed: imported.parsed,
          profileName: profileName,
        );
  }

  Future<void> _editBand(
    BuildContext context,
    WidgetRef ref,
    int index,
    PeqBand band,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final updated = await showLekisPanel<PeqBand>(
      context,
      builder: (_) => _PeqBandEditPanel(band: band),
    );
    if (updated != null) {
      await container
          .read(peqConfigProvider.notifier)
          .updateBand(index, updated);
      await container.read(equalizerProvider.notifier).syncModeToCore();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final peq = ref.watch(peqConfigProvider);

    return SettingsSection(
      title: l10n.pick(
        '参数均衡器 (PEQ) 与 AutoEQ',
        'Parametric EQ & AutoEQ',
        zhTw: '參數等化器 (PEQ) 與 AutoEQ',
        ja: 'パラメトリック EQ・AutoEQ',
      ),
      children: [
        SettingsBlockTile(
          key: const ValueKey('equalizer.peq-curve'),
          icon: Icons.show_chart_rounded,
          title:
              peq.profileName ??
              l10n.pick(
                '频响曲线预览（${peq.bands.length} 段）',
                'Frequency Response (${peq.bands.length} bands)',
                zhTw: '頻響曲線預覽（${peq.bands.length} 段）',
                ja: '周波数特性プレビュー（${peq.bands.length} バンド）',
              ),
          hint: l10n.pick(
            '导入 AutoEQ ParametricEQ.txt 或点击下方频段微调频率 / 增益 / Q 值',
            'Import an AutoEQ ParametricEQ.txt file or tap any band below to edit Freq / Gain / Q',
            zhTw: '匯入 AutoEQ ParametricEQ.txt 或點擊下方頻段微調頻率 / 增益 / Q 值',
            ja: 'AutoEQ ParametricEQ.txt を読み込むか、下のバンドをタップして周波数・ゲイン・Q 値を調整',
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 112,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceVariant.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(LekisRadius.md),
                    border: Border.all(
                      color: colors.outline.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(LekisSpacing.sm),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _PeqResponseCurvePainter(
                          bands: peq.bands,
                          accent: colors.accent,
                          gridColor: colors.outline.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: LekisSpacing.sm),
              Wrap(
                spacing: LekisSpacing.sm,
                runSpacing: LekisSpacing.xs,
                children: [
                  FilledButton.tonalIcon(
                    key: const ValueKey('equalizer.autoeq-import'),
                    icon: const Icon(Icons.file_open_outlined, size: 18),
                    onPressed: () => _openAutoEqImport(context, ref),
                    label: Text(
                      l10n.pick(
                        '导入 AutoEQ (.txt)',
                        'Import AutoEQ (.txt)',
                        zhTw: '匯入 AutoEQ (.txt)',
                        ja: 'AutoEQ (.txt) を読込',
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 18),
                    onPressed: peq.bands.length >= 16
                        ? null
                        : () {
                            final container = ProviderScope.containerOf(
                              context,
                              listen: false,
                            );
                            unawaited(() async {
                              await container
                                  .read(peqConfigProvider.notifier)
                                  .addBand();
                              await container
                                  .read(equalizerProvider.notifier)
                                  .syncModeToCore();
                            }());
                          },
                    label: Text(
                      l10n.pick('添加频段', 'Add Band', zhTw: '新增頻段', ja: 'バンド追加'),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final container = ProviderScope.containerOf(
                        context,
                        listen: false,
                      );
                      unawaited(() async {
                        await container
                            .read(peqConfigProvider.notifier)
                            .resetFlat();
                        await container
                            .read(equalizerProvider.notifier)
                            .syncModeToCore();
                      }());
                    },
                    child: Text(
                      l10n.pick(
                        '重置平直',
                        'Reset Flat',
                        zhTw: '重設平直',
                        ja: 'フラットに戻す',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        for (var i = 0; i < peq.bands.length; i++)
          ListTile(
            dense: true,
            leading: Checkbox(
              value: peq.bands[i].enabled,
              onChanged: (v) {
                final container = ProviderScope.containerOf(
                  context,
                  listen: false,
                );
                final updated = peq.bands[i].copyWith(enabled: v ?? true);
                unawaited(() async {
                  await container
                      .read(peqConfigProvider.notifier)
                      .updateBand(i, updated);
                  await container
                      .read(equalizerProvider.notifier)
                      .syncModeToCore();
                }());
              },
            ),
            title: Text(
              '${peq.bands[i].type.code} · ${peq.bands[i].freqHz.round()} Hz',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
            subtitle: Text(
              '${peq.bands[i].gainDb >= 0 ? '+' : ''}${peq.bands[i].gainDb.toStringAsFixed(1)} dB · Q ${peq.bands[i].q.toStringAsFixed(2)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: l10n.pick(
                    '编辑频段',
                    'Edit band',
                    zhTw: '編輯頻段',
                    ja: 'バンドを編集',
                  ),
                  onPressed: () => _editBand(context, ref, i, peq.bands[i]),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                IconButton(
                  tooltip: l10n.pick(
                    '删除频段',
                    'Remove band',
                    zhTw: '刪除頻段',
                    ja: 'バンドを削除',
                  ),
                  onPressed: peq.bands.length <= 1
                      ? null
                      : () {
                          final container = ProviderScope.containerOf(
                            context,
                            listen: false,
                          );
                          unawaited(() async {
                            await container
                                .read(peqConfigProvider.notifier)
                                .removeBand(i);
                            await container
                                .read(equalizerProvider.notifier)
                                .syncModeToCore();
                          }());
                        },
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                ),
              ],
            ),
            onTap: () => _editBand(context, ref, i, peq.bands[i]),
          ),
      ],
    );
  }
}

class _AutoEqImportPanel extends StatefulWidget {
  const _AutoEqImportPanel();

  @override
  State<_AutoEqImportPanel> createState() => _AutoEqImportPanelState();
}

class _AutoEqImportPanelState extends State<_AutoEqImportPanel> {
  final TextEditingController _controller = TextEditingController();
  AutoEqParseResult? _parsed;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _reparse(String text) {
    setState(() => _parsed = parseAutoEqText(text));
  }

  Future<void> _pickFile() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['txt'],
      );
      if (picked.isEmpty || !mounted) return;
      final path = picked.single.path;
      if (path != null && path.isNotEmpty) {
        final content = await File(path).readAsString();
        if (!mounted) return;
        _controller.text = content;
        _reparse(content);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final parsed = _parsed;

    return LekisPanel(
      title: l10n.pick(
        '导入 AutoEQ ParametricEQ.txt',
        'Import AutoEQ ParametricEQ.txt',
        zhTw: '匯入 AutoEQ ParametricEQ.txt',
        ja: 'AutoEQ ParametricEQ.txt をインポート',
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              onPressed: _pickFile,
              label: Text(
                l10n.pick(
                  '选择 .txt 文件',
                  'Choose .txt File',
                  zhTw: '選擇 .txt 檔案',
                  ja: '.txt ファイルを選択',
                ),
              ),
            ),
          ),
          const SizedBox(height: LekisSpacing.sm),
          TextField(
            controller: _controller,
            minLines: 6,
            maxLines: 10,
            style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
            decoration: InputDecoration(
              labelText: l10n.pick(
                '或直接粘贴 AutoEQ 参数文本',
                'Or paste AutoEQ ParametricEQ text',
                zhTw: '或直接貼上 AutoEQ 參數文字',
                ja: 'または AutoEQ テキストを直接貼り付け',
              ),
              hintText: 'Preamp: -6.2 dB\nFilter 1: ON LSC Fc 105 Hz Gain 2.4 dB Q 0.70\nFilter 2: ON PK Fc 1000 Hz Gain -1.8 dB Q 1.41',
              alignLabelWithHint: true,
            ),
            onChanged: _reparse,
          ),
          if (parsed != null) ...[
            const SizedBox(height: LekisSpacing.sm),
            Text(
              parsed.isValid
                  ? l10n.pick(
                      '解析成功：前级 ${parsed.preampDb.toStringAsFixed(1)} dB，共 ${parsed.bands.length} 个滤波频段',
                      'Parsed: Preamp ${parsed.preampDb.toStringAsFixed(1)} dB, ${parsed.bands.length} filter bands',
                      zhTw:
                          '解析成功：前級 ${parsed.preampDb.toStringAsFixed(1)} dB，共 ${parsed.bands.length} 個濾波頻段',
                      ja: '解析完了：プリアンプ ${parsed.preampDb.toStringAsFixed(1)} dB、${parsed.bands.length} バンド',
                    )
                  : l10n.pick(
                      '未识别到有效 Filter 频段，请检查格式',
                      'No valid Filter bands detected; please check the format',
                      zhTw: '未識別到有效 Filter 頻段，請檢查格式',
                      ja: '有効な Filter バンドが見つかりませんでした',
                    ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: parsed.isValid ? colors.accent : colors.danger,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
        ),
        FilledButton(
          onPressed: parsed != null && parsed.isValid
              ? () =>
                    Navigator.of(context)
                        .pop((rawText: _controller.text, parsed: parsed))
              : null,
          child: Text(
            l10n.pick('导入并应用', 'Import & Apply', zhTw: '匯入並套用', ja: '読込して適用'),
          ),
        ),
      ],
    );
  }
}

class _PeqBandEditPanel extends StatefulWidget {
  const _PeqBandEditPanel({required this.band});

  final PeqBand band;

  @override
  State<_PeqBandEditPanel> createState() => _PeqBandEditPanelState();
}

class _PeqBandEditPanelState extends State<_PeqBandEditPanel> {
  late PeqFilterType _type = widget.band.type;
  late final TextEditingController _freq = TextEditingController(
    text: widget.band.freqHz.round().toString(),
  );
  late final TextEditingController _gain = TextEditingController(
    text: widget.band.gainDb.toStringAsFixed(1),
  );
  late final TextEditingController _q = TextEditingController(
    text: widget.band.q.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _freq.dispose();
    _gain.dispose();
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LekisPanel(
      title: l10n.pick(
        '编辑参数频段',
        'Edit Parametric Band',
        zhTw: '編輯參數頻段',
        ja: 'パラメトリックバンド編集',
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<PeqFilterType>(
            initialValue: _type,
            decoration: InputDecoration(
              labelText: l10n.pick(
                '滤波器类型',
                'Filter Type',
                zhTw: '濾波器類型',
                ja: 'フィルター種別',
              ),
            ),
            items: [
              for (final t in PeqFilterType.values)
                DropdownMenuItem(value: t, child: Text(t.label(l10n))),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _type = v);
            },
          ),
          const SizedBox(height: LekisSpacing.sm),
          TextField(
            controller: _freq,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.pick(
                '中心频率 (20–20000 Hz)',
                'Frequency (20–20000 Hz)',
                zhTw: '中心頻率 (20–20000 Hz)',
                ja: '中心周波数 (20–20000 Hz)',
              ),
            ),
          ),
          const SizedBox(height: LekisSpacing.sm),
          TextField(
            controller: _gain,
            keyboardType: const TextInputType.numberWithOptions(
              signed: true,
              decimal: true,
            ),
            decoration: InputDecoration(
              labelText: l10n.pick(
                '增益 (-18 ~ +18 dB)',
                'Gain (-18 to +18 dB)',
                zhTw: '增益 (-18 ~ +18 dB)',
                ja: 'ゲイン (-18 〜 +18 dB)',
              ),
            ),
          ),
          const SizedBox(height: LekisSpacing.sm),
          TextField(
            controller: _q,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: l10n.pick(
                'Q 值 / 品质因数 (0.1–18.0)',
                'Q Factor (0.1–18.0)',
                zhTw: 'Q 值 / 品質因數 (0.1–18.0)',
                ja: 'Q 値 (0.1–18.0)',
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
        ),
        FilledButton(
          onPressed: () {
            final f = double.tryParse(_freq.text.trim()) ?? widget.band.freqHz;
            final g = double.tryParse(_gain.text.trim()) ?? widget.band.gainDb;
            final q = double.tryParse(_q.text.trim()) ?? widget.band.q;
            Navigator.of(context).pop(
              widget.band.copyWith(type: _type, freqHz: f, gainDb: g, q: q),
            );
          },
          child: Text(l10n.pick('保存', 'Save', zhTw: '儲存', ja: '保存')),
        ),
      ],
    );
  }
}

class _PeqResponseCurvePainter extends CustomPainter {
  const _PeqResponseCurvePainter({
    required this.bands,
    required this.accent,
    required this.gridColor,
  });

  final List<PeqBand> bands;
  final Color accent;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final midY = size.height / 2;
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;
    final zeroPaint = Paint()
      ..color = gridColor.withValues(alpha: (gridColor.a * 1.4).clamp(0.0, 1.0))
      ..strokeWidth = 1.0;

    // Horizontal gain reference gridlines (+7 dB, 0 dB, -7 dB).
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), zeroPaint);
    canvas.drawLine(
      Offset(0, midY * 0.5),
      Offset(size.width, midY * 0.5),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, midY * 1.5),
      Offset(size.width, midY * 1.5),
      gridPaint,
    );

    const steps = 64;
    final minLog = math.log(20.0);
    final maxLog = math.log(20000.0);
    final logSpan = maxLog - minLog;

    // Subtle logarithmic frequency reference dividers (100 Hz, 1 kHz, 10 kHz).
    for (final refHz in const [100.0, 1000.0, 10000.0]) {
      final rx = ((math.log(refHz) - minLog) / logSpan) * size.width;
      canvas.drawLine(Offset(rx, 0), Offset(rx, size.height), gridPaint);
    }

    final strokePath = Path();
    final fillPath = Path()..moveTo(0, midY);
    for (var i = 0; i <= steps; i++) {
      final frac = i / steps;
      final hz = math.exp(minLog + logSpan * frac);
      final totalDb = bands
          .fold<double>(0.0, (sum, b) => sum + evaluatePeqBandDb(b, hz))
          .clamp(-14.0, 14.0);
      final x = frac * size.width;
      final y = midY - (totalDb / 14.0) * (midY - 6.0);
      if (i == 0) {
        strokePath.moveTo(x, y);
        fillPath.lineTo(x, y);
      } else {
        strokePath.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath
      ..lineTo(size.width, midY)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.24),
            accent.withValues(alpha: 0.04),
            accent.withValues(alpha: 0.20),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      strokePath,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Highlight enabled PEQ band nodes along the response curve.
    final haloPaint = Paint()..color = accent.withValues(alpha: 0.28);
    final dotPaint = Paint()..color = accent;
    for (final band in bands) {
      if (!band.enabled) continue;
      final clampedHz = band.freqHz.clamp(20.0, 20000.0);
      final frac = (math.log(clampedHz) - minLog) / logSpan;
      final totalDb = bands
          .fold<double>(0.0, (sum, b) => sum + evaluatePeqBandDb(b, clampedHz))
          .clamp(-14.0, 14.0);
      final cx = frac * size.width;
      final cy = midY - (totalDb / 14.0) * (midY - 6.0);
      canvas.drawCircle(Offset(cx, cy), 5.0, haloPaint);
      canvas.drawCircle(Offset(cx, cy), 2.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(_PeqResponseCurvePainter old) =>
      old.bands != bands || old.accent != accent || old.gridColor != gridColor;
}
