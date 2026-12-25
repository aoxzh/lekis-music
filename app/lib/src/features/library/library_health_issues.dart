part of 'library_health_page.dart';

// ---------------------------------------------------------------------------
// 库健康
// ---------------------------------------------------------------------------

class _HealthTab extends ConsumerWidget {
  const _HealthTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(libraryHealthSummaryProvider).value;
    final tab = ref.watch(healthKindProvider);
    final list = ref.watch(healthEntriesProvider(tab));
    final scan = ref.watch(healthScanProvider);
    final scanning = scan.isLoading;
    final header = _HealthHeader(
      summary: summary,
      selected: tab,
      scanning: scanning,
      onSelect: (next) => ref.read(healthKindProvider.notifier).set(next),
      onScan: () => _scan(context, ref),
    );

    return ListenableBuilder(
      listenable: list,
      builder: (context, _) {
        if (list.error != null) {
          return _FlatList(
            header: header,
            itemCount: 1,
            itemBuilder: (_, _) =>
                _InlineError(error: list.error!, onRetry: list.retry),
          );
        }
        if (list.isInitialLoading) {
          return _FlatList(
            header: header,
            itemCount: 1,
            itemBuilder: (_, _) => const _LoadingBlock(),
          );
        }
        if (list.isEmpty) {
          return _FlatList(
            header: header,
            itemCount: 1,
            itemBuilder: (_, _) => _EmptyHealth(
              tab: tab,
              totalTracks: summary?.totalTracks.toInt() ?? 0,
              summaryLoaded: summary != null,
              onScan: scanning ? null : () => _scan(context, ref),
            ),
          );
        }
        return _FlatList(
          header: header,
          itemCount: list.itemCount,
          itemBuilder: (context, index) {
            final entry = list.itemAt(index);
            if (entry == null) return const _LoadingRow();
            return _HealthEntryRow(entry: entry);
          },
        );
      },
    );
  }

  Future<void> _scan(BuildContext context, WidgetRef ref) async {
    final report = await ref.read(healthScanProvider.notifier).scan();
    if (!context.mounted) return;
    if (report == null) {
      final error = ref.read(healthScanProvider).error;
      showFeatureSnack(
        context,
        error == null
            ? L10n.arb.sourcesDiscoveryError
            : L10n.arb.libraryScanFailed(describeCoreError(error)),
      );
      return;
    }
    final checked = report.filesChecked.toInt();
    final unreadable = report.unreadable.toInt();
    final failed = report.failedSources;
    showFeatureSnack(
      context,
      failed > 0
          ? L10n.arb.libraryScanCompleteWithFailed(checked, unreadable, failed)
          : L10n.arb.libraryScanCompleteFilesCheckedUnreadable(
              checked,
              unreadable,
            ),
    );
  }
}

class _HealthHeader extends ConsumerWidget {
  const _HealthHeader({
    required this.summary,
    required this.selected,
    required this.scanning,
    required this.onSelect,
    required this.onScan,
  });

  final LibraryHealthSummaryDto? summary;
  final HealthTabKind selected;
  final bool scanning;
  final ValueChanged<HealthTabKind> onSelect;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.lekisColors;
    final enriching = ref.watch(enrichProgressProvider)?.running == true;
    final tracks = summary?.totalTracks.toInt();
    void refreshAfterEnrich() {
      ref.invalidate(libraryHealthSummaryProvider);
      ref.invalidate(healthEntriesProvider);
    }

    BigInt? countOf(HealthTabKind kind) => switch (kind) {
      HealthTabKind.missingCover => summary?.missingCover,
      HealthTabKind.missingLyrics => summary?.missingLyrics,
      HealthTabKind.missingTags => summary?.missingTags,
      HealthTabKind.fakeLossless => summary?.fakeLossless,
      HealthTabKind.unreadable => summary?.unreadableFiles,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: context.l10n.arb.libraryScan,
          children: [
            SettingsTile(
              icon: Icons.health_and_safety_outlined,
              title: tracks == null
                  ? context.l10n.arb.libraryLoadingLibrary
                  : context.l10n.arb.libraryTracksInLibrary(tracks),
              subtitle: Text(context.l10n.arb.libraryChecksThatEveryFileCan),
              trailing: scanning
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TextButton(
                      onPressed: onScan,
                      child: Text(context.l10n.arb.libraryScanFiles),
                    ),
            ),
          ],
        ),
        SettingsSection(
          title: context.l10n.arb.libraryCategories,
          children: [
            for (final kind in HealthTabKind.values)
              Semantics(
                selected: kind == selected,
                child: SettingsTile(
                  icon: _healthIcon(kind.kind),
                  title: kind.label,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_count(countOf(kind))),
                      const SizedBox(width: LekisSpacing.sm),
                      Icon(
                        kind == selected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 20,
                        color: kind == selected
                            ? colors.accent
                            : colors.onSurfaceVariant,
                      ),
                    ],
                  ),
                  onTap: () => onSelect(kind),
                ),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(child: SettingsSectionHeader(selected.label)),
            if (selected == HealthTabKind.missingCover &&
                (summary?.missingCover.toInt() ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(right: settingsRowInset),
                child: FilledButton.tonalIcon(
                  key: const ValueKey('health.enrich-missing-covers'),
                  onPressed: enriching
                      ? null
                      : () => enrichMissingFromLibraryFlow(
                          context,
                          scope: EnrichScope.artwork,
                          onCompleted: refreshAfterEnrich,
                        ),
                  icon: const Icon(Icons.image_search_outlined, size: 18),
                  label: Text(context.l10n.arb.libraryFetchMissingCovers),
                ),
              ),
            if (selected == HealthTabKind.missingLyrics &&
                (summary?.missingLyrics.toInt() ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(right: settingsRowInset),
                child: FilledButton.tonalIcon(
                  key: const ValueKey('health.enrich-missing-lyrics'),
                  onPressed: enriching
                      ? null
                      : () => enrichMissingFromLibraryFlow(
                          context,
                          scope: EnrichScope.lyrics,
                          onCompleted: refreshAfterEnrich,
                        ),
                  icon: const Icon(Icons.lyrics_outlined, size: 18),
                  label: Text(context.l10n.arb.libraryFetchMissingLyrics),
                ),
              ),
          ],
        ),
      ],
    );
  }

  static String _count(BigInt? value) =>
      value == null ? '—' : value.toInt().toString();
}

