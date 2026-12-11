// Android 系统媒体会话：通知栏 / 锁屏 / 蓝牙按键。
//
// 播放发生在 Rust 核心里，这里的 AudioHandler 只做两件事：
// 1. 把核心的播放状态（coreEvents / playbackSnapshot）镜像成 audio_service 的 MediaItem / PlaybackState；
// 2. 把系统发来的播放控制转发给核心。
// 音频焦点和「耳机拔出」用 audio_session 处理，同样只是调用核心的 pause / play。

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:permission_handler/permission_handler.dart';

import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';

import 'android_home_widget.dart';

/// 启动 Android 媒体会话。只能调用一次（由 `initSystemMediaSession` 保证）。
Future<void> initAndroidMediaSession() async {
  // Android 13+ 发通知需要运行时权限；更低版本 permission_handler 直接返回 granted。
  try {
    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }
  } catch (e) {
    debugPrint('media session: notification permission request failed: $e');
  }

  final handler = await AudioService.init<LekisAudioHandler>(
    builder: LekisAudioHandler.new,
    config: AudioServiceConfig(
      androidNotificationChannelId: 'dev.lekis.lekis.playback',
      androidNotificationChannelName: L10n.tr('播放控制', 'Playback'),
      androidNotificationChannelDescription: L10n.tr(
        '月兔音乐播放控制',
        'Lekis Music playback controls',
      ),
      androidNotificationIcon: 'mipmap/ic_launcher_monochrome',
      androidStopForegroundOnPause: false,
      // 限制通知封面位图尺寸，避免国产 ROM（OriginOS / HyperOS）因 IPC 位图过大丢弃封面。
      artDownscaleWidth: 300,
      artDownscaleHeight: 300,
      fastForwardInterval: const Duration(seconds: 10),
      rewindInterval: const Duration(seconds: 10),
    ),
  );
  await handler.start();
}

/// 把核心播放状态镜像给系统，并把系统控制转发给核心。
class LekisAudioHandler extends BaseAudioHandler with SeekHandler {
  StreamSubscription<CoreEventDto>? _events;
  AudioSession? _session;

  PlaybackStateDto _state = PlaybackStateDto.idle;
  int? _trackId;
  int _durationMs = 0;
  int _positionMs = 0;
  DateTime _positionAt = DateTime.now();

  /// 上一次推给系统的状态是否是「播放中」（用来判断何时申请音频焦点）。
  bool _wasPlaying = false;

  /// 因为音频焦点被暂时拿走而暂停的（焦点回来时自动继续）。
  bool _pausedByInterruption = false;

  /// 闪避前的音量（`null` = 当前没有闪避）。
  /// 正在为别的 App 闪避（压低音量）。核心单独记闪避系数，不改用户音量。
  bool _ducked = false;

  /// 元数据请求的序号：切歌很快时丢弃过期的结果。
  int _metadataSeq = 0;

  Future<void> start() async {
    await _initAudioSession();

    final snap = core.playbackSnapshot();
    _applyPlayback(
      state: snap.state,
      trackId: snap.trackId,
      positionMs: snap.positionMs.toInt(),
      durationMs: snap.durationMs.toInt(),
    );

    _events = core.coreEvents().listen(
      (event) {
        switch (event) {
          case CoreEventDto_PlaybackChanged(
            :final state,
            :final trackId,
            :final positionMs,
            :final durationMs,
          ):
            _applyPlayback(
              state: state,
              trackId: trackId,
              positionMs: positionMs.toInt(),
              durationMs: durationMs.toInt(),
            );
          case CoreEventDto_PositionTick(:final positionMs):
            _applyTick(positionMs.toInt());
          default:
            break;
        }
      },
      onError: (Object e) => debugPrint('media session: core events error: $e'),
    );
  }

  Future<void> dispose() async {
    await _events?.cancel();
    _events = null;
  }

  // ---- 音频焦点 / 耳机拔出 ----

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      _session = session;

      session.becomingNoisyEventStream.listen((_) {
        _pausedByInterruption = false;
        _safe(core.pause);
      });

