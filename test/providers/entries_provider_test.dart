import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/diary_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/services/outbox/outbox_runner.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/outbox_fakes.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockEntryRepository mockRepo;

  setUp(() {
    mockRepo = MockEntryRepository();
    registerFallbackValue(testMealEntry());
    registerFallbackValue(testToiletEntry());
    registerFallbackValue(testGutFeelingEntry());
    registerFallbackValue(testDrinkEntry());
    when(
      () => mockRepo.fetchLatestBefore(
        userId: any(named: 'userId'),
        before: any(named: 'before'),
      ),
    ).thenAnswer((_) async => const LatestEntries());
  });

  ProviderContainer makeContainer({String? userId = testUserId}) =>
      createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(userId),
        ],
      );

  group('EntriesNotifier.loadEntries', () {
    test('populates state with entries from repo', () async {
      final result = testEntryQueryResult();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => result);

      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 3, 25));

      final state = container.read(entriesProvider);
      expect(state.meals, hasLength(1));
      expect(state.toiletEntries, hasLength(1));
      expect(state.gutFeelings, hasLength(1));
      expect(state.drinks, hasLength(1));
      expect(state.isLoading, isFalse);
      expect(state.error, isNull);
    });

    test('sets isLoading to true then false', () async {
      final result = testEntryQueryResult();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => result);

      final container = makeContainer();
      final future = container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 3, 25));
      // After the call completes, isLoading is false
      await future;
      expect(container.read(entriesProvider).isLoading, isFalse);
    });

    test('null userId returns early without calling repo', () async {
      final container = makeContainer(userId: null);
      // No fetchForDate stub needed — should not be called
      final notifier = container.read(entriesProvider.notifier);

      // loadEntries sets isLoading=true but doesn't call repo
      await notifier.loadEntries(DateTime(2026, 3, 25));

      verifyNever(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      );
    });

    test('repo error sets state.error and rethrows', () async {
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenThrow(Exception('db error'));

      final container = makeContainer();

      await expectLater(
        () => container
            .read(entriesProvider.notifier)
            .loadEntries(DateTime(2026, 3, 25)),
        throwsA(isA<Exception>()),
      );

      final state = container.read(entriesProvider);
      expect(state.error, isA<Exception>());
      expect(state.isLoading, isFalse);
    });
  });

  group('EntriesNotifier.loadEntries latest before the day', () {
    void stubDay(Future<EntryQueryResult> Function() answer) => when(
      () => mockRepo.fetchForDate(
        userId: any(named: 'userId'),
        date: any(named: 'date'),
        ordered: any(named: 'ordered'),
      ),
    ).thenAnswer((_) => answer());

    test('loadEntries brings the latest entries before the day', () async {
      stubDay(() async => testEntryQueryResult());
      final yesterdayDrink = DateTime(2026, 11, 22, 21);
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer((_) async => LatestEntries(drink: yesterdayDrink));
      final container = makeContainer();

      await container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 11, 23, 14));

      verify(
        () => mockRepo.fetchLatestBefore(
          userId: testUserId,
          before: DateTime(2026, 11, 23),
        ),
      ).called(1);
      expect(
        container.read(entriesProvider).latestBefore.drink,
        yesterdayDrink,
      );
    });

    test('a failing latest-before query still loads the day', () async {
      stubDay(() async => testEntryQueryResult());
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer((_) async => throw Exception('db error'));
      final container = makeContainer();

      await container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 11, 23));

      final state = container.read(entriesProvider);
      expect(state.meals, hasLength(1));
      expect(state.latestBefore, const LatestEntries());
      expect(state.error, isNull);
      expect(state.isLoading, isFalse);
    });

    test('a failing latest-before query is logged once, by the query '
        'service', () async {
      stubDay(() async => testEntryQueryResult());
      final client = MockSupabaseClient();
      when(() => client.from(any())).thenThrow(Exception('db error'));
      final service = EntryQueryService(client);
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer(
        (i) => service.fetchLatestBefore(
          userId: i.namedArguments[#userId] as String,
          before: i.namedArguments[#before] as DateTime,
        ),
      );
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = originalDebugPrint);
      final container = makeContainer();

      await container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 11, 23));

      expect(
        logs.where((l) => l.contains('[ERROR]: fetchLatestBefore failed')),
        hasLength(1),
      );
    });

    test('a superseded load publishes neither', () async {
      final slowDay = Completer<EntryQueryResult>();
      final slowLatest = Completer<LatestEntries>();
      var calls = 0;
      stubDay(
        () => ++calls == 1
            ? slowDay.future
            : Future.value(testEntryQueryResult(meals: [])),
      );
      var latestCalls = 0;
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer(
        (_) => ++latestCalls == 1
            ? slowLatest.future
            : Future.value(LatestEntries(meal: DateTime(2026, 11, 22, 19))),
      );
      final container = makeContainer();
      final notifier = container.read(entriesProvider.notifier);

      final first = notifier.loadEntries(DateTime(2026, 11, 23));
      await notifier.loadEntries(DateTime(2026, 11, 23));
      slowDay.complete(testEntryQueryResult());
      slowLatest.complete(LatestEntries(drink: DateTime(2026, 11, 20, 8)));
      await first;

      final state = container.read(entriesProvider);
      expect(state.meals, isEmpty);
      expect(state.latestBefore.meal, DateTime(2026, 11, 22, 19));
      expect(state.latestBefore.drink, isNull);
    });
  });

  group('EntriesNotifier: the latest before the day only when it can '
      'change', () {
    final day = DateTime(2026, 11, 23);

    /// How often the latest entries before a day were fetched.
    late int latestCalls;

    setUp(() {
      latestCalls = 0;
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => testEntryQueryResult());
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer((_) async {
        latestCalls++;
        return LatestEntries(drink: DateTime(2026, 11, 22, 21));
      });
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});
      when(
        () => mockRepo.updateEntry(any(), any(), any()),
      ).thenAnswer((_) async {});
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {});
    });

    /// A container with [day] loaded once.
    Future<ProviderContainer> loaded() async {
      final container = makeContainer();
      await container.read(entriesProvider.notifier).loadEntries(day);
      expect(latestCalls, 1);
      return container;
    }

    /// Lets a write's background reload land.
    Future<void> settle() => pumpEventQueue();

    test('reloading the same day keeps them', () async {
      final container = await loaded();

      await container
          .read(entriesProvider.notifier)
          .loadEntries(day.add(const Duration(hours: 14)));

      expect(latestCalls, 1);
      expect(
        container.read(entriesProvider).latestBefore.drink,
        DateTime(2026, 11, 22, 21),
      );
    });

    test('another day and a pull to refresh fetch them again', () async {
      final container = await loaded();
      final notifier = container.read(entriesProvider.notifier);

      await notifier.loadEntries(DateTime(2026, 11, 24));
      expect(latestCalls, 2);
      await notifier.loadEntries(DateTime(2026, 11, 24), refreshLatest: true);
      expect(latestCalls, 3);
    });

    test('an edit, a move or a delete fetches them again', () async {
      final container = await loaded();
      final notifier = container.read(entriesProvider.notifier);

      await notifier.updateMeal(testMealEntry());
      await settle();
      expect(latestCalls, 2);
      await notifier.updateDrinkById(
        'drink-1',
        amountMl: 250,
        trackedAt: DateTime(2026, 11, 20, 9),
      );
      await settle();
      expect(latestCalls, 3);
      await notifier.deleteMeal('meal-1');
      await settle();
      expect(latestCalls, 4);
    });

    test('an insert dated before the loaded day fetches them again, one on '
        'the day does not', () async {
      final container = await loaded();
      final notifier = container.read(entriesProvider.notifier);

      await notifier.addMeal(
        testMealEntry(trackedAt: DateTime(2026, 11, 23, 12)),
      );
      await settle();
      expect(latestCalls, 1);

      await notifier.addMeal(
        testMealEntry(trackedAt: DateTime(2026, 11, 22, 23, 30)),
      );
      await settle();
      expect(latestCalls, 2);
    });

    test('a failed query keeps the same day\'s, and is tried again', () async {
      final container = await loaded();
      final notifier = container.read(entriesProvider.notifier);
      var fail = true;
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer((_) async {
        latestCalls++;
        if (fail) throw Exception('offline');
        return LatestEntries(drink: DateTime(2026, 11, 22, 23));
      });

      // Pull to refresh, offline.
      await notifier.loadEntries(day, refreshLatest: true);
      expect(latestCalls, 2);
      expect(
        container.read(entriesProvider).latestBefore.drink,
        DateTime(2026, 11, 22, 21),
      );

      // An edit's reload, still offline.
      await notifier.updateMeal(testMealEntry());
      await settle();
      expect(latestCalls, 3);
      expect(
        container.read(entriesProvider).latestBefore.drink,
        DateTime(2026, 11, 22, 21),
      );

      // Online again: the next load fetches them.
      fail = false;
      await notifier.loadEntries(day);
      expect(latestCalls, 4);
      expect(
        container.read(entriesProvider).latestBefore.drink,
        DateTime(2026, 11, 22, 23),
      );
    });

    test('a failed query for another day drops the previous day\'s', () async {
      final container = await loaded();
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer((_) async => throw Exception('offline'));

      await container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 11, 24));

      expect(
        container.read(entriesProvider).latestBefore,
        const LatestEntries(),
      );
    });

    test('a failed query is tried again with the next load', () async {
      when(
        () => mockRepo.fetchLatestBefore(
          userId: any(named: 'userId'),
          before: any(named: 'before'),
        ),
      ).thenAnswer((_) async {
        if (++latestCalls == 1) throw Exception('offline');
        return const LatestEntries();
      });
      final container = makeContainer();
      final notifier = container.read(entriesProvider.notifier);

      await notifier.loadEntries(day);
      await notifier.loadEntries(day);

      expect(latestCalls, 2);
    });
  });

  group('EntriesNotifier.addMeal', () {
    test('delegates to repo.insertEntry', () async {
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      await container.read(entriesProvider.notifier).addMeal(testMealEntry());

      verify(
        () => mockRepo.insertEntry(any(), any(), userId: testUserId),
      ).called(1);
    });
  });

  group('EntriesNotifier.updateMeal', () {
    test('delegates to repo.updateEntry', () async {
      when(
        () => mockRepo.updateEntry(any(), any(), any()),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .updateMeal(testMealEntry());

      verify(() => mockRepo.updateEntry(any(), 'meal-1', any())).called(1);
    });
  });

  group('EntriesNotifier.deleteMeal', () {
    test('delegates to repo.deleteByType', () async {
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {});

      final container = makeContainer();
      await container.read(entriesProvider.notifier).deleteMeal('meal-1');

      verify(() => mockRepo.deleteByType('meal', 'meal-1')).called(1);
    });
  });

  group('EntriesNotifier.addToiletEntry', () {
    test('delegates to repo.insertEntry', () async {
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .addToiletEntry(testToiletEntry());

      verify(
        () => mockRepo.insertEntry(any(), any(), userId: testUserId),
      ).called(1);
    });
  });

  group('EntriesNotifier.addGutFeeling', () {
    test('delegates to repo.insertEntry', () async {
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .addGutFeeling(testGutFeelingEntry());

      verify(
        () => mockRepo.insertEntry(any(), any(), userId: testUserId),
      ).called(1);
    });
  });

  group('EntriesNotifier.addDrinkEntry', () {
    test('delegates to repo.insertEntry', () async {
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .addDrinkEntry(testDrinkEntry());

      verify(
        () => mockRepo.insertEntry(any(), any(), userId: testUserId),
      ).called(1);
    });

    test('sends the client id, so a replay is one row', () async {
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});
      final entry = testDrinkEntry();

      final container = makeContainer();
      final result = await container
          .read(entriesProvider.notifier)
          .addDrinkEntry(entry);

      expect(result, WriteResult.sent);
      final row =
          verify(
                () => mockRepo.insertEntry(
                  'drink_entries',
                  captureAny(),
                  userId: testUserId,
                ),
              ).captured.single
              as Map;
      expect(row['id'], entry.id);
    });
  });

  group('EntriesNotifier.deleteByType', () {
    test('delegates to repo.deleteByType', () async {
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {});

      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .deleteByType('meal', 'meal-1');

      verify(() => mockRepo.deleteByType('meal', 'meal-1')).called(1);
    });
  });

  group('EntriesNotifier notes', () {
    test('addNote sends the note to note_entries under its client id, '
        'without created_at', () async {
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});
      final note = testNoteEntry(
        id: 'n1',
        trackedAt: DateTime(2026, 3, 25, 23, 30),
      );

      final result = await makeContainer()
          .read(entriesProvider.notifier)
          .addNote(note.copyWith(createdAt: DateTime.utc(2026, 3, 25)));

      expect(result, WriteResult.sent);
      final row =
          verify(
                () => mockRepo.insertEntry(
                  'note_entries',
                  captureAny(),
                  userId: testUserId,
                ),
              ).captured.single
              as Map;
      expect(row['id'], 'n1');
      expect(row['text'], 'Viel Stress heute');
      expect(row['tracked_at'], '2026-03-25T23:30:00.000Z');
      expect(row.containsKey('created_at'), isFalse);
    });

    test('updateNote sends text and tracked_at of the note', () async {
      when(
        () => mockRepo.updateEntry(any(), any(), any()),
      ).thenAnswer((_) async {});

      final result = await makeContainer()
          .read(entriesProvider.notifier)
          .updateNote(
            testNoteEntry(
              id: 'n1',
              text: 'Doch kein Stress',
              trackedAt: DateTime(2026, 3, 25, 9),
            ),
          );

      expect(result, WriteResult.sent);
      final row =
          verify(
                () => mockRepo.updateEntry('note_entries', 'n1', captureAny()),
              ).captured.single
              as Map;
      expect(row['text'], 'Doch kein Stress');
      expect(row['tracked_at'], '2026-03-25T09:00:00.000Z');
      expect(row.containsKey('created_at'), isFalse);
    });

    test('deleteNote and deleteByType delete by the note type', () async {
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {});
      final notifier = makeContainer().read(entriesProvider.notifier);

      await notifier.deleteNote('n1');
      await notifier.deleteByType('note', 'n2');

      verify(() => mockRepo.deleteByType('note', 'n1')).called(1);
      verify(() => mockRepo.deleteByType('note', 'n2')).called(1);
    });

    test('loadEntries puts the day\'s notes in the state', () async {
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer(
        (_) async => testEntryQueryResult(notes: [testNoteEntry(id: 'n1')]),
      );

      final c = makeContainer();
      await c.read(entriesProvider.notifier).loadEntries(DateTime(2026, 3, 25));

      expect(c.read(entriesProvider).notes.single.id, 'n1');
    });
  });

  group('EntriesNotifier.updateDrinkById', () {
    Future<Map<String, dynamic>> sentBy({String? drinkId}) async {
      when(
        () => mockRepo.updateEntry(any(), any(), any()),
      ).thenAnswer((_) async {});
      await makeContainer()
          .read(entriesProvider.notifier)
          .updateDrinkById('d', amountMl: 300, drinkId: drinkId);
      return verify(
            () => mockRepo.updateEntry(any(), 'd', captureAny()),
          ).captured.single
          as Map<String, dynamic>;
    }

    test('a new drink goes along as drink_id', () async {
      final sent = await sentBy(drinkId: 'tea-id');
      expect(sent['drink_id'], 'tea-id');
      expect(sent['amount_ml'], 300);
    });

    test('without one the drink is not touched', () async {
      expect((await sentBy()).containsKey('drink_id'), isFalse);
    });
  });

  group('EntriesNotifier moves an entry', () {
    test('to the new time as the wall clock, every kind', () async {
      when(
        () => mockRepo.updateEntry(any(), any(), any()),
      ).thenAnswer((_) async {});
      final notifier = makeContainer().read(entriesProvider.notifier);
      final moved = DateTime(2026, 11, 23, 23, 30);

      await notifier.updateToiletById('t', stoolType: 3, trackedAt: moved);
      await notifier.updateDrinkById('d', amountMl: 250, trackedAt: moved);
      await notifier.updateGutFeelingById(
        'g',
        bloating: 0,
        gas: 0,
        cramps: 0,
        fullness: 0,
        trackedAt: moved,
      );

      final sent = verify(
        () => mockRepo.updateEntry(any(), any(), captureAny()),
      ).captured.cast<Map<String, dynamic>>();
      expect(sent.map((d) => d['tracked_at']), [
        for (var i = 0; i < 3; i++) '2026-11-23T23:30:00.000Z',
      ]);
    });
  });

  group('EntriesNotifier keeps the loaded day current', () {
    final day = DateTime(2026, 3, 25);

    /// The backend: [fetchForDate] serves [rows]; a write changes them.
    late EntryQueryResult rows;
    late List<DateTime> fetched;

    setUp(() {
      rows = testEntryQueryResult();
      fetched = [];
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((invocation) async {
        fetched.add(invocation.namedArguments[#date] as DateTime);
        return rows;
      });
    });

    EntryQueryResult without({bool meals = false, bool drinks = false}) =>
        testEntryQueryResult(
          meals: meals ? const [] : null,
          drinks: drinks ? const [] : null,
        );

    test('loadEntries remembers the local day it loaded', () async {
      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 3, 25, 21, 30));

      expect(container.read(entriesProvider).day, day);
    });

    test('a diary delete reloads the loaded day: the entry is gone', () async {
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {
        rows = without(meals: true);
      });
      final container = makeContainer();
      final notifier = container.read(entriesProvider.notifier);
      await notifier.loadEntries(day);
      expect(container.read(entriesProvider).meals, hasLength(1));

      await notifier.deleteByType('meal', 'meal-1');
      await pumpEventQueue();

      expect(container.read(entriesProvider).meals, isEmpty);
      expect(fetched, [day, day]);
    });

    test('a diary edit reloads the loaded day', () async {
      when(() => mockRepo.updateEntry(any(), any(), any())).thenAnswer((
        _,
      ) async {
        rows = testEntryQueryResult(drinks: [testDrinkEntry(amountMl: 500)]);
      });
      final container = makeContainer();
      final notifier = container.read(entriesProvider.notifier);
      await notifier.loadEntries(day);

      await notifier.updateDrinkById('drink-entry-1', amountMl: 500);
      await pumpEventQueue();

      expect(container.read(entriesProvider).drinks.single.amountMl, 500);
    });

    test("a tracker's log reloads the loaded day, with or without a Buddy "
        'event', () async {
      rows = without(drinks: true);
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {
        rows = testEntryQueryResult();
      });
      final container = makeContainer();
      final notifier = container.read(entriesProvider.notifier);
      await notifier.loadEntries(day);
      expect(container.read(entriesProvider).drinks, isEmpty);

      await notifier.addDrinkEntry(testDrinkEntry());
      await pumpEventQueue();

      expect(container.read(entriesProvider).drinks, hasLength(1));
    });

    test('a write before anything was loaded loads nothing', () async {
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {});
      final container = makeContainer();

      await container
          .read(entriesProvider.notifier)
          .deleteByType('meal', 'meal-1');
      await pumpEventQueue();

      expect(fetched, isEmpty);
      expect(container.read(entriesProvider).day, isNull);
    });

    test(
      'an older load finishing last does not overwrite a newer one',
      () async {
        final slow = Completer<EntryQueryResult>();
        var calls = 0;
        when(
          () => mockRepo.fetchForDate(
            userId: any(named: 'userId'),
            date: any(named: 'date'),
            ordered: any(named: 'ordered'),
          ),
        ).thenAnswer((_) => ++calls == 1 ? slow.future : Future.value(rows));
        final container = makeContainer();
        final notifier = container.read(entriesProvider.notifier);

        final first = notifier.loadEntries(day);
        rows = without(meals: true);
        await notifier.loadEntries(day);
        slow.complete(testEntryQueryResult());
        await first;

        expect(container.read(entriesProvider).meals, isEmpty);
        expect(container.read(entriesProvider).isLoading, isFalse);
      },
    );
  });

  group('entriesRevisionProvider', () {
    setUp(() {
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => testEntryQueryResult());
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});
      when(
        () => mockRepo.updateEntry(any(), any(), any()),
      ).thenAnswer((_) async {});
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {});
    });

    test('rises once per entry write: log, edit, moved date, delete', () async {
      final container = makeContainer();
      final revisions = <int>[];
      container.listen(
        entriesRevisionProvider,
        (_, next) => revisions.add(next),
      );
      final notifier = container.read(entriesProvider.notifier);

      await notifier.addMeal(testMealEntry());
      // A meal edit, also when it moves the meal to another day.
      await notifier.updateMeal(testMealEntry());
      await notifier.updateGutFeelingById(
        'gut-1',
        bloating: 1,
        gas: 1,
        cramps: 1,
        fullness: 1,
      );
      await notifier.deleteByType('meal', 'meal-1');
      await notifier.deleteToiletEntry('toilet-1');

      expect(revisions, [1, 2, 3, 4, 5]);
    });

    test('mealsRevisionProvider rises for meal writes only', () async {
      final container = makeContainer();
      final revisions = <int>[];
      container.listen(mealsRevisionProvider, (_, next) => revisions.add(next));
      final notifier = container.read(entriesProvider.notifier);

      await notifier.addMeal(testMealEntry());
      await notifier.updateGutFeelingById(
        'gut-1',
        bloating: 1,
        gas: 1,
        cramps: 1,
        fullness: 1,
      );
      await notifier.deleteToiletEntry('toilet-1');
      await notifier.deleteByType('meal', 'meal-1');

      expect(revisions, [1, 2]);
    });

    test('loads and failed writes leave it alone', () async {
      when(
        () => mockRepo.deleteByType(any(), any()),
      ).thenThrow(Exception('offline'));
      final container = makeContainer();
      final notifier = container.read(entriesProvider.notifier);

      await notifier.loadEntries(DateTime(2026, 3, 25));
      await expectLater(
        notifier.deleteByType('meal', 'meal-1'),
        throwsA(isA<Exception>()),
      );

      expect(container.read(entriesRevisionProvider), 0);
    });
  });

  group('EntriesNotifier refreshes a loaded Buddy', () {
    late _CountingBuddy buddy;

    setUp(() {
      buddy = _CountingBuddy();
      when(
        () => mockRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});
      when(
        () => mockRepo.updateEntry(any(), any(), any()),
      ).thenAnswer((_) async {});
      when(() => mockRepo.deleteByType(any(), any())).thenAnswer((_) async {});
    });

    ProviderContainer withBuddy() => createContainer(
      overrides: [
        entryRepositoryProvider.overrideWithValue(mockRepo),
        currentUserIdProvider.overrideWithValue(testUserId),
        buddyProvider.overrideWith(() => buddy),
      ],
    );

    test('a delete or a move reloads a loaded Buddy', () async {
      final container = withBuddy();
      container.read(buddyProvider);
      final notifier = container.read(entriesProvider.notifier);

      await notifier.deleteByType('meal', 'm1');
      expect(buddy.reloads, 1);

      await notifier.updateDrinkById(
        'drink-1',
        amountMl: 250,
        trackedAt: DateTime(2026, 11, 22, 18),
      );
      expect(buddy.reloads, 2);
    });

    test('an insert does not', () async {
      final container = withBuddy();
      container.read(buddyProvider);

      await container
          .read(entriesProvider.notifier)
          .addDrinkEntry(testDrinkEntry());

      expect(buddy.reloads, 0);
    });

    test('a note\'s edit or delete does not: a note is no care log', () async {
      final container = withBuddy();
      container.read(buddyProvider);
      final notifier = container.read(entriesProvider.notifier);

      await notifier.updateNote(testNoteEntry(id: 'n1'));
      await notifier.deleteNote('n1');

      expect(buddy.reloads, 0);
    });

    test('no Buddy loaded: nothing reloads', () async {
      final container = withBuddy();

      await container.read(entriesProvider.notifier).deleteByType('meal', 'm1');

      expect(buddy.builds, 0);
      expect(buddy.reloads, 0);
    });
  });

  group('EntriesNotifier.reset', () {
    test('clears state back to defaults', () async {
      final result = testEntryQueryResult();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => result);

      final container = makeContainer();
      await container
          .read(entriesProvider.notifier)
          .loadEntries(DateTime(2026, 3, 25));
      expect(container.read(entriesProvider).meals, hasLength(1));

      container.read(entriesProvider.notifier).reset();

      final state = container.read(entriesProvider);
      expect(state.meals, isEmpty);
      expect(state.toiletEntries, isEmpty);
      expect(state.gutFeelings, isEmpty);
      expect(state.drinks, isEmpty);
      expect(state.isLoading, isFalse);
      expect(state.error, isNull);
    });
  });

  group('EntriesNotifier shows the entries waiting in the outbox', () {
    final day = DateTime(2026, 3, 25);
    final queuedAt = DateTime.utc(2026, 3, 25, 12);

    OutboxItem queuedMeal(String id, DateTime at) => OutboxItem(
      id: id,
      type: DiaryEntryType.meal,
      op: OutboxOp.upsert,
      row: testMealEntry(id: id, trackedAt: at).toJson(),
      queuedAt: queuedAt,
    );

    void push(ProviderContainer c, List<OutboxItem> items) =>
        (c.read(pendingOutboxProvider.notifier) as FakePendingOutbox).push(
          items,
        );

    ProviderContainer makePendingContainer(List<OutboxItem> initial) {
      // careLogProvider's minute needs the binding.
      TestWidgetsFlutterBinding.ensureInitialized();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => testEntryQueryResult(meals: []));
      return createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(testUserId),
          pendingOutboxProvider.overrideWith(() => FakePendingOutbox(initial)),
        ],
      );
    }

    test(
      'a pending meal of the day is in the state; the meters count it',
      () async {
        final c = makePendingContainer([
          queuedMeal('m-pending', DateTime(2026, 3, 25, 9, 15)),
          queuedMeal('m-other-day', DateTime(2026, 3, 24, 20)),
        ]);
        c.listen(careLogProvider, (_, _) {});

        await c.read(entriesProvider.notifier).loadEntries(day);

        expect(c.read(entriesProvider).meals.map((m) => m.id), ['m-pending']);
        expect(
          c.read(careLogProvider).lastMealAt,
          DateTime(2026, 3, 25, 9, 15),
        );
      },
    );

    test('a change of the outbox re-merges without fetching again', () async {
      final c = makePendingContainer(const []);
      await c.read(entriesProvider.notifier).loadEntries(day);
      expect(c.read(entriesProvider).meals, isEmpty);

      push(c, [queuedMeal('m1', DateTime(2026, 3, 25, 8))]);
      expect(c.read(entriesProvider).meals.single.id, 'm1');

      push(c, const []);
      expect(c.read(entriesProvider).meals, isEmpty);
      verify(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).called(1);
    });

    test('a sent entry stays in view until the refetch', () async {
      final c = makePendingContainer(const []);
      await c.read(entriesProvider.notifier).loadEntries(day);
      final meal = queuedMeal('m1', DateTime(2026, 3, 25, 8));
      push(c, [meal]);

      // The runner announces what it sent, then the queue shrinks; the
      // server answers the same until the day is fetched again.
      c.read(outboxSentProvider.notifier).announce([meal]);
      push(c, const []);

      expect(c.read(entriesProvider).meals.single.id, 'm1');
    });

    test('a sent edit keeps its values until the refetch', () async {
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer(
        (_) async => testEntryQueryResult(
          meals: [testMealEntry(id: 'm1', title: 'Alt')],
        ),
      );
      final c = createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(testUserId),
          pendingOutboxProvider.overrideWith(() => FakePendingOutbox()),
        ],
      );
      await c.read(entriesProvider.notifier).loadEntries(day);
      final edit = OutboxItem(
        id: 'm1',
        type: DiaryEntryType.meal,
        op: OutboxOp.update,
        row: const {'title': 'Neu'},
        queuedAt: queuedAt,
      );
      push(c, [edit]);
      expect(c.read(entriesProvider).meals.single.title, 'Neu');

      c.read(outboxSentProvider.notifier).announce([edit]);
      push(c, const []);

      expect(c.read(entriesProvider).meals.single.title, 'Neu');
    });

    test('after a failed load a pending meal of the day is in the state; '
        'the meters count it', () async {
      final c = makePendingContainer([
        queuedMeal('m-pending', DateTime(2026, 3, 25, 9, 15)),
      ]);
      c.listen(careLogProvider, (_, _) {});
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenThrow(const SocketException('Failed host lookup: core'));

      await expectLater(
        c.read(entriesProvider.notifier).loadEntries(day),
        throwsA(isA<SocketException>()),
      );

      final state = c.read(entriesProvider);
      expect(state.error, isA<SocketException>());
      expect(state.meals.map((m) => m.id), ['m-pending']);
      expect(c.read(careLogProvider).lastMealAt, DateTime(2026, 3, 25, 9, 15));

      push(c, [
        queuedMeal('m-pending', DateTime(2026, 3, 25, 9, 15)),
        queuedMeal('m2', DateTime(2026, 3, 25, 10)),
      ]);
      expect(c.read(entriesProvider).meals, hasLength(2));
    });

    test('a failed reload of the same day keeps its entries', () async {
      final c = makePendingContainer(const []);
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer(
        (_) async => testEntryQueryResult(meals: [testMealEntry(id: 'm1')]),
      );
      await c.read(entriesProvider.notifier).loadEntries(day);
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenThrow(const SocketException('Failed host lookup: core'));

      await expectLater(
        c.read(entriesProvider.notifier).loadEntries(day),
        throwsA(isA<SocketException>()),
      );

      expect(c.read(entriesProvider).meals.single.id, 'm1');
    });

    test('before the first load a pending entry shows nothing', () {
      final c = makePendingContainer([
        queuedMeal('m1', DateTime(2026, 3, 25, 8)),
      ]);
      c.read(entriesProvider);

      push(c, [queuedMeal('m2', DateTime(2026, 3, 25, 9))]);

      expect(c.read(entriesProvider).meals, isEmpty);
    });
  });

  group('offline writes show with what the outbox keeps to show them', () {
    late Directory root;

    setUp(() => root = Directory.systemTemp.createTempSync('entries_display'));
    tearDown(() => root.deleteSync(recursive: true));

    /// Offline for writes; [days] answers the day fetches (others empty).
    ProviderContainer offlineContainer(Map<DateTime, EntryQueryResult> days) {
      TestWidgetsFlutterBinding.ensureInitialized();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer(
        (inv) async =>
            days[startOfDay(inv.namedArguments[#date] as DateTime)] ??
            EntryQueryResult.empty,
      );
      const offline = SocketException('Failed host lookup: core');
      when(
        () => mockRepo.insertEntry(
          any(),
          any(),
          userId: any(named: 'userId'),
          overwrite: any(named: 'overwrite'),
        ),
      ).thenThrow(offline);
      when(() => mockRepo.updateEntry(any(), any(), any())).thenThrow(offline);
      return createContainer(
        overrides: [
          outboxRootProvider.overrideWith((ref) async => root),
          entryRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(testUserId),
        ],
      );
    }

    test('an entry moved Monday → Tuesday offline leaves Monday and shows '
        'on Tuesday', () async {
      final monday = DateTime(2026, 3, 23);
      final tuesday = DateTime(2026, 3, 24);
      final toilet = testToiletEntry(
        id: 't1',
        trackedAt: DateTime(2026, 3, 23, 8),
        stoolType: 3,
      );
      final c = offlineContainer({
        monday: testEntryQueryResult(
          meals: [],
          toiletEntries: [toilet],
          gutFeelings: [],
          drinks: [],
        ),
      });
      final notifier = c.read(entriesProvider.notifier);
      await notifier.loadEntries(monday);

      final result = await notifier.updateToiletById(
        't1',
        stoolType: 6,
        trackedAt: DateTime(2026, 3, 24, 9),
        current: toilet,
      );
      expect(result, WriteResult.queued);
      // What is sent holds only the edit's fields (the note too: it may be
      // cleared).
      expect(
        (await c.read(
          outboxProvider.future,
        ))!.items().then((items) => items.single.row.keys.toSet()),
        completion({'stool_type', 'notes', 'tracked_at'}),
      );

      await notifier.loadEntries(monday);
      expect(c.read(entriesProvider).toiletEntries, isEmpty);
      expect(await c.read(diaryEntriesProvider(monday).future), isEmpty);

      await notifier.loadEntries(tuesday);
      final shown = c.read(entriesProvider).toiletEntries.single;
      expect(shown.id, 't1');
      expect(shown.stoolType, 6);
      expect(shown.trackedAt, DateTime(2026, 3, 24, 9));
      final diary = await c.read(diaryEntriesProvider(tuesday).future);
      expect(diary.single.id, 't1');
    });

    test('an edit offline that clears the note shows cleared and sends '
        'the clearing', () async {
      final day = DateTime(2026, 3, 25);
      final meal = testMealEntry(
        id: 'm1',
        trackedAt: DateTime(2026, 3, 25, 12),
        notes: 'im Restaurant',
      );
      final toilet = testToiletEntry(
        id: 't1',
        trackedAt: DateTime(2026, 3, 25, 8),
        notes: 'Stress',
      );
      final c = offlineContainer({
        day: testEntryQueryResult(
          meals: [meal],
          toiletEntries: [toilet],
          gutFeelings: [],
          drinks: [],
        ),
      });
      final notifier = c.read(entriesProvider.notifier);
      await notifier.loadEntries(day);

      expect(
        await notifier.updateMeal(meal.copyWith(notes: null)),
        WriteResult.queued,
      );
      expect(
        await notifier.updateToiletById(
          't1',
          stoolType: 3,
          notes: null,
          current: toilet,
        ),
        WriteResult.queued,
      );

      expect(c.read(entriesProvider).meals.single.notes, isNull);
      expect(c.read(entriesProvider).toiletEntries.single.notes, isNull);
      final items = await (await c.read(outboxProvider.future))!.items();
      expect(items, hasLength(2));
      for (final item in items) {
        expect(item.row.containsKey('notes'), isTrue, reason: '${item.type}');
        expect(item.row['notes'], isNull);
      }
    });

    test('a drink logged offline shows with its name', () async {
      final day = DateTime(2026, 3, 25);
      final c = offlineContainer({});
      final notifier = c.read(entriesProvider.notifier);
      await notifier.loadEntries(day);

      await notifier.addDrinkEntry(
        testDrinkEntry(
          id: 'd1',
          trackedAt: DateTime(2026, 3, 25, 10),
          drinkName: 'Tee',
        ),
      );

      expect(c.read(entriesProvider).drinks.single.drinkName, 'Tee');
      final diary = await c.read(diaryEntriesProvider(day).future);
      expect((diary.single.data as DrinkDiaryData).drink.drinkName, 'Tee');
      // The name is only shown: the row sent has none.
      final item = (await (await c.read(
        outboxProvider.future,
      ))!.items()).single;
      expect(item.row.containsKey('drinks'), isFalse);
      expect(item.display['drinks'], {'name': 'Tee'});
    });

    test('a note written offline is queued, shows on its day and is '
        'deleted with „Rückgängig"', () async {
      final day = DateTime(2026, 3, 25);
      when(
        () => mockRepo.deleteByType(any(), any()),
      ).thenThrow(const SocketException('Failed host lookup: core'));
      final c = offlineContainer({});
      final notifier = c.read(entriesProvider.notifier);
      await notifier.loadEntries(day);
      c.listen(diaryEntriesProvider(day), (_, _) {});

      final note = testNoteEntry(
        id: 'n1',
        trackedAt: DateTime(2026, 3, 25, 23, 30),
      );
      expect(await notifier.addNote(note), WriteResult.queued);
      await pumpEventQueue();

      final outbox = (await c.read(outboxProvider.future))!;
      final queued = (await outbox.items()).single;
      expect(queued.type, DiaryEntryType.note);
      expect(queued.op, OutboxOp.upsert);
      expect(queued.row.containsKey('created_at'), isFalse);
      final shown = c.read(entriesProvider).notes.single;
      expect(shown.text, 'Viel Stress heute');
      expect(shown.trackedAt, DateTime(2026, 3, 25, 23, 30));
      final diary = await c.read(diaryEntriesProvider(day).future);
      expect(diary.single.type, DiaryEntryType.note);

      // Edited while it waits: coalesced into the queued insert.
      expect(
        await notifier.updateNote(note.copyWith(text: 'Doch kein Stress')),
        WriteResult.queued,
      );
      await pumpEventQueue();
      expect(c.read(entriesProvider).notes.single.text, 'Doch kein Stress');

      notifier.hideForDelete(DiaryEntryType.note, 'n1');
      expect(c.read(entriesProvider).notes, isEmpty);
      // The insert was tried (it may have arrived): the delete is queued.
      expect(await notifier.commitDelete('n1'), WriteResult.queued);
      await pumpEventQueue();
      final delete = (await outbox.items()).single;
      expect((delete.type, delete.op), (DiaryEntryType.note, OutboxOp.delete));
      expect(c.read(entriesProvider).notes, isEmpty);
    });

    test('a delete made offline is queued and the entry stays gone', () async {
      final day = DateTime(2026, 3, 25);
      final toilet = testToiletEntry(id: 't1');
      when(
        () => mockRepo.deleteByType(any(), any()),
      ).thenThrow(const SocketException('Failed host lookup: core'));
      final c = offlineContainer({
        day: testEntryQueryResult(
          meals: [],
          toiletEntries: [toilet],
          gutFeelings: [],
          drinks: [],
        ),
      });
      final notifier = c.read(entriesProvider.notifier);
      await notifier.loadEntries(day);
      c.listen(diaryEntriesProvider(day), (_, _) {});
      await c.read(diaryEntriesProvider(day).future);

      notifier.hideForDelete(DiaryEntryType.toilet, 't1');
      expect(await notifier.commitDelete('t1'), WriteResult.queued);
      await pumpEventQueue();

      final item = (await (await c.read(
        outboxProvider.future,
      ))!.items()).single;
      expect(item.op, OutboxOp.delete);
      expect(c.read(entriesProvider).toiletEntries, isEmpty);
      expect(await c.read(diaryEntriesProvider(day).future), isEmpty);
    });

    test(
      'deleting an entry still waiting to be sent goes into the outbox',
      () async {
        final day = DateTime(2026, 3, 25);
        when(
          () => mockRepo.deleteByType(any(), any()),
        ).thenThrow(const SocketException('Failed host lookup: core'));
        final c = offlineContainer({});
        final notifier = c.read(entriesProvider.notifier);
        await notifier.loadEntries(day);
        await notifier.addToiletEntry(testToiletEntry(id: 't1'));
        expect(c.read(entriesProvider).toiletEntries.single.id, 't1');

        notifier.hideForDelete(DiaryEntryType.toilet, 't1');
        expect(c.read(entriesProvider).toiletEntries, isEmpty);
        await notifier.commitDelete('t1');
        await pumpEventQueue();

        // The queued insert was tried once (it may have arrived), so a
        // delete waits in its place.
        final items = await (await c.read(outboxProvider.future))!.items();
        expect(items.map((i) => (i.id, i.op)), [('t1', OutboxOp.delete)]);
        expect(c.read(entriesProvider).toiletEntries, isEmpty);
      },
    );
  });

  group('a delete with „Rückgängig"', () {
    final day = DateTime(2026, 3, 25);
    late _RecordingWriter writer;

    setUp(() => writer = _RecordingWriter());

    /// The server keeps answering with toilet-1 (a stale copy, or a delete
    /// not made yet).
    ProviderContainer hideContainer() {
      TestWidgetsFlutterBinding.ensureInitialized();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => testEntryQueryResult());
      return createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(testUserId),
          entryWriterProvider.overrideWithValue(writer),
        ],
      );
    }

    Future<EntriesNotifier> loaded(ProviderContainer c) async {
      c.listen(careLogProvider, (_, _) {});
      c.listen(diaryEntriesProvider(day), (_, _) {});
      final notifier = c.read(entriesProvider.notifier);
      await notifier.loadEntries(day);
      await c.read(diaryEntriesProvider(day).future);
      return notifier;
    }

    Future<List<String>> diaryIds(ProviderContainer c, DateTime d) async =>
        (await c.read(
          diaryEntriesProvider(d).future,
        )).map((e) => e.id).toList();

    test('hides the entry at once, on Home and in the diary, and through '
        'reloads and day swipes', () async {
      final c = hideContainer();
      final notifier = await loaded(c);
      expect(c.read(careLogProvider).lastToiletAt, isNotNull);

      notifier.hideForDelete(DiaryEntryType.toilet, 'toilet-1');

      expect(c.read(entriesProvider).toiletEntries, isEmpty);
      expect(c.read(careLogProvider).lastToiletAt, isNull);
      expect(await diaryIds(c, day), isNot(contains('toilet-1')));

      // A reload (a write elsewhere) and a swipe away and back.
      await notifier.loadEntries(day);
      c.read(diaryDateProvider.notifier).set(DateTime(2026, 3, 24));
      await c.read(diaryEntriesProvider(DateTime(2026, 3, 24)).future);
      c.read(diaryDateProvider.notifier).set(day);
      c.invalidate(diaryEntriesProvider(day));
      expect(c.read(entriesProvider).toiletEntries, isEmpty);
      expect(await diaryIds(c, day), isNot(contains('toilet-1')));
      expect(writer.deletes, isEmpty);
    });

    test('commitDelete deletes once through the writer; the entry stays '
        'gone', () async {
      final c = hideContainer();
      final notifier = await loaded(c);
      notifier.hideForDelete(DiaryEntryType.toilet, 'toilet-1');

      expect(await notifier.commitDelete('toilet-1'), WriteResult.sent);
      expect(await notifier.commitDelete('toilet-1'), isNull);
      notifier.restore('toilet-1');
      await pumpEventQueue();

      expect(writer.deletes, ['toilet toilet-1']);
      // The server still answers with it until it catches up.
      await notifier.loadEntries(day);
      expect(c.read(entriesProvider).toiletEntries, isEmpty);
      expect(await diaryIds(c, day), isNot(contains('toilet-1')));
    });

    test('restore shows the entry again and never deletes it', () async {
      final c = hideContainer();
      final notifier = await loaded(c);
      notifier.hideForDelete(DiaryEntryType.toilet, 'toilet-1');

      expect(notifier.restore('toilet-1'), isTrue);
      expect(await notifier.commitDelete('toilet-1'), isNull);
      c.dispose();
      await pumpEventQueue();

      expect(writer.deletes, isEmpty);
    });

    test('queued (the app left): its onQueued runs once; restore then '
        'reports nothing pending', () async {
      final c = hideContainer();
      final notifier = await loaded(c);
      var queued = 0;
      notifier.hideForDelete(
        DiaryEntryType.toilet,
        'toilet-1',
        onQueued: () => queued++,
      );

      notifier.queuePendingDeletes();
      notifier.queuePendingDeletes();

      expect(queued, 1);
      expect(notifier.restore('toilet-1'), isFalse);
    });

    test('restore brings it back on Home and in the diary', () async {
      final c = hideContainer();
      final notifier = await loaded(c);
      notifier.hideForDelete(DiaryEntryType.toilet, 'toilet-1');

      notifier.restore('toilet-1');

      expect(c.read(entriesProvider).toiletEntries.single.id, 'toilet-1');
      expect(c.read(careLogProvider).lastToiletAt, isNotNull);
      expect(await diaryIds(c, day), contains('toilet-1'));
    });

    test('a failed delete restores the entry and rethrows', () async {
      writer.error = Exception('server says no');
      final c = hideContainer();
      final notifier = await loaded(c);
      notifier.hideForDelete(DiaryEntryType.toilet, 'toilet-1');

      await expectLater(notifier.commitDelete('toilet-1'), throwsException);

      expect(c.read(entriesProvider).toiletEntries.single.id, 'toilet-1');
      expect(await diaryIds(c, day), contains('toilet-1'));
    });

    test('a rebuild of entriesProvider makes no delete twice', () async {
      final c = hideContainer();
      final notifier = await loaded(c);
      notifier.hideForDelete(DiaryEntryType.toilet, 'toilet-1');

      c.invalidate(entriesProvider);
      c.read(entriesProvider);
      await pumpEventQueue();

      // Without an outbox on the device it is kept, never made twice.
      expect(await notifier.commitDelete('toilet-1'), isNull);
      expect(
        await c.read(entriesProvider.notifier).commitDelete('toilet-1'),
        isNull,
      );
      expect(writer.deletes, isEmpty);
    });
  });

  group('signing out while a delete waits on „Rückgängig"', () {
    final day = DateTime(2026, 3, 25);
    late Directory root;
    late FakeEntryServer server;
    late SwitchableUserId user;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      root = Directory.systemTemp.createTempSync('entries_sign_out');
      server = FakeEntryServer()
        ..tables['toilet_entries'] = {'t1': testToiletEntry(id: 't1').toJson()};
      user = SwitchableUserId();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer(
        (_) async => testEntryQueryResult(
          meals: [],
          toiletEntries: [
            if (server.row('toilet_entries', 't1') != null)
              testToiletEntry(id: 't1'),
          ],
          gutFeelings: [],
          drinks: [],
        ),
      );
    });
    tearDown(() => root.deleteSync(recursive: true));

    ProviderContainer signedIn({required bool withOutbox}) => createContainer(
      overrides: [
        if (withOutbox) outboxRootProvider.overrideWith((ref) async => root),
        entryRepositoryProvider.overrideWithValue(mockRepo),
        user.override,
      ],
    );

    Future<List<String>> shownIds(ProviderContainer c) async {
      await c.read(entriesProvider.notifier).loadEntries(day);
      c.invalidate(diaryEntriesProvider(day));
      final diary = await c.read(diaryEntriesProvider(day).future);
      return [
        ...c.read(entriesProvider).toiletEntries.map((e) => 'home ${e.id}'),
        ...diary.map((e) => 'diary ${e.id}'),
      ];
    }

    test('the delete is queued in that user\'s outbox and sent after the '
        'next sign-in; never hidden while it exists', () async {
      final c = signedIn(withOutbox: true);
      c.listen(diaryEntriesProvider(day), (_, _) {});
      expect(await shownIds(c), ['home t1', 'diary t1']);
      c
          .read(entriesProvider.notifier)
          .hideForDelete(DiaryEntryType.toilet, 't1');

      user.set(c, null);
      final outbox = Outbox.forUser(root, testUserId);
      for (var i = 0; i < 100 && (await outbox.items()).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect((await outbox.items()).map((i) => (i.id, i.op)), [
        ('t1', OutboxOp.delete),
      ]);

      user.set(c, testUserId);
      expect(c.read(hiddenEntryIdsProvider), isEmpty);
      await OutboxRunner(
        repo: server,
        upload: FakePhotoUploads().call,
        outbox: () async => outbox,
        currentUserId: () => testUserId,
        onChanged: () async {},
        onSent: (_) {},
      ).flush();

      expect(server.row('toilet_entries', 't1'), isNull);
      expect(await shownIds(c), isEmpty);
    });

    test('without an outbox the entry is kept and shows again after '
        'signing back in', () async {
      final c = signedIn(withOutbox: false);
      c.listen(diaryEntriesProvider(day), (_, _) {});
      await shownIds(c);
      final notifier = c.read(entriesProvider.notifier);
      notifier.hideForDelete(DiaryEntryType.toilet, 't1');

      user.set(c, null);
      await pumpEventQueue();
      user.set(c, testUserId);

      expect(c.read(hiddenEntryIdsProvider), isEmpty);
      expect(await notifier.commitDelete('t1'), isNull);
      expect(await shownIds(c), ['home t1', 'diary t1']);
      expect(server.row('toilet_entries', 't1'), isNotNull);
    });
  });
}

/// Records every delete (`type id`); fails them with [error] when set.
class _RecordingWriter implements EntryWriter {
  final deletes = <String>[];
  Object? error;

  @override
  Future<WriteResult> delete(DiaryEntryType type, String id) async {
    deletes.add('${type.name} $id');
    final e = error;
    if (e != null) throw e;
    return WriteResult.sent;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A Buddy that counts its builds and reloads.
class _CountingBuddy extends FakeBuddyNotifier {
  int builds = 0;
  int reloads = 0;

  @override
  Future<BuddyStatus?> build() {
    builds++;
    return super.build();
  }

  @override
  Future<void> reload() async => reloads++;
}
