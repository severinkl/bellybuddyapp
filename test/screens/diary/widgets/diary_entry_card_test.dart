import 'package:belly_buddy/providers/diary_provider.dart';
import 'package:belly_buddy/screens/diary/widgets/diary_entry_card.dart';
import 'package:belly_buddy/screens/diary/widgets/meal_thumbnail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/fixtures.dart';

DiaryEntry _toilet() => DiaryEntry(
  id: 't1',
  type: DiaryEntryType.toilet,
  trackedAt: DateTime(2026, 3, 25, 9),
  title: 'Klo',
  subtitle: 'Normal',
  data: ToiletDiaryData(testToiletEntry(id: 't1')),
);

DiaryEntry _mealWithPhoto() {
  final meal = testMealEntry(id: 'm1', imageUrl: 'u1/1.jpg');
  return DiaryEntry(
    id: 'm1',
    type: DiaryEntryType.meal,
    trackedAt: meal.trackedAt,
    title: meal.title,
    subtitle: '2 Zutaten',
    data: MealDiaryData(meal),
  );
}

Future<void> _pump(WidgetTester tester, DiaryEntry entry, {bool? pending}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: pending == null
              ? DiaryEntryCard(entry: entry, onTap: () {})
              : DiaryEntryCard(entry: entry, pending: pending, onTap: () {}),
        ),
      ),
    );

void main() {
  testWidgets('a pending entry shows the cloud and „noch nicht gesendet"', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _toilet(), pending: true);

    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
    expect(find.text('noch nicht gesendet'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('noch nicht gesendet')), findsWidgets);
    semantics.dispose();
  });

  testWidgets('a sent entry shows no marker', (tester) async {
    await _pump(tester, _toilet());

    expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
    expect(find.text('noch nicht gesendet'), findsNothing);
  });

  testWidgets('a pending meal shows without its photo', (tester) async {
    await _pump(tester, _mealWithPhoto(), pending: true);

    expect(find.byType(MealThumbnail), findsNothing);
    expect(find.byIcon(Icons.restaurant), findsOneWidget);
  });
}
