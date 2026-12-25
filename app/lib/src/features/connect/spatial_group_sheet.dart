// 多设备空间声场编组配置面板。
//
// 复用 Lekis 的 [showLekisSheet] 玻璃面板体系：
//   - 预设切换（立体声 2.0 / 2.1 / 3.0 / 4.0 / 5.1 / 全屋同步 / 自由摆位）
//   - 交互式 2D 房间声场画布（拖动节点摆位、点击节点发定位测试音）
//   - 参与设备勾选、角色切换、单设备音量增益与毫秒级延迟校准 + 同步校准节拍音

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/dto.dart'
    show
        SpatialGroupModeDto,
        SpatialMemberConfigDto,
        SpatialPresetDto,
        SpatialRoleDto;
import '../../theme/theme.dart';
import '../../widgets/lekis_badge.dart';
import '../../widgets/lekis_glass_controls.dart';
import '../../widgets/lekis_slider.dart';
import 'connect_active.dart';
import 'connect_gateway.dart';
import 'connect_providers.dart';
import 'connect_strings.dart';
import 'connect_ui.dart';
import 'spatial_stage_canvas.dart';

part 'spatial_group_widgets.dart';

const String kSpatialLocalDeviceId = 'self';

/// 打开多设备空间声场配置面板。
Future<void> showSpatialGroupSheet(BuildContext context, WidgetRef ref) {
  return showLekisSheet<void>(
    context,
    heightFactor: 0.86,
    builder: (_) => const _SpatialGroupSheet(),
  );
}

class _DraftMember {
  const _DraftMember({
    required this.deviceId,
    required this.name,
    required this.isLocal,
    required this.role,
    required this.x,
    required this.y,
    this.gain = 1.0,
    this.delayMs = 0,
    this.muted = false,
  });

  final String deviceId;
  final String name;
  final bool isLocal;
  final SpatialRoleDto role;
  final double x;
  final double y;
  final double gain;
  final int delayMs;
  final bool muted;

  _DraftMember copyWith({
    String? name,
    SpatialRoleDto? role,
    double? x,
    double? y,
    double? gain,
    int? delayMs,
    bool? muted,
  }) => _DraftMember(
    deviceId: deviceId,
    name: name ?? this.name,
    isLocal: isLocal,
    role: role ?? this.role,
    x: x ?? this.x,
    y: y ?? this.y,
    gain: gain ?? this.gain,
    delayMs: delayMs ?? this.delayMs,
    muted: muted ?? this.muted,
  );

  SpatialMemberConfigDto toDto() => SpatialMemberConfigDto(
    deviceId: deviceId,
    role: role,
    x: x,
    y: y,
    gain: gain,
    delayMs: delayMs,
    muted: muted,
  );
}

