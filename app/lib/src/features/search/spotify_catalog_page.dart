import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../l10n/app_l10n.dart';
import '../../platform/external_url.dart';
import '../../theme/theme.dart';
import '../../widgets/lekis_glass_controls.dart';
import '../library/widgets/page_gutter.dart';
import '../settings/widgets/settings_widgets.dart';

const _spotifyCredential = 'lekis.spotify.access_token';
const _appleCredential = 'lekis.apple_music.developer_token';

typedef SpotifySearch = Future<List<core.SpotifyAlbumDto>> Function(
  String album,
  String artist,
  String market,
);

/// A temporary, attributed view of Spotify catalogue results.
class SpotifyCatalogPage extends StatefulWidget {
  const SpotifyCatalogPage({
    super.key,
    this.search,
    this.saveToken,
    this.deleteToken,
    this.hasToken,
    this.openLink,
    this.allowPersistentToken,
  });
  final bool? allowPersistentToken;
  final SpotifySearch? search;
  final Future<void> Function(String)? saveToken;
  final Future<void> Function()? deleteToken;
  final bool Function()? hasToken;
  final Future<bool> Function(String)? openLink;
  @override
  State<SpotifyCatalogPage> createState() => _SpotifyCatalogPageState();
}

class _SpotifyCatalogPageState extends State<SpotifyCatalogPage> {
  final album = TextEditingController();
  final artist = TextEditingController();
  final market = TextEditingController(text: 'SG');
  final token = TextEditingController();
  List<core.SpotifyAlbumDto> results = [];
  bool busy = false;
  bool searched = false;
  bool configured = false;
  String? sessionToken;
  bool apple = false;
  String get credential => apple ? _appleCredential : _spotifyCredential;
  bool get persistent =>
      widget.allowPersistentToken ?? (Platform.isAndroid || Platform.isWindows);
  String? error;

  @override
  void initState() {
    super.initState();
    configured =
        persistent &&
        (widget.hasToken?.call() ??
            core.hasCredential(credentialRef: credential));
  }

  @override
  void dispose() {
    album.dispose();
    artist.dispose();
    market.dispose();
    token.dispose();
    super.dispose();
  }

  void selectSource(bool nextApple) {
    if (apple == nextApple) return;
    setState(() {
      apple = nextApple;
      token.clear();
      sessionToken = null;
      results = [];
      searched = false;
      error = null;
      configured =
          persistent &&
          (widget.hasToken?.call() ??
              core.hasCredential(credentialRef: credential));
    });
  }

