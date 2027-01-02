// Canonical Queue Sessions / Queue Stash sheet and shared QueueStashBar.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_stash_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisNavForeground;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

export 'package:lekis/src/features/player/queue_stash_providers.dart'
    show maxQueueStashNameChars;

part 'queue_stash_sheet_widgets.dart';

/// Opens the canonical Queue Sessions / Queue Stash sheet (centered dialog on
/// desktop, full-height bottom sheet on mobile / DAPs, inheriting on-media
/// glass over artwork).
Future<void> showQueueStashSheet(BuildContext context) {
  return showLekisSheet<void>(
    context,
    heightFactor: UiProfile.current.prefersSheets ? 1.0 : 0.72,
    builder: (sheet) =>
        QueueStashSheet(onClose: () => Navigator.of(sheet).maybePop()),
  );
}

/// Prompts the user for a queue session name; returns `null` when cancelled.
Future<String?> askQueueStashName(
  BuildContext context, {
  required String title,
  String initial = '',
  String? confirmLabel,
}) async {
  final arb = context.l10n.arb;
  final initialText = initial.runes.length > maxQueueStashNameChars
      ? String.fromCharCodes(initial.runes.take(maxQueueStashNameChars))
      : initial;
  final controller = TextEditingController(text: initialText);
  if (initialText.isNotEmpty) {
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: initialText.length,
    );
  }
  final fieldKey = GlobalKey<FormFieldState<String>>();
  final result = await showLekisPanel<String>(
    context,
    dismissible: false,
    builder: (panel) {
      void submit() {
        if (fieldKey.currentState?.validate() ?? false) {
          Navigator.of(panel).pop(controller.text.trim());
        }
      }

      return LekisPanel(
        title: title,
        body: TextFormField(
          key: fieldKey,
          controller: controller,
          autofocus: true,
          maxLength: maxQueueStashNameChars,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(labelText: arb.queueStashNameLabel),
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          validator: (value) =>
              (value ?? '').trim().isEmpty ? arb.queueStashNameEmpty : null,
          onFieldSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(panel).pop(),
            child: Text(arb.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('queue-stash.name-dialog.confirm'),
            onPressed: submit,
            child: Text(confirmLabel ?? arb.queueStashSaveAction),
          ),
        ],
      );
    },
  );
  controller.dispose();
  return result;
}

/// Prompts for a name and saves the current playback queue (either as a new
/// session or overwriting [overwriteTarget]).
Future<QueueStashSummaryDto?> showSaveQueueStashDialog(
  BuildContext context,
  WidgetRef ref, {
  QueueStashSummaryDto? overwriteTarget,
}) async {
  final arb = context.l10n.arb;
  final actions = ref.read(queueStashActionsProvider);
  final suggested =
      overwriteTarget?.name ?? await actions.suggestDefaultName(arb);
  if (!context.mounted) return null;
  final name = await askQueueStashName(
    context,
    title: overwriteTarget != null
        ? arb.queueStashOverwriteConfirmTitle
        : arb.queueStashSaveCurrent,
    initial: suggested,
    confirmLabel: arb.queueStashSaveAction,
  );
  if (name == null || !context.mounted) return null;
  return actions.saveCurrent(
    context,
    name: name,
    overwriteId: overwriteTarget?.id,
  );
}

/// Prompts for a new name and renames [stash].
Future<QueueStashSummaryDto?> showRenameQueueStashDialog(
  BuildContext context,
  WidgetRef ref,
  QueueStashSummaryDto stash,
) async {
  final arb = context.l10n.arb;
  final name = await askQueueStashName(
    context,
    title: arb.queueStashRenameTitle,
    initial: stash.name,
    confirmLabel: arb.queueStashSaveAction,
  );
  if (name == null || !context.mounted) return null;
  return ref
      .read(queueStashActionsProvider)
      .rename(context, id: stash.id, name: name);
}