      session.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              if (_isPlaying(_state) && !_ducked) {
                _ducked = true;
                _safe(() => core.setDucked(ducked: true));
              }
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              if (_isPlaying(_state)) {
                _pausedByInterruption =
                    event.type == AudioInterruptionType.pause;
                _safe(core.pause);
              }
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              if (_ducked) {
                _ducked = false;
                _safe(() => core.setDucked(ducked: false));
              }
            case AudioInterruptionType.pause:
              if (_pausedByInterruption) {
                _pausedByInterruption = false;
                _safe(core.play);
              }
            case AudioInterruptionType.unknown:
              _pausedByInterruption = false;
          }
        }
      });
    } catch (e) {
      debugPrint('media session: audio_session init failed: $e');
    }
  }

  /// 开始播放时申请音频焦点；拿不到就暂停。
  Future<void> _requestFocus() async {
    final session = _session;
    if (session == null) return;
    try {
      final granted = await session.setActive(true);
      if (!granted) _safe(core.pause);
    } catch (e) {
      debugPrint('media session: setActive failed: $e');
    }
  }

  // ---- 核心状态 → 系统 ----

  void _applyPlayback({
    required PlaybackStateDto state,
    required int? trackId,
    required int positionMs,
    required int durationMs,
  }) {
    final trackChanged = trackId != _trackId;
    final durationChanged = durationMs != _durationMs && durationMs > 0;
    _state = state;
    _trackId = trackId;
    _durationMs = durationMs;
    _positionMs = positionMs;
    _positionAt = DateTime.now();

    if (trackChanged || durationChanged) {
      unawaited(_updateMediaItem(trackId, durationMs));
    }

    final playing = _isPlaying(state);
    if (playing && !_wasPlaying) {
      _pausedByInterruption = false;
      unawaited(_requestFocus());
    }
    _wasPlaying = playing;

    _pushPlaybackState();
    AndroidPlayerWidget.instance.setPlaying(playing);
  }

  /// audio_service 会按 updateTime + speed 自己外推进度，所以平时不用推；
  /// 只有实际位置和外推位置偏差较大（缓冲卡顿等）时才校正一次。
  void _applyTick(int positionMs) {
    if (!_isPlaying(_state)) return;
    final expected =
        _positionMs + DateTime.now().difference(_positionAt).inMilliseconds;
    if ((positionMs - expected).abs() < 1500) return;
    _positionMs = positionMs;
    _positionAt = DateTime.now();
    _pushPlaybackState();
  }

  void _pushPlaybackState() {
    final playing = _isPlaying(_state);
    final processing = switch (_state) {
      PlaybackStateDto.idle =>
        _trackId == null
            ? AudioProcessingState.idle
            : AudioProcessingState.ready,
      PlaybackStateDto.loading => AudioProcessingState.loading,
      PlaybackStateDto.buffering => AudioProcessingState.buffering,
      PlaybackStateDto.playing ||
      PlaybackStateDto.paused => AudioProcessingState.ready,
      PlaybackStateDto.ended => AudioProcessingState.completed,
    };
    // 原生 Android 13+ / Pixel / One UI / ColorOS 会由系统直接根据 PlaybackState 的
    // systemActions 渲染现代媒体卡片；而 OriginOS 等仍直接渲染 MediaStyle 通知按钮的系统，
    // 使用我们自定义的精致圆角矢量图标（ic_media_*）替代 audio_service 默认的复古粗 PNG。
    const prevControl = MediaControl(
      androidIcon: 'drawable/ic_media_prev',
      label: 'Previous',
      action: MediaAction.skipToPrevious,
    );
    const playControl = MediaControl(
      androidIcon: 'drawable/ic_media_play',
      label: 'Play',
      action: MediaAction.play,
    );
    const pauseControl = MediaControl(
      androidIcon: 'drawable/ic_media_pause',
      label: 'Pause',
      action: MediaAction.pause,
    );
    const nextControl = MediaControl(
      androidIcon: 'drawable/ic_media_next',
      label: 'Next',
      action: MediaAction.skipToNext,
    );

    // copyWith 不能改 updateTime，所以整个重建。
    playbackState.add(
      PlaybackState(
        controls: [
          prevControl,
          if (playing) pauseControl else playControl,
          nextControl,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.skipToPrevious,
          MediaAction.skipToNext,
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        processingState: processing,
        playing: playing,
        updatePosition: Duration(milliseconds: _positionMs),
        updateTime: _positionAt,
        speed: 1.0,
      ),
    );
  }

  Future<void> _updateMediaItem(int? trackId, int durationMs) async {
    final seq = ++_metadataSeq;
    if (trackId == null) {
      mediaItem.add(null);
      AndroidPlayerWidget.instance.clearTrack();
      return;
    }
    try {
      final track = await core.getTrack(trackId: trackId);
      Uri? artUri;
      try {
        final art = await core.artwork(trackId: trackId);
        if (art != null) {
          for (final width in const [512, 256, 1024, 128]) {
            final path = core.artworkPath(hash: art.hash, width: width);
            if (await File(path).exists()) {
              artUri = Uri.file(path);
              break;
            }
          }
        }
      } catch (e) {
        debugPrint('media session: artwork lookup failed: $e');
      }
      if (seq != _metadataSeq) return;

      final overlay = track.overlay;
      final artists = overlay?.artists ?? track.artists;
      final ms = durationMs > 0 ? durationMs : track.durationMs.toInt();
      final snap = core.playbackSnapshot();
      final vivoLoopMode = switch ((snap.shuffle, snap.repeat)) {
        (ShuffleModeDto.off, RepeatModeDto.one) => 2, // LOOP_MODE_SINGLE
        (ShuffleModeDto.off, _) => 1, // LOOP_MODE_LIST
        _ => 3, // LOOP_MODE_RANDOM
      };
      final title = overlay?.title ?? track.title;
      final album = overlay?.albumTitle ?? track.albumTitle;
      AndroidPlayerWidget.instance.setTrack(
        title: title,
        artist: artists.join(', '),
        album: album ?? '',
        artPath: artUri?.toFilePath(),
      );
      mediaItem.add(
        MediaItem(
          id: 'track:$trackId',
          title: title,
          artist: artists.isEmpty ? null : artists.join(', '),
          album: album,
          duration: ms > 0 ? Duration(milliseconds: ms) : null,
          artUri: artUri,
          rating: const Rating.newHeartRating(false),
          extras: {
            // vivo / iQOO OriginOS 原子随身听与原子岛（com.vivo.musicwidgetmix）协议字段：
            // play_control(0) | music_info(1) | music_image(2) | seek_position(4) |
            // favorite(6) | loop_mode(7)
            'vivomusicmix.media.metadata.support_event':
                (1 << 0) | (1 << 1) | (1 << 2) | (1 << 4) | (1 << 6) | (1 << 7),
            'vivomusicmix.media.metadata.LOOP_MODE': vivoLoopMode,
          },
        ),
      );
    } catch (e) {
      debugPrint('media session: getTrack($trackId) failed: $e');
    }
  }

  // ---- 系统 → 核心 ----

  @override
  Future<void> play() async => _safe(core.play);

  @override
  Future<void> pause() async => _safe(core.pause);

  @override
  Future<void> stop() async {
    _safe(core.pause);
    AndroidPlayerWidget.instance.setPlaying(false);
    await AndroidPlayerWidget.instance.flushNow();
    await _session?.setActive(false);
    await super.stop();
  }

  @override
  Future<void> skipToNext() async => _safe(core.next);

  @override
  Future<void> skipToPrevious() async => _safe(core.previous);

  @override
  Future<void> seek(Duration position) async {
    final ms = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
    _safe(() => core.seek(positionMs: BigInt.from(ms)));
  }

  @override
  Future<void> onTaskRemoved() async {
    // 划掉最近任务时停止播放（核心进程也会随之结束）。
    await stop();
  }

  // ---- Android Auto / 车机 MediaBrowserService 媒体浏览树与语音搜歌（PTF-03）----

  static const _rootRecent = 'lekis:recent';
  static const _rootLoved = 'lekis:loved';
  static const _rootPlaylists = 'lekis:playlists';
  static const _rootAlbums = 'lekis:albums';
  static const _rootArtists = 'lekis:artists';

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    try {
      if (parentMediaId == AudioService.browsableRootId) {
        return [
          MediaItem(
            id: _rootRecent,
            title: L10n.tr('最近播放', 'Recently Played'),
            playable: false,
          ),
          MediaItem(
            id: _rootLoved,
            title: L10n.tr('我喜欢的', 'Favorites'),
            playable: false,
          ),
          MediaItem(
            id: _rootPlaylists,
            title: L10n.tr('歌单', 'Playlists'),
            playable: false,
          ),
          MediaItem(
            id: _rootAlbums,
            title: L10n.tr('专辑', 'Albums'),
            playable: false,
          ),
          MediaItem(
            id: _rootArtists,
            title: L10n.tr('艺人', 'Artists'),
            playable: false,
          ),
        ];
      }
      if (parentMediaId == _rootRecent) {
        final tracks = await core.recentlyPlayed(limit: 50);
        return tracks.map((t) => _trackToMediaItem(t, 'recent')).toList();
      }
      if (parentMediaId == _rootLoved) {
        final tracks = await core.lovedTracks(offset: 0, limit: 100);
        return tracks.map((t) => _trackToMediaItem(t, 'loved')).toList();
      }
      if (parentMediaId == _rootPlaylists) {
        final playlists = await core.listPlaylists();
        return playlists
            .map(
              (p) => MediaItem(
                id: 'lekis:playlist:${p.id}',
                title: p.name,
                playable: false,
                displaySubtitle: '${p.trackCount}',
              ),
            )
            .toList();
      }
      if (parentMediaId == _rootAlbums) {
        final albums = await core.listAlbums(
          sort: TrackSortDto.recentlyAdded,
          offset: 0,
          limit: 60,
        );
        return albums
            .map(
              (a) => MediaItem(
                id: 'lekis:album:${a.id}',
                title: a.title,
                artist: a.artistLine,
                playable: false,
              ),
            )
            .toList();
      }
      if (parentMediaId == _rootArtists) {
        final artists = await core.listArtists(offset: 0, limit: 80);
        return artists
            .map(
              (a) => MediaItem(
                id: 'lekis:artist:${a.id}',
                title: a.name,
                playable: false,
              ),
            )
            .toList();
      }
      if (parentMediaId.startsWith('lekis:playlist:')) {
        final id = int.tryParse(parentMediaId.substring('lekis:playlist:'.length));
        if (id == null) return const [];
        final entries = await core.playlistItems(
          playlistId: id,
          offset: 0,
          limit: 200,
        );
        return entries
            .where((e) => e.track != null)
            .map((e) => _trackToMediaItem(e.track!, 'playlist:$id'))
            .toList();
      }
      if (parentMediaId.startsWith('lekis:album:')) {
        final id = int.tryParse(parentMediaId.substring('lekis:album:'.length));
        if (id == null) return const [];
        final tracks = await core.albumTracks(albumId: id, offset: 0, limit: 200);
        return tracks.map((t) => _trackToMediaItem(t, 'album:$id')).toList();
      }
      if (parentMediaId.startsWith('lekis:artist:')) {
        final id = int.tryParse(parentMediaId.substring('lekis:artist:'.length));
        if (id == null) return const [];
        final tracks = await core.artistTracks(artistId: id, offset: 0, limit: 150);
        return tracks.map((t) => _trackToMediaItem(t, 'artist:$id')).toList();
      }
    } catch (e) {
      debugPrint('media session: getChildren($parentMediaId) failed: $e');
    }
    return const [];
  }

  MediaItem _trackToMediaItem(TrackRowDto t, String scope) {
    return MediaItem(
      id: 'lekis:play:$scope:${t.id}',
      title: t.title,
      artist: t.artistLine,
      album: t.albumTitle,
      duration: Duration(milliseconds: t.durationMs.toInt()),
      playable: true,
    );
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    try {
      if (!mediaId.startsWith('lekis:play:')) return;
      final rest = mediaId.substring('lekis:play:'.length);
      final lastColon = rest.lastIndexOf(':');
      if (lastColon <= 0) return;
      final scope = rest.substring(0, lastColon);
      final trackId = int.tryParse(rest.substring(lastColon + 1));
      if (trackId == null) return;

      if (scope == 'recent') {
        final rows = await core.recentlyPlayed(limit: 50);
        final ids = rows.map((r) => r.id).toList();
        final idx = ids.indexOf(trackId);
        if (idx >= 0) {
          core.playTracks(trackIds: Int64List.fromList(ids), start: idx);
          return;
        }
      } else if (scope == 'loved') {
        final rows = await core.lovedTracks(offset: 0, limit: 200);
        final ids = rows.map((r) => r.id).toList();
        final idx = ids.indexOf(trackId);
        if (idx >= 0) {
          core.playTracks(trackIds: Int64List.fromList(ids), start: idx);
          return;
        }
      } else if (scope.startsWith('album:')) {
        final albumId = int.tryParse(scope.substring('album:'.length));
        if (albumId != null) {
          final rows = await core.albumTracks(albumId: albumId, offset: 0, limit: 200);
          final ids = rows.map((r) => r.id).toList();
          final idx = ids.indexOf(trackId);
          if (idx >= 0) {
            core.playTracks(trackIds: Int64List.fromList(ids), start: idx);
            return;
          }
        }
      } else if (scope.startsWith('artist:')) {
        final artistId = int.tryParse(scope.substring('artist:'.length));
        if (artistId != null) {
          final rows = await core.artistTracks(artistId: artistId, offset: 0, limit: 200);
          final ids = rows.map((r) => r.id).toList();
          final idx = ids.indexOf(trackId);
          if (idx >= 0) {
            core.playTracks(trackIds: Int64List.fromList(ids), start: idx);
            return;
          }
        }
      } else if (scope.startsWith('playlist:')) {
        final plId = int.tryParse(scope.substring('playlist:'.length));
        if (plId != null) {
          final items = await core.playlistItems(playlistId: plId, offset: 0, limit: 300);
          final ids = items
              .where((e) => e.track != null)
              .map((e) => e.track!.id)
              .toList();
          final idx = ids.indexOf(trackId);
          if (idx >= 0) {
            core.playTracks(trackIds: Int64List.fromList(ids), start: idx);
            return;
          }
        }
      }
      core.playTracks(trackIds: Int64List.fromList([trackId]), start: 0);
    } catch (e) {
      debugPrint('media session: playFromMediaId($mediaId) failed: $e');
    }
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    try {
      final trimmed = query.trim();
      if (trimmed.isEmpty) {
        final recent = await core.recentlyPlayed(limit: 50);
        if (recent.isNotEmpty) {
          core.playTracks(
            trackIds: Int64List.fromList(recent.map((t) => t.id).toList()),
            start: 0,
          );
        }
        return;
      }
      final results = await core.search(text: trimmed, limit: 30);
      if (results.tracks.isNotEmpty) {
        core.playTracks(
          trackIds: Int64List.fromList(
            results.tracks.map((t) => t.id).toList(),
          ),
          start: 0,
        );
        return;
      }
      if (results.albums.isNotEmpty) {
        await core.playContext(
          context: PlayContextDto.album(albumId: results.albums.first.id),
          startIndex: 0,
        );
        return;
      }
      if (results.artists.isNotEmpty) {
        await core.playContext(
          context: PlayContextDto.artist(artistId: results.artists.first.id),
          startIndex: 0,
        );
      }
    } catch (e) {
      debugPrint('media session: playFromSearch($query) failed: $e');
    }
  }

  static bool _isPlaying(PlaybackStateDto s) =>
      s == PlaybackStateDto.playing ||
      s == PlaybackStateDto.buffering ||
      s == PlaybackStateDto.loading;

  static void _safe(void Function() f) {
    try {
      f();
    } catch (e) {
      debugPrint('media session: core call failed: $e');
    }
  }
}
