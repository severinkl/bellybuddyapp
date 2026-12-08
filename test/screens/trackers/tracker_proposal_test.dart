// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';
import 'dart:convert';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_photo.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/drink_tracker_provider.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/screens/trackers/drink/drink_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/drink/widgets/drink_search.dart';
import 'package:belly_buddy/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/meal/meal_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/toilet/toilet_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/tracker_proposal.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:belly_buddy/widgets/common/discard_guard.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/logs.dart';
import '../../helpers/riverpod_helpers.dart';

/// Earlier today: no future-time refusal, no other day.
final _at = () {
  final now = DateTime.now().subtract(const Duration(minutes: 30));
  return DateTime(now.year, now.month, now.day, now.hour, now.minute);
}();

List<Override> _overrides({
  required FakeEntryRepository entries,
  FakeDrinkRepository? drinks,
}) => [
  entryRepositoryProvider.overrideWithValue(entries),
  drinkRepositoryProvider.overrideWithValue(drinks ?? FakeDrinkRepository()),
  ingredientRepositoryProvider.overrideWithValue(FakeIngredientRepository()),
  mealMediaRepositoryProvider.overrideWithValue(FakeMealMediaRepository()),
  buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
  currentUserIdProvider.overrideWithValue('test-user'),
];

/// The id a chat card's entry is saved under.
final _entryId = ChatCardActions.entryIdFor(
  'c0000000-0000-4000-8000-000000000001',
);

bool _dirty(WidgetTester tester) =>
    tester.widget<DiscardGuard>(find.byType(DiscardGuard)).dirty;

