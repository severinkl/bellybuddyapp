// ignore_for_file: invalid_use_of_internal_member
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/drink_tracker_provider.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/screens/trackers/drink/drink_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/drink/widgets/last_drink_row.dart';
import 'package:belly_buddy/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/meal/meal_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/toilet/toilet_tracker_screen.dart';
import 'package:belly_buddy/widgets/common/note_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/layout_checks.dart';

List<Override> _overrides(
  FakeEntryRepository entries, [
  FakeDrinkRepository? drinks,
]) => [
  entryRepositoryProvider.overrideWithValue(entries),
  drinkRepositoryProvider.overrideWithValue(drinks ?? FakeDrinkRepository()),
  ingredientRepositoryProvider.overrideWithValue(FakeIngredientRepository()),
  mealMediaRepositoryProvider.overrideWithValue(FakeMealMediaRepository()),
  buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
  currentUserIdProvider.overrideWithValue('test-user'),
];

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget screen,
  FakeEntryRepository entries, {
  FakeDrinkRepository? drinks,
}) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer.test(
    overrides: _overrides(entries, drinks),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pump(const Duration(milliseconds: 700));
  return container;
}

Future<void> _writeNote(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text('Notiz (optional)'));
  await tester.tap(find.text('Notiz (optional)'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(NoteField.fieldKey), text);
  await tester.pump();
}

void main() {
  group('Notiz on the trackers', () {
    testWidgets('Klo: the note is saved, trimmed', (tester) async {
      final entries = FakeEntryRepository();
      await _pump(tester, const ToiletTrackerScreen(), entries);
      expect(find.byKey(NoteField.fieldKey), findsNothing);

      await _writeNote(tester, '  nach dem Frühstück ');
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.inserted.single['notes'], 'nach dem Frühstück');
    });

    testWidgets('Klo: without a note none is saved', (tester) async {
      final entries = FakeEntryRepository();
      await _pump(tester, const ToiletTrackerScreen(), entries);
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.inserted.single['notes'], isNull);
    });

    testWidgets('Bauchgefühl: the note field is open below Stimmung and '
        'is saved', (tester) async {
      final entries = FakeEntryRepository();
      await _pump(tester, const GutFeelingTrackerScreen(), entries);
      final field = find.byKey(NoteField.fieldKey);
      expect(field, findsOneWidget);
      expect(
        tester.getTopLeft(field).dy,
        greaterThan(tester.getTopLeft(find.text('Stimmung (optional)')).dy),
      );

      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Stress im Büro');
      await tester.pump();
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.inserted.single['notes'], 'Stress im Büro');
    });

    testWidgets('Getränk: the note is saved; „Wie zuletzt" saves none', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      final container = await _pump(
        tester,
        const DrinkTrackerScreen(),
        entries,
        drinks: FakeDrinkRepository(),
      );
      container.read(drinkTrackerProvider.notifier)
        ..toggleDrink(testDrink())
        ..selectAmount(250);
      await tester.pump();

      await _writeNote(tester, 'zum Restaurant');
      await tester.ensureVisible(find.byKey(DrinkTrackerScreen.saveKey));
      await tester.tap(find.byKey(DrinkTrackerScreen.saveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.inserted.single['notes'], 'zum Restaurant');
    });

    testWidgets('Getränk: „Wie zuletzt" saves without a note', (tester) async {
      final entries = FakeEntryRepository();
      final container = await _pump(
        tester,
        const DrinkTrackerScreen(),
        entries,
      );
      // A note typed for a chosen drink does not travel with „Wie zuletzt".
      container.read(drinkTrackerProvider.notifier)
        ..setNotes('alt')
        ..clearSelection();
      await tester.pump();
      await tester.ensureVisible(find.byKey(LastDrinkRow.saveKey));
      await tester.tap(find.byKey(LastDrinkRow.saveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.inserted.single['notes'], isNull);
    });

    testWidgets('Mahlzeit: the note is saved and can be emptied again', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      final container = await _pump(tester, const MealTrackerScreen(), entries);
      await tester.pump();
      container.read(mealTrackerProvider.notifier)
        ..addIngredient('Tomate')
        ..setTitle('Tomatensalat');
      await tester.pump();

      await _writeNote(tester, 'im Restaurant');
      expect(container.read(mealTrackerProvider).notes, 'im Restaurant');
      await tester.enterText(find.byKey(NoteField.fieldKey), '  ');
      expect(container.read(mealTrackerProvider).notes, isNull);
      await tester.enterText(find.byKey(NoteField.fieldKey), 'im Restaurant');

      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.addedMeals.single.notes, 'im Restaurant');
    });

    testWidgets('Mahlzeit: editing a meal shows its note, row open', (
      tester,
    ) async {
      final meal = testMealEntry(notes: 'im Restaurant');
      await _pump(
        tester,
        MealTrackerScreen(mealId: meal.id, initial: meal),
        FakeEntryRepository(),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byKey(NoteField.fieldKey), findsOneWidget);
      expect(find.text('im Restaurant'), findsOneWidget);
    });

    testWidgets('Klo: a five-line note on a small screen at 200 % text '
        'overflows nothing and Speichern stays reachable', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(
        overrides: _overrides(FakeEntryRepository()),
      );
      final errors = await collectFlutterErrors(() async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: const ToiletTrackerScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await _writeNote(tester, 'a\nb\nc\nd\ne');
        await tester.pumpAndSettle();
      });
      expect(errors, isEmpty);

      final save = find.text('Speichern');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      final box = tester.getRect(save);
      expect(box.bottom, lessThanOrEqualTo(568));
      expect(box.top, greaterThanOrEqualTo(0));
    });
  });
}
