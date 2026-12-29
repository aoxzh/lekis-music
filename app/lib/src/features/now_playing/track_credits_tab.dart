part of 'signal_path_credits_sheet.dart';

class _CreditsTab extends ConsumerWidget {
  const _CreditsTab({
    required this.track,
    required this.creditsOverride,
    required this.signalPath,
  });

  final TrackRowDto? track;
  final TrackCreditsInfo? creditsOverride;
  final SignalPathDto? signalPath;

  Future<void> _copyFilePath(BuildContext context, String filePath) async {
    final arb = context.l10n.arb;
    await Clipboard.setData(ClipboardData(text: filePath));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(arb.creditsPathCopied)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;

    final currentTrack = ref.watch(currentTrackProvider).value;
    final trackId = track?.id ?? currentTrack?.id;
    final asyncCredits = creditsOverride != null || trackId == null
        ? null
        : ref.watch(trackCreditsProvider(trackId));
    final loaded = creditsOverride ?? asyncCredits?.value;

    final title =
        _clean(loaded?.title) ??
        _clean(track?.title) ??
        _clean(currentTrack?.title);
    final artist =
        _clean(loaded?.artist) ??
        _clean(track?.artistLine) ??
        _clean(
          currentTrack?.artists
              .map((a) => a.trim())
              .where((a) => a.isNotEmpty)
              .join(' / '),
        );
    final album =
        _clean(loaded?.album) ??
        _clean(track?.albumTitle) ??
        _clean(currentTrack?.albumTitle);
    final albumArtist = _clean(loaded?.albumArtist);
    final composer = _clean(loaded?.composer);
    final work = _clean(loaded?.work);
    final movement = _clean(loaded?.movement);
    final year = loaded?.year ?? currentTrack?.year;
    final genresList = loaded != null && loaded.genres.isNotEmpty
        ? loaded.genres
        : (currentTrack?.genres ?? const <String>[]);
    final genre = _clean(
      genresList.map((g) => g.trim()).where((g) => g.isNotEmpty).join(', '),
    );
    final playCount = loaded?.playCount ?? currentTrack?.playCount.toInt();
    final replaygainDb = signalPath?.replaygainDb;
    final filePath = _clean(loaded?.filePath);
    final fileGateway = ref.read(localFileGatewayProvider);
    final isLocalTrack = track?.isLocal ?? currentTrack?.isLocal ?? false;
    final canRevealTrack =
        fileGateway.canReveal && trackId != null && trackId > 0 && isLocalTrack;

    final rows = <({String label, String value, bool tabular})>[
      if (title != null)
        (label: arb.enrichTagTitle, value: title, tabular: false),
      if (artist != null)
        (label: arb.enrichTagArtists, value: artist, tabular: false),
      if (album != null)
        (label: arb.enrichTagAlbum, value: album, tabular: false),
      if (albumArtist != null)
        (label: arb.creditsAlbumArtist, value: albumArtist, tabular: false),
      if (composer != null)
        (label: arb.creditsComposer, value: composer, tabular: false),
      if (work != null) (label: arb.creditsWork, value: work, tabular: false),
      if (movement != null)
        (label: arb.creditsMovement, value: movement, tabular: false),
      if (year != null && year > 0)
        (label: arb.creditsYear, value: '$year', tabular: true),
      if (genre != null)
        (label: arb.creditsGenre, value: genre, tabular: false),
      if (playCount != null)
        (label: arb.creditsPlayCount, value: '$playCount', tabular: true),
      if (replaygainDb != null)
        (
          label: arb.signalPathReplayGain,
          value: _formatDb(replaygainDb),
          tabular: true,
        ),
    ];

    final rawQuality =
        _clean(loaded?.qualityBadge) ??
        _clean(track?.qualityBadge) ??
        _clean(currentTrack?.qualityBadge);
    final hasAudioProps =
        (signalPath != null &&
            (signalPath!.isDop || _clean(signalPath!.sourceCodec) != null)) ||
        rawQuality != null;

    if (rows.isEmpty && filePath == null && !hasAudioProps) {
      if (asyncCredits != null && asyncCredits.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        key: const ValueKey('credits.empty'),
        child: Padding(
          padding: const EdgeInsets.all(LekisSpacing.xl),
          child: Text(
            arb.signalPathIdle,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return ListView(
      key: const ValueKey('credits.list'),
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.md,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      children: [
        if (hasAudioProps) ...[
          _CreditsAudioPropertiesCard(
            key: const ValueKey('credits.audio-properties-card'),
            signalPath: signalPath,
            rawQualityBadge: rawQuality,
          ),
          if (rows.isNotEmpty || filePath != null)
            const SizedBox(height: LekisSpacing.md),
        ],
        for (var i = 0; i < rows.length; i++) ...[
          _CreditRow(
            label: rows[i].label,
            value: rows[i].value,
            tabular: rows[i].tabular,
          ),
          if (i < rows.length - 1)
            Divider(height: 1, color: colors.outline.withValues(alpha: 0.4)),
        ],
        if (filePath != null) ...[
          if (rows.isNotEmpty) const SizedBox(height: LekisSpacing.lg),
          Container(
            key: const ValueKey('credits.file-path-card'),
            padding: const EdgeInsets.all(LekisSpacing.md),
            decoration: BoxDecoration(
              color: colors.surfaceVariant.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(LekisRadius.md),
              border: Border.all(color: colors.outline.withValues(alpha: 0.55)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: LekisSpacing.xs,
                  runSpacing: LekisSpacing.xxs,
                  children: [
                    Text(
                      arb.creditsFilePath,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (canRevealTrack)
                      TextButton.icon(
                        key: const ValueKey('credits.reveal-path'),
                        onPressed: () =>
                            unawaited(revealLocalTrack(context, ref, trackId)),
                        icon: const Icon(Icons.folder_open_rounded, size: 15),
                        label: Text(
                          revealFileMenuLabel(context, gateway: fileGateway),
                        ),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.sm,
                            vertical: LekisSpacing.xs,
                          ),
                        ),
                      ),
                    TextButton.icon(
                      key: const ValueKey('credits.copy-path'),
                      onPressed: () =>
                          unawaited(_copyFilePath(context, filePath)),
                      icon: const Icon(Icons.content_copy_rounded, size: 15),
                      label: Text(arb.creditsCopyPath),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: LekisSpacing.sm,
                          vertical: LekisSpacing.xs,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LekisSpacing.xs),
                SelectableText(
                  filePath,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CreditsAudioPropertiesCard extends StatelessWidget {
  const _CreditsAudioPropertiesCard({
    super.key,
    required this.signalPath,
    required this.rawQualityBadge,
  });

  final SignalPathDto? signalPath;
  final String? rawQualityBadge;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arb = l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final surface = context.lekisSurface;
    final sp = signalPath;

    final badgeLabel = formatNowPlayingQualityBadge(
      rawQualityBadge: rawQualityBadge,
      signalPath: sp,
      dopLabel: arb.signalPathDop,
    );
    final specs = <String>[
      if (sp?.sourceBitsPerSample != null) '${sp!.sourceBitsPerSample}-bit',
      if (sp?.sourceSampleRate != null)
        formatAudioSampleRate(sp!.sourceSampleRate!),
      if (sp?.sourceChannels != null) formatAudioChannels(sp!.sourceChannels!),
      if (sp?.sourceBitrateKbps != null && sp!.sourceBitrateKbps! > 0)
        '${sp.sourceBitrateKbps} kbps',
    ];
    final outputParts = <String>[
      if (sp?.outputSampleRate != null)
        sp!.isDop
            ? '${formatAudioSampleRate(sp.outputSampleRate!)} (${arb.signalPathDop})'
            : formatAudioSampleRate(sp.outputSampleRate!),
      if (_clean(sp?.outputBackend) != null) sp!.outputBackend.trim(),
    ];

    final resampled = sp != null && isSignalPathResampled(sp);
    final statusColor = sp == null
        ? colors.accent
        : sp.isBitPerfect
        ? _SignalPathTab._bitPerfectColor(context)
        : resampled
        ? _SignalPathTab._resampledColor(context)
        : colors.accent;
    final statusPill = sp == null
        ? null
        : sp.isBitPerfect
        ? arb.signalPathBitPerfect
        : resampled
        ? arb.signalPathResampled
        : sp.outputMode == 'exclusive'
        ? arb.signalPathExclusive
        : arb.signalPathShared;

    return Container(
      padding: const EdgeInsets.all(LekisSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceVariant.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(LekisRadius.md),
        border: Border.all(
          color: surface.onMedia
              ? surface.panelBorder
              : colors.outline.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: LekisSpacing.xs,
            runSpacing: LekisSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                Icons.graphic_eq_rounded,
                size: 15,
                color: statusColor,
              ),
              Text(
                l10n.pick(
                  '音频流规格',
                  'Audio Stream',
                  zhTw: '音訊串流規格',
                  ja: 'オーディオ仕様',
                ),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (badgeLabel != null)
                _MiniStatusPill(
                  label: badgeLabel,
                  color: sp != null && isDsdSignalPath(sp)
                      ? colors.moon
                      : colors.accent,
                  filled: true,
                ),
              if (statusPill != null)
                _MiniStatusPill(label: statusPill, color: statusColor),
            ],
          ),
          if (specs.isNotEmpty) ...[
            const SizedBox(height: LekisSpacing.xs),
            Text(
              specs.join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w600,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
          ],
          if (outputParts.isNotEmpty) ...[
            const SizedBox(height: LekisSpacing.xxs),
            Text(
              '${arb.signalPathOutput}: ${outputParts.join(' · ')}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CreditRow extends StatelessWidget {
  const _CreditRow({
    required this.label,
    required this.value,
    this.tabular = false,
  });

  final String label;
  final String value;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: tabular ? LekisText.tabularFigures : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm + 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
          final stacked = constraints.maxWidth < 340 || textScale >= 1.5;
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: labelStyle),
                const SizedBox(height: LekisSpacing.xxs),
                SelectableText(value, style: valueStyle),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 112, child: Text(label, style: labelStyle)),
              const SizedBox(width: LekisSpacing.md),
              Expanded(child: SelectableText(value, style: valueStyle)),
            ],
          );
        },
      ),
    );
  }
}
