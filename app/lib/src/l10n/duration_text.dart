// Shared human-readable total running time for albums, artists and playlists.
//
// Kept separate from any one feature so the same wording is used everywhere.

import 'package:lekis/src/l10n/app_l10n.dart';

/// Formats a total duration such as "1 小时 12 分" / "1h 12m".
String formatTotalDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h > 0) return L10n.arb.commonHM(h, m);
  final s = d.inSeconds.remainder(60);
  return s == 0 ? L10n.arb.commonM(m) : L10n.arb.commonMS(m, s);
}
