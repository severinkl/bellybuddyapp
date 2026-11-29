import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/screens/patterns/widgets/noticed_list.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';

import '../../../helpers/learned_fixtures.dart';

Future<void> _pump(WidgetTester tester, LearnedFoods learned) =>
    tester.pumpWidget(
      ProviderScope(
        overrides: [learnedFoodsProvider.overrideWithValue(learned)],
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
}
