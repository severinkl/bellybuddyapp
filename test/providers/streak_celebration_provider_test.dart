import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/streak_celebration_provider.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';

import '../helpers/fakes.dart';
import '../helpers/riverpod_helpers.dart';

final _today = DateTime(2026, 12, 1);

/// The celebrated flag: one key per user holding the day.
const _key = 'streak_celebrated_u1';
const _day = '2026-12-01';

/// The Buddy's clock: noon on [_today], unless [_clockNow] moves it.
DateTime _clockNow = DateTime(2026, 12, 1, 12);
final _clock = buddyClockProvider.overrideWithValue(() => _clockNow);

StreakCelebration _celebration({int day = 5}) => StreakCelebration(
  day: day,
  today: _today,
  weekBefore: {DateTime(2026, 11, 30)},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SwitchableUserId user;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    user = SwitchableUserId('u1');
    _clockNow = DateTime(2026, 12, 1, 12);
  });

  test('weekAfter adds today', () {
    expect(_celebration().weekAfter, {DateTime(2026, 11, 30), _today});
  });

  test('offer then take returns it once; shown, the day is flagged', () async {
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    final offered = _celebration();
    await notifier.offer(offered);
    expect(c.read(streakCelebrationProvider), same(offered));

    expect(notifier.take(), same(offered));
    expect(c.read(streakCelebrationProvider), isNull);
    expect(notifier.celebratedOn(_today), isTrue);
    expect(notifier.take(), isNull);
    await pumpEventQueue();
    final prefs = await SharedPreferences.getInstance();
    // Saved only once its page is up.
    expect(prefs.containsKey(_key), isFalse);
    notifier.confirmShown(offered);
    await pumpEventQueue();
    expect(prefs.getString(_key), _day);

    await notifier.offer(_celebration());
    expect(c.read(streakCelebrationProvider), isNull);
  });

  test('still pending at midnight: dropped, the new day celebrates', () async {
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    _clockNow = DateTime(2026, 12, 1, 23, 59);
    await notifier.offer(_celebration());
    expect(c.read(streakCelebrationProvider), isNotNull);

    _clockNow = DateTime(2026, 12, 2, 0, 1);
    expect(notifier.take(), isNull);
    expect(c.read(streakCelebrationProvider), isNull);
    expect(notifier.celebratedOn(_today), isFalse);

    // Another stale one, then the new day's first entry: that one pends.
    _clockNow = DateTime(2026, 12, 1, 23, 59);
    await notifier.offer(_celebration());
    _clockNow = DateTime(2026, 12, 2, 8);
    final tomorrow = StreakCelebration(
      day: 6,
      today: DateTime(2026, 12, 2),
      weekBefore: {_today},
    );
    await notifier.offer(tomorrow);
    expect(c.read(streakCelebrationProvider), same(tomorrow));
    expect(notifier.take(), same(tomorrow));
  });

  test("an earlier day's flag blocks nothing; today's replaces it", () async {
    SharedPreferences.setMockInitialValues({_key: '2026-11-30'});
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    final offered = _celebration();
    await notifier.offer(offered);
    expect(c.read(streakCelebrationProvider), same(offered));
    notifier
      ..take()
      ..confirmShown(offered);
    await pumpEventQueue();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_key), _day);
    expect(prefs.getKeys().where((k) => k.startsWith('streak_celebrated')), [
      _key,
    ]);
  });

  test('a flag from an earlier run blocks the offer', () async {
    SharedPreferences.setMockInitialValues({_key: _day});
    final c = createContainer(overrides: [user.override, _clock]);
    await c.read(streakCelebrationProvider.notifier).offer(_celebration());
    expect(c.read(streakCelebrationProvider), isNull);
  });

  group('revoke (its entry was undone)', () {
    test(
      'pending: dropped unflagged, the next first entry offers again',
      () async {
        final c = createContainer(overrides: [user.override, _clock]);
        final notifier = c.read(streakCelebrationProvider.notifier);
        final offered = _celebration();
        await notifier.offer(offered);
        notifier.revoke(offered);
        expect(c.read(streakCelebrationProvider), isNull);
        expect(notifier.celebratedOn(_today), isFalse);
        await pumpEventQueue();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey(_key), isFalse);

        await notifier.offer(_celebration());
        expect(c.read(streakCelebrationProvider), isNotNull);
      },
    );

    test('another entry\'s undo leaves the pending one', () async {
      final c = createContainer(overrides: [user.override, _clock]);
      final notifier = c.read(streakCelebrationProvider.notifier);
      final offered = _celebration();
      await notifier.offer(offered);
      notifier.revoke(_celebration());
      expect(c.read(streakCelebrationProvider), same(offered));
    });

    test('shown: the day is freed (memory and flag), its page told', () async {
      final c = createContainer(overrides: [user.override, _clock]);
      final notifier = c.read(streakCelebrationProvider.notifier);
      final offered = _celebration();
      await notifier.offer(offered);
      notifier
        ..take()
        ..confirmShown(offered);
      await pumpEventQueue();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(_key), _day);

      notifier.revoke(offered);
      expect(c.read(streakCelebrationRevokedProvider), same(offered));
      expect(notifier.celebratedOn(_today), isFalse);
      await pumpEventQueue();
      expect(prefs.containsKey(_key), isFalse);
      // A confirm arriving late saves nothing.
      notifier.confirmShown(offered);
      await pumpEventQueue();
      expect(prefs.containsKey(_key), isFalse);

      await notifier.offer(_celebration());
      expect(c.read(streakCelebrationProvider), isNotNull);
    });
  });

  test('untake: never shown, it is pending again', () async {
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    final offered = _celebration();
    await notifier.offer(offered);
    notifier
      ..take()
      ..untake(offered);
    expect(c.read(streakCelebrationProvider), same(offered));
    expect(notifier.celebratedOn(_today), isFalse);
  });

  test('a pending one is not replaced', () async {
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    final first = _celebration();
    await notifier.offer(first);
    await notifier.offer(_celebration(day: 6));
    expect(c.read(streakCelebrationProvider), same(first));
  });

  test('another user starts empty', () async {
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    await notifier.offer(_celebration());
    await notifier.markCelebrated(DateTime(2026, 11, 30));
    user.set(c, 'u2');
    expect(c.read(streakCelebrationProvider), isNull);
    final fresh = c.read(streakCelebrationProvider.notifier);
    expect(fresh.celebratedOn(DateTime(2026, 11, 30)), isFalse);
  });

  test('signed out: offers nothing', () async {
    final c = createContainer(
      overrides: [SwitchableUserId(null).override, _clock],
    );
    final notifier = c.read(streakCelebrationProvider.notifier);
    await notifier.offer(_celebration());
    expect(c.read(streakCelebrationProvider), isNull);
    expect(notifier.take(), isNull);
    expect(notifier.celebratedOn(_today), isFalse);
    expect(await notifier.goalAskDue(buddyStatus(streak: 1), 1), isFalse);
  });

  test('a day marked celebrated blocks the offer', () async {
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    await notifier.markCelebrated(_today);
    expect(notifier.celebratedOn(_today), isTrue);
    await notifier.offer(_celebration());
    expect(c.read(streakCelebrationProvider), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_key), _day);
  });

  group('goalAskDue', () {
    test('true without a goal on day 1, false once asked', () async {
      final c = createContainer(overrides: [user.override, _clock]);
      final notifier = c.read(streakCelebrationProvider.notifier);
      expect(await notifier.goalAskDue(buddyStatus(streak: 1), 1), isTrue);
      await notifier.markGoalAsked();
      expect(await notifier.goalAskDue(buddyStatus(streak: 1), 1), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('streak_goal_asked_u1'), isTrue);
    });

    test('false with a goal set', () async {
      final c = createContainer(overrides: [user.override, _clock]);
      final notifier = c.read(streakCelebrationProvider.notifier);
      expect(
        await notifier.goalAskDue(buddyStatus(streak: 1, goal: 14), 1),
        isFalse,
      );
    });

    test('false when no goal is left to pick', () async {
      final c = createContainer(overrides: [user.override, _clock]);
      final notifier = c.read(streakCelebrationProvider.notifier);
      expect(await notifier.goalAskDue(buddyStatus(streak: 100), 100), isFalse);
    });

    test('false without a status', () async {
      final c = createContainer(overrides: [user.override, _clock]);
      final notifier = c.read(streakCelebrationProvider.notifier);
      expect(await notifier.goalAskDue(null, 1), isFalse);
    });
  });

  test('markCelebrated drops a pending celebration of that day only', () async {
    final c = createContainer(overrides: [user.override, _clock]);
    final notifier = c.read(streakCelebrationProvider.notifier);
    final offered = _celebration();
    await notifier.offer(offered);
    await notifier.markCelebrated(DateTime(2026, 11, 30));
    expect(c.read(streakCelebrationProvider), same(offered));
    await notifier.markCelebrated(_today);
    expect(c.read(streakCelebrationProvider), isNull);
    expect(notifier.celebratedOn(_today), isTrue);
  });
}
