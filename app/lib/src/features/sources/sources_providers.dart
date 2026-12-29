// 音源相关的状态：配置列表（来自核心）+ 运行时状态（扫描进度、可达性，来自事件流）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_events.dart';
import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../rust/api/error.dart';
import 'common.dart';
import 'source_credentials.dart';
import 'source_draft.dart';
import 'source_gateway.dart';

/// 已配置的全部音源。音源变化（`LibraryChanged(sources)`）时自动重新读取。
final sourcesProvider =
    AsyncNotifierProvider<SourcesNotifier, List<SourceConfigDto>>(
      SourcesNotifier.new,
    );

class SourcesNotifier extends AsyncNotifier<List<SourceConfigDto>> {
  @override
  Future<List<SourceConfigDto>> build() {
    ref.listen<int>(sourcesRevisionProvider, (_, _) {
      ref.invalidateSelf();
    });
    return core.listSources();
  }

  Future<void> reload() async {
    state = await AsyncValue.guard(core.listSources);
  }
}

/// 核心持久化的扫描记录（上次扫描时间、失败原因），按音源 ID 索引。
/// 扫描结束、音源变化时重新读取。
final sourceScanHistoryProvider = FutureProvider<Map<int, SourceInfoDto>>((
  ref,
) async {
  ref.listen<SequencedCoreEvent>(scanCoreEventProvider, (_, next) {
    final event = next.event;
    final refresh = switch (event) {
      CoreEventDto_ScanFinished() => true,
      CoreEventDto_ScanFailed() => true,
      CoreEventDto_SourceReachability(:final reachable) => !reachable,
      CoreEventDto_LibraryChanged(:final scope) =>
        scope == LibraryScopeDto.sources,
      _ => false,
    };
    if (refresh) ref.invalidateSelf();
  });
  final infos = await core.listSourceInfos();
  return {
    for (final i in infos)
      if (i.config.id case final id?) id.toInt(): i,
  };
});

/// 本次启动里看到的最近一次扫描结果（带增删统计）。重启前的记录见
/// [sourceScanHistoryProvider]。
@immutable
class ScanSummary {
  const ScanSummary({
    required this.finishedAt,
    required this.added,
    required this.updated,
    required this.removed,
  });

  final DateTime finishedAt;
  final int added;
  final int updated;
  final int removed;

  @override
  bool operator ==(Object other) =>
      other is ScanSummary &&
      other.finishedAt == finishedAt &&
      other.added == added &&
      other.updated == updated &&
      other.removed == removed;

  @override
  int get hashCode => Object.hash(finishedAt, added, updated, removed);
}

/// 一个音源的运行时状态。
@immutable
class SourceRuntime {
  const SourceRuntime({
    this.scanning = false,
    this.cancelling = false,
    this.phase,
    this.done = 0,
    this.total,
    this.scanStartedAt,
    this.lastScan,
    this.reachable,
    this.lastError,
  });

  /// 正在扫描（包括已经发起、还没收到第一条进度的阶段）。
  final bool scanning;

  /// 已向核心发送停止扫描请求，正在等待扫描任务退出。
  final bool cancelling;
  final ScanPhaseDto? phase;
  final int done;
  final int? total;

  /// 当前阶段有总数后开始计时，用于估算剩余时间。
  final DateTime? scanStartedAt;
  final ScanSummary? lastScan;

  /// `null` 表示还没有探测结果。
  final bool? reachable;

  /// 最近一次操作失败的原因（核心错误）。
  final Object? lastError;

  /// 0..1 的进度；总数未知时为 `null`（不确定进度条）。
  double? get fraction {
    final t = total;
    if (t == null || t == 0) return null;
    return (done / t).clamp(0.0, 1.0);
  }

  /// 按当前阶段的平均速度估算剩余时间；样本太少或总数未知时为 `null`。
  Duration? get eta {
    final t = total;
    final start = scanStartedAt;
    if (t == null || t <= 0 || start == null || done <= 0) return null;
    final elapsed = DateTime.now().difference(start).inMilliseconds;
    if (elapsed < 1500) return null;
    final remaining = t - done;
    if (remaining <= 0) return null;
    return Duration(milliseconds: (elapsed * remaining / done).round());
  }

