import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/screens/discover/widgets/discover_tips_card.dart';

import '../../../helpers/fixtures.dart';
import '../../../helpers/riverpod_helpers.dart';

void main() {
  Future<void> pumpCard(WidgetTester tester, List items) async {
    await tester.pumpWithProviders(
      Scaffold(
        body: DiscoverTipsCard(
          set: testRecommendation(
            createdAt: DateTime.utc(2026, 11, 16, 10),
            recommendations: [...items],
          ),
          onTap: () {},
        ),
      ),
    );
  }

  testWidgets('a letter: „Alle 3 lesen", the focus in the box, the others '
      'as lines', (tester) async {
    await pumpCard(tester, [
      testRecommendationItem(ingredient: 'Zwiebel', alternative: 'Lauch'),
      testRecommendationItem(
        ingredient: 'Knoblauch',
        alternative: 'Knoblauch-Öl',
        focus: true,
      ),
      testRecommendationItem(type: 'try', ingredient: 'Reis'),
    ]);

    expect(find.text('Woche 47'), findsOneWidget);
    expect(find.text('Alle 3 lesen'), findsOneWidget);
    expect(find.text('TIPP DER WOCHE'), findsOneWidget);
    expect(find.text('Knoblauch → Knoblauch-Öl'), findsOneWidget);
    expect(find.text('Zwiebel → Lauch'), findsOneWidget);
    expect(find.text('Reis'), findsOneWidget);
  });

  testWidgets('one tip reads „Lesen", not „Alle 1 lesen"', (tester) async {
    await pumpCard(tester, [
      testRecommendationItem(type: 'try', ingredient: 'A'),
    ]);

    expect(find.text('Lesen'), findsOneWidget);
    expect(find.textContaining('Alle'), findsNothing);
  });

  testWidgets('an older set: at most three lines, no focus box', (
    tester,
  ) async {
    await pumpCard(tester, [
      for (final name in ['A', 'B', 'C', 'D'])
        testRecommendationItem(type: 'try', ingredient: name),
    ]);

    expect(find.text('Alle 4 lesen'), findsOneWidget);
    expect(find.text('TIPP DER WOCHE'), findsNothing);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('C'), findsOneWidget);
    expect(find.text('D'), findsNothing);
  });
}
