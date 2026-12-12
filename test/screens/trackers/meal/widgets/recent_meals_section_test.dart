import 'package:belly_buddy/screens/trackers/meal/widgets/recent_meals_section.dart';
import 'package:belly_buddy/services/meals/recent_meals.dart';
import 'package:belly_buddy/widgets/common/bb_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const long = RecentMeal(
    title: 'Flammkuchen mit sehr viel Belag und einem langen Namen',
    ingredients: ['Flammkuchenteig', 'Sauerrahm', 'Zwiebel', 'Speck'],
    slotCount: 0,
  );
  const short = RecentMeal(title: 'Toast', ingredients: ['Brot'], slotCount: 0);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: RecentMealsSection(
              meals: const [long, short],
              onFill: (_) {},
              onRepeat: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a short title starts where a long one does', (tester) async {
    await pump(tester);

    final longLeft = tester.getTopLeft(find.text(long.title)).dx;
    expect(tester.getTopLeft(find.text(short.title)).dx, longLeft);
    expect(tester.getTopLeft(find.text(short.summary)).dx, longLeft);
  });

  testWidgets('„Nochmal" keeps clear of its row\'s border', (tester) async {
    await pump(tester);

    for (final i in [0, 1]) {
      final button = tester.getRect(
        find.byKey(RecentMealsSection.repeatKey(i)),
      );
      final card = tester.getRect(
        find.ancestor(
          of: find.byKey(RecentMealsSection.repeatKey(i)),
          matching: find.byType(BbCard),
        ),
      );
      expect(button.top - card.top, greaterThanOrEqualTo(8), reason: '$i');
      expect(
        card.bottom - button.bottom,
        greaterThanOrEqualTo(8),
        reason: '$i',
      );
      expect(card.right - button.right, greaterThanOrEqualTo(8), reason: '$i');
    }
  });
}
