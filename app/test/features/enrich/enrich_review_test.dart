// Feature tests for Metadata Enrichment Review (EnrichReviewPage,
// CandidateCard, enrich_models parsers, and EnrichQueueNotifier).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/enrich/enrich_models.dart';
import 'package:lekis/src/features/enrich/enrich_progress.dart';
import 'package:lekis/src/features/enrich/enrich_providers.dart';
import 'package:lekis/src/features/enrich/enrich_review_page.dart';
import 'package:lekis/src/features/enrich/strings.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

EnrichCandidateDto _candidate({
  required int id,
  required String kind,
  required String payloadJson,
  String source = 'lrclib',
  double score = 0.92,
  int? trackId = 10,
}) => EnrichCandidateDto(
  id: id,
  trackId: trackId,
  kind: kind,
  payloadJson: payloadJson,
  source: source,
  score: score,
  createdAt: 1700000000000,
);

TrackDto _track() => TrackDto(
  id: 10,
  uid: 't-10',
  title: 'Old Title',
  artists: const ['Original Artist'],
  albumTitle: 'Old Album',
  year: 2020,
  durationMs: BigInt.from(200000),
  genres: const ['Rock'],
  loved: false,
  playCount: 1,
  isLocal: true,
);

class _FakePendingCount extends EnrichPendingCountNotifier {
  _FakePendingCount(this._count);
  final int? _count;

  @override
  int? build() => _count;
}

class _FakeEnrichQueue extends EnrichQueueNotifier {
  _FakeEnrichQueue(this._items, {this.failLoad = false, this.acceptAllGate});

  List<EnrichCandidateDto> _items;
  final bool failLoad;
  final Completer<int>? acceptAllGate;
  final calls = <String>[];

  @override
  Future<List<EnrichCandidateDto>> build() async {
    if (failLoad) throw StateError('db unavailable');
    return List.of(_items);
  }

  @override
  Future<void> reload() async {
    calls.add('reload');
    state = AsyncData(List.of(_items));
  }

  @override
  Future<void> accept(EnrichCandidateDto candidate) async {
    calls.add('accept:${candidate.id}');
    _items = _items.where((c) => c.id != candidate.id).toList();
    state = AsyncData(List.of(_items));
  }

  @override
  Future<void> reject(EnrichCandidateDto candidate) async {
    calls.add('reject:${candidate.id}');
    _items = _items.where((c) => c.id != candidate.id).toList();
    state = AsyncData(List.of(_items));
  }

  @override
  Future<int> acceptAll() async {
    final n = _items.length;
    calls.add('acceptAll:$n');
    final gate = acceptAllGate;
    final applied = gate == null ? n : await gate.future;
    _items = [];
    state = const AsyncData([]);
    return applied;
  }
}

class _IdleProgress extends EnrichProgressNotifier {
  @override
  EnrichTaskProgress? build() => null;
}

