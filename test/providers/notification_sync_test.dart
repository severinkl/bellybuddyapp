import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/app_foreground_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/daily_review_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/notification_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/providers/patterns_access_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/providers/today_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/services/notifications/reminder_planner.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/services/reminder_copy.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/outbox_fakes.dart';
import '../helpers/riverpod_helpers.dart';

/// 10:00 on a Sunday: today's 12:30 / 18:30 meals and 20:00 evening ahead.
final _now = DateTime(2026, 11, 29, 10);
final _today = DateTime(2026, 11, 29);

final _profile = testUserProfile(
  mealReminderTimes: ['12:30', '18:30'],
  dailyReviewTime: '20:00',
);

class _Profile extends ProfileNotifier {
  _Profile(this._initial);
  final UserProfile _initial;

  @override
  AsyncValue<UserProfile?> build() => AsyncValue.data(_initial);

  void set(UserProfile p) => state = AsyncValue.data(p);
}

class _Entries extends EntriesNotifier {
  _Entries(this._initial);
  final EntriesState _initial;

  @override
  EntriesState build() => _initial;

  void set(EntriesState s) => state = s;
}

class _Closed extends DailyReviewClosedNotifier {
  _Closed(this._day);
  final DateTime? _day;

  @override
  Future<DateTime?> build() async => _day;
}

class _Stats extends PatternStatsNotifier {
  _Stats(this._initial);
  final PatternStats? _initial;

  @override
  Future<PatternStats?> build() async => _initial;

  void set(PatternStats? s) => state = AsyncData(s);
}

class _Today extends TodayNotifier {
  @override
  DateTime build() => _today;
}

/// The write count, raised by the test (only [EntriesNotifier] does in
/// the app).
class _Revision extends EntriesRevision {
  void bump() => state++;
}

class _Foreground extends AppForegroundNotifier {
  @override
  int build() => 0;

  void bump() => state++;
}

MealEntry _meal(DateTime at) =>
    MealEntry(id: 'm$at', trackedAt: at, title: 'Essen');

GutFeelingEntry _gut(DateTime at) => GutFeelingEntry(
  id: 'g$at',
  trackedAt: at,
  bloating: 1,
  gas: 1,
  cramps: 1,
  fullness: 1,
);

EntriesState _entries({
  List<MealEntry> meals = const [],
  List<GutFeelingEntry> gut = const [],
}) => EntriesState(meals: meals, gutFeelings: gut, day: _today);

ToleranceTestView _test({String status = 'active'}) => ToleranceTestView(
  id: 't1',
  subject: const TestSubject('ingredient', 'onion', 'Zwiebel'),
  origin: 'picked',
  status: status,
  phase: TestPhase.leaveOut,
  // Started 3 days ago: reintroduction in 2 days, the result in 5.
  startsOn: DateTime(2026, 11, 26),
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: 4,
  days: const [],
);

PatternStats _stats(ToleranceTestView? test) => PatternStats(
  windowDays: 90,
  ratedDays: 10,
  hardDays: 2,
  ready: true,
  test: test,
);

List<int> _ids(List<PlannedNotification> plan) => [for (final n in plan) n.id];

