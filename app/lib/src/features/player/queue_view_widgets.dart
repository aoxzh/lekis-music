part of 'queue_view.dart';

List<LekisMenuAction<String>> _buildQueueTrackMenuActions(
  BuildContext context,
  WidgetRef ref,
  TrackRowDto row, {
  required VoidCallback? moveToNext,
}) {
  final fileGateway = ref.read(localFileGatewayProvider);
  final currentTrack = ref.read(currentTrackProvider).value;
  final rowUid = currentTrack?.id == row.id ? currentTrack?.uid : null;
  final canLocate = canLocateTrackInFolder(row, trackUid: rowUid);
  final canReveal = canLocate && row.isLocal && fileGateway.canReveal;
  final canDeleteFile = canDeleteLocalFile(row, gateway: fileGateway);
  return [
    if (moveToNext != null)
      LekisMenuAction(
        'next',
        Icons.queue_play_next_rounded,
        moveToNextLabel(context),
      ),
    LekisMenuAction(
      'playlist',
      Icons.playlist_add_rounded,
      context.l10n.arb.playlistAddToPlaylist,
    ),
    if (canLocate)
      LekisMenuAction(
        'locate',
        Icons.drive_file_move_outlined,
        context.l10n.arb.localFileLocateInLibraryFolder,
        startsGroup: true,
      ),
    if (canReveal)
      LekisMenuAction(
        'reveal',
        Icons.folder_open_rounded,
        revealFileMenuLabel(context, gateway: fileGateway),
      ),
    LekisMenuAction(
      'remove',
      Icons.close_rounded,
      context.l10n.arb.playerRemoveFromQueue,
      destructive: true,
      startsGroup: true,
    ),
    if (canDeleteFile)
      LekisMenuAction(
        'delete',
        Icons.delete_forever_outlined,
        context.l10n.arb.localFileDeleteFromDisk,
        destructive: true,
      ),
  ];
}

/// Mobile queue sheet body with an `Up Next | History` switcher.
class QueueView extends StatefulWidget {
  const QueueView({super.key, this.onClose});

  /// Optional close callback shown in the sheet header when non-null.
  final VoidCallback? onClose;

  @override
  State<QueueView> createState() => _QueueViewState();
}

class _QueueViewState extends State<QueueView> {
  QueueTab _tab = QueueTab.upNext;
  final _jumpSignal = ValueNotifier<int>(0);

  @override
  void dispose() {
    _jumpSignal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final horizontalInset = MediaQuery.sizeOf(context).width >= 600
        ? LekisSpacing.lg
        : LekisSpacing.xl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalInset,
            0,
            horizontalInset,
            LekisSpacing.sm,
          ),
          child: Consumer(
            builder: (context, ref, _) {
              final queue = ref.watch(
                playbackProvider.select(
                  (s) => (length: s.queueLength, index: s.queueIndex),
                ),
              );
              return Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            _tab == QueueTab.history
                                ? l10n.arb.playerQueueHistory
                                : l10n.queue,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        if (_tab == QueueTab.upNext) ...[
                          const SizedBox(width: LekisSpacing.sm),
                          Text(
                            l10n.arb.playerTracks3(queue.length),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: context.lekisColors.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_tab == QueueTab.upNext && queue.index != null)
                    IconButton(
                      key: const ValueKey('queue-view.jump-to-current'),
                      tooltip: l10n.arb.playerJumpToNowPlaying,
                      onPressed: () => _jumpSignal.value++,
                      icon: const Icon(Icons.my_location_rounded),
                    ),
                  if (_tab == QueueTab.upNext)
                    const AutoplayToggleButton(
                      key: ValueKey('queue-view.autoplay'),
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      key: const ValueKey('queue-view.close'),
                      tooltip: l10n.arb.playerCloseQueue,
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              );
            },
          ),
        ),
        QueueTabSwitcher(
          selected: _tab,
          onSelected: (next) => setState(() => _tab = next),
          padding: EdgeInsets.fromLTRB(
            horizontalInset,
            0,
            horizontalInset,
            LekisSpacing.sm,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _tab == QueueTab.history
              ? const QueueHistoryList()
              : QueueList(jumpSignal: _jumpSignal),
        ),
      ],
    );
  }
}

/// Opens the queue: a right-hand side panel on expanded / wide windows and
/// on every desktop window, the familiar bottom sheet on medium / compact
/// phones and tablets.
Future<void> showQueueSheet(BuildContext context) {
  if (usesQueueSidePanel(context)) return showQueueSidePanel(context);
  return _showQueueBottomSheet(context);
}

Future<void> _showQueueBottomSheet(BuildContext context) {
  return showLekisSheet<void>(
    context,
    heightFactor: null,
    builder: (context) => Padding(
      // Keep the queue still while a covering editor raises its keyboard.
      padding: EdgeInsets.only(
        bottom: ModalRoute.isCurrentOf(context) == true
            ? MediaQuery.viewInsetsOf(context).bottom
            : 0,
      ),
      child: FractionallySizedBox(
        heightFactor: 1.0,
        child: QueueView(onClose: () => Navigator.of(context).maybePop()),
      ),
    ),
  );
}
