import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/drink.dart';
import 'package:belly_buddy/models/drink_entry.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/drink_tracker_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/utils/wall_clock.dart';

import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/outbox_fakes.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockDrinkRepository mockDrinkRepo;
  late MockEntryRepository mockEntryRepo;

  setUp(() {
    mockDrinkRepo = MockDrinkRepository();
    mockEntryRepo = MockEntryRepository();
    registerFallbackValue(testDrink());
    registerFallbackValue(testDrinkEntry());
    when(
      () => mockDrinkRepo.fetchLastEntry(any()),
    ).thenAnswer((_) async => null);
    when(
      () => mockDrinkRepo.fetchArchivedOwn(any()),
    ).thenAnswer((_) async => const []);
    when(
      () => mockDrinkRepo.fetchLastAmountFor(any(), any()),
    ).thenAnswer((_) async => null);
  });

  ProviderContainer makeContainer({String? userId = testUserId}) =>
      createContainer(
        overrides: [
          drinkRepositoryProvider.overrideWithValue(mockDrinkRepo),
          entryRepositoryProvider.overrideWithValue(mockEntryRepo),
          currentUserIdProvider.overrideWithValue(userId),
        ],
      );

  void stubLoad(List<Drink> drinks, {DrinkEntry? lastEntry}) {
    when(() => mockDrinkRepo.fetchAll()).thenAnswer((_) async => drinks);
    when(() => mockDrinkRepo.fetchRecentDrinks(any())).thenAnswer(
      (_) async => (ids: <String>[], lastAmounts: const <String, int?>{}),
    );
    when(
      () => mockDrinkRepo.fetchLastEntry(any()),
    ).thenAnswer((_) async => lastEntry);
  }

  test(
    'another user signing in starts with none of the last user\'s drinks',
    () async {
      stubLoad([testDrink(id: 'own', name: 'Mein Tee')]);
      final user = SwitchableUserId();
      final c = createContainer(
        overrides: [
          drinkRepositoryProvider.overrideWithValue(mockDrinkRepo),
          entryRepositoryProvider.overrideWithValue(mockEntryRepo),
          user.override,
        ],
      );
      c.listen(drinkTrackerProvider, (_, _) {});
      await c.read(drinkTrackerProvider.notifier).loadDrinks();
      expect(c.read(drinkTrackerProvider).allDrinks, isNotEmpty);

      user.set(c, null);
      user.set(c, 'other-user');

      final state = c.read(drinkTrackerProvider);
      expect(state.allDrinks, isEmpty);
      expect(state.isLoading, isTrue);
    },
  );

  group('DrinkTrackerNotifier.loadDrinks', () {
    test('populates allDrinks and quickDrinks', () async {
      final drinks = [testDrink(id: 'd-1', name: 'Wasser')];
      when(() => mockDrinkRepo.fetchAll()).thenAnswer((_) async => drinks);
      when(() => mockDrinkRepo.fetchRecentDrinks(any())).thenAnswer(
        (_) async => (ids: <String>[], lastAmounts: const <String, int?>{}),
      );

      final container = makeContainer();
      await container.read(drinkTrackerProvider.notifier).loadDrinks();

      final state = container.read(drinkTrackerProvider);
      expect(state.allDrinks, hasLength(1));
      expect(state.isLoading, isFalse);
    });

    test('resolves the last entry to its drink and amount', () async {
      final tee = testDrink(id: 'tee-id', name: 'Tee');
      stubLoad([
        tee,
      ], lastEntry: testDrinkEntry(drinkId: 'tee-id', amountMl: 400));

      final container = makeContainer();
      await container.read(drinkTrackerProvider.notifier).loadDrinks();

      expect(container.read(drinkTrackerProvider).lastDrink, (
        drink: tee,
        amountMl: 400,
      ));
    });

    test('a last entry whose drink is unknown shows no row', () async {
      stubLoad([testDrink()], lastEntry: testDrinkEntry(drinkId: 'gone'));

      final container = makeContainer();
      await container.read(drinkTrackerProvider.notifier).loadDrinks();

      expect(container.read(drinkTrackerProvider).lastDrink, isNull);
    });

    for (final amount in [0, 3001]) {
      test('a last entry of $amount ml shows no row', () async {
        stubLoad([
          testDrink(),
        ], lastEntry: testDrinkEntry(drinkId: 'water-id', amountMl: amount));

        final container = makeContainer();
        await container.read(drinkTrackerProvider.notifier).loadDrinks();

        expect(container.read(drinkTrackerProvider).lastDrink, isNull);
      });
    }

    test('no last entry means no row', () async {
      stubLoad([testDrink()]);

      final container = makeContainer();
      await container.read(drinkTrackerProvider.notifier).loadDrinks();

      expect(container.read(drinkTrackerProvider).lastDrink, isNull);
    });

    test(
      'a failing last-entry fetch leaves lastDrink null and loads the rest',
      () async {
        stubLoad([testDrink()]);
        when(
          () => mockDrinkRepo.fetchLastEntry(any()),
        ).thenAnswer((_) async => throw Exception('db error'));

        final container = makeContainer();
        await container.read(drinkTrackerProvider.notifier).loadDrinks();

        final state = container.read(drinkTrackerProvider);
        expect(state.lastDrink, isNull);
        expect(state.allDrinks, hasLength(1));
        expect(state.isLoading, isFalse);
      },
    );

    test('a failing recent-drinks fetch is logged and still loads the '
        'catalogue and the starter tiles', () async {
      final wasser = testDrink();
      final kaffee = testDrink(id: 'kaffee-id', name: 'Kaffee');
      final mate = testDrink(id: 'mate-id', name: 'Mate');
      stubLoad([kaffee, mate, wasser]);
      when(
        () => mockDrinkRepo.fetchRecentDrinks(any()),
      ).thenAnswer((_) async => throw Exception('db error'));
      final logs = <String>[];
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = print);

      final container = makeContainer();
      await container.read(drinkTrackerProvider.notifier).loadDrinks();
      debugPrint = print;

      final state = container.read(drinkTrackerProvider);
      expect(state.allDrinks, hasLength(3));
      expect(state.quickDrinks, [wasser, kaffee]);
      expect(state.isLoading, isFalse);
      expect(
        logs,
        contains('DrinkTracker [ERROR]: failed to load recent drinks'),
      );
      expect(logs, contains('DrinkTracker [ERROR]: Exception: db error'));
      expect(logs.where((l) => l.contains('failed to load drinks')), isEmpty);
    });

    test('sets isLoading false on error', () async {
      when(() => mockDrinkRepo.fetchAll()).thenThrow(Exception('db error'));

      final container = makeContainer();
      await container.read(drinkTrackerProvider.notifier).loadDrinks();

      expect(container.read(drinkTrackerProvider).isLoading, isFalse);
    });
  });

  group('DrinkTrackerNotifier.toggleDrink', () {
    test('selects drink when not selected', () {
      final container = makeContainer();
      final drink = testDrink();

      container.read(drinkTrackerProvider.notifier).toggleDrink(drink);

      expect(container.read(drinkTrackerProvider).selectedDrink, equals(drink));
    });

    test('deselects drink when already selected', () {
      final container = makeContainer();
      final drink = testDrink();
      final notifier = container.read(drinkTrackerProvider.notifier);

      notifier.toggleDrink(drink);
      notifier.toggleDrink(drink);

      expect(container.read(drinkTrackerProvider).selectedDrink, isNull);
    });

    test('deselecting drops the note: it does not return with the next '
        'drink', () {
      final container = makeContainer();
      final drink = testDrink();
      final notifier = container.read(drinkTrackerProvider.notifier);

      notifier
        ..toggleDrink(drink)
        ..setNotes('mit Zitrone')
        ..toggleDrink(drink);
      expect(container.read(drinkTrackerProvider).notes, isNull);

      notifier
        ..toggleDrink(drink)
        ..setNotes('mit Zitrone')
        ..clearSelection();
      expect(container.read(drinkTrackerProvider).notes, isNull);
    });
  });

  group('DrinkTrackerNotifier amount preselection', () {
    final tee = testDrink(id: 'tee-id', name: 'Tee');

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('selecting a drink preselects its last amount', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), 'tee-id'),
      ).thenAnswer((_) async => 330);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 330);
    });

    test('a drink of the recent entries gets its last amount without a '
        'lookup', () async {
      stubLoad([tee]);
      when(() => mockDrinkRepo.fetchRecentDrinks(any())).thenAnswer(
        (_) async => (ids: ['tee-id'], lastAmounts: {'tee-id': 330}),
      );
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();

      await notifier.toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 330);
      verifyNever(() => mockDrinkRepo.fetchLastAmountFor(any(), any()));
    });

    test('a last amount that is no vessel size shows in the field', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), 'tee-id'),
      ).thenAnswer((_) async => 400);
      final container = makeContainer();

      await container.read(drinkTrackerProvider.notifier).toggleDrink(tee);

      final state = container.read(drinkTrackerProvider);
      expect(state.selectedAmount, 400);
      expect(state.customAmount, '400');
    });

    test('a last amount of a vessel size leaves the field empty', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), 'tee-id'),
      ).thenAnswer((_) async => 330);
      final container = makeContainer();

      await container.read(drinkTrackerProvider.notifier).toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).customAmount, isEmpty);
    });

    test('a drink never entered gets 250 ml', () async {
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.selectDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 250);
    });

    test('a failing lookup falls back to 250 ml', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), any()),
      ).thenAnswer((_) async => throw Exception('offline'));
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 250);
    });

    test('an amount the form would refuse falls back to 250 ml', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), any()),
      ).thenAnswer((_) async => 0);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 250);
    });

    test('signed out: 250 ml without a lookup', () async {
      final container = makeContainer(userId: null);
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 250);
      verifyNever(() => mockDrinkRepo.fetchLastAmountFor(any(), any()));
    });

    test('the lookup is for the signed-in user', () async {
      final container = makeContainer();
      await container.read(drinkTrackerProvider.notifier).toggleDrink(tee);

      verify(
        () => mockDrinkRepo.fetchLastAmountFor(testUserId, 'tee-id'),
      ).called(1);
    });

    test('another drink gets its own last amount', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), 'tee-id'),
      ).thenAnswer((_) async => 330);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.toggleDrink(testDrink());
      await notifier.toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 330);
    });

    test('an amount the user chose is kept', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), any()),
      ).thenAnswer((_) async => 330);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      notifier.selectAmount(500);
      await notifier.toggleDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 500);
    });

    test('an amount tapped while the lookup runs wins', () async {
      final answer = Completer<int?>();
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), any()),
      ).thenAnswer((_) => answer.future);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      final selecting = notifier.toggleDrink(tee);
      notifier.selectAmount(500);
      answer.complete(330);
      await selecting;

      expect(container.read(drinkTrackerProvider).selectedAmount, 500);
    });

    test('a late answer for a deselected drink changes nothing', () async {
      final answer = Completer<int?>();
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), any()),
      ).thenAnswer((_) => answer.future);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      final selecting = notifier.toggleDrink(tee);
      notifier.clearSelection();
      answer.complete(330);
      await selecting;
      await settle();

      expect(container.read(drinkTrackerProvider).selectedDrink, isNull);
      expect(container.read(drinkTrackerProvider).selectedAmount, isNull);
    });

    test('picking the selected drink in the search keeps its amount', () async {
      when(
        () => mockDrinkRepo.fetchLastAmountFor(any(), any()),
      ).thenAnswer((_) async => 330);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.toggleDrink(tee);
      notifier.selectAmount(500);

      await notifier.selectDrink(tee);

      expect(container.read(drinkTrackerProvider).selectedAmount, 500);
    });
  });

  group('DrinkTrackerNotifier.selectDrink', () {
    test('the already selected drink stays selected with its amount, and '
        'the search closes without suggestions', () async {
      final tee = testDrink(id: 'tee-id', name: 'Tee');
      stubLoad([testDrink(), tee]);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();
      notifier
        ..toggleDrink(tee)
        ..selectAmount(330)
        ..openSearch()
        ..searchDrinks('Te');
      expect(container.read(drinkTrackerProvider).suggestions, isNotEmpty);

      notifier.selectDrink(tee);

      final state = container.read(drinkTrackerProvider);
      expect(state.selectedDrink, tee);
      expect(state.selectedAmount, 330);
      expect(state.isSearchOpen, isFalse);
      expect(state.suggestions, isEmpty);
    });

    test('another drink becomes the selected one', () {
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      final tee = testDrink(id: 'tee-id', name: 'Tee');
      notifier
        ..toggleDrink(testDrink())
        ..openSearch()
        ..selectDrink(tee);

      final state = container.read(drinkTrackerProvider);
      expect(state.selectedDrink, tee);
      expect(state.isSearchOpen, isFalse);
    });
  });

  group('DrinkTrackerNotifier.reset', () {
    test('closes an open search and drops its suggestions', () async {
      stubLoad([testDrink()]);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();
      notifier
        ..openSearch()
        ..searchDrinks('Was');
      expect(container.read(drinkTrackerProvider).suggestions, isNotEmpty);

      notifier.reset();

      final state = container.read(drinkTrackerProvider);
      expect(state.isSearchOpen, isFalse);
      expect(state.suggestions, isEmpty);
    });
  });

  group('DrinkTrackerNotifier.selectAmount', () {
    test('sets selectedAmount and clears customAmount', () {
      final container = makeContainer();
      container.read(drinkTrackerProvider.notifier).selectAmount(250);

      final state = container.read(drinkTrackerProvider);
      expect(state.selectedAmount, equals(250));
      expect(state.customAmount, isEmpty);
    });
  });

  group('DrinkTrackerNotifier.setCustomAmount', () {
    test('sets customAmount and parses selectedAmount', () {
      final container = makeContainer();
      container.read(drinkTrackerProvider.notifier).setCustomAmount('350');

      final state = container.read(drinkTrackerProvider);
      expect(state.customAmount, equals('350'));
      expect(state.selectedAmount, equals(350));
    });

    test('an amount over the cap selects nothing', () {
      final container = makeContainer();
      container.read(drinkTrackerProvider.notifier).setCustomAmount('99999');

      final state = container.read(drinkTrackerProvider);
      expect(state.customAmount, equals('99999'));
      expect(state.selectedAmount, isNull);
    });
  });

  group('DrinkTrackerNotifier day total', () {
    test("loads the total of the entry's day", () async {
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), any()),
      ).thenAnswer((_) async => {'s1': 750});
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      notifier.setTrackedAt(DateTime(2026, 11, 22, 12));
      await pumpEventQueue();
      clearInteractions(mockDrinkRepo);

      await notifier.loadDayTotal();

      verify(
        () => mockDrinkRepo.fetchDayAmounts(testUserId, DateTime(2026, 11, 22)),
      ).called(1);
      expect(container.read(drinkTrackerProvider).dayTotal, 750);
    });

    test('moving the entry to another day reloads that day', () async {
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), DateTime(2026, 11, 22)),
      ).thenAnswer((_) async => {'s1': 750});
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), DateTime(2026, 11, 21)),
      ).thenAnswer((_) async => {'s1': 200});
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      notifier.setTrackedAt(DateTime(2026, 11, 22, 12));
      await pumpEventQueue();
      expect(container.read(drinkTrackerProvider).dayTotal, 750);

      notifier.setTrackedAt(DateTime(2026, 11, 22, 18));
      await pumpEventQueue();
      verify(
        () => mockDrinkRepo.fetchDayAmounts(any(), DateTime(2026, 11, 22)),
      ).called(1);

      notifier.setTrackedAt(DateTime(2026, 11, 21, 18));
      await pumpEventQueue();
      expect(container.read(drinkTrackerProvider).dayTotal, 200);
    });

    OutboxItem queuedDrink(String id, DateTime at, int ml) => OutboxItem(
      id: id,
      type: DiaryEntryType.drink,
      op: OutboxOp.upsert,
      row: {
        'id': id,
        ...testDrinkEntry(id: id, trackedAt: at, amountMl: ml).toInsertJson(),
      },
      queuedAt: DateTime.utc(2026, 11, 22),
    );

    ProviderContainer pendingContainer(List<OutboxItem> pending) =>
        createContainer(
          overrides: [
            drinkRepositoryProvider.overrideWithValue(mockDrinkRepo),
            entryRepositoryProvider.overrideWithValue(mockEntryRepo),
            currentUserIdProvider.overrideWithValue(testUserId),
            pendingOutboxProvider.overrideWith(
              () => FakePendingOutbox(pending),
            ),
          ],
        );

    test('the drinks of the day waiting in the outbox count', () async {
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), any()),
      ).thenAnswer((_) async => {'s1': 750});
      final container = pendingContainer([
        queuedDrink('q1', DateTime(2026, 11, 22, 23, 30), 300),
        queuedDrink('q2', DateTime(2026, 11, 21, 9), 200), // another day
      ]);
      final notifier = container.read(drinkTrackerProvider.notifier);
      notifier.setTrackedAt(DateTime(2026, 11, 22, 12));
      await pumpEventQueue();

      expect(container.read(drinkTrackerProvider).dayTotal, 1050);
    });

    test('a queued drink the server already has (a tried insert) counts '
        'once', () async {
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), any()),
      ).thenAnswer((_) async => {'s1': 750, 'q1': 300});
      final container = pendingContainer([
        queuedDrink('q1', DateTime(2026, 11, 22, 23, 30), 300),
      ]);
      container
          .read(drinkTrackerProvider.notifier)
          .setTrackedAt(DateTime(2026, 11, 22, 12));
      await pumpEventQueue();

      expect(container.read(drinkTrackerProvider).dayTotal, 1050);
    });

    Future<int> totalOf(
      ProviderContainer container, {
      void Function()? before,
    }) async {
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), any()),
      ).thenAnswer((_) async => {'s1': 750, 's2': 250});
      before?.call();
      container
          .read(drinkTrackerProvider.notifier)
          .setTrackedAt(DateTime(2026, 11, 22, 12));
      await pumpEventQueue();
      return container.read(drinkTrackerProvider).dayTotal;
    }

    test('a drink deleted from the diary (still open to „Rückgängig") does '
        'not count', () async {
      final container = pendingContainer(const []);
      final total = await totalOf(
        container,
        before: () => container
            .read(entriesProvider.notifier)
            .hideForDelete(DiaryEntryType.drink, 's2'),
      );
      expect(total, 750);
    });

    test(
      'a drink waiting in the outbox to be deleted does not count',
      () async {
        final container = pendingContainer([
          OutboxItem(
            id: 's2',
            type: DiaryEntryType.drink,
            op: OutboxOp.delete,
            row: const {},
            queuedAt: DateTime.utc(2026, 11, 22),
          ),
        ]);
        expect(await totalOf(container), 750);
      },
    );

    test('a queued drink deleted from the diary does not count', () async {
      final container = pendingContainer([
        queuedDrink('q1', DateTime(2026, 11, 22, 9), 300),
      ]);
      final total = await totalOf(
        container,
        before: () => container
            .read(entriesProvider.notifier)
            .hideForDelete(DiaryEntryType.drink, 'q1'),
      );
      expect(total, 1000);
    });

    /// A queued edit of an entry that was [was] before: [row] over it.
    OutboxItem queuedEdit(
      Map<String, dynamic> row, {
      required DateTime was,
      int wasMl = 250,
      bool snapshot = true,
    }) => OutboxItem(
      id: 'e1',
      type: DiaryEntryType.drink,
      op: OutboxOp.update,
      row: row,
      display: snapshot
          ? {
              'id': 'e1',
              ...testDrinkEntry(
                id: 'e1',
                trackedAt: was,
                amountMl: wasMl,
              ).toInsertJson(),
            }
          : const {},
      queuedAt: DateTime.utc(2026, 11, 22),
    );

    /// The total of the 22nd with [server] as its server drinks (by
    /// default e1 is not among them).
    Future<int> totalWith(
      List<OutboxItem> pending, {
      Map<String, int> server = const {'s1': 750},
    }) async {
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), any()),
      ).thenAnswer((_) async => server);
      final container = pendingContainer(pending);
      container
          .read(drinkTrackerProvider.notifier)
          .setTrackedAt(DateTime(2026, 11, 22, 12));
      await pumpEventQueue();
      return container.read(drinkTrackerProvider).dayTotal;
    }

    /// The 22nd on the server with e1 (250) among its 750 ml.
    const e1OnTheDay = {'s1': 500, 'e1': 250};

    test(
      'a queued edit of the amount changes the total by the difference',
      () async {
        final total = await totalWith([
          queuedEdit({'amount_ml': 500}, was: DateTime(2026, 11, 22, 9)),
        ], server: e1OnTheDay);
        expect(total, 1000); // 750 - 250 + 500
      },
    );

    test('a queued edit of only the drink leaves the total alone', () async {
      final total = await totalWith([
        queuedEdit({
          'amount_ml': 250,
          'drink_id': 'tea-id',
        }, was: DateTime(2026, 11, 22, 9)),
      ], server: e1OnTheDay);
      expect(total, 750);
    });

    test('a queued edit moving a drink off the day takes it out', () async {
      final total = await totalWith([
        queuedEdit({
          'amount_ml': 250,
          'tracked_at': '2026-11-21T09:00:00.000Z',
        }, was: DateTime(2026, 11, 22, 9)),
      ], server: e1OnTheDay);
      expect(total, 500);
    });

    test('a queued edit moving a drink onto the day adds it', () async {
      final total = await totalWith([
        queuedEdit({
          'amount_ml': 400,
          'tracked_at': '2026-11-22T09:00:00.000Z',
        }, was: DateTime(2026, 11, 21, 9)),
      ]);
      expect(total, 1150);
    });

    test('a queued edit without a snapshot counts nothing', () async {
      final total = await totalWith([
        queuedEdit(
          {'amount_ml': 900},
          was: DateTime(2026, 11, 22, 9),
          snapshot: false,
        ),
      ]);
      expect(total, 750);
    });

    /// The day total of [day] with [server] as the server's drinks of
    /// every day asked for ([serverByDay] per day, when given).
    Future<int> totalOn(
      DateTime day,
      List<OutboxItem> pending, {
      required Map<DateTime, Map<String, int>> serverByDay,
    }) async {
      when(() => mockDrinkRepo.fetchDayAmounts(any(), any())).thenAnswer(
        (inv) async =>
            serverByDay[inv.positionalArguments[1] as DateTime] ?? const {},
      );
      final container = pendingContainer(pending);
      container
          .read(drinkTrackerProvider.notifier)
          .setTrackedAt(day.add(const Duration(hours: 12)));
      await pumpEventQueue();
      return container.read(drinkTrackerProvider).dayTotal;
    }

    test('two offline edits of a drink on the server: the server amount is '
        'the old one', () async {
      // Server: e1 at 250. Edited offline to 300, then to 400: the outbox
      // merges them (rows and display newest-wins), so the snapshot shows
      // the first edit (300), not the server's 250.
      final total = await totalOn(
        DateTime(2026, 11, 22),
        [
          queuedEdit(
            {'amount_ml': 400},
            was: DateTime(2026, 11, 22, 9),
            wasMl: 300,
          ),
        ],
        serverByDay: {
          DateTime(2026, 11, 22): {'s1': 750, 'e1': 250},
        },
      );
      expect(total, 1150); // 750 + 400
    });

    test('a drink moved across days twice offline counts only on the day it '
        'is now', () async {
      // Server: e1 on the 21st at 250. Moved to the 22nd (300), then to the
      // 23rd (400): the merged snapshot is the 22nd at 300.
      final pending = [
        queuedEdit(
          {'amount_ml': 400, 'tracked_at': '2026-11-23T09:00:00.000Z'},
          was: DateTime(2026, 11, 22, 9),
          wasMl: 300,
        ),
      ];
      final serverByDay = {
        DateTime(2026, 11, 21): {'e1': 250},
        DateTime(2026, 11, 22): {'s1': 750},
      };
      expect(
        await totalOn(
          DateTime(2026, 11, 21),
          pending,
          serverByDay: serverByDay,
        ),
        0,
      );
      expect(
        await totalOn(
          DateTime(2026, 11, 22),
          pending,
          serverByDay: serverByDay,
        ),
        750,
      );
      expect(
        await totalOn(
          DateTime(2026, 11, 23),
          pending,
          serverByDay: serverByDay,
        ),
        400,
      );
    });

    test('offline: the last server total with the queued drinks', () async {
      var offline = false;
      when(() => mockDrinkRepo.fetchDayAmounts(any(), any())).thenAnswer(
        (_) async => offline
            ? throw const SocketException('Failed host lookup')
            : {'s1': 750},
      );
      final container = pendingContainer(const []);
      final notifier = container.read(drinkTrackerProvider.notifier);
      notifier.setTrackedAt(DateTime(2026, 11, 22, 12));
      await pumpEventQueue();
      expect(container.read(drinkTrackerProvider).dayTotal, 750);

      offline = true;
      (container.read(pendingOutboxProvider.notifier) as FakePendingOutbox)
          .push([queuedDrink('q1', DateTime(2026, 11, 22, 8), 250)]);
      await notifier.loadDayTotal();

      expect(container.read(drinkTrackerProvider).dayTotal, 1000);
    });
  });

  group('DrinkTrackerNotifier.createDrink', () {
    test('returns the created drink', () async {
      final newDrink = testDrink(id: 'new-1', name: 'Saft');
      when(
        () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async => newDrink);
      final container = makeContainer();

      expect(
        await container.read(drinkTrackerProvider.notifier).createDrink('Saft'),
        newDrink,
      );
    });

    test('without a user returns null and selects nothing', () async {
      final container = createContainer(
        overrides: [
          drinkRepositoryProvider.overrideWithValue(mockDrinkRepo),
          entryRepositoryProvider.overrideWithValue(mockEntryRepo),
          currentUserIdProvider.overrideWithValue(null),
        ],
      );

      expect(
        await container.read(drinkTrackerProvider.notifier).createDrink('Saft'),
        isNull,
      );
      expect(container.read(drinkTrackerProvider).selectedDrink, isNull);
      verifyNever(
        () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
      );
    });

    test(
      'calls insertDrink, adds to allDrinks, and selects new drink',
      () async {
        final newDrink = testDrink(id: 'new-1', name: 'Saft');
        when(
          () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
        ).thenAnswer((_) async => newDrink);

        final container = makeContainer();
        await container.read(drinkTrackerProvider.notifier).createDrink('Saft');

        verify(
          () => mockDrinkRepo.insertDrink('Saft', userId: testUserId),
        ).called(1);

        final state = container.read(drinkTrackerProvider);
        expect(state.allDrinks, contains(newDrink));
        expect(state.selectedDrink, equals(newDrink));
        // A new drink has no last amount: the glass, without a lookup.
        expect(state.selectedAmount, 250);
        verifyNever(() => mockDrinkRepo.fetchLastAmountFor(any(), any()));
      },
    );

    test('returns early when userId is null', () async {
      final container = makeContainer(userId: null);
      await container.read(drinkTrackerProvider.notifier).createDrink('Saft');

      verifyNever(
        () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
      );
    });
  });

  group('DrinkTrackerNotifier search and creating', () {
    test('openSearch and closeSearch', () {
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      notifier.openSearch();
      expect(container.read(drinkTrackerProvider).isSearchOpen, isTrue);
      notifier.closeSearch();
      expect(container.read(drinkTrackerProvider).isSearchOpen, isFalse);
    });

    test('closing the search drops its suggestions', () async {
      stubLoad([testDrink()]);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();
      notifier
        ..openSearch()
        ..searchDrinks('Was');
      expect(container.read(drinkTrackerProvider).suggestions, isNotEmpty);

      notifier.closeSearch();
      expect(container.read(drinkTrackerProvider).suggestions, isEmpty);
      notifier.openSearch();
      expect(container.read(drinkTrackerProvider).suggestions, isEmpty);
    });

    test(
      'a new drink\'s name seeds the search once the drinks loaded',
      () async {
        stubLoad([testDrink()]);
        final container = makeContainer();
        final notifier = container.read(drinkTrackerProvider.notifier);
        await notifier.loadDrinks();

        notifier.choose(null, 250, newDrinkName: ' Mate ');
        expect(container.read(drinkTrackerProvider).searchSeed, 'Mate');
        expect(container.read(drinkTrackerProvider).isSearchOpen, isTrue);
      },
    );

    test('drinks that failed to load: a new drink seeds nothing', () async {
      when(() => mockDrinkRepo.fetchAll()).thenThrow(Exception('db error'));
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();
      expect(container.read(drinkTrackerProvider).loadFailed, isTrue);

      notifier.choose(null, 250, newDrinkName: 'Mate');

      final state = container.read(drinkTrackerProvider);
      expect(state.searchSeed, isNull);
      expect(state.isSearchOpen, isFalse);
    });

    test('closing the search drops a seed not taken', () async {
      stubLoad([testDrink()]);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();
      notifier.choose(null, 250, newDrinkName: 'Mate');

      notifier.closeSearch();

      expect(container.read(drinkTrackerProvider).searchSeed, isNull);
    });

    test('picking a drink closes the search', () {
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier)
        ..openSearch();

      notifier.toggleDrink(testDrink());

      expect(container.read(drinkTrackerProvider).isSearchOpen, isFalse);
    });

    test('creating a drink closes the search', () async {
      when(
        () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async => testDrink(id: 'new-1', name: 'Saft'));
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier)
        ..openSearch();

      await notifier.createDrink('Saft');

      expect(container.read(drinkTrackerProvider).isSearchOpen, isFalse);
    });

    test(
      'createDrink selects the new drink without reordering quickDrinks',
      () async {
        final wasser = testDrink();
        stubLoad([wasser]);
        final newDrink = testDrink(id: 'new-1', name: 'Saft');
        when(
          () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
        ).thenAnswer((_) async => newDrink);
        final container = makeContainer();
        final notifier = container.read(drinkTrackerProvider.notifier);
        await notifier.loadDrinks();
        final before = container.read(drinkTrackerProvider).quickDrinks;

        await notifier.createDrink('Saft');

        final state = container.read(drinkTrackerProvider);
        expect(state.quickDrinks, before);
        expect(state.selectedDrink, newDrink);
      },
    );
  });

  group('DrinkTrackerNotifier archiving an own drink', () {
    final mate = testDrink(
      id: 'mate-id',
      name: 'Mate',
      addedByUserId: testUserId,
    );
    final tee = testDrink(id: 'tee-id', name: 'Tee');

    test('archive keeps entries: only archiveDrink is called, once', () async {
      stubLoad([mate, tee]);
      when(() => mockDrinkRepo.archiveDrink(any())).thenAnswer((_) async {});
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();

      await notifier.archiveDrink(mate);

      verify(() => mockDrinkRepo.archiveDrink('mate-id')).called(1);
      verifyNever(() => mockDrinkRepo.fetchDayAmounts(any(), any()));
      verifyNever(
        () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
      );
    });

    test('an archived drink disappears from the quick grid, search, '
        'suggestions, selection and „Wie zuletzt"', () async {
      stubLoad([
        mate,
        tee,
      ], lastEntry: testDrinkEntry(drinkId: 'mate-id', amountMl: 250));
      when(() => mockDrinkRepo.fetchRecentDrinks(any())).thenAnswer(
        (_) async => (
          ids: <String>['mate-id', 'tee-id'],
          lastAmounts: const <String, int?>{},
        ),
      );
      when(() => mockDrinkRepo.archiveDrink(any())).thenAnswer((_) async {});
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();
      notifier
        ..selectDrink(mate)
        ..searchDrinks('Mate');
      expect(container.read(drinkTrackerProvider).quickDrinks, contains(mate));
      expect(container.read(drinkTrackerProvider).lastDrink?.drink, mate);

      await notifier.archiveDrink(mate);

      final state = container.read(drinkTrackerProvider);
      expect(state.allDrinks, [tee]);
      expect(state.quickDrinks, isNot(contains(mate)));
      expect(state.suggestions, isEmpty);
      expect(state.selectedDrink, isNull);
      expect(state.lastDrink, isNull);
      notifier.searchDrinks('Mate');
      expect(container.read(drinkTrackerProvider).suggestions, isEmpty);
    });

    test('restore brings it back', () async {
      stubLoad([tee]);
      when(() => mockDrinkRepo.restoreDrink(any())).thenAnswer((_) async {});
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();
      // The server now lists Mate again.
      stubLoad([mate, tee]);

      await notifier.restoreDrink(mate);

      verify(() => mockDrinkRepo.restoreDrink('mate-id')).called(1);
      final state = container.read(drinkTrackerProvider);
      expect(state.allDrinks, [mate, tee]);
    });

    test('a failing archive keeps the row and rethrows', () async {
      stubLoad([mate]);
      when(
        () => mockDrinkRepo.archiveDrink(any()),
      ).thenAnswer((_) async => throw Exception('db error'));
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();

      await expectLater(notifier.archiveDrink(mate), throwsException);

      expect(container.read(drinkTrackerProvider).allDrinks, [mate]);
    });

    test('re-adding the name restores the archived drink', () async {
      final archived = testDrink(
        id: 'mate-id',
        name: 'Mate',
        addedByUserId: testUserId,
      );
      when(
        () => mockDrinkRepo.fetchArchivedOwn(any()),
      ).thenAnswer((_) async => [archived]);
      when(() => mockDrinkRepo.restoreDrink(any())).thenAnswer((_) async {});
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.createDrink('  mate ');

      verify(() => mockDrinkRepo.restoreDrink('mate-id')).called(1);
      verifyNever(
        () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
      );
      final state = container.read(drinkTrackerProvider);
      expect(state.selectedDrink, archived);
      expect(state.allDrinks, contains(archived));
    });

    test('a failed archive lookup still adds the drink', () async {
      final mate = testDrink(
        id: 'new-id',
        name: 'Mate',
        addedByUserId: testUserId,
      );
      when(
        () => mockDrinkRepo.fetchArchivedOwn(any()),
      ).thenAnswer((_) async => throw Exception('db error'));
      when(
        () => mockDrinkRepo.insertDrink(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async => mate);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      await notifier.createDrink('Mate');

      verify(
        () => mockDrinkRepo.insertDrink('Mate', userId: testUserId),
      ).called(1);
      expect(container.read(drinkTrackerProvider).selectedDrink, mate);
    });
  });

  group('DrinkTrackerNotifier.saveLast', () {
    test(
      'stores the last drink at the chosen time and shows success',
      () async {
        final tee = testDrink(id: 'tee-id', name: 'Tee');
        stubLoad([
          tee,
        ], lastEntry: testDrinkEntry(drinkId: 'tee-id', amountMl: 400));
        when(
          () => mockEntryRepo.insertEntry(
            any(),
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => mockDrinkRepo.fetchDayAmounts(any(), any()),
        ).thenAnswer((_) async => {'s1': 400});
        final container = makeContainer();
        final notifier = container.read(drinkTrackerProvider.notifier);
        await notifier.loadDrinks();
        final wasser = testDrink();
        notifier
          ..setTrackedAt(DateTime(2026, 11, 26, 20))
          ..toggleDrink(wasser)
          ..setCustomAmount('300');

        await notifier.saveLast();

        final data =
            verify(
                  () => mockEntryRepo.insertEntry(
                    any(),
                    captureAny(),
                    userId: testUserId,
                  ),
                ).captured.single
                as Map<String, dynamic>;
        expect(data['drink_id'], 'tee-id');
        expect(data['amount_ml'], 400);
        expect(data['tracked_at'], wallClockToWire(DateTime(2026, 11, 26, 20)));
        final state = container.read(drinkTrackerProvider);
        expect(state.showSuccess, isTrue);
        // The selection stays as it was.
        expect(state.selectedDrink, wasser);
        expect(state.selectedAmount, 300);
        expect(state.customAmount, '300');
      },
    );

    test('without a last entry stores nothing', () async {
      stubLoad([testDrink()]);
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);
      await notifier.loadDrinks();

      await notifier.saveLast();

      verifyNever(
        () => mockEntryRepo.insertEntry(
          any(),
          any(),
          userId: any(named: 'userId'),
        ),
      );
      expect(container.read(drinkTrackerProvider).showSuccess, isFalse);
    });
  });

  group('DrinkTrackerNotifier.save', () {
    test('creates drink entry and sets showSuccess', () async {
      final drink = testDrink();

      when(
        () => mockEntryRepo.insertEntry(
          any(),
          any(),
          userId: any(named: 'userId'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => mockDrinkRepo.fetchDayAmounts(any(), any()),
      ).thenAnswer((_) async => {'s1': 250});

      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      // Select drink and amount before saving
      notifier.toggleDrink(drink);
      notifier.selectAmount(250);

      await notifier.save();

      verify(
        () => mockEntryRepo.insertEntry(any(), any(), userId: testUserId),
      ).called(1);

      final state = container.read(drinkTrackerProvider);
      expect(state.showSuccess, isTrue);
      expect(state.isSaving, isFalse);
    });

    test('returns early when no drink selected', () async {
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      // No drink selected
      notifier.selectAmount(250);
      await notifier.save();

      verifyNever(
        () => mockEntryRepo.insertEntry(
          any(),
          any(),
          userId: any(named: 'userId'),
        ),
      );
    });

    test('returns early when no amount selected', () async {
      final container = makeContainer();
      final notifier = container.read(drinkTrackerProvider.notifier);

      // No amount selected
      notifier.toggleDrink(testDrink());
      await notifier.save();

      verifyNever(
        () => mockEntryRepo.insertEntry(
          any(),
          any(),
          userId: any(named: 'userId'),
        ),
      );
    });
  });
}