void main() {
  group('enrich_models', () {
    test('parseProposal handles artwork, lyrics, tags, and invalid JSON safely', () {
      final art = parseProposal(
        _candidate(
          id: 1,
          kind: 'artwork',
          payloadJson:
              '{"url":"https://img.test/a.jpg","width":1000,"height":1000}',
        ),
      );
      expect(art, isA<ArtworkProposal>());
      final artP = art as ArtworkProposal;
      expect(artP.url, 'https://img.test/a.jpg');
      expect(artP.width, 1000);
      expect(artP.height, 1000);

      final lrc = parseProposal(
        _candidate(
          id: 2,
          kind: 'lyrics',
          payloadJson:
              '{"format":"lrc","content":"[00:01.00]Hello\\n[00:05.00]World"}',
        ),
      );
      expect(lrc, isA<LyricsProposal>());
      expect((lrc as LyricsProposal).format, 'lrc');

      final tags = parseProposal(
        _candidate(
          id: 3,
          kind: 'tags',
          payloadJson: '{"title":"New Title","artists":["A","B"],"year":2026}',
        ),
      );
      expect(tags, isA<TagsProposal>());
      final diffs = diffTags(_track(), tags as TagsProposal);
      expect(diffs.length, 3);
      expect(diffs.every((d) => d.changed), isTrue);

      expect(
        parseProposal(_candidate(id: 4, kind: 'artwork', payloadJson: '{bad')),
        isA<UnknownProposal>(),
      );
      expect(
        parseProposal(_candidate(id: 5, kind: 'tags', payloadJson: '{}')),
        isA<UnknownProposal>(),
      );
      expect(
        parseProposal(_candidate(id: 6, kind: 'mystery', payloadJson: '{}')),
        isA<UnknownProposal>(),
      );
    });

    test(
      'lyricsPreview strips LRC and word-timing tags and clamps line count',
      () {
        const raw = '''
[ar:Artist]
[00:01.00]<00:01.10>Line One
[00:02.00]Line Two
[00:03.00]Line Three
[00:04.00]Line Four
''';
        expect(lyricsPreview(raw, maxLines: 2), 'Line One\nLine Two');
      },
    );
  });

  group('EnrichReviewPage widget', () {
    Future<_FakeEnrichQueue> pumpReview(
      WidgetTester tester, {
      required List<EnrichCandidateDto> items,
      bool failLoad = false,
      Completer<int>? acceptAllGate,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 800);
      addTearDown(tester.view.reset);

      late _FakeEnrichQueue queue;

      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            enrichPendingCountProvider.overrideWith(
              () => _FakePendingCount(failLoad ? null : items.length),
            ),
            enrichQueueProvider.overrideWith(
              () => queue = _FakeEnrichQueue(
                items,
                failLoad: failLoad,
                acceptAllGate: acceptAllGate,
              ),
            ),
            enrichProgressProvider.overrideWith(_IdleProgress.new),
            candidateCurrentProvider.overrideWith(
              (_, c) async => CandidateCurrent(
                track: _track(),
                lyrics: '[00:01.00]Old lyric line',
              ),
            ),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const EnrichReviewPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return queue;
    }

    testWidgets('shows empty state when queue is empty', (tester) async {
      await pumpReview(tester, items: const []);
      expect(find.text(EnrichStrings.emptyTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('enrich.start-batch')), findsOneWidget);
      expect(find.text(EnrichStrings.acceptAll), findsNothing);
    });

    testWidgets('shows retryable error state when loading fails', (
      tester,
    ) async {
      final queue = await pumpReview(tester, items: const [], failLoad: true);
      expect(find.text(EnrichStrings.loadFailed), findsOneWidget);

      await tester.tap(find.text(EnrichStrings.retry));
      await tester.pumpAndSettle();
      expect(queue.calls, contains('reload'));
    });

    testWidgets(
      'renders candidate cards and handles accept, reject, and accept all',
      (tester) async {
        final lyricsCand = _candidate(
          id: 1,
          kind: 'lyrics',
          source: 'lrclib',
          score: 0.92,
          payloadJson: '{"format":"lrc","content":"[00:01.00]Fresh chorus"}',
        );
        final tagsCand = _candidate(
          id: 2,
          kind: 'tags',
          source: 'musicbrainz',
          score: 0.88,
          payloadJson: '{"title":"Remastered Title","year":2025}',
        );

        final queue = await pumpReview(tester, items: [lyricsCand, tagsCand]);

        expect(find.text(EnrichStrings.titleWithCount(2)), findsOneWidget);
        expect(find.textContaining('92%'), findsOneWidget);
        expect(find.text('Fresh chorus'), findsOneWidget);
        expect(find.text('Remastered Title'), findsOneWidget);

        // Reject first candidate.
        await tester.tap(find.text(EnrichStrings.reject).first);
        await tester.pumpAndSettle();
        expect(queue.calls, contains('reject:1'));
        expect(find.text('Fresh chorus'), findsNothing);
        expect(find.text('Remastered Title'), findsOneWidget);

        // Accept all remaining via confirmation dialog.
        await tester.tap(find.byIcon(Icons.done_all));
        await tester.pumpAndSettle();
        expect(find.text(EnrichStrings.acceptAllConfirmTitle), findsOneWidget);

        await tester.tap(find.text(EnrichStrings.confirm).last);
        await tester.pumpAndSettle();
        expect(queue.calls, contains('acceptAll:1'));
        expect(find.text(EnrichStrings.emptyTitle), findsOneWidget);
      },
    );

    testWidgets(
      'accept all shows busy indicator, disables button while in flight, and blocks double submit',
      (tester) async {
        final gate = Completer<int>();
        final artCand = _candidate(
          id: 10,
          kind: 'lyrics',
          source: 'lrclib',
          score: 0.72,
          payloadJson: '{"format":"lrc","content":"[00:01.00]Batch line"}',
        );

        final queue = await pumpReview(
          tester,
          items: [artCand],
          acceptAllGate: gate,
        );

        await tester.tap(find.byKey(const ValueKey('enrich.accept-all')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(EnrichStrings.confirm).last);
        // Wait for showLekisPanel's reverse animation (_presentSurface awaits route completion)
        // without pumpAndSettle (which would time out on the indeterminate progress indicator).
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();

        final acceptAllBtn = find.byKey(const ValueKey('enrich.accept-all'));
        expect(
          find.descendant(
            of: acceptAllBtn,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.done_all), findsNothing);

        // Tapping while in flight must not open another dialog or re-run acceptAll.
        await tester.tap(acceptAllBtn, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text(EnrichStrings.acceptAllConfirmTitle), findsNothing);
        expect(queue.calls.where((c) => c.startsWith('acceptAll')).length, 1);

        gate.complete(1);
        await tester.pumpAndSettle();

        expect(find.text(EnrichStrings.acceptedAll(1)), findsOneWidget);
        expect(find.text(EnrichStrings.emptyTitle), findsOneWidget);
      },
    );
  });
}
