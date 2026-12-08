// Shared playlist dialogs / commands used by the list and detail pages.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/progress_dialog.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lekis/src/features/playlists/playlist_strings.dart';

part 'playlist_actions_sort.dart';

/// 弹窗问歌单名；取消或空名字返回 `null`。
Future<String?> askPlaylistName(
  BuildContext context, {
  required String title,
  String initial = '',
  String? confirm,
}) async {
  final controller = TextEditingController(text: initial);
  final field = GlobalKey<FormFieldState<String>>();
  final result = await showLekisPanel<String>(
    context,
    dismissible: false,
    builder: (panel) {
      void submit() {
        if (field.currentState!.validate()) {
          Navigator.pop(panel, controller.text.trim());
        }
      }

      return LekisPanel(
        title: title,
        body: TextFormField(
          key: field,
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: PlaylistStrings.nameLabel),
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          validator: (value) =>
              (value ?? '').trim().isEmpty ? PlaylistStrings.nameEmpty : null,
          onFieldSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(panel),
            child: Text(PlaylistStrings.cancel),
          ),
          FilledButton(
            onPressed: submit,
            child: Text(confirm ?? PlaylistStrings.ok),
          ),
        ],
      );
    },
  );
  controller.dispose();
  return result;
}

Future<bool> confirmDeletePlaylist(
  BuildContext context,
  PlaylistDto playlist,
) async {
  final ok = await showLekisPanel<bool>(
    context,
    builder: (context) => LekisPanel(
      title: PlaylistStrings.deleteTitle,
      body: Text(
        playlist.kind == PlaylistKindDto.smart
            ? PlaylistStrings.deleteSmartBody(playlist.name)
            : PlaylistStrings.deleteBody(playlist.name),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(PlaylistStrings.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(PlaylistStrings.delete),
        ),
      ],
    ),
  );
  return ok ?? false;
}

void showPlaylistError(BuildContext context, Object error) {
  final text = error is CoreError ? error.detail : '$error';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(PlaylistStrings.actionFailed(text))));
}

/// 在核心里把整个歌单放进队列（智能歌单会实时求值）。
Future<void> playPlaylistContext(
  BuildContext context,
  PlaylistDto playlist, {
  int startIndex = 0,
  bool shuffle = false,
}) async {
  try {
    if (shuffle) {
      core.setShuffle(mode: ShuffleModeDto.random);
    }
    await core.playContext(
      context: PlayContextDto.playlist(playlistId: playlist.id),
      startIndex: startIndex,
    );
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  }
}

/// Create a new playlist from [tracks], preserving their order.
///
/// Track rows only carry local ids, so each row is resolved to its stable uid
/// before being added.
Future<void> saveTracksAsPlaylistFlow(
  BuildContext context,
  WidgetRef ref,
  List<TrackRowDto> tracks, {
  required String suggestedName,
}) async {
  if (tracks.isEmpty) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(PlaylistStrings.noTracksToSave)));
    return;
  }
  final name = await askPlaylistName(
    context,
    title: PlaylistStrings.saveAsPlaylist,
    initial: suggestedName,
    confirm: PlaylistStrings.save,
  );
  if (name == null || !context.mounted) return;

  final total = tracks.length;
  final progress = ValueNotifier<int>(0);
  final closeProgress = showProgressPanel(
    context,
    title: PlaylistStrings.savingPlaylist,
    progress: progress,
    builder: (done) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LinearProgressIndicator(
          value: total == 0 ? 0 : (done / total).clamp(0.0, 1.0),
        ),
        const SizedBox(height: LekisSpacing.md),
        Text('$done / $total'),
      ],
    ),
  );

  var saved = 0;
  var failed = 0;
  try {
    final playlistId = await core.createPlaylist(name: name);
    for (final row in tracks) {
      try {
        final track = await core.getTrack(trackId: row.id);
        await core.addToPlaylist(playlistId: playlistId, trackUid: track.uid);
        saved++;
      } catch (_) {
        failed++;
      }
      progress.value = saved + failed;
    }
    if (saved == 0) {
      try {
        await core.deletePlaylist(playlistId: playlistId);
      } catch (_) {
        // Best-effort cleanup; the empty result is the useful signal.
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(PlaylistStrings.savePlaylistEmpty)),
          );
      }
    } else {
      if (context.mounted) {
        ref.invalidate(playlistsProvider);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                PlaylistStrings.savedPlaylistTracks(saved, failed, name),
              ),
            ),
          );
      }
    }
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  } finally {
    await closeProgress();
  }
}

/// 删除并返回是否成功；调用方决定要不要 pop 详情页。
Future<bool> deletePlaylistFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
) async {
  if (!await confirmDeletePlaylist(context, playlist)) return false;
  try {
    await core.deletePlaylist(playlistId: playlist.id);
    // 事件会刷新 provider；这里主动失效一次，保证详情页立刻感知。
    if (context.mounted) {
      ref.invalidate(playlistsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(PlaylistStrings.deleted(playlist.name))),
        );
    }
    return true;
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
    return false;
  }
}

/// 重命名；成功返回新名字。
Future<String?> renamePlaylistFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
) async {
  final name = await askPlaylistName(
    context,
    title: PlaylistStrings.renameTitle,
    initial: playlist.name,
    confirm: PlaylistStrings.save,
  );
  if (name == null) return null;
  try {
    await core.renamePlaylist(playlistId: playlist.id, name: name);
    if (context.mounted) ref.invalidate(playlistsProvider);
    return name;
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
    return null;
  }
}