Future<void> _save(WidgetTester tester, Finder button) async {
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  // The success page's Buddy animates on: pump past its intro only.
  await tester.pump(const Duration(milliseconds: 700));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('toilet: filled from the proposal, its save reports the id', (
    tester,
  ) async {
    final entries = FakeEntryRepository();
    final saved = <String>[];
    await tester.pumpWithProviders(
      ToiletTrackerScreen(
        proposal: TrackerProposal(
          ToiletProposal(
            stoolType: 2,
            notes: 'nach dem Kaffee',
            trackedAt: _at,
          ),
          entryId: _entryId,
          onSaved: saved.add,
        ),
      ),
      overrides: _overrides(entries: entries),
    );
    await tester.pump();

    expect(find.text('nach dem Kaffee'), findsOneWidget);
    expect(_dirty(tester), isFalse);

    await _save(tester, find.text('Speichern'));

    final row = entries.inserted.single;
    expect(row['stool_type'], 2);
    expect(row['notes'], 'nach dem Kaffee');
    expect(row['tracked_at'], wallClockToWire(_at));
    expect(row['id'], _entryId);
    expect(saved, [_entryId]);
  });

  testWidgets('gut feeling: filled from the proposal, open mood values at '
      'the best, its save reports the id', (tester) async {
    final entries = FakeEntryRepository();
    final saved = <String>[];
    await tester.pumpWithProviders(
      GutFeelingTrackerScreen(
        proposal: TrackerProposal(
          GutFeelingProposal(
            bloating: 4,
            gas: 2,
            cramps: 5,
            fullness: 1,
            stress: 3,
            happiness: null,
            energy: 2,
            focus: null,
            bodyFeel: 4,
            notes: null,
            trackedAt: _at,
          ),
          entryId: _entryId,
          onSaved: saved.add,
        ),
      ),
      overrides: _overrides(entries: entries),
    );
    await tester.pumpAndSettle();

    expect(_dirty(tester), isFalse);

    await _save(tester, find.text('Speichern'));

    final row = entries.inserted.single;
    expect(
      [row['bloating'], row['gas'], row['cramps'], row['fullness']],
      [4, 2, 5, 1],
    );
    expect(
      [
        row['stress'],
        row['happiness'],
        row['energy'],
        row['focus'],
        row['body_feel'],
      ],
      [3, 1, 2, 1, 4],
    );
    expect(row['tracked_at'], wallClockToWire(_at));
    expect(row['id'], _entryId);
    expect(saved, [_entryId]);
  });

  testWidgets('drink: the drink and amount chosen once loaded, its save '
      'reports the id', (tester) async {
    final entries = FakeEntryRepository();
    final drinks = FakeDrinkRepository()
      ..seedDrinks([testDrink(id: 'kaffee', name: 'Kaffee')]);
    final saved = <String>[];
    await tester.pumpWithProviders(
      DrinkTrackerScreen(
        proposal: TrackerProposal(
          DrinkProposal(
            drinkId: 'kaffee',
            drinkName: 'Kaffee',
            amountMl: 250,
            trackedAt: _at,
          ),
          entryId: _entryId,
          onSaved: saved.add,
        ),
      ),
      overrides: _overrides(entries: entries, drinks: drinks),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(DrinkTrackerScreen.saveKey), findsOneWidget);
    expect(_dirty(tester), isFalse);

    await _save(tester, find.byKey(DrinkTrackerScreen.saveKey));

    final row = entries.inserted.single;
    expect(row['drink_id'], 'kaffee');
    expect(row['amount_ml'], 250);
    expect(row['tracked_at'], wallClockToWire(_at));
    expect(row['id'], _entryId);
    expect(saved, [_entryId]);
  });

  testWidgets('drink: a new drink opens the search on its name; added there, '
      'it is saved with the proposed amount', (tester) async {
    final entries = FakeEntryRepository();
    final drinks = FakeDrinkRepository()
      ..seedDrinks([testDrink(id: 'kaffee', name: 'Kaffee')]);
    final saved = <String>[];
    await tester.pumpWithProviders(
      DrinkTrackerScreen(
        proposal: TrackerProposal(
          DrinkProposal(
            drinkId: null,
            drinkName: 'Alkoholfreier Glühwein',
            amountMl: 250,
            trackedAt: _at,
          ),
          entryId: _entryId,
          onSaved: saved.add,
        ),
      ),
      overrides: _overrides(entries: entries, drinks: drinks),
    );
    await tester.pumpAndSettle();

    // Nothing was added by opening the form.
    expect(await drinks.fetchAll(), hasLength(1));
    final field = tester.widget<TextField>(
      find.byKey(DrinkSearch.searchFieldKey),
    );
    expect(field.controller!.text, 'Alkoholfreier Glühwein');
    final add = find.text('„Alkoholfreier Glühwein“ hinzufügen');
    expect(add, findsOneWidget);

    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(await drinks.fetchAll(), hasLength(2));
    // The „hinzugefügt" snackbar lies over the save button until it goes.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _save(tester, find.byKey(DrinkTrackerScreen.saveKey));

    final row = entries.inserted.single;
    expect(row['drink_id'], 'new-drink');
    expect(row['amount_ml'], 250);
    expect(row['id'], _entryId);
    expect(saved, [_entryId]);
  });

  testWidgets('drink: a new drink that is on the list by now is chosen', (
    tester,
  ) async {
    final drinks = FakeDrinkRepository()
      ..seedDrinks([testDrink(id: 'own', name: 'Chai Latte')]);
    late ProviderContainer container;
    await tester.pumpWithProviders(
      Consumer(
        builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return DrinkTrackerScreen(
            proposal: TrackerProposal(
              DrinkProposal(
                drinkId: null,
                drinkName: 'chai latte',
                amountMl: 250,
                trackedAt: _at,
              ),
              entryId: _entryId,
              onSaved: (_) {},
            ),
          );
        },
      ),
      overrides: _overrides(entries: FakeEntryRepository(), drinks: drinks),
    );
    await tester.pumpAndSettle();

    final state = container.read(drinkTrackerProvider);
    expect(state.selectedDrink?.id, 'own');
    expect(state.selectedAmount, 250);
    expect(state.isSearchOpen, isFalse);
  });

  for (final drink in [true, false]) {
    testWidgets('${drink ? 'drink' : 'meal'}: closed while it saves, nothing '
        'is read from the closed tracker', (tester) async {
      captureLogs();
      final entries = FakeEntryRepository()..insertHold = Completer<void>();
      final drinks = FakeDrinkRepository()
        ..seedDrinks([testDrink(id: 'kaffee', name: 'Kaffee')]);
      final saved = <String>[];
      final drinkProposal = TrackerProposal(
        DrinkProposal(
          drinkId: 'kaffee',
          drinkName: 'Kaffee',
          amountMl: 250,
          trackedAt: _at,
        ),
        entryId: _entryId,
        onSaved: saved.add,
      );
      final mealProposal = TrackerProposal(
        MealProposal(
          title: 'Porridge',
          ingredients: const [
            MealProposalIngredient(name: 'Haferflocken', fodmaps: []),
          ],
          trackedAt: _at,
          hasPhoto: false,
        ),
        entryId: _entryId,
        onSaved: saved.add,
      );
      final open = ValueNotifier(true);
      addTearDown(open.dispose);
      await tester.pumpWithProviders(
        ValueListenableBuilder<bool>(
          valueListenable: open,
          builder: (_, shown, _) => !shown
              ? const SizedBox()
              : drink
              ? DrinkTrackerScreen(proposal: drinkProposal)
              : MealTrackerScreen(proposal: mealProposal),
        ),
        overrides: _overrides(entries: entries, drinks: drinks),
      );
      await tester.pumpAndSettle();

      final button = drink
          ? find.byKey(DrinkTrackerScreen.saveKey)
          : find.text('Speichern');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      open.value = false;
      await tester.pump();
      entries.insertHold!.complete();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(saved, isEmpty, reason: 'the card settles through its lookup');
    });
  }

  testWidgets('drink: one no longer in the list leaves the choice open', (
    tester,
  ) async {
    await tester.pumpWithProviders(
      DrinkTrackerScreen(
        proposal: TrackerProposal(
          DrinkProposal(
            drinkId: 'gone',
            drinkName: 'Kaffee',
            amountMl: 250,
            trackedAt: _at,
          ),
          onSaved: (_) {},
        ),
      ),
      overrides: _overrides(entries: FakeEntryRepository()),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(DrinkTrackerScreen.saveKey), findsNothing);
  });

  testWidgets('meal: title, ingredients and time from the proposal, its '
      'save reports the id', (tester) async {
    // The own recipes are not served here (logged, not needed).
    captureLogs();
    final entries = FakeEntryRepository();
    final saved = <String>[];
    await tester.pumpWithProviders(
      MealTrackerScreen(
        proposal: TrackerProposal(
          MealProposal(
            title: 'Porridge',
            ingredients: const [
              MealProposalIngredient(name: 'Haferflocken', fodmaps: []),
              MealProposalIngredient(name: 'Banane', fodmaps: ['Fruktane']),
            ],
            trackedAt: _at,
            hasPhoto: false,
          ),
          entryId: _entryId,
          onSaved: saved.add,
        ),
      ),
      overrides: _overrides(entries: entries),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MealTrackerScreen)),
    );
    final form = container.read(mealTrackerProvider);
    expect(form.title, 'Porridge');
    expect(form.ingredients, ['Haferflocken', 'Banane']);
    expect(form.trackedAt, _at);
    expect(_dirty(tester), isFalse);

    await _save(tester, find.text('Speichern'));

    final meal = entries.addedMeals.single;
    expect(meal.title, 'Porridge');
    expect(meal.trackedAt, _at);
    expect(meal.id, _entryId);
    expect(saved, [_entryId]);
  });

  testWidgets('meal from a photo: the photo of the chat comes along and is '
      'saved with the meal', (tester) async {
    captureLogs();
    final entries = FakeEntryRepository();
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    await tester.pumpWithProviders(
      MealTrackerScreen(
        proposal: TrackerProposal(
          MealProposal(
            title: 'Porridge',
            ingredients: const [
              MealProposalIngredient(name: 'Haferflocken', fodmaps: []),
            ],
            trackedAt: _at,
            hasPhoto: true,
          ),
          entryId: _entryId,
          photo: ChatPhoto(bytes: png, mime: 'image/png'),
          onSaved: (_) {},
        ),
      ),
      overrides: _overrides(entries: entries),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MealTrackerScreen)),
    );
    final form = container.read(mealTrackerProvider);
    expect(form.imageBytes, png);
    expect(form.imageFileName, endsWith('.png'));
    // The ingredients the Buddy read stay: the photo is not analysed again.
    expect(form.ingredients, ['Haferflocken']);
    expect(form.title, 'Porridge');

    await _save(tester, find.text('Speichern'));

    final meal = entries.addedMeals.single;
    expect(meal.id, _entryId);
    expect(meal.imageUrl, 'test-user/image.jpg');
  });
}