/// Asks for confirmation before overwriting [stash] with the current queue.
Future<QueueStashSummaryDto?> confirmOverwriteQueueStash(
  BuildContext context,
  WidgetRef ref,
  QueueStashSummaryDto stash,
) async {
  final arb = context.l10n.arb;
  final confirmed = await showLekisPanel<bool>(
    context,
    builder: (dialog) => LekisPanel(
      title: arb.queueStashOverwriteConfirmTitle,
      body: Text(arb.queueStashOverwriteConfirmBody(stash.name)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(arb.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('queue-stash.overwrite-dialog.confirm'),
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(arb.queueStashSaveAction),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return null;
  return ref
      .read(queueStashActionsProvider)
      .saveCurrent(context, name: stash.name, overwriteId: stash.id);
}

/// Asks for confirmation before deleting [stash].
Future<bool> confirmDeleteQueueStash(
  BuildContext context,
  WidgetRef ref,
  QueueStashSummaryDto stash,
) async {
  final arb = context.l10n.arb;
  final confirmed = await showLekisPanel<bool>(
    context,
    builder: (dialog) => LekisPanel(
      title: arb.queueStashDeleteConfirmTitle,
      body: Text(arb.queueStashDeleteConfirmBody(stash.name)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: Text(arb.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('queue-stash.delete-dialog.confirm'),
          style: LekisButtonStyles.destructiveFilled(dialog),
          onPressed: () => Navigator.of(dialog).pop(true),
          child: Text(arb.playlistDelete),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  return ref.read(queueStashActionsProvider).delete(context, stash);
}

enum _StartNewChoice { discard, saveFirst }

/// Starts a fresh empty queue. If the current queue is non-empty and unsaved,
/// offers the choice to save it first or discard it.
Future<bool> showStartNewQueueFlow(BuildContext context, WidgetRef ref) async {
  final queueLength = ref.read(playbackProvider).queueLength;
  final activeId = ref.read(activeQueueStashIdProvider);
  final actions = ref.read(queueStashActionsProvider);

  if (queueLength == 0 || activeId != null) {
    return actions.startNew(context);
  }

  final arb = context.l10n.arb;
  final choice = await showLekisPanel<_StartNewChoice>(
    context,
    builder: (dialog) => LekisPanel(
      title: arb.queueStashNewEmptyQueue,
      body: Text(arb.queueStashNewQueueConfirmBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: Text(arb.actionCancel),
        ),
        OutlinedButton(
          key: const ValueKey('queue-stash.new-queue.discard'),
          onPressed: () => Navigator.of(dialog).pop(_StartNewChoice.discard),
          child: Text(arb.queueStashDiscardAndStartNew),
        ),
        FilledButton(
          key: const ValueKey('queue-stash.new-queue.save-first'),
          onPressed: () => Navigator.of(dialog).pop(_StartNewChoice.saveFirst),
          child: Text(arb.queueStashSaveAndStartNew),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;

  if (choice == _StartNewChoice.discard) {
    return actions.startNew(context);
  }

  final suggested = await actions.suggestDefaultName(arb);
  if (!context.mounted) return false;
  final name = await askQueueStashName(
    context,
    title: arb.queueStashSaveCurrent,
    initial: suggested,
    confirmLabel: arb.queueStashSaveAndStartNew,
  );
  if (name == null || !context.mounted) return false;
  return actions.startNew(context, stashCurrentAs: name);
}

/// Canonical sheet body for saving, switching, renaming, overwriting, and
/// deleting named queue sessions.
class QueueStashSheet extends ConsumerWidget {
  const QueueStashSheet({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stashesAsync = ref.watch(queueStashesProvider);
    final stashes = stashesAsync.value ?? const [];
    final activeId = ref.watch(activeQueueStashIdProvider);
    final activeStash = ref.watch(activeQueueStashProvider);
    final switchingId = ref.watch(queueStashSwitchingIdProvider);
    final queueLength = ref.watch(
      playbackProvider.select((s) => s.queueLength),
    );
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final arb = context.l10n.arb;

    return Column(
      key: const ValueKey('queue-stash.sheet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            LekisSpacing.xl,
            0,
            onClose == null ? LekisSpacing.xl : LekisSpacing.md,
            LekisSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(Icons.bookmarks_rounded, size: 22, color: colors.accent),
              const SizedBox(width: LekisSpacing.sm),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Semantics(
                        header: true,
                        child: Text(
                          arb.queueStashSheetTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ),
                    if (stashes.isNotEmpty) ...[
                      const SizedBox(width: LekisSpacing.xs),
                      Badge(label: Text('${stashes.length}')),
                    ],
                  ],
                ),
              ),
              if (onClose != null)
                IconButton(
                  key: const ValueKey('queue-stash.sheet.close'),
                  tooltip: arb.connectClose,
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.outline.withValues(alpha: 0.5)),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              LekisSpacing.lg,
              LekisSpacing.md,
              LekisSpacing.lg,
              LekisSpacing.xl,
            ),
            children: [
              _SheetActionStrip(
                queueLength: queueLength,
                activeStash: activeStash,
                onDismiss: onClose,
              ),
              const SizedBox(height: LekisSpacing.md),
              if (stashesAsync.isLoading && !stashesAsync.hasValue)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: LekisSpacing.xxl),
                  child: Center(
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (stashes.isEmpty)
                _StashEmptyState(
                  title: arb.queueStashEmptyTitle,
                  detail: arb.queueStashEmptyDetail,
                )
              else
                for (var i = 0; i < stashes.length; i++) ...[
                  if (i > 0) const SizedBox(height: LekisSpacing.sm),
                  _QueueStashListItem(
                    key: ValueKey('queue-stash.sheet.item-${stashes[i].id}'),
                    stash: stashes[i],
                    isActive: activeId == stashes[i].id,
                    isSwitching: switchingId != null,
                    isSwitchingThis: switchingId == stashes[i].id,
                    canOverwrite: queueLength > 0,
                    onSwitch: (autoPlay) async {
                      final res = await ref
                          .read(queueStashActionsProvider)
                          .switchTo(context, stashes[i], autoPlay: autoPlay);
                      if (res != null && context.mounted) {
                        onClose?.call();
                      }
                    },
                    onOverwrite: () => unawaited(
                      confirmOverwriteQueueStash(context, ref, stashes[i]),
                    ),
                    onRename: () => unawaited(
                      showRenameQueueStashDialog(context, ref, stashes[i]),
                    ),
                    onDelete: () => unawaited(
                      confirmDeleteQueueStash(context, ref, stashes[i]),
                    ),
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SheetActionStrip extends ConsumerWidget {
  const _SheetActionStrip({
    required this.queueLength,
    required this.activeStash,
    this.onDismiss,
  });

  final int queueLength;
  final QueueStashSummaryDto? activeStash;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arb = context.l10n.arb;
    final active = activeStash;
    final actions = ref.read(queueStashActionsProvider);

    return Wrap(
      spacing: LekisSpacing.sm,
      runSpacing: LekisSpacing.sm,
      children: [
        if (queueLength > 0 && active != null) ...[
          FilledButton.icon(
            key: const ValueKey('queue-stash.sheet.update-active'),
            onPressed: () => unawaited(
              actions.saveCurrent(
                context,
                name: active.name,
                overwriteId: active.id,
              ),
            ),
            icon: const Icon(Icons.bookmark_added_rounded, size: 18),
            label: Text(
              arb.queueStashUpdateActive(active.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          OutlinedButton.icon(
            key: const ValueKey('queue-stash.sheet.save-copy'),
            onPressed: () => unawaited(showSaveQueueStashDialog(context, ref)),
            icon: const Icon(Icons.bookmark_add_outlined, size: 18),
            label: Text(
              arb.queueStashSaveAsNew,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ] else if (queueLength > 0)
          FilledButton.icon(
            key: const ValueKey('queue-stash.sheet.save-current'),
            onPressed: () => unawaited(showSaveQueueStashDialog(context, ref)),
            icon: const Icon(Icons.bookmark_add_rounded, size: 18),
            label: Text(
              arb.queueStashSaveCurrent,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        OutlinedButton.icon(
          key: const ValueKey('queue-stash.sheet.new-queue'),
          onPressed: queueLength > 0 || active != null
              ? () async {
                  final ok = await showStartNewQueueFlow(context, ref);
                  if (ok && context.mounted) {
                    onDismiss?.call();
                  }
                }
              : null,
          icon: const Icon(Icons.playlist_add_rounded, size: 18),
          label: Text(
            arb.queueStashNewEmptyQueue,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
