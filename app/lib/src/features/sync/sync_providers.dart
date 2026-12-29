// 多设备同步状态与操作（SYN-*）。
//
// 核心已经有 `sync_now(source_id)` 和 `CoreEvent::SyncStatus`；这里通过可替换的
// [SyncGateway] 把它们接到界面，方便 widget 测试不碰真实 FFI。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_events.dart';
import '../../l10n/app_l10n.dart';
import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../library/library_actions.dart';
import '../library/library_providers.dart';
import '../player/player_providers.dart';
import 'sync_strings.dart';

/// 同步设置键名（保存在核心设置表里）。
abstract final class SyncSettingKeys {
  static const sourceId = 'sync.source_id';
  static const autoOnLaunch = 'sync.auto_on_launch';
  static const lastSummary = 'sync.last_summary';
  static const httpUrl = 'sync.http_url';
  static const httpToken = 'sync.http_token';
}

/// 将 [SyncReportDto] 格式化为清晰易懂的用户反馈文案（避免只读共享或单设备无远端日志时显示 “0, 0, 0”）。
String formatSyncReport(SyncReportDto report, {bool isHttp = false}) {
  final arb = L10n.arb;
  final pushed = report.pushed.toInt();
  final pulled = report.pulled.toInt();
  final applied = report.applied.toInt();
  final pending = report.pendingOutbox.toInt();
  final remoteDevices = report.remoteDevices;

  if (report.pushSkippedReadOnly) {
    if (pulled > 0 || applied > 0) {
      return pending > 0
          ? arb.syncReportReadOnlyPulledPending(pulled, applied, pending)
          : arb.syncReportReadOnlyPulled(pulled, applied);
    }
    if (remoteDevices == 0) {
      return pending > 0
          ? arb.syncReportReadOnlyNoRemoteLogs(pending)
          : arb.syncReportReadOnlyNoRemoteLogsClean;
    }
    return pending > 0
        ? arb.syncReportReadOnlyUpToDate(pending)
        : arb.syncReportReadOnlyUpToDateClean;
  }

  if (pushed == 0 && pulled == 0 && applied == 0) {
    if (!isHttp && remoteDevices == 0) {
      return arb.syncReportNoRemoteLogs;
    }
    return arb.syncReportUpToDate;
  }

  return SyncStrings.report(pushed, pulled, applied);
}

/// 生成带时间戳的同步历史摘要（写入 `sync.last_summary`）。
String formatSyncSummary(
  String stamp,
  SyncReportDto report, {
  bool isHttp = false,
}) {
  final pushed = report.pushed.toInt();
  final pulled = report.pulled.toInt();
  final applied = report.applied.toInt();
  if (!report.pushSkippedReadOnly &&
      (pushed > 0 || pulled > 0 || applied > 0)) {
    return isHttp
        ? L10n.arb.syncHttpPushedPulledApplied(
            stamp,
            report.pushed,
            report.pulled,
            report.applied,
          )
        : L10n.arb.syncPushedPulledApplied(
            stamp,
            report.pushed,
            report.pulled,
            report.applied,
          );
  }
  final detail = formatSyncReport(report, isHttp: isHttp);
  return isHttp ? '$stamp · HTTP · $detail' : '$stamp · $detail';
}

/// 哪些音源类型能作为同步通道（和核心 `SourceKind::is_filesystem()` 保持一致）。
bool isSyncCapableSource(SourceKindDto kind) => switch (kind) {
  SourceKindDto.local ||
  SourceKindDto.smb ||
  SourceKindDto.webDav ||
  SourceKindDto.nfs ||
  SourceKindDto.sftp => true,
  _ => false,
};

/// 供 UI 与测试注入的同步接口。
abstract interface class SyncGateway {
  Future<String?> getSetting(String key);
  Future<void> setSetting(String key, String value);
  Future<SyncReportDto> syncNow(int sourceId);
  Future<SyncReportDto> syncHttp(String baseUrl, String? token);
}

class _CoreSyncGateway implements SyncGateway {
  const _CoreSyncGateway();

  @override
  Future<String?> getSetting(String key) => core.getSetting(key: key);

  @override
  Future<void> setSetting(String key, String value) =>
      core.setSetting(key: key, value: value);

