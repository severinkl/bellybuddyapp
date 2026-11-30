import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';

import '../helpers/fakes.dart';
import '../helpers/riverpod_helpers.dart';

Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeBuddyRepository buddyRepo;
  late FakeEntryRepository entryRepo;
  final event = BuddyLogEvent(
    EntryKind.meal,
    LogSentiment.good,
    at: DateTime(2026, 11, 22, 12),
    trackedAt: DateTime(2026, 11, 22, 12),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    buddyRepo = FakeBuddyRepository();
    entryRepo = FakeEntryRepository();
  });

  ProviderContainer makeContainer({String? userId = 'u1'}) => createContainer(
    overrides: [
      buddyRepositoryProvider.overrideWithValue(buddyRepo),
      entryRepositoryProvider.overrideWithValue(entryRepo),
      currentUserIdProvider.overrideWithValue(userId),
      buddyTodayProvider.overrideWithValue(() => DateTime(2026, 11, 22, 14)),
    ],
  );

  test('starts empty', () {
    expect(makeContainer().read(buddyEventsProvider), isNull);
  });

  test('emit then consume returns the event and clears it', () async {
    final c = makeContainer();
    final notifier = c.read(buddyEventsProvider.notifier);

    notifier.emit(event);
    expect(c.read(buddyEventsProvider), same(event));

    expect(notifier.consume(), same(event));
    expect(c.read(buddyEventsProvider), isNull);
    expect(notifier.consume(), isNull);
    await settle();
  });

  test('emit refreshes the Buddy', () async {
    final c = makeContainer();
    await c.read(buddyProvider.future);
    final fetchesBefore = buddyRepo.fetchCount;
    final daysBefore = entryRepo.activityDaysFetchCount;

    c.read(buddyEventsProvider.notifier).emit(event);
    await settle();

    expect(buddyRepo.fetchCount, fetchesBefore + 1);
    expect(entryRepo.activityDaysFetchCount, daysBefore + 1);
  });

  test('a failing refresh is logged, not thrown', () async {
    final c = makeContainer();
    await c.read(buddyProvider.future);
    buddyRepo.throwOnFetch = true;

    c.read(buddyEventsProvider.notifier).emit(event);
    await settle();

    expect(c.read(buddyEventsProvider), same(event));
    expect(c.read(buddyProvider).value, isNotNull);
    // The kept refresh completes normally.
    await c.read(buddyEventsProvider.notifier).lastRefresh;
  });

  test(
    'emit keeps its refresh; it completes once the Buddy shows the log',
    () async {
      final c = makeContainer();
      expect((await c.read(buddyProvider.future))!.todayCounted, isFalse);
      final notifier = c.read(buddyEventsProvider.notifier);
      expect(notifier.lastRefresh, isNull);

      entryRepo.seedActivityDays({DateTime(2026, 11, 22)});
      notifier.emit(event);
      final refresh = notifier.lastRefresh;
      expect(refresh, isNotNull);
      await refresh;

      expect(c.read(buddyProvider).value!.todayCounted, isTrue);
      // consume() leaves the refresh for the reaction to wait on.
      notifier.consume();
      expect(notifier.lastRefresh, same(refresh));
    },
  );

  test('emit while signed out only stores the event', () async {
    final c = makeContainer(userId: null);

    c.read(buddyEventsProvider.notifier).emit(event);
    await settle();

    expect(c.read(buddyEventsProvider), same(event));
    expect(buddyRepo.fetchCount, 0);
  });

  group('withdraw (the entry was undone)', () {
    test('a pending event is dropped', () {
      final c = makeContainer();
      final events = c.read(buddyEventsProvider.notifier);
      events.emit(event);
      events.withdraw(event);
      expect(c.read(buddyEventsProvider), isNull);
      expect(events.isWithdrawn(event), isTrue);
    });

    test('one already taken stays taken but reads as withdrawn', () {
      final c = makeContainer();
      final events = c.read(buddyEventsProvider.notifier);
      events.emit(event);
      expect(events.consume(), same(event));
      events.withdraw(event);
      expect(events.isWithdrawn(event), isTrue);
    });

    test('a newer pending event is kept', () {
      final c = makeContainer();
      final events = c.read(buddyEventsProvider.notifier);
      final newer = BuddyLogEvent(
        EntryKind.drink,
        LogSentiment.good,
        at: DateTime(2026, 11, 22, 13),
        trackedAt: DateTime(2026, 11, 22, 13),
      );
      events.emit(event);
      events.emit(newer);
      events.withdraw(event);
      expect(c.read(buddyEventsProvider), same(newer));
      expect(events.isWithdrawn(newer), isFalse);
      expect(events.isWithdrawn(null), isFalse);
    });
  });
}
