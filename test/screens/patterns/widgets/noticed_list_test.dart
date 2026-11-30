import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/services/insights/insight_copy.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/widgets/common/fodmap_info_sheet.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/providers/tolerance_test_provider.dart';
import 'package:belly_buddy/screens/patterns/widgets/finding_next_steps.dart';
import 'package:belly_buddy/screens/patterns/widgets/noticed_list.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';

import '../../../helpers/learned_fixtures.dart';

Future<void> _pump(
  WidgetTester tester,
  LearnedFoods learned, {
  bool canTest = false,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      learnedFoodsProvider.overrideWithValue(learned),
      canOfferTestProvider.overrideWithValue(canTest),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: NoticedList(
          noticed: [learnedNoticed('Zwiebel'), learnedNoticed('Knoblauch')],
        ),
      ),
    ),
  ),
);

TextStyle? _style(WidgetTester tester, String start) =>
    tester.widget<Text>(find.textContaining(start).first).style;

void main() {
  testWidgets('a quiet item shows muted with its „getestet" badge', (
    tester,
  ) async {
    await _pump(
      tester,
      learnedFoods(tested: [learnedTest(learnedFructans, TestOutcome.better)]),
    );
    expect(find.text('getestet: kein Problem'), findsOneWidget);
    expect(_style(tester, 'Zwiebel ·'), AppTheme.bodyMutedStyle);
    // Garlic has a second group: still flagged, no badge.
    expect(_style(tester, 'Knoblauch ·'), AppTheme.bodyStyle);
  });

  testWidgets('nothing learned: no badge, rows as before', (tester) async {
    await _pump(tester, LearnedFoods.none);
    expect(find.textContaining('getestet'), findsNothing);
    expect(_style(tester, 'Zwiebel ·'), AppTheme.bodyStyle);
  });

  testWidgets('every row not quieted leads somewhere: [Testen] while a test '
      'may be offered, [Alternativen] always', (tester) async {
    await _pump(
      tester,
      learnedFoods(tested: [learnedTest(learnedFructans, TestOutcome.better)]),
      canTest: true,
    );
    // Garlic is still flagged: both steps.
    expect(find.byKey(FindingNextSteps.testKey('Knoblauch')), findsOneWidget);
    expect(
      find.byKey(FindingNextSteps.alternativesKey('Knoblauch')),
      findsOneWidget,
    );
    // Onion is quiet (tested, kein Problem): no steps.
    expect(find.byKey(FindingNextSteps.testKey('Zwiebel')), findsNothing);
    expect(
      find.byKey(FindingNextSteps.alternativesKey('Zwiebel')),
      findsNothing,
    );
  });

  testWidgets('no test may be offered (one running, Plus locked): only '
      '[Alternativen]', (tester) async {
    await _pump(tester, LearnedFoods.none);
    expect(find.text(NextStepCopy.test), findsNothing);
    expect(find.text(NextStepCopy.alternatives), findsNWidgets(2));
  });

  testWidgets('the „erst 2-mal dabei" badge is explained: „Was heißt das?" '
      'opens the sheet', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          learnedFoodsProvider.overrideWithValue(LearnedFoods.none),
          canOfferTestProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: NoticedList(
              noticed: [
                learnedNoticed('Zwiebel'),
                learnedNoticed('Kaffee', uncertain: true),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(NoticedList.infoKey('Zwiebel')), findsNothing);
    final info = find.byKey(NoticedList.infoKey('Kaffee'));
    expect(tester.getSize(info).height, greaterThanOrEqualTo(48));
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.byType(FodmapInfoSheet), findsOneWidget);
    // It explains this badge, „erst 2-mal dabei", first.
    final twice = find.byKey(FodmapInfoSheet.twiceKey);
    expect(twice, findsOneWidget);
    expect(
      find.descendant(
        of: twice,
        matching: find.textContaining(InsightCopy.uncertainExplain),
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(twice).dy,
      lessThan(
        tester
            .getTopLeft(
              find.byKey(FodmapInfoSheet.levelKeyOf(StatLevel.unsure)),
            )
            .dy,
      ),
    );
  });
}