  SourceRuntime copyWith({
    bool? scanning,
    bool? cancelling,
    ScanPhaseDto? phase,
    int? done,
    int? total,
    DateTime? scanStartedAt,
    ScanSummary? lastScan,
    bool? reachable,
    Object? lastError,
    bool clearPhase = false,
    bool clearTotal = false,
    bool clearScanStartedAt = false,
    bool clearError = false,
  }) => SourceRuntime(
    scanning: scanning ?? this.scanning,
    cancelling: cancelling ?? this.cancelling,
    phase: clearPhase ? null : (phase ?? this.phase),
    done: done ?? this.done,
    total: clearPhase || clearTotal ? null : (total ?? this.total),
    scanStartedAt: clearScanStartedAt
        ? null
        : (scanStartedAt ?? this.scanStartedAt),
    lastScan: lastScan ?? this.lastScan,
    reachable: reachable ?? this.reachable,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );

  @override
  bool operator ==(Object other) =>
      other is SourceRuntime &&
      other.scanning == scanning &&
      other.cancelling == cancelling &&
      other.phase == phase &&
      other.done == done &&
      other.total == total &&
      other.scanStartedAt == scanStartedAt &&
      other.lastScan == lastScan &&
      other.reachable == reachable &&
      other.lastError == lastError;

  @override
  int get hashCode => Object.hash(
    scanning,
    cancelling,
    phase,
    done,
    total,
    scanStartedAt,
    lastScan,
    reachable,
    lastError,
  );
}

/// 每个音源的运行时状态，按音源 ID 索引。
final sourceRuntimeProvider =
    NotifierProvider<SourceRuntimeNotifier, Map<int, SourceRuntime>>(
      SourceRuntimeNotifier.new,
    );

class SourceRuntimeNotifier extends Notifier<Map<int, SourceRuntime>> {
  @override
  Map<int, SourceRuntime> build() {
    ref.listen<SequencedCoreEvent>(scanCoreEventProvider, (_, next) {
      final event = next.event;
      if (event != null) _onEvent(event);
    });
    return const {};
  }

  SourceRuntime _get(int id) => state[id] ?? const SourceRuntime();

  void _put(int id, SourceRuntime value) {
    if (state[id] == value) return;
    state = {...state, id: value};
  }

  void _onEvent(CoreEventDto event) {
    switch (event) {
      case CoreEventDto_ScanProgress(
        :final sourceId,
        :final phase,
        :final done,
        :final total,
      ):
        final before = _get(sourceId);
        // Defensive guard (Issue #28): a late post-completion artwork progress
        // event must never resurrect `scanning = true` after `ScanFinished`.
        if (!before.scanning &&
            before.lastScan != null &&
            phase == ScanPhaseDto.artwork) {
          return;
        }
        if (before.reachable != true) {
          // 能收到进度说明连上了，顺手告诉核心，让它调整选源顺序。
          try {
            core.reportSourceReachability(sourceId: sourceId, reachable: true);
          } catch (_) {
            // Tests without an initialized bridge still exercise event state.
          }
        }
        final totalInt = total?.toInt();
        final samePhase = before.phase == phase && before.total == totalInt;
        final startedAt = totalInt == null
            ? null
            : samePhase
            ? before.scanStartedAt
            : DateTime.now();
        _put(
          sourceId,
          before.copyWith(
            scanning: true,
            cancelling: before.cancelling,
            phase: phase,
            done: done.toInt(),
            total: totalInt,
            clearTotal: totalInt == null,
            scanStartedAt: startedAt,
            clearScanStartedAt: totalInt == null,
            reachable: true,
            clearError: true,
          ),
        );
      case CoreEventDto_ScanFinished(
        :final sourceId,
        :final added,
        :final updated,
        :final removed,
      ):
        _put(
          sourceId,
          SourceRuntime(
            scanning: false,
            cancelling: false,
            reachable: true,
            lastScan: ScanSummary(
              finishedAt: DateTime.now(),
              added: added.toInt(),
              updated: updated.toInt(),
              removed: removed.toInt(),
            ),
          ),
        );
      case CoreEventDto_ScanFailed(:final sourceId, :final kind, :final detail):
        final before = _get(sourceId);
        if (kind == ErrorKind.cancelled) {
          _put(
            sourceId,
            before.copyWith(
              scanning: false,
              cancelling: false,
              clearPhase: true,
              clearTotal: true,
              clearScanStartedAt: true,
              clearError: true,
            ),
          );
        } else {
          final unreachable = kind == ErrorKind.network;
          _put(
            sourceId,
            before.copyWith(
              scanning: false,
              cancelling: false,
              clearPhase: true,
              clearTotal: true,
              clearScanStartedAt: true,
              lastError: CoreError(kind: kind, detail: detail),
              reachable: unreachable ? false : before.reachable,
            ),
          );
        }
      case CoreEventDto_SourceReachability(:final sourceId, :final reachable):
        final before = _get(sourceId);
        _put(
          sourceId,
          // 服务器源同步失败时核心只发这条事件，所以不可达也意味着扫描结束了。
          reachable
              ? before.copyWith(reachable: true)
              : before.copyWith(
                  reachable: false,
                  scanning: false,
                  cancelling: false,
                  clearPhase: true,
                  clearTotal: true,
                  clearScanStartedAt: true,
                ),
        );
      default:
        break;
    }
  }