/// 歌单副标题：智能歌单显示"实时规则"，普通歌单显示曲目数。
String playlistSubtitle(PlaylistDto playlist) =>
    playlist.kind == PlaylistKindDto.smart
    ? PlaylistStrings.smartSubtitle
    : PlaylistStrings.songCount(playlist.trackCount);

/// Append another playlist's tracks to [target], preserving their order.
///
/// Only regular playlists can receive tracks; smart playlists are rule-driven.
Future<void> mergePlaylistFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto target,
  List<PlaylistDto> playlists,
) async {
  if (target.kind == PlaylistKindDto.smart) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(PlaylistStrings.mergeSmartTarget)));
    return;
  }
  final others = [
    for (final playlist in playlists)
      if (playlist.id != target.id) playlist,
  ];
  if (others.isEmpty) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(PlaylistStrings.mergeNoOthers)));
    return;
  }

  final source = await showLekisActionList(
    context,
    title: PlaylistStrings.mergePickTitle,
    actions: [
      for (final playlist in others)
        LekisMenuAction(
          playlist,
          playlist.kind == PlaylistKindDto.smart
              ? Icons.auto_awesome_rounded
              : Icons.queue_music_rounded,
          playlist.name,
          description: PlaylistStrings.songCount(playlist.trackCount),
        ),
    ],
  );
  if (source == null || !context.mounted) return;

  final confirmed = await showLekisPanel<bool>(
    context,
    builder: (dialog) => LekisPanel(
      title: PlaylistStrings.mergePlaylist,
      body: Text(PlaylistStrings.mergeBody(source.name, source.trackCount)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(PlaylistStrings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(PlaylistStrings.mergeAction),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final total = source.trackCount;
  final progress = ValueNotifier<int>(0);
  final closeProgress = showProgressPanel(
    context,
    title: PlaylistStrings.mergingPlaylist,
    progress: progress,
    builder: (done) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LinearProgressIndicator(
          value: total <= 0 ? null : (done / total).clamp(0.0, 1.0),
        ),
        const SizedBox(height: LekisSpacing.md),
        Text(total <= 0 ? '$done' : '$done / $total'),
      ],
    ),
  );

  var added = 0;
  var failed = 0;
  try {
    var offset = 0;
    const pageSize = 500;
    while (true) {
      final page = await core.playlistItems(
        playlistId: source.id,
        offset: offset,
        limit: pageSize,
      );
      if (page.isEmpty) break;
      for (final entry in page) {
        // Unresolved entries are placeholders; do not copy them.
        if (entry.track != null) {
          try {
            await core.addToPlaylist(
              playlistId: target.id,
              trackUid: entry.trackUid,
            );
            added++;
          } catch (_) {
            failed++;
          }
        }
        progress.value++;
      }
      offset += page.length;
      if (page.length < pageSize) break;
    }
    if (context.mounted) {
      ref.invalidate(playlistEntriesProvider(target.id));
      ref.invalidate(playlistsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(PlaylistStrings.mergedPlaylist(added, failed)),
          ),
        );
    }
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  } finally {
    await closeProgress();
  }
}

/// Duplicate a regular playlist into a new one, preserving order.
Future<void> duplicatePlaylistFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
) async {
  if (playlist.kind == PlaylistKindDto.smart) {
    try {
      final rules = await core.getPlaylistRules(playlistId: playlist.id);
      if (rules == null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(PlaylistStrings.duplicateSmartUnsupported),
              ),
            );
        }
        return;
      }
      if (!context.mounted) return;
      final name = await askPlaylistName(
        context,
        title: PlaylistStrings.duplicateTitle,
        initial: PlaylistStrings.duplicateName(playlist.name),
        confirm: PlaylistStrings.create,
      );
      if (name == null || !context.mounted) return;
      final newId = await core.createPlaylist(name: name);
      try {
        await core.setPlaylistRules(playlistId: newId, rules: rules);
      } catch (_) {
        try {
          await core.deletePlaylist(playlistId: newId);
        } catch (_) {
          // Best-effort cleanup; the original error is the useful one.
        }
        rethrow;
      }
      if (context.mounted) {
        ref.invalidate(playlistsProvider);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(PlaylistStrings.duplicatedSmart(name))),
          );
      }
    } catch (e) {
      if (context.mounted) showPlaylistError(context, e);
    }
    return;
  }
  final name = await askPlaylistName(
    context,
    title: PlaylistStrings.duplicateTitle,
    initial: PlaylistStrings.duplicateName(playlist.name),
    confirm: PlaylistStrings.create,
  );
  if (name == null || !context.mounted) return;
  final progress = ValueNotifier<int>(0);
  final closeProgress = showProgressPanel(
    context,
    title: PlaylistStrings.duplicating,
    progress: progress,
    builder: (done) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox.square(
          dimension: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: LekisSpacing.md),
        Text('$done'),
      ],
    ),
  );
  var saved = 0;
  try {
    final newId = await core.createPlaylist(name: name);
    var offset = 0;
    while (true) {
      final rows = await core.playlistItems(
        playlistId: playlist.id,
        offset: offset,
        limit: 200,
      );
      if (rows.isEmpty) break;
      for (final row in rows) {
        await core.addToPlaylist(playlistId: newId, trackUid: row.trackUid);
        saved++;
        progress.value = saved;
      }
      offset += rows.length;
    }
    if (context.mounted) {
      ref.invalidate(playlistsProvider);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(PlaylistStrings.duplicated(name, saved))),
        );
    }
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  } finally {
    await closeProgress();
  }
}