/// 按声场预设自动给已选设备分配最佳声道角色与 2D 房间坐标。
List<_DraftMember> _applyPresetToMembers(
  SpatialPresetDto preset,
  List<_DraftMember> members,
) {
  if (members.isEmpty) return members;
  if (preset == SpatialPresetDto.custom) return members;
  if (preset == SpatialPresetDto.fullSync) {
    final count = members.length;
    return [
      for (var i = 0; i < count; i++)
        () {
          final angle = (2 * math.pi * i / count) - math.pi / 2;
          final radius = count == 1 ? 0.0 : 0.65;
          return members[i].copyWith(
            role: SpatialRoleDto.fullStereo,
            x: math.cos(angle) * radius,
            y: -math.sin(angle) * radius,
          );
        }(),
    ];
  }

  final slots = switch (preset) {
    SpatialPresetDto.stereoPair => const [
      (SpatialRoleDto.left, -0.72, 0.58),
      (SpatialRoleDto.right, 0.72, 0.58),
      (SpatialRoleDto.surroundLeft, -0.78, -0.56),
      (SpatialRoleDto.surroundRight, 0.78, -0.56),
    ],
    SpatialPresetDto.surround21 => const [
      (SpatialRoleDto.left, -0.72, 0.58),
      (SpatialRoleDto.right, 0.72, 0.58),
      (SpatialRoleDto.subwoofer, 0.0, 0.52),
      (SpatialRoleDto.surroundLeft, -0.78, -0.56),
      (SpatialRoleDto.surroundRight, 0.78, -0.56),
    ],
    SpatialPresetDto.surround30 => const [
      (SpatialRoleDto.left, -0.72, 0.58),
      (SpatialRoleDto.center, 0.0, 0.82),
      (SpatialRoleDto.right, 0.72, 0.58),
      (SpatialRoleDto.surroundLeft, -0.78, -0.56),
      (SpatialRoleDto.surroundRight, 0.78, -0.56),
    ],
    SpatialPresetDto.surround40 => const [
      (SpatialRoleDto.left, -0.72, 0.58),
      (SpatialRoleDto.right, 0.72, 0.58),
      (SpatialRoleDto.surroundLeft, -0.78, -0.56),
      (SpatialRoleDto.surroundRight, 0.78, -0.56),
      (SpatialRoleDto.center, 0.0, 0.82),
    ],
    SpatialPresetDto.surround51 => const [
      (SpatialRoleDto.left, -0.72, 0.58),
      (SpatialRoleDto.right, 0.72, 0.58),
      (SpatialRoleDto.center, 0.0, 0.82),
      (SpatialRoleDto.surroundLeft, -0.78, -0.56),
      (SpatialRoleDto.surroundRight, 0.78, -0.56),
      (SpatialRoleDto.subwoofer, 0.0, 0.45),
    ],
    SpatialPresetDto.fullSync || SpatialPresetDto.custom => const [],
  };

  return [
    for (var i = 0; i < members.length; i++)
      if (i < slots.length)
        members[i].copyWith(role: slots[i].$1, x: slots[i].$2, y: slots[i].$3)
      else
        () {
          // 超出标准声道数的额外设备沿圆周均匀分布为自由空间点。
          final angle = (2 * math.pi * i / members.length);
          return members[i].copyWith(
            role: SpatialRoleDto.customPosition,
            x: math.sin(angle) * 0.82,
            y: math.cos(angle) * 0.82,
          );
        }(),
  ];
}

(double, double) _defaultPosForRole(SpatialRoleDto role) => switch (role) {
  SpatialRoleDto.fullStereo => (0.0, 0.0),
  SpatialRoleDto.left => (-0.72, 0.58),
  SpatialRoleDto.right => (0.72, 0.58),
  SpatialRoleDto.center => (0.0, 0.82),
  SpatialRoleDto.subwoofer => (0.0, 0.50),
  SpatialRoleDto.surroundLeft => (-0.78, -0.56),
  SpatialRoleDto.surroundRight => (0.78, -0.56),
  SpatialRoleDto.customPosition => (0.0, 0.70),
};

class _SpatialGroupSheet extends ConsumerStatefulWidget {
  const _SpatialGroupSheet();

  @override
  ConsumerState<_SpatialGroupSheet> createState() => _SpatialGroupSheetState();
}

class _SpatialGroupSheetState extends ConsumerState<_SpatialGroupSheet> {
  late SpatialPresetDto _preset;
  late List<_DraftMember> _draft;
  String? _selectedId;
  bool _busy = false;
  Timer? _liveUpdateTimer;

  @override
  void initState() {
    super.initState();
    _initDraftFromState();
  }

  @override
  void dispose() {
    _liveUpdateTimer?.cancel();
    super.dispose();
  }

  void _initDraftFromState() {
    final connect = ref.read(connectProvider).value;
    final spatial = ref.read(spatialGroupProvider);
    final localName = (connect?.settings.deviceName ?? '').isEmpty
        ? ConnectStrings.thisDevice
        : connect!.settings.deviceName;

    if (spatial.mode == SpatialGroupModeDto.host &&
        spatial.members.isNotEmpty) {
      _preset = spatial.preset;
      _draft = [
        for (final m in spatial.members)
          _DraftMember(
            deviceId: m.deviceId,
            name: m.isLocal ? localName : m.name,
            isLocal: m.isLocal,
            role: m.role,
            x: m.x,
            y: m.y,
            gain: m.gain,
            delayMs: m.delayMs,
            muted: m.muted,
          ),
      ];
      _selectedId = _draft.first.deviceId;
      return;
    }

    // 默认预选本机 + 已配对在线的局域网设备（最多前 4 台），自动套用合适预设。
    final pairedOnline = [
      for (final d in connect?.sortedDevices ?? const <ConnectDeviceInfo>[])
        if (d.paired) d,
    ];
    final initial = <_DraftMember>[
      _DraftMember(
        deviceId: kSpatialLocalDeviceId,
        name: localName,
        isLocal: true,
        role: SpatialRoleDto.left,
        x: -0.72,
        y: 0.58,
      ),
      for (final d in pairedOnline.take(4))
        _DraftMember(
          deviceId: d.deviceId,
          name: d.name,
          isLocal: false,
          role: SpatialRoleDto.right,
          x: 0.72,
          y: 0.58,
        ),
    ];
    _preset = switch (initial.length) {
      <= 2 => SpatialPresetDto.stereoPair,
      3 => SpatialPresetDto.surround30,
      4 => SpatialPresetDto.surround40,
      _ => SpatialPresetDto.surround51,
    };
    _draft = _applyPresetToMembers(_preset, initial);
    _selectedId = _draft.first.deviceId;

    // 异步回填已保存的校准延迟。
    unawaited(_loadSavedCalibrations());
  }