  void markScanStarting(int id) => _put(
    id,
    _get(id).copyWith(
      scanning: true,
      cancelling: false,
      done: 0,
      clearPhase: true,
      clearTotal: true,
      clearScanStartedAt: true,
      clearError: true,
    ),
  );

  void markCancelling(int id) {
    final before = _get(id);
    if (!before.scanning || before.cancelling) return;
    _put(id, before.copyWith(cancelling: true));
  }

  /// Clears stuck scanning state when the core confirms no scan is active for
  /// [id] (e.g. scan already finished or exited before a terminal event landed).
  void reconcileNotScanning(int id) {
    final before = _get(id);
    if (!before.scanning && !before.cancelling) return;
    _put(
      id,
      before.copyWith(
        scanning: false,
        cancelling: false,
        clearPhase: true,
        clearTotal: true,
        clearScanStartedAt: true,
      ),
    );
  }

  void markFailed(int id, Object error) {
    final unreachable = coreErrorKind(error) == ErrorKind.network;
    _put(
      id,
      _get(id).copyWith(
        scanning: false,
        cancelling: false,
        clearPhase: true,
        clearTotal: true,
        clearScanStartedAt: true,
        lastError: error,
        reachable: unreachable ? false : null,
      ),
    );
  }

  /// Failsafe: clears stale `scanning` state if the backend no longer tracks an
  /// active scan for [id] (e.g. after a missed terminal event).
  void markScanStopped(int id) => reconcileNotScanning(id);
}

/// 添加音源的结果。`scanError` 非空表示音源已保存，但第一次扫描没能开始；
/// `scanStarted` 为 `false` 表示按用户选择（仅连接不扫描或尚未勾选内容）暂未自动扫描。
@immutable
class AddSourceResult {
  const AddSourceResult(
    this.sourceId, {
    this.scanError,
    this.scanStarted = true,
  });
  final int sourceId;
  final Object? scanError;
  final bool scanStarted;
}

/// 音源相关的操作。界面只调用这里，不直接碰核心。
final sourceActionsProvider = Provider<SourceActions>(SourceActions.new);

class SourceActions {
  SourceActions(this._ref, {SourceGateway gateway = const CoreSourceGateway()})
    : _credentials = SourceCredentialService(gateway);

  final Ref _ref;
  final SourceCredentialService _credentials;

  /// 保存音源，并按所选扫描模式决定是否立即开始第一次扫描。保存失败时抛出核心错误。
  ///
  /// 密码先按 `credential_ref` 写进核心的凭据库，地址 / options / 数据库里
  /// 只留下引用。扫描失败时音源仍会留在列表里。
  Future<AddSourceResult> add(SourceDraft draft) async {
    final id = await _credentials.add(draft);
    _ref.invalidate(sourcesProvider);
    final shouldScan = switch (draft.scanMode) {
      SourceScanMode.manual => false,
      SourceScanMode.selected =>
        draft.includeFolders.isNotEmpty || draft.includeFiles.isNotEmpty,
      SourceScanMode.all => true,
    };
    if (!shouldScan) {
      return AddSourceResult(id, scanStarted: false);
    }
    try {
      await rescan(id);
      return AddSourceResult(id);
    } catch (e) {
      return AddSourceResult(id, scanError: e);
    }
  }

  /// 修改音源。没填新密码时沿用已保存的凭据。
  Future<void> update(SourceConfigDto existing, SourceDraft draft) async {
    await _credentials.update(existing, draft);
    _ref.invalidate(sourcesProvider);
  }

  /// 删除音源和它的凭据（凭据清理失败时返回 `false`，音源已经删除）。
  Future<bool> delete(SourceConfigDto source) async {
    final cleaned = await _credentials.delete(source);
    _ref.invalidate(sourcesProvider);
    return cleaned;
  }

  /// 测试一个已保存的音源，不扫描、不写库。
  Future<void> test(SourceConfigDto source) => _credentials.test(source);

  /// 测试表单里的未保存配置；临时凭据测完即删。
  Future<void> testDraft(SourceDraft draft, {SourceConfigDto? existing}) =>
      _credentials.testDraft(draft, existing: existing);

