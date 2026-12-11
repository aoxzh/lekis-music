import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/widgets/marquee_text.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('short text renders plain Text without ShaderMask', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: LekisMarqueeText('Short Title', active: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Short Title'), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
  });

  testWidgets('overflowing active text enables marquee and settles cleanly', (
    tester,
  ) async {
    const longTitle =
        'Symphony No. 9 in D Minor, Op. 125 "Choral" - IV. Presto - Allegro assai';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 140,
            child: LekisMarqueeText(
              longTitle,
              active: true,
              startPause: Duration(milliseconds: 50),
              loopPause: Duration(milliseconds: 200),
            ),
          ),
        ),
      ),
    );
    expect(find.text(longTitle), findsOneWidget);
    expect(find.byType(ShaderMask), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(longTitle), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('inactive overflowing text stays static plain Text', (
    tester,
  ) async {
    const longTitle =
        'A Very Long Track Title That Definitely Overflows Narrow Widths';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 120,
            child: LekisMarqueeText(longTitle, active: false),
          ),
        ),
      ),
    );
    expect(find.text(longTitle), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
  });

  testWidgets('reduced motion disables marquee even when overflowing', (
    tester,
  ) async {
    const longTitle =
        'A Very Long Track Title That Definitely Overflows Narrow Widths';
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SizedBox(
              width: 120,
              child: LekisMarqueeText(longTitle, active: true),
            ),
          ),
        ),
      ),
    );
    expect(find.text(longTitle), findsOneWidget);
    expect(find.byType(ShaderMask), findsNothing);
  });
}