  @override
  Future<SyncReportDto> syncNow(int sourceId) =>
      core.syncNow(sourceId: sourceId);

  @override
  Future<SyncReportDto> syncHttp(String baseUrl, String? token) =>
      core.syncHttp(baseUrl: baseUrl, token: token);
}

final syncGatewayProvider = Provider<SyncGateway>(
  (_) => const _CoreSyncGateway(),
);

@immutable
class SyncUiState {
  const SyncUiState({
    this.sourceId,
    this.httpUrl = '',
    this.httpToken = '',
    this.autoOnLaunch = false,
    this.status = SyncStateDto.idle,
    this.busy = false,
    this.lastSummary,
    this.lastReport,
    this.error,
  });

  /// 选作同步通道的音源 ID；`null` 表示未启用。
  final int? sourceId;

  /// 自托管 `lekis-node` HTTP 同步中枢地址（SYN-04）。
  final String httpUrl;

  /// `lekis-node` Bearer 令牌（可选）。
  final String httpToken;
  final bool autoOnLaunch;
  final SyncStateDto status;
  final bool busy;
  final String? lastSummary;
  final SyncReportDto? lastReport;
  final Object? error;

  bool get hasHttpServer => httpUrl.trim().isNotEmpty;

  SyncUiState copyWith({
    int? Function()? sourceId,
    String? httpUrl,
    String? httpToken,
    bool? autoOnLaunch,
    SyncStateDto? status,
    bool? busy,
    String? Function()? lastSummary,
    SyncReportDto? Function()? lastReport,
    Object? Function()? error,
  }) => SyncUiState(
    sourceId: sourceId != null ? sourceId() : this.sourceId,
    httpUrl: httpUrl ?? this.httpUrl,
    httpToken: httpToken ?? this.httpToken,
    autoOnLaunch: autoOnLaunch ?? this.autoOnLaunch,
    status: status ?? this.status,
    busy: busy ?? this.busy,
    lastSummary: lastSummary != null ? lastSummary() : this.lastSummary,
    lastReport: lastReport != null ? lastReport() : this.lastReport,
    error: error != null ? error() : this.error,
  );
}

final syncControllerProvider =
    AsyncNotifierProvider<SyncController, SyncUiState>(SyncController.new);

class SyncController extends AsyncNotifier<SyncUiState> {
  @override
  Future<SyncUiState> build() async {
    final gw = ref.watch(syncGatewayProvider);

    ref.listen<AsyncValue<CoreEventDto>>(coreEventsProvider, (_, next) {
      final ev = next.value;
      if (ev is CoreEventDto_SyncStatus) {
        final cur = state.value;
        if (cur != null) {
          state = AsyncData(cur.copyWith(status: ev.state));
        }
      }
    });

    final rawId = await gw.getSetting(SyncSettingKeys.sourceId);
    final rawAuto = await gw.getSetting(SyncSettingKeys.autoOnLaunch);
    final lastSummary = await gw.getSetting(SyncSettingKeys.lastSummary);
    final httpUrl = await gw.getSetting(SyncSettingKeys.httpUrl);
    final httpToken = await gw.getSetting(SyncSettingKeys.httpToken);
    return SyncUiState(
      sourceId: rawId == null || rawId.isEmpty ? null : int.tryParse(rawId),
      httpUrl: (httpUrl ?? '').trim(),
      httpToken: (httpToken ?? '').trim(),
      autoOnLaunch: rawAuto == 'true',
      lastSummary: lastSummary == null || lastSummary.isEmpty
          ? null
          : lastSummary,
    );
  }

  Future<void> setHttpConfig({
    required String url,
    required String token,
  }) async {
    final gw = ref.read(syncGatewayProvider);
    final cur = state.value ?? const SyncUiState();
    final trimmedUrl = url.trim();
    final trimmedToken = token.trim();
    state = AsyncData(
      cur.copyWith(
        httpUrl: trimmedUrl,
        httpToken: trimmedToken,
        error: () => null,
      ),
    );
    await gw.setSetting(SyncSettingKeys.httpUrl, trimmedUrl);
    await gw.setSetting(SyncSettingKeys.httpToken, trimmedToken);
  }

