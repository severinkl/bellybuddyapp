import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/widgets/common/fodmap_info_sheet.dart';

/// A page with [button]; tapping it opens the sheet.
Future<void> _pump(
  WidgetTester tester,
  Widget button, {
  double textScale = 1,
}) => tester.pumpWidget(
  MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(body: Center(child: button)),
  ),
);

Finder _rich(String text) => find.text(text, findRichText: true);

const _groups = [
  'Fruktane stecken z. B. in Weizen, Roggen, Zwiebel und Knoblauch.',
  'GOS stecken vor allem in Hülsenfrüchten wie Linsen, Kichererbsen und '
      'Bohnen.',
  'Laktose ist Milchzucker, z. B. in Milch, Joghurt und Frischkäse.',
  'Fruktose ist Fruchtzucker, z. B. in Äpfeln, Mango und Honig.',
  'Sorbit ist ein Zuckeralkohol, z. B. in Steinobst und zuckerfreiem '
      'Kaugummi.',
  'Mannit ist ein Zuckeralkohol, z. B. in Pilzen und Blumenkohl.',
];

const _badges = [
  'auffällig: war an schweren Tagen deutlich öfter dabei',
  'noch unsicher: noch zu wenige Tage für eine Aussage',
  'unauffällig: kein Unterschied zu anderen Tagen',
];

void main() {
  testWidgets('the six groups and the three badges, word for word (spec §9)', (
    tester,
  ) async {
    await _pump(tester, const FodmapInfoButton());
    await tester.tap(find.byTooltip('Was heißt das?'));
    await tester.pumpAndSettle();

    expect(find.text('Was heißt das?'), findsOneWidget);
    for (final line in [..._groups, ..._badges]) {
      await tester.scrollUntilVisible(
        _rich(line),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(_rich(line), findsOneWidget, reason: line);
    }
  });

  testWidgets('the asked group and badge lead their lists', (tester) async {
    await _pump(
      tester,
      const FodmapInfoButton(groupKey: 'lactose', level: StatLevel.unsure),
    );
    await tester.tap(find.byTooltip('Was heißt das?'));
    await tester.pumpAndSettle();

    double top(Key key) => tester.getTopLeft(find.byKey(key)).dy;
    expect(
      top(FodmapInfoSheet.groupKeyOf('lactose')),
      lessThan(top(FodmapInfoSheet.groupKeyOf('fructans'))),
    );
    expect(
      top(FodmapInfoSheet.levelKeyOf(StatLevel.unsure)),
      lessThan(top(FodmapInfoSheet.levelKeyOf(StatLevel.noticed))),
    );
  });

  testWidgets('„deutlich auffällig" is explained like „auffällig"', (
    tester,
  ) async {
    await _pump(tester, const FodmapInfoButton(level: StatLevel.strong));
    await tester.tap(find.byTooltip('Was heißt das?'));
    await tester.pumpAndSettle();
    double top(Key key) => tester.getTopLeft(find.byKey(key)).dy;
    expect(
      top(FodmapInfoSheet.levelKeyOf(StatLevel.noticed)),
      lessThan(top(FodmapInfoSheet.levelKeyOf(StatLevel.unsure))),
    );
  });

  testWidgets('at 200 % text it scrolls, nothing overflows, and closes', (
    tester,
  ) async {
    await _pump(tester, const FodmapInfoButton(), textScale: 2);
    await tester.tap(find.byTooltip('Was heißt das?'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byKey(FodmapInfoSheet.closeKey),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(FodmapInfoSheet.closeKey));
    await tester.pumpAndSettle();
    expect(find.byType(FodmapInfoSheet), findsNothing);
  });

  testWidgets('the button is a 48-point target, read as „Was heißt das?"', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const FodmapInfoButton());
    final size = tester.getSize(find.byType(FodmapInfoButton));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(find.byType(IconButton)),
      matchesSemantics(
        tooltip: 'Was heißt das?',
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('the link opens the sheet too', (tester) async {
    await _pump(tester, const FodmapInfoLink());
    await tester.tap(find.byKey(FodmapInfoLink.linkKey));
    await tester.pumpAndSettle();
    expect(find.byType(FodmapInfoSheet), findsOneWidget);
  });
}