  /// 列出草稿主机上的 SMB 共享 / NFS 导出。临时凭据用完即删。
  Future<List<ShareDto>> listShares(
    SourceDraft draft, {
    SourceConfigDto? existing,
  }) => _credentials.listShares(draft, existing: existing);

  /// 浏览草稿配置里 `path` 下的子文件夹。临时凭据用完即删。
  Future<SourceListingDto> browse(
    SourceDraft draft,
    String path, {
    SourceConfigDto? existing,
  }) => _credentials.browse(draft, path, existing: existing);

  /// 用草稿拼一次配置，供文件夹浏览器连续浏览（临时凭据只写一次）。
  Future<T> withPreparedConfig<T>(
    SourceDraft draft,
    Future<T> Function(SourceConfigDto config) body, {
    SourceConfigDto? existing,
  }) => _credentials.withPreparedConfig(draft, body, existing: existing);

  /// 用准备好的配置浏览子文件夹（配合 [withPreparedConfig]）。
  Future<SourceListingDto> browseConfig(SourceConfigDto config, String path) =>
      _credentials.browseConfig(config, path);

  /// 某个凭据引用是否已保存（编辑表单判断要不要重新输入密码）。
  bool hasCredential(String credentialRef) =>
      _credentials.hasCredential(credentialRef);

  /// 重新扫描一个音源。失败时抛出核心错误（同时记进运行时状态）。
  Future<void> rescan(int id) async {
    final runtime = _ref.read(sourceRuntimeProvider.notifier);
    runtime.markScanStarting(id);
    try {
      await core.startScan(sourceId: id);
    } catch (e) {
      runtime.markFailed(id, e);
      if (coreErrorKind(e) == ErrorKind.network) {
        core.reportSourceReachability(sourceId: id, reachable: false);
      }
      rethrow;
    }
  }

  /// 停止一个正在进行的音源扫描。
  ///
  /// 若核心确认当前已无活跃扫描（例如扫描其实已结束但状态未重置），立即清理
  /// UI 的扫描状态并刷新扫描历史，避免「停止扫描」无响应且「重新扫描」永久置灰。
  bool cancelScan(int id) {
    final runtime = _ref.read(sourceRuntimeProvider.notifier);
    var stopped = false;
    try {
      stopped = core.cancelScan(sourceId: id);
    } catch (_) {
      stopped = false;
    }
    if (stopped) {
      runtime.markCancelling(id);
    } else {
      runtime.reconcileNotScanning(id);
      _ref.invalidate(sourceScanHistoryProvider);
    }
    return stopped;
  }

  /// 浏览已保存文件系统音源下的目录（含子文件夹与音频文件，附带已入库标记）。
  Future<SourceListingDto> browseSaved(int sourceId, String path) =>
      core.browseSavedSource(sourceId: sourceId, path: path);

  /// 增量导入已选文件夹与单曲到资料库（不影响已入库的其他歌曲）。
  Future<void> importItems(
    int sourceId, {
    required List<String> folders,
    required List<String> files,
  }) async {
    final runtime = _ref.read(sourceRuntimeProvider.notifier);
    runtime.markScanStarting(sourceId);
    try {
      await core.importSourceItems(
        sourceId: sourceId,
        folders: folders,
        files: files,
      );
      _ref.invalidate(sourcesProvider);
    } catch (e) {
      runtime.markFailed(sourceId, e);
      rethrow;
    }
  }

  /// 更新文件系统音源的扫描范围配置，并可选择是否立即扫描。
  Future<void> updateScanScope(
    int sourceId, {
    required SourceScanMode mode,
    required List<String> folders,
    required List<String> files,
    required bool fastScan,
    required bool startScanNow,
  }) async {
    final runtime = _ref.read(sourceRuntimeProvider.notifier);
    if (startScanNow) runtime.markScanStarting(sourceId);
    try {
      await core.updateSourceScanScope(
        sourceId: sourceId,
        scanMode: mode.optionValue,
        folders: folders,
        files: files,
        fastScan: fastScan,
        startScanNow: startScanNow,
      );
      _ref.invalidate(sourcesProvider);
    } catch (e) {
      if (startScanNow) runtime.markFailed(sourceId, e);
      rethrow;
    }
  }

  /// 免扫描直接流式播放文件系统音源中指定的一组相对路径。
  Future<int> playSourceFiles(
    int sourceId,
    List<String> paths,
    int startIndex,
  ) => core.playSourceFiles(
    sourceId: sourceId,
    paths: paths,
    startIndex: startIndex,
  );

  /// 用这个文件系统音源跑一轮跨设备同步。
  Future<SyncReportDto> syncNow(int id) => core.syncNow(sourceId: id);
}
