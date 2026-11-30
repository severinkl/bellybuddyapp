import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:belly_buddy/models/drink.dart';
import 'package:belly_buddy/providers/drink_tracker_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/trackers/drink/drink_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/drink/widgets/drink_search.dart';
import 'package:belly_buddy/screens/trackers/drink/widgets/quick_drink_grid.dart';

import '../../../helpers/fakes.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/riverpod_helpers.dart';

void main() {
  testWidgets('a synonym finds the drink under its name, without „neu"', (
    tester,
  ) async {
    final repo = FakeDrinkRepository()
      ..seedDrinks([
        testDrink(),
        testDrink(id: 'lim', name: 'Limonade', synonyms: ['Kracherl']),
      ]);
    await tester.pumpWithProviders(
      const DrinkTrackerScreen(),
      overrides: [
        entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
        drinkRepositoryProvider.overrideWithValue(repo),
        buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
        currentUserIdProvider.overrideWithValue('test-user'),
      ],
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(QuickDrinkGrid.searchTileKey));
    await tester.pump();
    await tester.enterText(find.byKey(DrinkSearch.searchFieldKey), 'Kracherl');
    await tester.pump(const Duration(milliseconds: 500));

    final list = find.byKey(DrinkSearch.suggestionsKey);
    expect(
      find.descendant(of: list, matching: find.text('Limonade')),
      findsOneWidget,
    );
    expect(find.textContaining('hinzufügen'), findsNothing);
    expect(
      find.descendant(of: list, matching: find.text('Kracherl')),
      findsNothing,
    );
  });

  group('pick mode: a new drink', () {
    Future<List<Drink>> typeNewDrink(
      WidgetTester tester, {
      String? userId = 'test-user',
      bool failing = false,
    }) async {
      final picked = <Drink>[];
      await tester.pumpWithProviders(
        Scaffold(body: DrinkSearch(autofocus: true, onPicked: picked.add)),
        overrides: [
          entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
          drinkRepositoryProvider.overrideWithValue(
            failing ? _FailingInsertRepository() : FakeDrinkRepository(),
          ),
          buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
          currentUserIdProvider.overrideWithValue(userId),
        ],
      );
      await tester.pump();
      // A stale choice from an earlier session must never be picked.
      ProviderScope.containerOf(
        tester.element(find.byType(DrinkSearch)),
      ).read(drinkTrackerProvider.notifier).state = DrinkTrackerState(
        trackedAt: DateTime(2026, 11, 22),
        selectedDrink: testDrink(id: 'stale', name: 'Stale'),
        // Loaded: a name not among them can be created.
        isLoading: false,
      );
      await tester.enterText(find.byKey(DrinkSearch.searchFieldKey), 'Mate');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.textContaining('hinzufügen'));
      await tester.pump(const Duration(milliseconds: 500));
      return picked;
    }

    testWidgets('is picked, with a typographic closing quote', (tester) async {
      final picked = await typeNewDrink(tester);

      expect(picked.map((d) => d.name), ['Mate']);
      expect(find.text('„Mate“ hinzugefügt'), findsOneWidget);
    });

    testWidgets('a failed create picks nothing', (tester) async {
      final picked = await typeNewDrink(tester, failing: true);

      expect(picked, isEmpty);
      expect(find.text(ErrorCopy.actionFailed('Anlegen')), findsOneWidget);
    });

    testWidgets('without a user picks nothing, not the stale choice', (
      tester,
    ) async {
      final picked = await typeNewDrink(tester, userId: null);

      expect(picked, isEmpty);
    });
  });

  group('removing an own drink', () {
    Future<FakeDrinkRepository> openSuggestions(WidgetTester tester) async {
      final repo = FakeDrinkRepository()
        ..seedDrinks([
          testDrink(),
          testDrink(
            id: 'lemon',
            name: 'Wasser mit Zitrone',
            addedByUserId: 'test-user',
          ),
        ]);
      await tester.pumpWithProviders(
        const DrinkTrackerScreen(),
        overrides: [
          entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
          drinkRepositoryProvider.overrideWithValue(repo),
          buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
          currentUserIdProvider.overrideWithValue('test-user'),
        ],
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(QuickDrinkGrid.searchTileKey));
      await tester.pump();
      await tester.enterText(find.byKey(DrinkSearch.searchFieldKey), 'Zitrone');
      await tester.pump(const Duration(milliseconds: 500));
      return repo;
    }

    testWidgets('the dialog explains that the entries stay', (tester) async {
      final repo = await openSuggestions(tester);

      await tester.tap(find.byTooltip('Aus der Liste entfernen'));
      await tester.pumpAndSettle();

      expect(
        find.text('Wasser mit Zitrone aus deiner Liste entfernen?'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Deine bisherigen Einträge mit Wasser mit Zitrone bleiben im '
          'Tagebuch.',
        ),
        findsOneWidget,
      );
      expect(find.text('Abbrechen'), findsOneWidget);
      expect(find.text('Entfernen'), findsOneWidget);

      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(repo.archiveCalls, isEmpty);
    });

    testWidgets('Entfernen archives it; Rückgängig restores it', (
      tester,
    ) async {
      final repo = await openSuggestions(tester);

      await tester.tap(find.byTooltip('Aus der Liste entfernen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entfernen'));
      await tester.pumpAndSettle();

      expect(repo.archiveCalls, ['lemon']);
      expect(find.text('Wasser mit Zitrone entfernt.'), findsOneWidget);
      expect(find.text('Rückgängig'), findsOneWidget);

      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();

      expect(repo.restoreCalls, ['lemon']);
    });

    testWidgets('a failed Entfernen offers „Nochmal", which removes it', (
      tester,
    ) async {
      final repo = await openSuggestions(tester);
      repo.archiveFailures = 1;

      await tester.tap(find.byTooltip('Aus der Liste entfernen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entfernen'));
      await tester.pumpAndSettle();
      expect(find.text(ErrorCopy.actionFailed('Entfernen')), findsOneWidget);

      await tester.tap(find.text(ErrorCopy.retryShort));
      await tester.pumpAndSettle();
      expect(repo.archiveCalls, ['lemon', 'lemon']);
      expect(find.text('Wasser mit Zitrone entfernt.'), findsOneWidget);
    });

    testWidgets('a failed Rückgängig offers „Nochmal", which restores it', (
      tester,
    ) async {
      final repo = await openSuggestions(tester);
      repo.restoreFailures = 1;

      await tester.tap(find.byTooltip('Aus der Liste entfernen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entfernen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text(ErrorCopy.actionFailed('Zurückholen')), findsOneWidget);

      await tester.tap(find.text(ErrorCopy.retryShort));
      await tester.pumpAndSettle();
      expect(repo.restoreCalls, ['lemon', 'lemon']);
      expect(repo.archivedDrinks, isEmpty);
    });
  });
}

class _FailingInsertRepository extends FakeDrinkRepository {
  @override
  Future<Drink> insertDrink(String name, {required String userId}) =>
      throw Exception('down');
}
