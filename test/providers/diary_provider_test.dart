import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/diary_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';

import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/outbox_fakes.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockEntryRepository mockRepo;

  setUp(() {
    mockRepo = MockEntryRepository();
  });

  ProviderContainer makeContainer({String? userId = testUserId}) =>
      createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(userId),
        ],
      );

  group('diaryEntriesProvider', () {
    test('returns diary entries for the given date', () async {
      final queryResult = testEntryQueryResult();
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => queryResult);

      final container = makeContainer();
      final date = DateTime(2026, 3, 25);

      final result = await container.read(diaryEntriesProvider(date).future);

      // testEntryQueryResult has 1 meal + 1 toilet + 1 gut feeling + 1 drink = 4
      expect(result, hasLength(4));
    });

    test('returns empty list when userId is null', () async {
      final container = makeContainer(userId: null);
      final date = DateTime(2026, 3, 25);

      final result = await container.read(diaryEntriesProvider(date).future);

      expect(result, isEmpty);
      verifyNever(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      );
    });

    test('calls repo and repo throws → verifies repo was called', () async {
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenThrow(Exception('db error'));

      final container = makeContainer();
      final date = DateTime(2026, 3, 25);

      // Start listening so the provider is kept alive
      AsyncValue<List<DiaryEntry>>? lastState;
      container.listen(diaryEntriesProvider(date), (_, next) {
        lastState = next;
      });

      // Pump microtasks to let the future settle
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Repo was called
      verify(
        () => mockRepo.fetchForDate(
          userId: testUserId,
          date: date,
          ordered: any(named: 'ordered'),
        ),
      ).called(1);

      // The last state transition included an error
      expect(lastState?.hasError, isTrue);
    });
  });

  group('diaryEntriesProvider shows the entries waiting in the outbox', () {
    final date = DateTime(2026, 3, 25);
    final queuedAt = DateTime.utc(2026, 3, 25, 12);

    OutboxItem queued(OutboxOp op, String id, Map<String, dynamic> row) =>
        OutboxItem(
          id: id,
          type: DiaryEntryType.toilet,
          op: op,
          row: row,
          queuedAt: queuedAt,
        );

    ProviderContainer makePendingContainer(List<OutboxItem> initial) {
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer(
        (_) async => testEntryQueryResult(
          meals: [],
          gutFeelings: [],
          drinks: [],
          toiletEntries: [
            testToiletEntry(
              id: 't-server',
              trackedAt: DateTime(2026, 3, 25, 7),
            ),
          ],
        ),
      );
      return createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(testUserId),
          pendingOutboxProvider.overrideWith(() => FakePendingOutbox(initial)),
        ],
      );
    }

    void push(ProviderContainer c, List<OutboxItem> items) =>
        (c.read(pendingOutboxProvider.notifier) as FakePendingOutbox).push(
          items,
        );

    test('a queued insert shows, a queued delete hides', () async {
      final c = makePendingContainer([
        queued(
          OutboxOp.upsert,
          't-new',
          testToiletEntry(
            id: 't-new',
            trackedAt: DateTime(2026, 3, 25, 21),
          ).toJson(),
        ),
        queued(OutboxOp.delete, 't-server', const {}),
      ]);

      final entries = await c.read(diaryEntriesProvider(date).future);

      expect(entries.map((e) => e.id), ['t-new']);
    });

    test('a change of the outbox re-merges without fetching again', () async {
      final c = makePendingContainer(const []);
      c.listen(diaryEntriesProvider(date), (_, _) {});
      expect(
        (await c.read(diaryEntriesProvider(date).future)).map((e) => e.id),
        ['t-server'],
      );

      push(c, [
        queued(OutboxOp.update, 't-server', {'stool_type': 6}),
      ]);

      final entries = c.read(diaryEntriesProvider(date)).requireValue;
      final toilet = (entries.single.data as ToiletDiaryData).toilet;
      expect(toilet.stoolType, 6);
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
      c.listen(diaryEntriesProvider(date), (_, _) {});
      await c.read(diaryEntriesProvider(date).future);
      final insert = queued(
        OutboxOp.upsert,
        't-new',
        testToiletEntry(
          id: 't-new',
          trackedAt: DateTime(2026, 3, 25, 21),
        ).toJson(),
      );
      push(c, [insert]);

      c.read(outboxSentProvider.notifier).announce([insert]);
      push(c, const []);

      expect(c.read(diaryEntriesProvider(date)).requireValue.map((e) => e.id), [
        't-new',
        't-server',
      ]);
    });

    test('a sent edit keeps its values until the refetch', () async {
      final c = makePendingContainer(const []);
      c.listen(diaryEntriesProvider(date), (_, _) {});
      await c.read(diaryEntriesProvider(date).future);
      final edit = queued(OutboxOp.update, 't-server', {'stool_type': 6});
      push(c, [edit]);

      c.read(outboxSentProvider.notifier).announce([edit]);
      push(c, const []);

      final entries = c.read(diaryEntriesProvider(date)).requireValue;
      expect((entries.single.data as ToiletDiaryData).toilet.stoolType, 6);
    });

    test('the fetch fails: the queued entries of the day show', () async {
      final c = makePendingContainer([
        queued(
          OutboxOp.upsert,
          't-new',
          testToiletEntry(
            id: 't-new',
            trackedAt: DateTime(2026, 3, 25, 21),
          ).toJson(),
        ),
      ]);
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenThrow(const SocketException('Failed host lookup: core'));
      c.listen(diaryEntriesProvider(date), (_, _) {});

      final entries = await c.read(diaryEntriesProvider(date).future);

      expect(entries.map((e) => e.id), ['t-new']);
      // The diary says the day itself did not load.
      expect(c.read(diaryEntriesProvider(date).notifier).loadFailed, isTrue);

      // Once nothing waits any more, the failure shows.
      push(c, const []);
      expect(c.read(diaryEntriesProvider(date)).error, isA<SocketException>());
    });

    test('a day that loaded is not marked failed', () async {
      final c = makePendingContainer(const []);
      c.listen(diaryEntriesProvider(date), (_, _) {});
      await c.read(diaryEntriesProvider(date).future);

      expect(c.read(diaryEntriesProvider(date).notifier).loadFailed, isFalse);
    });

    test('the fetch fails with nothing queued: an error', () async {
      final c = makePendingContainer(const []);
      when(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenThrow(const SocketException('Failed host lookup: core'));
      AsyncValue<List<DiaryEntry>>? last;
      c.listen(diaryEntriesProvider(date), (_, next) => last = next);

      // Riverpod retries a failed build, so its future stays open.
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(last?.error, isA<SocketException>());
    });

    test('invalidated, it fetches the day again', () async {
      final c = makePendingContainer(const []);
      c.listen(diaryEntriesProvider(date), (_, _) {});
      await c.read(diaryEntriesProvider(date).future);

      c.invalidate(diaryEntriesProvider(date));
      await c.read(diaryEntriesProvider(date).future);

      verify(
        () => mockRepo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).called(2);
    });
  });

  group('diaryDateProvider', () {
    test('defaults to today (date-only)', () {
      final container = makeContainer();
      final date = container.read(diaryDateProvider);
      final now = DateTime.now();

      expect(date.year, equals(now.year));
      expect(date.month, equals(now.month));
      expect(date.day, equals(now.day));
      expect(date.hour, equals(0));
      expect(date.minute, equals(0));
      expect(date.second, equals(0));
    });

    test('set() changes the date', () {
      final container = makeContainer();
      final newDate = DateTime(2026, 1, 15);

      container.read(diaryDateProvider.notifier).set(newDate);

      expect(container.read(diaryDateProvider), equals(newDate));
    });

    test('set() with the current date does not notify listeners', () {
      // Load-bearing: the bottom-nav diary tap calls .set(today)
      // unconditionally, relying on this guard to avoid invalidating diary
      // entries when the user is already on today.
      final container = makeContainer();
      final initial = container.read(diaryDateProvider);

      var notifications = 0;
      container.listen(diaryDateProvider, (_, _) => notifications++);

      container.read(diaryDateProvider.notifier).set(initial);

      expect(notifications, equals(0));
    });
  });
}
