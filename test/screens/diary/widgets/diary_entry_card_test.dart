import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/diary_provider.dart';
import 'package:belly_buddy/screens/diary/widgets/diary_entry_card.dart';
import 'package:belly_buddy/screens/diary/widgets/meal_thumbnail.dart';
import 'package:belly_buddy/utils/diary_helpers.dart';
import 'package:belly_buddy/widgets/buddy/need_icon.dart';
import 'package:belly_buddy/widgets/common/mascot_image.dart';
import 'package:belly_buddy/utils/gut_feeling_rating.dart';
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

DiaryEntry _gut({int bloating = 1, int gas = 1, int cramps = 1}) {
  final gut = testGutFeelingEntry(
    bloating: bloating,
    gas: gas,
    cramps: cramps,
    fullness: 1,
  );
  return DiaryEntry(
    id: 'g1',
    type: DiaryEntryType.gutFeeling,
    trackedAt: gut.trackedAt,
    title: 'Bauchgefühl',
    subtitle: gutFeelingSubtitle(gut),
    data: GutFeelingDiaryData(gut),
  );
}

DiaryEntry _drink() {
  final drink = testDrinkEntry(id: 'd1');
  return DiaryEntry(
    id: 'd1',
    type: DiaryEntryType.drink,
    trackedAt: drink.trackedAt,
    title: drink.drinkName,
    subtitle: '${drink.amountMl} ml',
    data: DrinkDiaryData(drink),
  );
}

Color? _tileColor(WidgetTester tester) {
  final tile = tester
      .widgetList<Container>(find.byType(Container))
      .firstWhere((c) => c.child is Center);
  return (tile.decoration as BoxDecoration).color;
}

void main() {
  testWidgets('a Bauchgefühl card says its level and worst symptom once', (
    tester,
  ) async {
    await _pump(tester, _gut(bloating: 2, gas: 4, cramps: 3));

    expect(find.text('Schlecht · Blähungen 4 von 5'), findsOneWidget);
    expect(find.text('Blähungen'), findsNothing);
  });

  testWidgets('a Bauchgefühl with a Völlegefühl names it once in its card', (
    tester,
  ) async {
    final gut = testGutFeelingEntry(
      bloating: 1,
      gas: 1,
      cramps: 1,
      fullness: 2,
    );
    await _pump(
      tester,
      DiaryEntry(
        id: 'g2',
        type: DiaryEntryType.gutFeeling,
        trackedAt: gut.trackedAt,
        title: 'Bauchgefühl',
        subtitle: gutFeelingSubtitle(gut),
        data: GutFeelingDiaryData(gut),
      ),
    );

    expect(
      find.descendant(
        of: find.byType(DiaryEntryCard),
        matching: find.textContaining('Völlegefühl'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a Bauchgefühl with all four at 1 says „Alles gut" once', (
    tester,
  ) async {
    await _pump(tester, _gut());

    expect(find.text('Alles gut'), findsOneWidget);
  });

  testWidgets('a Bauchgefühl tile is an icon tile in Home\'s gut colours', (
    tester,
  ) async {
    await _pump(tester, _gut());

    expect(_tileColor(tester), AppTheme.careGutSoft);
    expect(find.byType(NeedIcon), findsOneWidget);
    expect(find.byType(MascotImage), findsNothing);
  });

  testWidgets('a drink tile is on the soft Trinken colour', (tester) async {
    await _pump(tester, _drink());

    expect(_tileColor(tester), AppTheme.careWaterSoft);
  });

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
    expect(find.byType(NeedIcon), findsOneWidget);
  });

  testWidgets('a note: „Notiz", its text on up to two lines, its own icon '
      'and colour', (tester) async {
    final entry = DiaryHelpers.buildEntries(
      testEntryQueryResult(
        meals: [],
        toiletEntries: [],
        gutFeelings: [],
        drinks: [],
        notes: [testNoteEntry(text: 'Schlecht geschlafen')],
      ),
    ).single;
    await _pump(tester, entry);

    expect(find.text('Notiz'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Schlecht geschlafen')).maxLines, 2);
    final icon = tester.widget<Icon>(find.byIcon(AppConstants.noteEntryIcon));
    expect(icon.color, AppTheme.noteEntry);
  });
}