class _HealthEntryRow extends ConsumerWidget {
  const _HealthEntryRow({required this.entry});

  final LibraryHealthEntryDto entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final title = entry.title.trim().isEmpty
        ? L10n.arb.libraryUnknownTitle
        : entry.title;
    final artist = entry.artistLine.trim().isEmpty
        ? context.l10n.unknownArtist
        : entry.artistLine;
    final album = entry.albumTitle?.trim();
    final tech = _trackTech(
      format: entry.format,
      codec: entry.codec,
      bitrateKbps: entry.bitrateKbps,
      bitDepth: entry.bitDepth,
      sampleRate: entry.sampleRate,
      sizeBytes: entry.sizeBytes.toInt(),
      durationMs: entry.durationMs.toInt(),
    );
    final lines = <Widget>[
      Text(
        [artist, if (album != null && album.isNotEmpty) album].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      if (entry.path.isNotEmpty)
        Text(
          _displayPath(entry.path),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      if (entry.detail != null && entry.detail!.isNotEmpty)
        Text(
          entry.detail!,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
        ),
      if (tech.isNotEmpty) Text(tech),
    ];
    return SettingsTile(
      icon: _healthIcon(entry.kind),
      title: title,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const SizedBox(height: LekisSpacing.xxs),
            lines[i],
          ],
        ],
      ),
      trailing: entry.kind == HealthIssueKindDto.unreadable
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (entry.kind == HealthIssueKindDto.missingCover)
                  IconButton(
                    tooltip: context.l10n.arb.libraryFetchCover,
                    onPressed: () => enrichTracksFlow(context, [
                      entry.trackId.toInt(),
                    ], scope: EnrichScope.artwork),
                    icon: const Icon(Icons.image_search_outlined),
                  )
                else if (entry.kind == HealthIssueKindDto.missingLyrics)
                  IconButton(
                    tooltip: context.l10n.arb.libraryFetchLyrics,
                    onPressed: () => enrichTracksFlow(context, [
                      entry.trackId.toInt(),
                    ], scope: EnrichScope.lyrics),
                    icon: const Icon(Icons.lyrics_outlined),
                  ),
                IconButton(
                  tooltip: context.l10n.arb.actionPlay,
                  onPressed: () => ref.read(playerActionsProvider).playTracks([
                    entry.trackId.toInt(),
                  ]),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              ],
            ),
      onTap: entry.albumId == null
          ? null
          : () =>
                Navigator.of(context)
                    .push(AlbumDetailPage.route(entry.albumId!.toInt())),
    );
  }
}

class _EmptyHealth extends StatelessWidget {
  const _EmptyHealth({
    required this.tab,
    required this.totalTracks,
    required this.summaryLoaded,
    required this.onScan,
  });

  final HealthTabKind tab;
  final int totalTracks;
  final bool summaryLoaded;
  final VoidCallback? onScan;

  @override
  Widget build(BuildContext context) {
    if (!summaryLoaded) {
      return SizedBox(
        height: 380,
        child: LekisEmptyState(
          mascot: LekisMascotPose.running,
          mascotSize: 112,
          eyebrow: L10n.arb.libraryHealth,
          title: L10n.arb.libraryLoadingLibrary2,
          message: L10n.arb.libraryOnceTracksAndDuplicatesAre,
        ),
      );
    }
    if (totalTracks == 0) {
      return SizedBox(
        height: 380,
        child: LekisEmptyState(
          mascot: LekisMascotPose.jumping,
          mascotSize: 112,
          eyebrow: L10n.arb.libraryHealth,
          title: L10n.arb.libraryYourLibraryIsEmpty,
          message: L10n.arb.libraryAddALocalFolderOr,
        ),
      );
    }
    final message = switch (tab) {
      HealthTabKind.missingCover => L10n.arb.libraryEveryTrackHasArtworkIts,
      HealthTabKind.missingLyrics => L10n.arb.libraryNoTracksAreMissingLyrics,
      HealthTabKind.missingTags => L10n.arb.libraryEveryTrackHasATitle,
      HealthTabKind.fakeLossless => L10n.arb.libraryNoSuspiciouslyLowBitratesOr,
      HealthTabKind.unreadable => L10n.arb.libraryTheLastScanFoundNo,
    };
    return SizedBox(
      height: 380,
      child: LekisEmptyState(
        mascot: LekisMascotPose.thumbsUp,
        mascotSize: 112,
        eyebrow: tab.label,
        title: tab == HealthTabKind.unreadable
            ? L10n.arb.libraryNoUnreadableFiles
            : L10n.arb.libraryNoIssuesHere,
        message: message,
        action: tab == HealthTabKind.unreadable
            ? FilledButton.tonalIcon(
                onPressed: onScan,
                icon: const Icon(Icons.health_and_safety_outlined),
                label: Text(L10n.arb.libraryScanForDamagedFiles),
              )
            : null,
      ),
    );
  }
}