  Future<void> _loadSavedCalibrations() async {
    final notifier = ref.read(connectProvider.notifier);
    final updated = <_DraftMember>[];
    var changed = false;
    for (final m in _draft) {
      try {
        final saved = await notifier.savedSpatialCalibration(m.deviceId);
        if (saved != m.delayMs) {
          changed = true;
          updated.add(m.copyWith(delayMs: saved));
        } else {
          updated.add(m);
        }
      } catch (_) {
        updated.add(m);
      }
    }
    if (changed && mounted) {
      setState(() => _draft = updated);
    }
  }

  bool get _isHostActive =>
      ref.read(spatialGroupProvider).mode == SpatialGroupModeDto.host;

  void _scheduleLiveUpdate() {
    if (!_isHostActive) return;
    _liveUpdateTimer?.cancel();
    _liveUpdateTimer = Timer(const Duration(milliseconds: 140), () {
      if (mounted && _isHostActive && _draft.isNotEmpty) {
        unawaited(_commitGroup(silent: true));
      }
    });
  }

  Future<void> _commitGroup({bool silent = false}) async {
    if (_draft.isEmpty) {
      if (!silent && mounted) {
        showConnectSnack(context, ConnectStrings.spatialNeedDevices);
      }
      return;
    }
    if (!silent) setState(() => _busy = true);
    try {
      // 开启空间声场时退出单设备遥控态，确保本机解码器负责播放与分发。
      ref.read(activeRemoteProvider.notifier).clear();
      await ref
          .read(connectProvider.notifier)
          .startSpatialGroup(
            members: [for (final m in _draft) m.toDto()],
            preset: _preset,
          );
    } catch (error) {
      if (mounted) {
        showConnectSnack(
          context,
          '${ConnectStrings.spatialFailed}：${connectErrorText(error)}',
        );
      }
    } finally {
      if (!silent && mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopGroup() async {
    setState(() => _busy = true);
    try {
      await ref.read(connectProvider.notifier).stopSpatialGroup();
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        showConnectSnack(
          context,
          '${ConnectStrings.spatialFailed}：${connectErrorText(error)}',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleDevice({
    required String deviceId,
    required String name,
    required bool isLocal,
    ConnectDeviceInfo? deviceInfo,
  }) async {
    final existingIdx = _draft.indexWhere((m) => m.deviceId == deviceId);
    if (existingIdx >= 0) {
      setState(() {
        _draft = [..._draft]..removeAt(existingIdx);
        if (_preset != SpatialPresetDto.custom) {
          _draft = _applyPresetToMembers(_preset, _draft);
        }
        if (_selectedId == deviceId) {
          _selectedId = _draft.firstOrNull?.deviceId;
        }
      });
      _scheduleLiveUpdate();
      return;
    }

    if (!isLocal && deviceInfo != null && !deviceInfo.paired) {
      final ok = await ensureConnectPaired(context, ref, deviceInfo);
      if (!ok || !mounted) return;
    }

    var savedDelay = 0;
    try {
      savedDelay = await ref
          .read(connectProvider.notifier)
          .savedSpatialCalibration(deviceId);
    } catch (_) {}
    if (!mounted) return;

    setState(() {
      final next = [
        ..._draft,
        _DraftMember(
          deviceId: deviceId,
          name: name,
          isLocal: isLocal,
          role: SpatialRoleDto.right,
          x: 0.72,
          y: 0.58,
          delayMs: savedDelay,
        ),
      ];
      _draft = _preset == SpatialPresetDto.custom
          ? next
          : _applyPresetToMembers(_preset, next);
      _selectedId = deviceId;
    });
    _scheduleLiveUpdate();
  }

  void _updateMember(
    String deviceId,
    _DraftMember Function(_DraftMember) transform, {
    bool livePush = true,
  }) {
    setState(() {
      _draft = [
        for (final m in _draft)
          if (m.deviceId == deviceId) transform(m) else m,
      ];
    });
    if (livePush) _scheduleLiveUpdate();
  }

  Future<void> _locate(String deviceId) async {
    try {
      await ref.read(connectProvider.notifier).locateSpatialDevice(deviceId);
    } catch (error) {
      if (mounted) {
        showConnectSnack(
          context,
          '${ConnectStrings.spatialFailed}：${connectErrorText(error)}',
        );
      }
    }
  }

  Future<void> _syncClick() async {
    try {
      await ref.read(connectProvider.notifier).triggerSpatialSyncClick();
      if (mounted) {
        showConnectSnack(context, ConnectStrings.spatialSyncClickHint);
      }
    } catch (error) {
      if (mounted) {
        showConnectSnack(
          context,
          '${ConnectStrings.spatialFailed}：${connectErrorText(error)}',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final connect = ref.watch(connectProvider).value;
    final spatial = ref.watch(spatialGroupProvider);
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    if (spatial.mode == SpatialGroupModeDto.member) {
      return _MemberActiveView(
        hostName: spatial.hostName ?? 'Lekis',
        role: spatial.localRole ?? SpatialRoleDto.fullStereo,
        nowPlayingTitle: spatial.nowPlayingTitle,
        busy: _busy,
        onLeave: _stopGroup,
      );
    }

    final localName = (connect?.settings.deviceName ?? '').isEmpty
        ? ConnectStrings.thisDevice
        : connect!.settings.deviceName;
    final lanDevices = connect?.sortedDevices ?? const <ConnectDeviceInfo>[];
    final statusById = {for (final m in spatial.members) m.deviceId: m};
    final isHost = spatial.mode == SpatialGroupModeDto.host;

    final stageNodes = [
      for (final m in _draft)
        SpatialStageNode(
          deviceId: m.deviceId,
          name: m.name,
          role: m.role,
          x: m.x,
          y: m.y,
          isLocal: m.isLocal,
          connected: m.isLocal || (statusById[m.deviceId]?.connected ?? false),
          muted: m.muted,
          rttMs: statusById[m.deviceId]?.rttMs,
        ),
    ];

    return Column(
      key: const ValueKey('spatial.sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.lg,
            0,
            LekisSpacing.md,
            LekisSpacing.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            ConnectStrings.spatialTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: LekisSpacing.xs),
                        LekisBadge(
                          key: const ValueKey('spatial.beta-badge'),
                          label: ConnectStrings.spatialBetaBadge,
                          variant: LekisBadgeVariant.accent,
                          shape: LekisBadgeShape.pill,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(ConnectStrings.spatialBetaNotice, style: mutedStyle),
                  ],
                ),
              ),
              if (isHost)
                IconButton(
                  key: const ValueKey('spatial.sync-click'),
                  tooltip: ConnectStrings.spatialSyncClick,
                  icon: const Icon(Icons.graphic_eq_rounded),
                  onPressed: _syncClick,
                ),
            ],
          ),
        ),
        // 声场预设条
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.lg),
            children: [
              for (final preset in SpatialPresetDto.values)
                Padding(
                  padding: const EdgeInsets.only(right: LekisSpacing.xs),
                  child: LekisChoiceChip(
                    key: ValueKey('spatial.preset.${preset.name}'),
                    label: ConnectStrings.spatialPresetLabel(preset),
                    selected: _preset == preset,
                    onSelected: (_) {
                      setState(() {
                        _preset = preset;
                        _draft = _applyPresetToMembers(preset, _draft);
                      });
                      _scheduleLiveUpdate();
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: LekisSpacing.sm),
        // 主滚动内容：2D 舞台 + 设备与微调列表
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              LekisSpacing.lg,
              0,
              LekisSpacing.lg,
              LekisSpacing.md,
            ),
            children: [
              SpatialStageCanvas(
                nodes: stageNodes,
                selectedId: _selectedId,
                onSelect: (id) {
                  setState(() => _selectedId = id);
                  unawaited(_locate(id));
                },
                onMove: (id, x, y) {
                  setState(() {
                    _preset = SpatialPresetDto.custom;
                    _draft = [
                      for (final m in _draft)
                        if (m.deviceId == id)
                          m.copyWith(
                            role: SpatialRoleDto.customPosition,
                            x: x,
                            y: y,
                          )
                        else
                          m,
                    ];
                    _selectedId = id;
                  });
                },
                onMoveEnd: _scheduleLiveUpdate,
              ),
              const SizedBox(height: LekisSpacing.md),
              Text(
                ConnectStrings.spatialDevicesHeader,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.accent,
                ),
              ),
              const SizedBox(height: LekisSpacing.xs),
              _DeviceTuningCard(
                deviceId: kSpatialLocalDeviceId,
                title: '$localName（${ConnectStrings.thisDevice}）',
                isLocal: true,
                paired: true,
                member: _draft
                    .where((m) => m.deviceId == kSpatialLocalDeviceId)
                    .firstOrNull,
                status: statusById[kSpatialLocalDeviceId],
                expanded: _selectedId == kSpatialLocalDeviceId,
                onToggleInclude: () => _toggleDevice(
                  deviceId: kSpatialLocalDeviceId,
                  name: localName,
                  isLocal: true,
                ),
                onSelectExpand: () =>
                    setState(() => _selectedId = kSpatialLocalDeviceId),
                onLocate: () => _locate(kSpatialLocalDeviceId),
                onRoleChanged: (role) {
                  final pos = _defaultPosForRole(role);
                  _updateMember(
                    kSpatialLocalDeviceId,
                    (m) => m.copyWith(role: role, x: pos.$1, y: pos.$2),
                  );
                },
                onGainChanged: (g) => _updateMember(
                  kSpatialLocalDeviceId,
                  (m) => m.copyWith(gain: g),
                ),
                onDelayChanged: (d) => _updateMember(
                  kSpatialLocalDeviceId,
                  (m) => m.copyWith(delayMs: d),
                ),
                onToggleMute: () => _updateMember(
                  kSpatialLocalDeviceId,
                  (m) => m.copyWith(muted: !m.muted),
                ),
              ),
              for (final device in lanDevices)
                _DeviceTuningCard(
                  deviceId: device.deviceId,
                  title: device.name,
                  isLocal: false,
                  paired: device.paired,
                  member: _draft
                      .where((m) => m.deviceId == device.deviceId)
                      .firstOrNull,
                  status: statusById[device.deviceId],
                  expanded: _selectedId == device.deviceId,
                  onToggleInclude: () => _toggleDevice(
                    deviceId: device.deviceId,
                    name: device.name,
                    isLocal: false,
                    deviceInfo: device,
                  ),
                  onSelectExpand: () =>
                      setState(() => _selectedId = device.deviceId),
                  onLocate: () => _locate(device.deviceId),
                  onRoleChanged: (role) {
                    final pos = _defaultPosForRole(role);
                    _updateMember(
                      device.deviceId,
                      (m) => m.copyWith(role: role, x: pos.$1, y: pos.$2),
                    );
                  },
                  onGainChanged: (g) => _updateMember(
                    device.deviceId,
                    (m) => m.copyWith(gain: g),
                  ),
                  onDelayChanged: (d) => _updateMember(
                    device.deviceId,
                    (m) => m.copyWith(delayMs: d),
                  ),
                  onToggleMute: () => _updateMember(
                    device.deviceId,
                    (m) => m.copyWith(muted: !m.muted),
                  ),
                ),
              if (lanDevices.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: LekisSpacing.sm),
                  child: Text(
                    ConnectStrings.spatialEmptyHint,
                    style: mutedStyle,
                  ),
                ),
            ],
          ),
        ),
        // 底部操作栏
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              LekisSpacing.lg,
              LekisSpacing.xs,
              LekisSpacing.lg,
              LekisSpacing.md,
            ),
            child: Row(
              children: [
                if (isHost) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('spatial.stop-button'),
                      onPressed: _busy ? null : _stopGroup,
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: Text(ConnectStrings.spatialDisband),
                    ),
                  ),
                  const SizedBox(width: LekisSpacing.sm),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('spatial.apply-button'),
                      onPressed: _busy || _draft.isEmpty
                          ? null
                          : () => _commitGroup(),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(ConnectStrings.spatialApply),
                    ),
                  ),
                ] else
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('spatial.start-button'),
                      onPressed: _busy || _draft.isEmpty
                          ? null
                          : () => _commitGroup(),
                      icon: const Icon(Icons.surround_sound_rounded, size: 18),
                      label: Text(
                        ConnectStrings.spatialStartWithCount(_draft.length),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