  void _refreshSyncedUserState(SyncReportDto report) {
    if (report.applied <= BigInt.zero) return;
    ref.read(lovedOverridesProvider.notifier).pruneSettled();
    ref.read(ratingOverridesProvider.notifier).pruneSettled();
    ref.invalidate(currentTrackProvider);
    ref.invalidate(songsListProvider);
    ref.invalidate(queuePreviewProvider);
    ref.invalidate(queueListProvider);
  }

  Future<SyncReportDto?> syncHttpNow() async {
    final cur = state.value;
    final url = cur?.httpUrl.trim() ?? '';
    if (cur == null || url.isEmpty || cur.busy) return null;
    final gw = ref.read(syncGatewayProvider);
    state = AsyncData(
      cur.copyWith(busy: true, status: SyncStateDto.syncing, error: () => null),
    );
    try {
      final token = cur.httpToken.trim();
      final report = await gw.syncHttp(url, token.isEmpty ? null : token);
      final now = DateTime.now();
      final stamp =
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')} '
          '${now.hour.toString().padLeft(2, '0')}:'
          '${now.minute.toString().padLeft(2, '0')}';
      final summary = formatSyncSummary(stamp, report, isHttp: true);
      await gw.setSetting(SyncSettingKeys.lastSummary, summary);
      _refreshSyncedUserState(report);
      state = AsyncData(
        (state.value ?? cur).copyWith(
          busy: false,
          status: SyncStateDto.idle,
          lastReport: () => report,
          lastSummary: () => summary,
          error: () => null,
        ),
      );
      return report;
    } catch (e) {
      state = AsyncData(
        (state.value ?? cur).copyWith(
          busy: false,
          status: SyncStateDto.unavailable,
          error: () => e,
        ),
      );
      return null;
    }
  }

  Future<void> setSourceId(int? sourceId) async {
    final gw = ref.read(syncGatewayProvider);
    final cur = state.value ?? const SyncUiState();
    state = AsyncData(
      cur.copyWith(sourceId: () => sourceId, error: () => null),
    );
    await gw.setSetting(
      SyncSettingKeys.sourceId,
      sourceId == null ? '' : '$sourceId',
    );
  }

  Future<void> setAutoOnLaunch(bool enabled) async {
    final gw = ref.read(syncGatewayProvider);
    final cur = state.value ?? const SyncUiState();
    state = AsyncData(cur.copyWith(autoOnLaunch: enabled));
    await gw.setSetting(
      SyncSettingKeys.autoOnLaunch,
      enabled ? 'true' : 'false',
    );
  }

  Future<SyncReportDto?> syncNow() async {
    final cur = state.value;
    final id = cur?.sourceId;
    if (cur == null || id == null || cur.busy) return null;
    return syncSource(id);
  }

  /// 对指定文件系统音源执行一轮多设备状态同步，并同步更新设置页状态与最近摘要。
  Future<SyncReportDto?> syncSource(
    int sourceId, {
    bool rethrowError = false,
  }) async {
    final cur = state.value ?? const SyncUiState();
    if (cur.busy) return null;
    final gw = ref.read(syncGatewayProvider);
    state = AsyncData(
      cur.copyWith(busy: true, status: SyncStateDto.syncing, error: () => null),
    );
    try {
      final report = await gw.syncNow(sourceId);
      final now = DateTime.now();
      final stamp =
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')} '
          '${now.hour.toString().padLeft(2, '0')}:'
          '${now.minute.toString().padLeft(2, '0')}';
      final summary = formatSyncSummary(stamp, report);
      await gw.setSetting(SyncSettingKeys.lastSummary, summary);
      _refreshSyncedUserState(report);
      state = AsyncData(
        (state.value ?? cur).copyWith(
          busy: false,
          status: SyncStateDto.idle,
          lastReport: () => report,
          lastSummary: () => summary,
          error: () => null,
        ),
      );
      return report;
    } catch (e) {
      state = AsyncData(
        (state.value ?? cur).copyWith(
          busy: false,
          status: SyncStateDto.unavailable,
          error: () => e,
        ),
      );
      if (rethrowError) rethrow;
      return null;
    }
  }
}
