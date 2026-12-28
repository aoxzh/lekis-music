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
      androidNotificationChannelName: L10n.tr(
        '播放控制',
        'Playback',
        zhTw: '播放控制',
        ja: '再生コントロール',
      ),
      androidNotificationChannelDescription: L10n.tr(
        '月兔音乐播放控制',
        'Lekis Music playback controls',
        zhTw: '月兔音樂播放控制',
        ja: 'Lekis Music の再生コントロール',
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
  RepeatModeDto _repeat = RepeatModeDto.off;
  ShuffleModeDto _shuffle = ShuffleModeDto.off;
  bool _loved = false;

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
    _repeat = snap.repeat;
    _shuffle = snap.shuffle;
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
          case CoreEventDto_PlaybackOptionsChanged(
            :final repeat,
            :final shuffle,
          ):
            _applyOptions(repeat: repeat, shuffle: shuffle);
          case CoreEventDto_LibraryChanged(:final scope):
            if (scope == LibraryScopeDto.userState && _trackId != null) {
              unawaited(_refreshCurrentLoved(_trackId!));
            }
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

  void _applyOptions({
    required RepeatModeDto repeat,
    required ShuffleModeDto shuffle,
  }) {
    if (_repeat == repeat && _shuffle == shuffle) return;
    _repeat = repeat;
    _shuffle = shuffle;
    _pushPlaybackState();
    _syncMediaItemLoopMode();
  }

  void _syncMediaItemLoopMode() {
    final current = mediaItem.value;
    if (current == null) return;
    final updatedExtras = <String, dynamic>{
      ...?current.extras,
      'vivomusicmix.media.metadata.LOOP_MODE': _vivoLoopMode(_shuffle, _repeat),
    };
    mediaItem.add(current.copyWith(extras: updatedExtras));
  }

  Future<void> _refreshCurrentLoved(int trackId) async {
    try {
      final track = await core.getTrack(trackId: trackId);
      if (_trackId != trackId || track.loved == _loved) return;
      _loved = track.loved;
      final current = mediaItem.value;
      if (current != null && current.id == 'track:$trackId') {
        mediaItem.add(current.copyWith(rating: Rating.newHeartRating(_loved)));
      }
    } catch (e) {
      debugPrint('media session: refresh loved($trackId) failed: $e');
    }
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
          MediaAction.setRating,
          MediaAction.setRepeatMode,
          MediaAction.setShuffleMode,
        },
        processingState: processing,
        playing: playing,
        repeatMode: repeatModeToAudioService(_repeat),
        shuffleMode: shuffleModeToAudioService(_shuffle),
        updatePosition: Duration(milliseconds: _positionMs),
        updateTime: _positionAt,
        speed: 1.0,
      ),
    );
  }

  Future<void> _updateMediaItem(int? trackId, int durationMs) async {
    final seq = ++_metadataSeq;
    if (trackId == null) {
      _loved = false;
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
      _repeat = snap.repeat;
      _shuffle = snap.shuffle;
      _loved = track.loved;
      final vivoLoopMode = _vivoLoopMode(_shuffle, _repeat);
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
          rating: Rating.newHeartRating(track.loved),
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
  Future<void> setRating(Rating rating, [Map<String, dynamic>? extras]) async {
    final trackId = _trackId;
    if (trackId == null || trackId <= 0) return;
    final loved = ratingToLoved(rating);
    try {
      await core.setLoved(trackId: trackId, loved: loved);
      if (_trackId != trackId) return;
      _loved = loved;
      final current = mediaItem.value;
      if (current != null && current.id == 'track:$trackId') {
        mediaItem.add(current.copyWith(rating: Rating.newHeartRating(loved)));
      }
    } catch (e) {
      debugPrint('media session: setRating($trackId, $loved) failed: $e');
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final mode = repeatModeFromAudioService(repeatMode);
    _repeat = mode;
    _safe(() => core.setRepeat(mode: mode));
    _pushPlaybackState();
    _syncMediaItemLoopMode();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final mode = shuffleModeFromAudioService(shuffleMode);
    _shuffle = mode;
    _safe(() => core.setShuffle(mode: mode));
    _pushPlaybackState();
    _syncMediaItemLoopMode();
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
            title: L10n.tr(
              '最近播放',
              'Recently Played',
              zhTw: '最近播放',
              ja: '最近再生した曲',
            ),
            playable: false,
          ),
          MediaItem(
            id: _rootLoved,
            title: L10n.tr('我喜欢的', 'Favorites', zhTw: '我的最愛', ja: 'お気に入り'),
            playable: false,
          ),
          MediaItem(
            id: _rootPlaylists,
            title: L10n.tr('歌单', 'Playlists', zhTw: '播放清單', ja: 'プレイリスト'),
            playable: false,
          ),
          MediaItem(
            id: _rootAlbums,
            title: L10n.tr('专辑', 'Albums', zhTw: '專輯', ja: 'アルバム'),
            playable: false,
          ),
          MediaItem(
            id: _rootArtists,
            title: L10n.tr('艺人', 'Artists', zhTw: '藝人', ja: 'アーティスト'),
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
        final id = int.tryParse(
          parentMediaId.substring('lekis:playlist:'.length),
        );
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
        final tracks = await core.albumTracks(
          albumId: id,
          offset: 0,
          limit: 200,
        );
        return tracks.map((t) => _trackToMediaItem(t, 'album:$id')).toList();
      }
      if (parentMediaId.startsWith('lekis:artist:')) {
        final id = int.tryParse(
          parentMediaId.substring('lekis:artist:'.length),
        );
        if (id == null) return const [];
        final tracks = await core.artistTracks(
          artistId: id,
          offset: 0,
          limit: 150,
        );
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
          final rows = await core.albumTracks(
            albumId: albumId,
            offset: 0,
            limit: 200,
          );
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
          final rows = await core.artistTracks(
            artistId: artistId,
            offset: 0,
            limit: 200,
          );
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
          final items = await core.playlistItems(
            playlistId: plId,
            offset: 0,
            limit: 300,
          );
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
    await playFromMediaSearch(query, extras: extras);
  }

  static int _vivoLoopMode(ShuffleModeDto shuffle, RepeatModeDto repeat) =>
      switch ((shuffle, repeat)) {
        (ShuffleModeDto.off, RepeatModeDto.one) => 2, // LOOP_MODE_SINGLE
        (ShuffleModeDto.off, _) => 1, // LOOP_MODE_LIST
        _ => 3, // LOOP_MODE_RANDOM
      };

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

/// 将核心循环模式映射到 `audio_service`。
@visibleForTesting
AudioServiceRepeatMode repeatModeToAudioService(RepeatModeDto mode) =>
    switch (mode) {
      RepeatModeDto.off => AudioServiceRepeatMode.none,
      RepeatModeDto.all => AudioServiceRepeatMode.all,
      RepeatModeDto.one => AudioServiceRepeatMode.one,
    };

/// 将系统 `audio_service` 循环模式映射到核心。
@visibleForTesting
RepeatModeDto repeatModeFromAudioService(AudioServiceRepeatMode mode) =>
    switch (mode) {
      AudioServiceRepeatMode.none => RepeatModeDto.off,
      AudioServiceRepeatMode.one => RepeatModeDto.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => RepeatModeDto.all,
    };

/// 将核心随机模式映射到 `audio_service`。
@visibleForTesting
AudioServiceShuffleMode shuffleModeToAudioService(ShuffleModeDto mode) =>
    switch (mode) {
      ShuffleModeDto.off => AudioServiceShuffleMode.none,
      ShuffleModeDto.random ||
      ShuffleModeDto.smart => AudioServiceShuffleMode.all,
    };

/// 将系统 `audio_service` 随机模式映射到核心。
@visibleForTesting
ShuffleModeDto shuffleModeFromAudioService(AudioServiceShuffleMode mode) =>
    switch (mode) {
      AudioServiceShuffleMode.none => ShuffleModeDto.off,
      AudioServiceShuffleMode.all ||
      AudioServiceShuffleMode.group => ShuffleModeDto.random,
    };

/// 把 Android MediaSession 评分（Heart / Thumb / Percentage / Stars）转为收藏状态。
@visibleForTesting
bool ratingToLoved(Rating rating) => switch (rating.getRatingStyle()) {
  RatingStyle.heart => rating.hasHeart(),
  RatingStyle.thumbUpDown => rating.isThumbUp(),
  RatingStyle.percentage => rating.getPercentRating() > 0,
  RatingStyle.range3stars ||
  RatingStyle.range4stars ||
  RatingStyle.range5stars => rating.getStarRating() > 0,
  RatingStyle.none => false,
};

/// 语音搜歌直达播放：供 Android Auto `MediaSession.playFromSearch` 与
/// `MainActivity` 接收到的 `android.media.action.MEDIA_PLAY_FROM_SEARCH` 共用。
Future<void> playFromMediaSearch(
  String query, {
  Map<String, dynamic>? extras,
}) async {
  try {
    var trimmed = query.trim();
    if (trimmed.isEmpty && extras != null) {
      final parts = [
        extras['title'],
        extras['artist'],
        extras['album'],
      ].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty);
      trimmed = parts.join(' ');
    }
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
    final focus = (extras?['focus'] as String?)?.toLowerCase() ?? '';
    if (focus.contains('artist') && results.artists.isNotEmpty) {
      await core.playContext(
        context: PlayContextDto.artist(artistId: results.artists.first.id),
        startIndex: 0,
      );
      return;
    }
    if (focus.contains('album') && results.albums.isNotEmpty) {
      await core.playContext(
        context: PlayContextDto.album(albumId: results.albums.first.id),
        startIndex: 0,
      );
      return;
    }
    if (results.tracks.isNotEmpty) {
      core.playTracks(
        trackIds: Int64List.fromList(results.tracks.map((t) => t.id).toList()),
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
    debugPrint('media session: playFromMediaSearch($query) failed: $e');
  }
}
