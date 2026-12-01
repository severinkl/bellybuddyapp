import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/auth_repository.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/log_moment.dart';

import '../helpers/app_lifecycle.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/riverpod_helpers.dart';

/// Delays the next [fetch] answer until [release] (opt-in via [gateNext]).
class _GatedBuddyRepository extends FakeBuddyRepository {
  Completer<void>? _gate;
  bool _armed = false;

  void gateNext() {
    _gate = Completer<void>();
    _armed = true;
  }

  void release() => _gate?.complete();

  @override
  Future<BuddyState?> fetch(String userId, {bool retry = true}) async {
    // Read now, answer late: like a slow request returning old data.
    final row = await super.fetch(userId, retry: retry);
    if (_armed) {
      _armed = false;
      await _gate!.future;
    }
    return row;
  }
}

/// November 2026 day [d], local midnight.
DateTime nov(int d) => DateTime(2026, 11, d);

/// Local days `from`..`to` (inclusive) in November 2026.
Set<DateTime> novDays(int from, int to) => {
  for (var d = from; d <= to; d++) nov(d),
};

Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Switchable signed-in user for the user-switch tests.
final _user = SwitchableUserId('u1');

void main() {
  // The day follows the app's foreground (an AppLifecycleListener).
  TestWidgetsFlutterBinding.ensureInitialized();

  late _GatedBuddyRepository buddyRepo;
  late FakeEntryRepository entryRepo;
  late DateTime now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    buddyRepo = _GatedBuddyRepository();
    entryRepo = FakeEntryRepository();
    now = DateTime(2026, 11, 22, 14);
  });

  ProviderContainer makeContainer({String? userId = 'u1'}) => createContainer(
    overrides: [
      buddyRepositoryProvider.overrideWithValue(buddyRepo),
      entryRepositoryProvider.overrideWithValue(entryRepo),
      currentUserIdProvider.overrideWithValue(userId),
      buddyTodayProvider.overrideWithValue(() => now),
    ],
  );

  Future<BuddyStatus> load(ProviderContainer c) async {
    final status = await c.read(buddyProvider.future);
    return status!;
  }

  group('a new day (todayProvider) re-evaluates him', () {
    // The app stays open (or in the background) over midnight: back in the
    // foreground the next morning.
    Future<BuddyStatus> nextMorning(ProviderContainer c) async {
      now = DateTime(2026, 11, 23, 7);
      returnFromBackground();
      await settle();
      return c.read(buddyProvider).value!;
    }

    /// The streak day a meal logged now ignites, with [buddy] as he is.
    int? firstEntryIgnites(BuddyStatus buddy) => logMomentFor(
      kind: EntryKind.meal,
      trackedAt: now,
      care: const CareLog(),
      now: now,
      buddy: buddy,
    ).ignitesDay;

    test('yesterday counted: today not yet, the streak goes on', () async {
      entryRepo.seedActivityDays(novDays(21, 22));
      final c = makeContainer();
      final evening = await load(c);
      expect((evening.streak, evening.todayCounted), (2, true));

      final morning = await nextMorning(c);

      expect((morning.streak, morning.todayCounted), (2, false));
      // The morning's first entry lights day 3.
      expect(firstEntryIgnites(morning), 3);
    });

    test('yesterday missed: the streak is over', () async {
      now = DateTime(2026, 11, 22, 23, 50);
      entryRepo.seedActivityDays(novDays(20, 21));
      final c = makeContainer();
      final evening = await load(c);
      expect((evening.streak, evening.todayCounted), (2, false));

      final morning = await nextMorning(c);

      expect((morning.streak, morning.todayCounted), (0, false));
      // The morning's first entry starts over: day 1, not day 3.
      expect(firstEntryIgnites(morning), 1);
    });

    test('also while nobody watches him', () async {
      entryRepo.seedActivityDays(novDays(21, 22));
      final c = makeContainer();
      final sub = c.listen(buddyProvider, (_, _) {});
      await load(c);
      sub.close();

      final morning = await nextMorning(c);

      expect(morning.todayCounted, isFalse);
    });
  });

  group('build', () {
    test('no row: hasRow false, streak computed, nothing saved', () async {
      entryRepo.seedActivityDays(novDays(20, 22));
      final status = await load(makeContainer());

      expect(status.hasRow, isFalse);
      expect(status.streak, 3);
      expect(status.todayCounted, isTrue);
      expect(status.state.savers, 0);
      expect(status.announcements, isEmpty);
      expect(buddyRepo.saveCount, 0);
      expect(buddyRepo.store, isEmpty);
    });

    test('no row and no entries: streak 0', () async {
      final status = await load(makeContainer());

      expect(status.hasRow, isFalse);
      expect(status.streak, 0);
      expect(status.todayCounted, isFalse);
      expect(status.state.name, 'Buddy');
    });

    test('existing row with consumable gap: saved once + saverUsed', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 1);
      entryRepo.seedActivityDays({...novDays(18, 20), nov(22)});

      final status = await load(makeContainer());

      expect(status.hasRow, isTrue);
      expect(status.streak, 5);
      expect(status.announcements, [BuddyAnnouncement.saverUsed]);
      expect(buddyRepo.saveCount, 1);
      expect(buddyRepo.store['u1']!.savedDays, [nov(21)]);
      expect(buddyRepo.store['u1']!.savers, 0);
      expect(status.state.savedDays, [nov(21)]);
    });

    test('weekDays: this week\'s counted days, entries and saved days', () {
      // Sunday 22 Nov; the week runs Mon 16 – Sun 22.
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 1);
      entryRepo.seedActivityDays({nov(15), ...novDays(18, 20), nov(22)});

      return load(makeContainer()).then((status) {
        // 21 is filled by the saver; 15 belongs to last week.
        expect(status.weekDays, novDays(18, 22));
      });
    });

    test('weekDays: empty without entries', () async {
      final status = await load(makeContainer());
      expect(status.weekDays, isEmpty);
    });

    test('existing row without changes is not saved', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 1);
      entryRepo.seedActivityDays(novDays(20, 22));

      final status = await load(makeContainer());

      expect(status.hasRow, isTrue);
      expect(status.streak, 3);
      expect(buddyRepo.saveCount, 0);
      expect(status.announcements, isEmpty);
    });

    test('signed out: null, nothing fetched', () async {
      final c = makeContainer(userId: null);

      expect(await c.read(buddyProvider.future), isNull);
      expect(buddyRepo.fetchCount, 0);
    });

    test('repository throws: AsyncError', () async {
      buddyRepo.throwOnFetch = true;
      final c = makeContainer();
      c.listen(buddyProvider, (_, _) {});

      await expectLater(c.read(buddyProvider.future), throwsA(anything));
      expect(c.read(buddyProvider), isA<AsyncError<BuddyStatus?>>());
    });

    test(
      'streak reaching the window start refetches a larger window',
      () async {
        entryRepo.seedActivityDays({
          for (var i = 0; i < 200; i++) DateTime(2026, 11, 22 - i),
        });

        final status = await load(makeContainer());

        expect(status.streak, 200);
        expect(entryRepo.activityDaysFetchCount, 2);
        // The larger window fetches only the days it adds.
        expect(entryRepo.activityDaysFetches, [
          (since: DateTime(2026, 11, 22 - 120), until: null),
          (
            since: DateTime(2026, 11, 22 - 240),
            until: DateTime(2026, 11, 22 - 120),
          ),
        ]);
      },
    );

    test('loads and refreshes retry the read; mutations try once', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);

      await notifier.refresh();
      await notifier.setName('Bauchi');
      await notifier.setStreakGoal(14);
      await notifier.completeOnboarding();

      expect(buddyRepo.fetchRetries, [true, true, false, false, false]);
    });

    test('refreshes queued behind running work share one fetch', () async {
      final c = makeContainer();
      c.listen(buddyProvider, (_, _) {});
      await load(c);
      final fetches = buddyRepo.fetchCount;
      final notifier = c.read(buddyProvider.notifier);

      buddyRepo.gateNext();
      final running = notifier.refresh();
      await settle();
      final queued = notifier.refresh();
      expect(identical(notifier.refresh(), queued), isTrue);
      buddyRepo.release();
      await Future.wait([running, queued]);

      expect(buddyRepo.fetchCount, fetches + 2);
    });
  });

  Future<Map<String, Object>> flags() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      for (final key in prefs.getKeys())
        if (key.startsWith(AppConstants.keyBuddyAnnouncedPrefix))
          key: prefs.get(key)!,
    };
  }

  group('announcements', () {
    test('second refresh on the same day does not repeat them', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 1);
      entryRepo.seedActivityDays({...novDays(18, 20), nov(22)});
      final c = makeContainer();
      await load(c);

      // Still pending (not yet shown): kept once, not duplicated.
      await c.read(buddyProvider.notifier).refresh();
      expect(c.read(buddyProvider).value!.announcements, [
        BuddyAnnouncement.saverUsed,
      ]);

      await c.read(buddyProvider.notifier).markAnnouncementsShown(const [
        BuddyAnnouncement.saverUsed,
      ]);
      expect(c.read(buddyProvider).value!.announcements, isEmpty);

      await c.read(buddyProvider.notifier).refresh();
      expect(c.read(buddyProvider).value!.announcements, isEmpty);
      expect(buddyRepo.saveCount, 1);
    });

    test('BuddyStatus.brokenRun carries the broken run', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(15, 19));
      final c = makeContainer();
      final status = await load(c);
      expect(status.brokenRun, 5);
      // copyWith keeps it.
      expect(status.copyWith(announcements: const []).brokenRun, 5);
    });

    test('BuddyStatus.brokenRun is null without a break', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(15, 22));
      expect((await load(makeContainer())).brokenRun, isNull);
    });

    test('streakBroken is announced once per break, once shown', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(15, 19));

      final c = makeContainer();
      expect((await load(c)).announcements, [BuddyAnnouncement.streakBroken]);
      await c.read(buddyProvider.notifier).markAnnouncementsShown(const [
        BuddyAnnouncement.streakBroken,
      ]);

      // App restart, same day.
      final again = await load(makeContainer());
      expect(again.announcements, isEmpty);

      // Next day, the gap is still open: same break, no repeat.
      now = DateTime(2026, 11, 23, 9);
      final nextDay = await load(makeContainer());
      expect(nextDay.announcements, isEmpty);
    });

    test('evaluating writes no flags: an announcement not yet shown comes '
        'back after a restart', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(15, 19));

      expect((await load(makeContainer())).announcements, [
        BuddyAnnouncement.streakBroken,
      ]);
      expect(await flags(), isEmpty);

      // The app was closed before the dashboard played it.
      expect((await load(makeContainer())).announcements, [
        BuddyAnnouncement.streakBroken,
      ]);
    });

    test('markAnnouncementsShown writes per-user flags and drops only the '
        'given announcements', () async {
      // 21.11. is filled by the saver; the streak reaches 7.
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 1);
      entryRepo.seedActivityDays({...novDays(16, 20), nov(22)});
      final c = makeContainer();
      expect((await load(c)).announcements, [
        BuddyAnnouncement.saverUsed,
        BuddyAnnouncement.saverEarned,
      ]);

      await c.read(buddyProvider.notifier).markAnnouncementsShown(const [
        BuddyAnnouncement.saverUsed,
      ]);

      expect(c.read(buddyProvider).value!.announcements, [
        BuddyAnnouncement.saverEarned,
      ]);
      expect(await flags(), {'buddy_announced_u1_saverUsed_2026-11-22': true});
    });

    test('announcementShown: marked shown counts at once, also when its flag '
        'did not land', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 1);
      entryRepo.seedActivityDays({...novDays(16, 20), nov(22)});
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);
      expect(
        await notifier.announcementShown(
          BuddyAnnouncement.saverUsed,
          '2026-11-22',
        ),
        isFalse,
      );

      await notifier.markAnnouncementsShown(const [
        BuddyAnnouncement.saverUsed,
      ]);
      // The flags gone (a failed write).
      SharedPreferences.setMockInitialValues({});
      expect(
        await notifier.announcementShown(
          BuddyAnnouncement.saverUsed,
          '2026-11-22',
        ),
        isTrue,
      );
    });

    test('marking during a running refresh: the refresh does not bring it '
        'back', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(15, 19));
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);

      buddyRepo.gateNext();
      final refresh = notifier.refresh();
      await settle();
      await notifier.markAnnouncementsShown(const [
        BuddyAnnouncement.streakBroken,
      ]);
      buddyRepo.release();
      await refresh;

      expect(c.read(buddyProvider).value!.announcements, isEmpty);
    });

    test('marking while the Buddy reloads (loading with the previous value) '
        'works', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(15, 19));
      final c = makeContainer();
      c.listen(buddyProvider, (_, _) {});
      await load(c);

      buddyRepo.gateNext();
      c.invalidate(buddyProvider);
      await settle();
      final reloading = c.read(buddyProvider);
      expect(reloading.isLoading, isTrue);
      expect(reloading.value!.announcements, [BuddyAnnouncement.streakBroken]);

      await c.read(buddyProvider.notifier).markAnnouncementsShown(const [
        BuddyAnnouncement.streakBroken,
      ]);
      expect(c.read(buddyProvider).value!.announcements, isEmpty);

      buddyRepo.release();
      final reloaded = await c.read(buddyProvider.future);
      expect(reloaded!.announcements, isEmpty);
      expect(await flags(), {
        'buddy_announced_u1_streakBroken_2026-11-19': true,
      });
    });

    test('saverEarned when a milestone adds a saver', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(16, 22));

      final status = await load(makeContainer());

      expect(status.streak, 7);
      expect(status.announcements, [BuddyAnnouncement.saverEarned]);
      expect(buddyRepo.store['u1']!.savers, 1);
      expect(buddyRepo.store['u1']!.lastMilestone, 7);
      expect(buddyRepo.store['u1']!.lastSaverEarnedOn, nov(22));
    });

    test('no saverEarned when the stock is already full', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 2);
      entryRepo.seedActivityDays(novDays(16, 22));

      final status = await load(makeContainer());

      expect(status.announcements, isEmpty);
      expect(buddyRepo.store['u1']!.lastMilestone, 7);
      expect(buddyRepo.store['u1']!.savers, 2);
    });

    test('goalReached keeps the stored goal and comes once per goal', () async {
      buddyRepo.store['u1'] = const BuddyState(
        userId: 'u1',
        savers: 2,
        lastMilestone: 7,
        streakGoal: 7,
      );
      entryRepo.seedActivityDays(novDays(14, 22));
      final c = makeContainer();

      final status = await load(c);
      expect(status.announcements, [BuddyAnnouncement.goalReached]);
      expect(status.state.streakGoal, 7);
      expect(buddyRepo.store['u1']!.streakGoal, 7);
      expect(buddyRepo.saveCount, 0);

      final notifier = c.read(buddyProvider.notifier);
      await notifier.markAnnouncementsShown(const [
        BuddyAnnouncement.goalReached,
      ]);
      expect(await flags(), {'buddy_announced_u1_goalReached_7': true});

      // Still reached, already shown: not again (also not the next day).
      await notifier.refresh();
      expect(c.read(buddyProvider).value!.announcements, isEmpty);
      now = DateTime(2026, 11, 23, 9);
      entryRepo.seedActivityDays(novDays(14, 23));
      await notifier.refresh();
      expect(c.read(buddyProvider).value!.announcements, isEmpty);

      // A new goal that is reached is announced again.
      await notifier.setStreakGoal(10);
      await notifier.refresh();
      expect(c.read(buddyProvider).value!.announcements, [
        BuddyAnnouncement.goalReached,
      ]);
    });

    test('a goal picked while goalReached is pending: it keeps the goal it '
        'was announced for', () async {
      buddyRepo.store['u1'] = const BuddyState(
        userId: 'u1',
        savers: 2,
        lastMilestone: 7,
        streakGoal: 7,
      );
      entryRepo.seedActivityDays(novDays(16, 22));
      final c = makeContainer();
      final status = await load(c);
      expect(status.announcements, [BuddyAnnouncement.goalReached]);
      expect(status.reachedGoal, 7);

      await c.read(buddyProvider.notifier).setStreakGoal(14);
      await c.read(buddyProvider.notifier).refresh();

      final after = c.read(buddyProvider).value!;
      expect(after.announcements, [BuddyAnnouncement.goalReached]);
      expect(after.reachedGoal, 7);
      expect(after.state.streakGoal, 14);
    });
  });

  group('offerAnnouncement', () {
    const tips = BuddyAnnouncement.tipsArrived;
    const weekly = BuddyAnnouncement.weeklyTipsOffer;

    List<BuddyAnnouncement> pending(ProviderContainer c) =>
        c.read(buddyProvider).value!.announcements;

    test('offered once', () async {
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);

      await notifier.offerAnnouncement(tips, suffix: 'rec-1');
      await notifier.offerAnnouncement(tips, suffix: 'rec-1');

      expect(pending(c), [tips]);
      expect(c.read(buddyProvider).value!.announcementKeys, {
        tips: 'buddy_announced_u1_tipsArrived_rec-1',
      });
    });

    test('a set flag stops it', () async {
      SharedPreferences.setMockInitialValues({
        'buddy_announced_u1_tipsArrived_rec-1': true,
      });
      final c = makeContainer();
      await load(c);

      await c
          .read(buddyProvider.notifier)
          .offerAnnouncement(tips, suffix: 'rec-1');

      expect(pending(c), isEmpty);
    });

    test('not after it was shown', () async {
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);
      await notifier.offerAnnouncement(weekly, suffix: 'once');
      expect(pending(c), [weekly]);

      await notifier.markAnnouncementsShown(const [weekly]);
      await notifier.offerAnnouncement(weekly, suffix: 'once');

      expect(pending(c), isEmpty);
      expect(await flags(), {'buddy_announced_u1_weeklyTipsOffer_once': true});
    });

    test('not after a restart', () async {
      final first = makeContainer();
      await load(first);
      await first
          .read(buddyProvider.notifier)
          .offerAnnouncement(weekly, suffix: 'once');
      await first.read(buddyProvider.notifier).markAnnouncementsShown(const [
        weekly,
      ]);

      final again = makeContainer();
      await load(again);
      await again
          .read(buddyProvider.notifier)
          .offerAnnouncement(weekly, suffix: 'once');

      expect(pending(again), isEmpty);
    });

    test('a newer set replaces a pending one', () async {
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);

      await notifier.offerAnnouncement(tips, suffix: 'rec-1');
      await notifier.offerAnnouncement(weekly, suffix: 'once');
      await notifier.offerAnnouncement(tips, suffix: 'rec-2');

      // It keeps its place in the queue and takes the newer set's flag.
      expect(pending(c), [tips, weekly]);
      expect(
        c.read(buddyProvider).value!.announcementKeys[tips],
        endsWith('_rec-2'),
      );
    });

    test('pending offers survive a refresh', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(15, 19));
      final c = makeContainer();
      expect((await load(c)).announcements, [BuddyAnnouncement.streakBroken]);
      final notifier = c.read(buddyProvider.notifier);
      await notifier.offerAnnouncement(tips, suffix: 'rec-1');

      await notifier.refresh();

      final status = c.read(buddyProvider).value!;
      expect(status.announcements, [BuddyAnnouncement.streakBroken, tips]);
      expect(
        status.announcementKeys[tips],
        'buddy_announced_u1_tipsArrived_rec-1',
      );
    });

    test('signed out: nothing, not even once signed in', () async {
      final user = SwitchableUserId(null);
      final c = createContainer(
        overrides: [
          buddyRepositoryProvider.overrideWithValue(buddyRepo),
          entryRepositoryProvider.overrideWithValue(entryRepo),
          user.override,
          buddyTodayProvider.overrideWithValue(() => now),
        ],
      );

      await c
          .read(buddyProvider.notifier)
          .offerAnnouncement(tips, suffix: 'rec-1');
      expect(await c.read(buddyProvider.future), isNull);

      user.set(c, 'u1');
      await load(c);
      expect(pending(c), isEmpty);
    });

    test('waits for the first load', () async {
      final c = makeContainer();
      c.listen(buddyProvider, (_, _) {});
      buddyRepo.gateNext();
      await settle();
      expect(c.read(buddyProvider).isLoading, isTrue);

      final offer = c
          .read(buddyProvider.notifier)
          .offerAnnouncement(tips, suffix: 'rec-1');
      await settle();
      buddyRepo.release();
      await offer;

      expect(pending(c), [tips]);
    });
  });

  group('setName', () {
    test('trims and creates the row', () async {
      final c = makeContainer();
      await load(c);

      await c.read(buddyProvider.notifier).setName('  Bauchi  ');

      expect(buddyRepo.store['u1']!.name, 'Bauchi');
      final status = c.read(buddyProvider).value!;
      expect(status.hasRow, isTrue);
      expect(status.state.name, 'Bauchi');
    });

    test('empty or too long names throw ArgumentError', () async {
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);

      await expectLater(notifier.setName(''), throwsArgumentError);
      await expectLater(notifier.setName('   '), throwsArgumentError);
      await expectLater(notifier.setName('a' * 21), throwsArgumentError);
      expect(buddyRepo.saveCount, 0);
    });

    test('uses the auth repository\'s user while the user id lags', () async {
      // Right after sign-up the reactive user id can still be null while the
      // auth repository already has the new user.
      final c = createContainer(
        overrides: [
          buddyRepositoryProvider.overrideWithValue(buddyRepo),
          entryRepositoryProvider.overrideWithValue(entryRepo),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          currentUserIdProvider.overrideWithValue(null),
          buddyTodayProvider.overrideWithValue(() => now),
        ],
      );

      await c.read(buddyProvider.notifier).setName('Bauchi');

      expect(buddyRepo.store[testUserId]!.name, 'Bauchi');
    });

    test('20 characters are accepted', () async {
      final c = makeContainer();
      await load(c);

      await c.read(buddyProvider.notifier).setName('a' * 20);

      expect(buddyRepo.store['u1']!.name, 'a' * 20);
    });

    test('keeps the rest of an existing row', () async {
      buddyRepo.store['u1'] = const BuddyState(
        userId: 'u1',
        savers: 2,
        streakGoal: 14,
      );
      final c = makeContainer();
      await load(c);

      await c.read(buddyProvider.notifier).setName('Bauchi');

      expect(
        buddyRepo.store['u1'],
        const BuddyState(
          userId: 'u1',
          name: 'Bauchi',
          savers: 2,
          streakGoal: 14,
        ),
      );
    });
  });

  group('fetchStoredRow', () {
    test('reads the row once, without retry, and changes nothing', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', name: 'Bubu');
      final c = makeContainer();

      final row = await c.read(buddyProvider.notifier).fetchStoredRow();

      expect(row!.name, 'Bubu');
      expect(buddyRepo.fetchRetries.where((retry) => !retry), hasLength(1));
      await load(c);
      expect(buddyRepo.saveCount, 0);
    });

    test('null without a row; throws when the read fails', () async {
      final c = makeContainer();
      final notifier = c.read(buddyProvider.notifier);
      expect(await notifier.fetchStoredRow(), isNull);

      buddyRepo.throwOnFetch = true;
      await expectLater(notifier.fetchStoredRow(), throwsException);
    });

    test("uses the auth repository's user while the user id lags", () async {
      buddyRepo.store[testUserId] = const BuddyState(name: 'Bubu');
      final c = createContainer(
        overrides: [
          buddyRepositoryProvider.overrideWithValue(buddyRepo),
          entryRepositoryProvider.overrideWithValue(entryRepo),
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
          currentUserIdProvider.overrideWithValue(null),
          buddyTodayProvider.overrideWithValue(() => now),
        ],
      );

      final row = await c.read(buddyProvider.notifier).fetchStoredRow();

      expect(row!.name, 'Bubu');
    });
  });

  group('setStreakGoal', () {
    test('stores and clears the goal', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      final c = makeContainer();
      await load(c);

      await c.read(buddyProvider.notifier).setStreakGoal(14);
      expect(buddyRepo.store['u1']!.streakGoal, 14);
      expect(c.read(buddyProvider).value!.state.streakGoal, 14);

      await c.read(buddyProvider.notifier).setStreakGoal(null);
      expect(buddyRepo.store['u1']!.streakGoal, isNull);
    });
  });

  group('completeOnboarding', () {
    test('twice: the timestamp only once, never a saver', () async {
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);

      await notifier.completeOnboarding();
      final completedAt = buddyRepo.store['u1']!.onboardingCompletedAt;
      expect(completedAt, now);
      expect(buddyRepo.store['u1']!.savers, 0);

      now = DateTime(2026, 11, 22, 15);
      await notifier.completeOnboarding();
      expect(buddyRepo.store['u1']!.savers, 0);
      expect(buddyRepo.store['u1']!.onboardingCompletedAt, completedAt);

      final status = c.read(buddyProvider).value!;
      expect(status.hasRow, isTrue);
      expect(status.state.onboardingCompletedAt, completedAt);
    });

    test('new row starts at the current milestone (no saver flood)', () async {
      entryRepo.seedActivityDays(novDays(1, 22));
      final c = makeContainer();
      await load(c);

      await c.read(buddyProvider.notifier).completeOnboarding();

      final stored = buddyRepo.store['u1']!;
      expect(stored.lastMilestone, 21);
      expect(stored.savers, 0);
      expect(c.read(buddyProvider).value!.announcements, isEmpty);
    });

    test('keeps the savers a user already earned', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 2);
      final c = makeContainer();
      await load(c);

      await c.read(buddyProvider.notifier).completeOnboarding();

      expect(buddyRepo.store['u1']!.savers, 2);
      expect(buddyRepo.store['u1']!.onboardingCompletedAt, now);
    });

    test('a slow refresh cannot overwrite a later mutation', () async {
      final c = makeContainer();
      await load(c);
      final notifier = c.read(buddyProvider.notifier);

      buddyRepo.gateNext();
      final refresh = notifier.refresh();
      final complete = notifier.completeOnboarding();
      await settle();
      buddyRepo.release();
      await Future.wait([refresh, complete]);

      final status = c.read(buddyProvider).value!;
      expect(status.hasRow, isTrue);
      expect(status.state.onboardingCompletedAt, now);
    });
  });

  group('refresh', () {
    test('picks up new activity', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(20, 21));
      final c = makeContainer();
      expect((await load(c)).todayCounted, isFalse);

      entryRepo.seedActivityDays(novDays(20, 22));
      await c.read(buddyProvider.notifier).refresh();

      final status = c.read(buddyProvider).value!;
      expect(status.todayCounted, isTrue);
      expect(status.streak, 3);
    });

    test('failure keeps the last data and rethrows', () async {
      final c = makeContainer();
      await load(c);

      buddyRepo.throwOnFetch = true;
      await expectLater(
        c.read(buddyProvider.notifier).refresh(),
        throwsA(anything),
      );
      expect(c.read(buddyProvider).value, isNotNull);
    });
  });

  group('reload', () {
    test('during the first load: waits for it, no second sync', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      final c = makeContainer();
      c.listen(buddyProvider, (_, _) {});
      buddyRepo.gateNext();
      await settle();
      expect(c.read(buddyProvider).isLoading, isTrue);

      final reload = c.read(buddyProvider.notifier).reload();
      buddyRepo.release();
      await reload;

      expect(c.read(buddyProvider).value, isNotNull);
      expect(buddyRepo.fetchCount, 1);
    });

    test('after the first load: refreshes', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
      entryRepo.seedActivityDays(novDays(20, 21));
      final c = makeContainer();
      expect((await load(c)).todayCounted, isFalse);

      entryRepo.seedActivityDays(novDays(20, 22));
      await c.read(buddyProvider.notifier).reload();

      expect(c.read(buddyProvider).value!.todayCounted, isTrue);
    });

    test('never throws: a failed first load or refresh only logs', () async {
      buddyRepo.throwOnFetch = true;
      final c = makeContainer();
      c.listen(buddyProvider, (_, _) {});

      await c.read(buddyProvider.notifier).reload();
      expect(c.read(buddyProvider).hasError, isTrue);

      await c.read(buddyProvider.notifier).reload();
      expect(c.read(buddyProvider).hasError, isTrue);
    });
  });

  group('user switch', () {
    ProviderContainer makeSwitchable() => createContainer(
      overrides: [
        buddyRepositoryProvider.overrideWithValue(buddyRepo),
        entryRepositoryProvider.overrideWithValue(entryRepo),
        _user.override,
        buddyTodayProvider.overrideWithValue(() => now),
      ],
    );

    test('u1 -> u2 rebuilds from u2, sign-out -> null', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', name: 'Eins');
      buddyRepo.store['u2'] = const BuddyState(userId: 'u2', name: 'Zwei');
      final c = makeSwitchable();
      c.listen(buddyProvider, (_, _) {});

      expect((await load(c)).state.name, 'Eins');

      _user.set(c, 'u2');
      final u2 = await load(c);
      expect(u2.state.name, 'Zwei');
      expect(u2.state.userId, 'u2');

      _user.set(c, null);
      expect(await c.read(buddyProvider.future), isNull);
    });

    test(
      "one user's shown flags don't hide another user's announcement",
      () async {
        buddyRepo.store['u1'] = const BuddyState(userId: 'u1');
        buddyRepo.store['u2'] = const BuddyState(userId: 'u2');
        entryRepo.seedActivityDays(novDays(15, 19));
        final c = makeSwitchable();
        c.listen(buddyProvider, (_, _) {});
        expect((await load(c)).announcements, [BuddyAnnouncement.streakBroken]);
        await c.read(buddyProvider.notifier).markAnnouncementsShown(const [
          BuddyAnnouncement.streakBroken,
        ]);

        _user.set(c, 'u2');

        expect((await load(c)).announcements, [BuddyAnnouncement.streakBroken]);
      },
    );

    test('pending announcements do not leak to the next user', () async {
      buddyRepo.store['u1'] = const BuddyState(userId: 'u1', savers: 1);
      entryRepo.seedActivityDays({...novDays(18, 20), nov(22)});
      final c = makeSwitchable();
      c.listen(buddyProvider, (_, _) {});
      expect((await load(c)).announcements, [BuddyAnnouncement.saverUsed]);

      _user.set(c, 'u2');
      await load(c);
      await c.read(buddyProvider.notifier).refresh();

      expect(c.read(buddyProvider).value!.announcements, isEmpty);
    });

    test("an offer for the previous user doesn't reach the next", () async {
      final c = makeSwitchable();
      c.listen(buddyProvider, (_, _) {});
      await load(c);

      final offer = c
          .read(buddyProvider.notifier)
          .offerAnnouncement(BuddyAnnouncement.tipsArrived, suffix: 'rec-1');
      _user.set(c, 'u2');
      await offer;

      final u2 = await load(c);
      expect(u2.state.userId, 'u2');
      expect(u2.announcements, isEmpty);
    });
  });
}