PlannedNotification? _byId(List<PlannedNotification> plan, int id) {
  for (final n in plan) {
    if (n.id == id) return n;
  }
  return null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late FakeNotificationScheduler scheduler;
  late FakeProfileRepository profiles;
  late _Profile profile;
  late _Entries entries;
  late _Stats stats;
  late _Foreground foreground;
  late _Revision revision;
  late AuthorizationStatus permission;

  /// Whether today's review has something to do
  /// ([reviewActionableOnProvider]); switchable per test.
  late NotifierProvider<Switchable<bool>, bool> actionable;

  ProviderContainer make({
    UserProfile? initial,
    EntriesState? today,
    DateTime? closedDay,
    PatternStats? patternStats,
    FakeBuddyNotifier? buddy,
    SwitchableUserId? user,
    bool plusLocked = false,
    FakeEntryRepository? server,
    bool reviewActionable = true,
  }) {
    actionable = NotifierProvider<Switchable<bool>, bool>(
      () => Switchable(reviewActionable),
    );
    scheduler = FakeNotificationScheduler();
    profiles = FakeProfileRepository();
    profile = _Profile(initial ?? _profile);
    entries = _Entries(today ?? _entries());
    stats = _Stats(patternStats);
    foreground = _Foreground();
    revision = _Revision();
    final c = createContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(
          NotificationRepository(
            scheduler,
            authorizationStatus: () async => permission,
          ),
        ),
        profileRepositoryProvider.overrideWithValue(profiles),
        profileProvider.overrideWith(() => profile),
        (user ?? SwitchableUserId()).override,
        buddyProvider.overrideWith(() => buddy ?? FakeBuddyNotifier()),
        if (server == null)
          entriesProvider.overrideWith(() => entries)
        else ...[
          entryRepositoryProvider.overrideWithValue(server),
          pendingOutboxProvider.overrideWith(FakePendingOutbox.new),
        ],
        dailyReviewClosedProvider.overrideWith(() => _Closed(closedDay)),
        reviewActionableOnProvider.overrideWith(
          (ref, _) => ref.watch(actionable),
        ),
        patternStatsProvider.overrideWith(() => stats),
        patternsLockedProvider.overrideWithValue(plusLocked),
        todayProvider.overrideWith(_Today.new),
        appForegroundProvider.overrideWith(() => foreground),
        entriesRevisionProvider.overrideWith(() => revision),
        buddyClockProvider.overrideWithValue(() => _now),
        notificationRandomProvider.overrideWithValue(() => Random(1)),
      ],
    );
    c.listen(notificationSyncProvider, (_, _) {});
    return c;
  }

  /// Lets the loads settle and the debounce run out.
  void settle(FakeAsync async) {
    async.flushMicrotasks();
    async.elapse(notificationSyncDelay);
    async.flushMicrotasks();
  }

  setUp(() => permission = AuthorizationStatus.authorized);

  test('schedules the plan once everything is loaded', () {
    fakeAsync((async) {
      make();
      settle(async);

      expect(scheduler.plans, hasLength(1));
      final plan = scheduler.plans.single;
      // Today's 12:30 and 18:30, the evening at 20:00.
      expect(_ids(plan).take(3), [1100, 1101, 2100]);
      expect(_byId(plan, 2100)!.body, ReminderCopy.eveningGutFeeling);
    });
  });

  test('logging a meal re-plans and drops today\'s slot', () {
    fakeAsync((async) {
      make();
      settle(async);
      expect(_ids(scheduler.plans.last), contains(1100));

      entries.set(_entries(meals: [_meal(DateTime(2026, 11, 29, 9, 45))]));
      settle(async);

      expect(scheduler.plans, hasLength(2));
      final plan = scheduler.plans.last;
      expect(_ids(plan), isNot(contains(1100)));
      expect(_ids(plan), containsAll([1101, 1110, 1111]));
    });
  });

  test('deleting the only Bauchgefühl restores the evening with the '
      'Bauchgefühl text', () {
    fakeAsync((async) {
      // Bauchgefühl in, review closed: the evening skips today.
      make(
        today: _entries(
          meals: [_meal(DateTime(2026, 11, 29, 8))],
          gut: [_gut(DateTime(2026, 11, 29, 9))],
        ),
        closedDay: _today,
      );
      settle(async);
      expect(_ids(scheduler.plans.last), isNot(contains(2100)));

      entries.set(_entries(meals: [_meal(DateTime(2026, 11, 29, 8))]));
      settle(async);

      final evening = _byId(scheduler.plans.last, 2100)!;
      expect(evening.body, ReminderCopy.eveningGutFeeling);
      expect(evening.route, RoutePaths.gutFeelingTracker);
    });
  });

  test('a Bauchgefühl in and the review open: the evening points to the '
      'review; a review without meals counts as done', () {
    fakeAsync((async) {
      make(
        today: _entries(
          meals: [_meal(DateTime(2026, 11, 29, 8))],
          gut: [_gut(DateTime(2026, 11, 29, 9))],
        ),
      );
      settle(async);
      expect(
        _byId(scheduler.plans.last, 2100)!.body,
        ReminderCopy.eveningReview,
      );

      entries.set(_entries(gut: [_gut(DateTime(2026, 11, 29, 9))]));
      settle(async);
      expect(_ids(scheduler.plans.last), isNot(contains(2100)));
    });
  });

  test('a Bauchgefühl in and a review with nothing to do (Home hides it): '
      'no review push today; something to do again: the push is back', () {
    fakeAsync((async) {
      final c = make(
        today: _entries(
          meals: [_meal(DateTime(2026, 11, 29, 8))],
          gut: [_gut(DateTime(2026, 11, 29, 9))],
        ),
        reviewActionable: false,
      );
      settle(async);
      final plan = scheduler.plans.last;
      expect(_ids(plan), isNot(contains(2100)));
      // Tomorrow's evening stays.
      expect(_byId(plan, 2101)!.body, ReminderCopy.eveningAhead);

      c.read(actionable.notifier).set(true);
      settle(async);
      expect(
        _byId(scheduler.plans.last, 2100)!.body,
        ReminderCopy.eveningReview,
      );
    });
  });

  test('master off cancels all; on again restores the plan with the '
      'per-type switches unchanged', () {
    fakeAsync((async) {
      make();
      settle(async);
      final before = scheduler.plans.last;

      profile.set(_profile.copyWith(notificationsEnabled: false));
      settle(async);
      expect(scheduler.plans.last, isEmpty);

      profile.set(_profile.copyWith(notificationsEnabled: true));
      settle(async);
      expect(_ids(scheduler.plans.last), _ids(before));
      expect(scheduler.plans, hasLength(3));
    });
  });

  test('every type off schedules nothing', () {
    fakeAsync((async) {
      make(initial: _profile.withEveryTypeOff());
      settle(async);
      expect(scheduler.plans.single, isEmpty);
    });
  });

  for (final status in [
    AuthorizationStatus.denied,
    AuthorizationStatus.notDetermined,
  ]) {
    test('permission $status: nothing scheduled, no profile write', () {
      fakeAsync((async) {
        permission = status;
        make();
        settle(async);

        expect(scheduler.plans.single, isEmpty);
        expect(profiles.updateWrites, 0);
        expect(profiles.optInWrites, 0);
        expect(profiles.weeklyTipsWrites, isEmpty);
      });
    });
  }

  test('a burst of changes schedules once, 500 ms after the last', () {
    fakeAsync((async) {
      make();
      settle(async);
      expect(scheduler.plans, hasLength(1));

      for (var i = 0; i < 5; i++) {
        entries.set(_entries(meals: [_meal(DateTime(2026, 11, 29, 9, i))]));
        foreground.bump();
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 100));
      }
      expect(scheduler.plans, hasLength(1));

      async.elapse(const Duration(milliseconds: 399));
      async.flushMicrotasks();
      expect(scheduler.plans, hasLength(1));

      async.elapse(const Duration(milliseconds: 1));
      async.flushMicrotasks();
      expect(scheduler.plans, hasLength(2));
    });
  });

  test('back in the foreground re-plans', () {
    fakeAsync((async) {
      make();
      settle(async);
      foreground.bump();
      settle(async);
      expect(scheduler.plans, hasLength(2));
    });
  });

  test('permission granted (the permission read again, as after a request) '
      're-plans with the plan', () {
    fakeAsync((async) {
      permission = AuthorizationStatus.notDetermined;
      final c = make();
      settle(async);
      expect(scheduler.plans.single, isEmpty);

      permission = AuthorizationStatus.authorized;
      c.invalidate(notificationPermissionProvider);
      settle(async);

      expect(scheduler.plans, hasLength(2));
      expect(_ids(scheduler.plans.last).take(3), [1100, 1101, 2100]);
    });
  });

  test('an active test plans its reminders; stopping it drops them', () {
    fakeAsync((async) {
      make(patternStats: _stats(_test()));
      settle(async);
      expect(
        _ids(scheduler.plans.last),
        containsAll([testReintroId, testResultId]),
      );

      stats.set(_stats(_test(status: 'stopped')));
      settle(async);
      expect(
        _ids(scheduler.plans.last),
        isNot(anyOf(contains(testReintroId), contains(testResultId))),
      );
    });
  });

  test('waits for the Buddy\'s first load and uses his name', () {
    fakeAsync((async) {
      final gate = Completer<void>();
      make(
        buddy: FakeBuddyNotifier(() async {
          await gate.future;
          return buddyStatus(name: 'Krümel');
        }),
      );
      settle(async);
      expect(scheduler.plans, isEmpty);

      gate.complete();
      settle(async);
      expect(scheduler.plans, hasLength(1));
      expect(_byId(scheduler.plans.single, 1100)!.body, contains('Krümel'));
    });
  });

  test('waits while the entries hold no day yet', () {
    fakeAsync((async) {
      make(today: const EntriesState());
      settle(async);
      expect(scheduler.plans, isEmpty);

      entries.set(_entries());
      settle(async);
      expect(scheduler.plans, hasLength(1));
    });
  });

  test('a Buddy that fails to load plans without a name', () {
    fakeAsync((async) {
      final buddy = FakeBuddyNotifier(() => throw StateError('backend down'));
      make(buddy: buddy);
      settle(async);
      expect(scheduler.plans, hasLength(1));
      expect(
        _byId(scheduler.plans.single, 1100)!.body,
        isNot(contains('Krümel')),
      );
    });
  });

  test('a rename re-plans with the new name', () {
    fakeAsync((async) {
      final buddy = FakeBuddyNotifier(() => buddyStatus(name: 'Bubu'));
      make(buddy: buddy);
      settle(async);
      expect(_byId(scheduler.plans.last, 1100)!.body, contains('Bubu'));

      unawaited(buddy.setName('Krümel'));
      settle(async);
      expect(scheduler.plans, hasLength(2));
      expect(_byId(scheduler.plans.last, 1100)!.body, contains('Krümel'));
    });
  });

  test('signing out cancels the plan at once, also a waiting one', () {
    fakeAsync((async) {
      final user = SwitchableUserId();
      final c = make(user: user);
      settle(async);
      expect(scheduler.plans, hasLength(1));

      // A change waits, then the sign-out comes.
      entries.set(_entries(meals: [_meal(DateTime(2026, 11, 29, 9))]));
      async.flushMicrotasks();
      user.set(c, null);
      async.elapse(Duration.zero);
      async.flushMicrotasks();
      expect(scheduler.plans, hasLength(2));
      expect(scheduler.plans.last, isEmpty);

      async.elapse(notificationSyncDelay * 2);
      async.flushMicrotasks();
      expect(scheduler.plans, hasLength(2));
    });
  });

  test('Plus locked: no test reminders', () {
    fakeAsync((async) {
      make(patternStats: _stats(_test()), plusLocked: true);
      settle(async);
      expect(_ids(scheduler.plans.single), isNot(contains(testResultId)));
    });
  });

  test('a failed load of today\'s entries keeps the pending plan; the '
      'next load plans', () {
    fakeAsync((async) {
      make(
        today: EntriesState(day: _today, error: StateError('offline')),
      );
      settle(async);
      expect(scheduler.calls, 0);

      entries.set(_entries(meals: [_meal(DateTime(2026, 11, 29, 11))]));
      settle(async);
      expect(_ids(scheduler.plans.single), isNot(contains(1100)));
    });
  });

  test('a failed reload with the day\'s entries still plans with them', () {
    fakeAsync((async) {
      make(
        today: EntriesState(
          day: _today,
          meals: [_meal(DateTime(2026, 11, 29, 11))],
          error: StateError('offline'),
        ),
      );
      settle(async);
      expect(_ids(scheduler.plans.single), isNot(contains(1100)));
    });
  });

  test('a write announced without a change of the day\'s lists re-plans '
      '(entriesRevisionProvider)', () {
    fakeAsync((async) {
      make();
      settle(async);
      expect(scheduler.plans, hasLength(1));

      revision.bump();
      settle(async);

      expect(scheduler.plans, hasLength(2));
    });
  });

  test('a meal logged offline counts at once (it waits in the outbox); the '
      'outbox sending it later re-plans and keeps today\'s slot dropped', () {
    fakeAsync((async) {
      final server = FakeEntryRepository()
        ..seedResult(testEntryQueryResult(meals: []));
      final c = make(server: server);
      c.read(entriesProvider.notifier).loadEntries(_today).ignore();
      settle(async);
      expect(_ids(scheduler.plans.last), contains(1100));

      // Offline: the meal waits in the outbox, the day shows it.
      final meal = OutboxItem(
        id: 'm-offline',
        type: DiaryEntryType.meal,
        op: OutboxOp.upsert,
        row: _meal(DateTime(2026, 11, 29, 9, 45)).toJson(),
        queuedAt: _now.toUtc(),
      );
      final outbox = c.read(pendingOutboxProvider.notifier) as FakePendingOutbox
        ..push([meal]);
      settle(async);
      expect(c.read(entriesProvider).meals.map((m) => m.id), ['m-offline']);
      expect(_ids(scheduler.plans.last), isNot(contains(1100)));
      final plans = scheduler.plans.length;

      // Back online: the runner announces what it sent, the queue empties,
      // the server has the meal and the replay is announced.
      server.seedResult(
        testEntryQueryResult(meals: [_meal(DateTime(2026, 11, 29, 9, 45))]),
      );
      c.read(outboxSentProvider.notifier).announce([meal]);
      outbox.push(const []);
      c.read(entriesProvider.notifier).announceReplayed();
      settle(async);

      expect(revision.state, 1);
      expect(scheduler.plans.length, greaterThan(plans));
      expect(_ids(scheduler.plans.last), isNot(contains(1100)));
      expect(_ids(scheduler.plans.last), contains(1101));
    });
  });

  test('a failing schedule is logged; a request that joined meanwhile '
      'still runs', () {
    fakeAsync((async) {
      final gate = Completer<void>();
      make();
      scheduler
        ..gate = gate.future
        ..nextError = StateError('plugin down');
      settle(async);
      expect(scheduler.calls, 1);

      // A change while the first run waits: it joins the run.
      entries.set(_entries(meals: [_meal(DateTime(2026, 11, 29, 9, 45))]));
      settle(async);
      expect(scheduler.calls, 1);

      gate.complete();
      async.flushMicrotasks();
      expect(scheduler.calls, 2);
      expect(_ids(scheduler.plans.single), isNot(contains(1100)));
    });
  });
}