  Future<void> save() async {
    final value = token.text.trim();
    if (value.isEmpty) return;
    try {
      if (persistent) {
        await (widget.saveToken?.call(value) ??
            core.setCredential(credentialRef: credential, secret: value));
      } else {
        sessionToken = value;
      }
      token.clear();
      if (mounted) {
        setState(() {
          configured = true;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.l10n.arb.searchCouldNotSaveTheCredential,
        );
      }
    }
  }

  Future<void> remove() async {
    try {
      if (persistent) {
        await (widget.deleteToken?.call() ??
            core.deleteCredential(credentialRef: credential));
      } else {
        sessionToken = null;
      }
      if (mounted) {
        setState(() {
          configured = false;
          results = [];
          searched = false;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = context.l10n.arb.searchCouldNotRemoveTheCredential,
        );
      }
    }
  }

  Future<void> search() async {
    if (album.text.trim().isEmpty ||
        artist.text.trim().isEmpty ||
        !RegExp(r'^[A-Za-z]{2}$').hasMatch(market.text.trim())) {
      setState(() => error = context.l10n.arb.searchEnterAnAlbumArtistAnd);
      return;
    }
    setState(() {
      busy = true;
      searched = false;
      error = null;
      results = [];
    });
    try {
      final found =
          await (widget.search?.call(
                album.text.trim(),
                artist.text.trim(),
                market.text.trim(),
              ) ??
              (apple
                  ? (persistent
                        ? core.searchAppleAlbums(
                            album: album.text.trim(),
                            artist: artist.text.trim(),
                            market: market.text.trim(),
                          )
                        : core.searchAppleAlbumsSession(
                            album: album.text.trim(),
                            artist: artist.text.trim(),
                            market: market.text.trim(),
                            token: sessionToken!,
                          ))
                  : (persistent
                        ? core.searchSpotifyAlbums(
                            album: album.text.trim(),
                            artist: artist.text.trim(),
                            market: market.text.trim(),
                          )
                        : core.searchSpotifyAlbumsSession(
                            album: album.text.trim(),
                            artist: artist.text.trim(),
                            market: market.text.trim(),
                            token: sessionToken!,
                          ))));
      if (mounted) {
        setState(() {
          results = found;
          searched = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = context.l10n.arb.searchFailedCheckTheToken);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final gutter = pageGutterOf(context);

    return SettingsScaffold(
      title: l10n.arb.searchAlbumCatalogue,
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          gutter,
          LekisSpacing.sm,
          gutter,
          scrollEndPadding(context),
        ),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: LekisSizes.contentMaxForm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: LekisSegmentedControl<bool>(
                    segments: [
                      LekisSegmentItem(
                        value: false,
                        label: 'Spotify',
                        enabled: !busy,
                      ),
                      LekisSegmentItem(
                        value: true,
                        label: 'Apple Music',
                        enabled: !busy,
                      ),
                    ],
                    selected: apple,
                    onSelected: selectSource,
                  ),
                ),
                const SizedBox(height: LekisSpacing.md),
                Text(
                  apple
                      ? l10n.arb.searchAppleDeveloperTokenHint
                      : l10n.arb.searchSpotifyAccessTokenHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (!persistent) ...[
                  const SizedBox(height: LekisSpacing.xs),
                  Text(
                    l10n.arb.searchOnThisDeviceTheToken,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: LekisSpacing.md),
                TextField(
                  controller: token,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: configured
                        ? l10n.arb.searchReplaceToken
                        : 'Access token',
                  ),
                ),
                const SizedBox(height: LekisSpacing.sm),
                Wrap(
                  spacing: LekisSpacing.sm,
                  runSpacing: LekisSpacing.sm,
                  children: [
                    FilledButton.tonal(
                      onPressed: save,
                      child: Text(
                        persistent
                            ? l10n.arb.searchSaveSecurely
                            : l10n.arb.searchUseForThisSession,
                      ),
                    ),
                    if (configured)
                      TextButton(
                        style: LekisButtonStyles.destructiveText(context),
                        onPressed: remove,
                        child: Text(l10n.arb.searchRemoveToken),
                      ),
                  ],
                ),
                const SizedBox(height: LekisSpacing.lg),
                TextField(
                  controller: album,
                  decoration: InputDecoration(
                    labelText: l10n.arb.enrichTagAlbum,
                  ),
                ),
                const SizedBox(height: LekisSpacing.md),
                TextField(
                  controller: artist,
                  decoration: InputDecoration(
                    labelText: l10n.arb.searchArtist,
                  ),
                ),
                const SizedBox(height: LekisSpacing.md),
                TextField(
                  controller: market,
                  decoration: InputDecoration(
                    labelText: l10n.arb.searchMarketEGSg,
                  ),
                  maxLength: 2,
                ),
                const SizedBox(height: LekisSpacing.sm),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: busy || !configured ? null : search,
                    child: Text(l10n.arb.searchAlbums),
                  ),
                ),
                if (busy) ...[
                  const SizedBox(height: LekisSpacing.md),
                  const LinearProgressIndicator(),
                ],
                if (error != null) ...[
                  const SizedBox(height: LekisSpacing.md),
                  Text(
                    error!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.danger,
                    ),
                  ),
                ],
                if (searched && results.isEmpty) ...[
                  const SizedBox(height: LekisSpacing.lg),
                  Text(
                    l10n.arb.searchNoAlbumsFound,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (results.isNotEmpty && apple) ...[
                  const SizedBox(height: LekisSpacing.lg),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: LekisSpacing.xs,
                    ),
                    child: Text(
                      'Apple Music',
                      key: const ValueKey('catalog.attribution.apple'),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                if (results.isNotEmpty && !apple) ...[
                  const SizedBox(height: LekisSpacing.lg),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: LekisPalette.darkBackground,
                      borderRadius: BorderRadius.circular(LekisRadius.sm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(LekisSpacing.md),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Image.asset(
                          'assets/spotify/spotify_white.png',
                          width: 100,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                ],
                if (results.isNotEmpty) ...[
                  const SizedBox(height: LekisSpacing.sm),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final result in results)
                          ListTile(
                            leading: result.imageUrl == null
                                ? const Icon(Icons.album_outlined)
                                : ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      LekisRadius.artworkList,
                                    ),
                                    child: Image.network(
                                      result.imageUrl!,
                                      width: 56,
                                      height: 56,
                                      cacheWidth:
                                          (56 *
                                                  MediaQuery.devicePixelRatioOf(
                                                    context,
                                                  ))
                                              .ceil()
                                              .clamp(64, 256),
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) =>
                                          const Icon(Icons.album_outlined),
                                    ),
                                  ),
                            title: Text(
                              result.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${result.artists.join(', ')}${result.releaseDate == null ? '' : ' · ${result.releaseDate}'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.open_in_new),
                            onTap: () async {
                              final ok =
                                  await (widget.openLink?.call(
                                        result.spotifyUrl,
                                      ) ??
                                      openExternalUrl(result.spotifyUrl));
                              if (!ok && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      l10n.arb.searchCouldNotOpenLink,
                                    ),
                                  ),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
