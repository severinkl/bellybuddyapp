import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/avoided_food.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/avoided_foods_provider.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/providers/recipe_collection_provider.dart';
import 'package:belly_buddy/services/learned/learned_record.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/riverpod_helpers.dart';

const fructans = TestSubject('group', 'fructans', 'Fruktane');
const onion = TestSubject('ingredient', 'zwiebel', 'Zwiebel');
const garlic = TestSubject('ingredient', 'knoblauch', 'Knoblauch');

final today = DateTime(2026, 12, 20, 15);

TestedItem tested(TestSubject s, TestOutcome o, {int daysAgo = 5}) =>
    TestedItem(
      subject: s,
      outcome: o,
      endedOn: DateTime(today.year, today.month, today.day - daysAgo),
    );

AvoidedFood avoidedFood(TestSubject s) => AvoidedFood(
  id: 'a-${s.key}',
  subject: s,
  source: AvoidSource.manual,
  createdAt: DateTime.utc(2026, 12, 16),
);

LearnedRecord record({
  List<TestedItem> t = const [],
  List<AvoidedFood> a = const [],
  Set<String> i = const {},
}) => buildLearnedRecord(tested: t, avoided: a, intoleranceGroups: i);

void main() {
  const onionGroups = {'fructans'};
  const garlicGroups = {'fructans', 'fructose'};

  group('quiet', () {
    test(
      'group test tolerated: only-group ingredient quiet, two-group not',
      () {
        final r = record(t: [tested(fructans, TestOutcome.better)]);
        expect(
          r.quiet('zwiebel', highGroups: onionGroups, today: today),
          isTrue,
        );
        expect(
          r.quiet('knoblauch', highGroups: garlicGroups, today: today),
          isFalse,
        );
      },
    );

    test('days 0–59 quiet (core\'s bound, as PatternStats.testedFor), day 60 '
        'and 61 not; the test itself still reads', () {
      for (final (days, quiet) in [
        (0, true),
        (59, true),
        (60, false),
        (61, false),
      ]) {
        final r = record(
          t: [tested(fructans, TestOutcome.better, daysAgo: days)],
        );
        expect(
          r.quiet('zwiebel', highGroups: onionGroups, today: today),
          quiet,
          reason: '$days days',
        );
        expect(r.testOf(fructans)!.outcome, TestOutcome.better);
      }
      // After 61 days the badge still reads the tolerated outcome.
      final old = record(
        t: [tested(fructans, TestOutcome.better, daysAgo: 61)],
      );
      expect(
        old.quiet('zwiebel', highGroups: onionGroups, today: today),
        false,
      );
      expect(old.testOf(fructans)!.outcome, TestOutcome.better);
    });

    test('a test ending in the future is not quiet', () {
      final r = record(t: [tested(fructans, TestOutcome.better, daysAgo: -1)]);
      expect(r.quiet('zwiebel', highGroups: onionGroups, today: today), false);
    });

    test('the ingredient\'s own newer test that was not tolerated wins over '
        'a tolerated group test; an older one does not', () {
      final newer = record(
        t: [
          tested(fructans, TestOutcome.better, daysAgo: 20),
          tested(onion, TestOutcome.worse, daysAgo: 2),
        ],
      );
      expect(
        newer.quiet('zwiebel', highGroups: onionGroups, today: today),
        isFalse,
      );
      final older = record(
        t: [
          tested(fructans, TestOutcome.better, daysAgo: 2),
          tested(onion, TestOutcome.worse, daysAgo: 20),
        ],
      );
      expect(
        older.quiet('zwiebel', highGroups: onionGroups, today: today),
        isTrue,
      );
    });

    test('ingredient test tolerated quiets it even with several groups', () {
      final r = record(t: [tested(garlic, TestOutcome.noDifference)]);
      expect(
        r.quiet('knoblauch', highGroups: garlicGroups, today: today),
        isTrue,
      );
    });

    test('worse, unclear and slightly worse are not quiet', () {
      for (final o in [
        TestOutcome.worse,
        TestOutcome.slightlyWorse,
        TestOutcome.unclear,
      ]) {
        final r = record(t: [tested(fructans, o)]);
        expect(
          r.quiet('zwiebel', highGroups: onionGroups, today: today),
          isFalse,
        );
      }
    });

    test('latest test of a subject counts; today is the local day', () {
      final r = record(
        t: [
          tested(fructans, TestOutcome.better, daysAgo: 90),
          tested(fructans, TestOutcome.worse, daysAgo: 3),
        ],
      );
      expect(r.testOf(fructans)!.outcome, TestOutcome.worse);
      expect(r.quiet('zwiebel', highGroups: onionGroups, today: today), false);
      final late = record(
        t: [tested(fructans, TestOutcome.better, daysAgo: 59)],
      );
      expect(
        late.quiet(
          'zwiebel',
          highGroups: onionGroups,
          today: DateTime(2026, 12, 20, 23, 59),
        ),
        isTrue,
      );
    });
  });

  group('avoided', () {
    test('ingredient, group or intolerance', () {
      expect(
        record(a: [avoidedFood(onion)]).avoided('zwiebel', highGroups: {}),
        isTrue,
      );
      expect(
        record(
          a: [avoidedFood(fructans)],
        ).avoided('knoblauch', highGroups: garlicGroups),
        isTrue,
      );
      expect(
        record(i: {'fructose'}).avoided('knoblauch', highGroups: garlicGroups),
        isTrue,
      );
      expect(record().avoided('zwiebel', highGroups: onionGroups), isFalse);
    });

    test('testOf is null without a test of the subject', () {
      final r = record(a: [avoidedFood(onion)]);
      expect(r.testOf(onion), isNull);
    });
  });

  group('learnedRecordProvider', () {
    late AsyncValue<PatternStats?> statsState;
    ProviderContainer make({SwitchableUserId? user}) => createContainer(
      overrides: [
        (user ?? SwitchableUserId(testUserId)).override,
        patternStatsProvider.overrideWith(() => _Stats(() => statsState)),
        intoleranceRulesProvider.overrideWith(
          (ref) async => testIntoleranceRules(),
        ),
        avoidedFoodsProvider.overrideWith(() => _Avoided([avoidedFood(onion)])),
        profileProvider.overrideWith(
          () => _Profile(testUserProfile(intolerances: ['Fruktose'])),
        ),
      ],
    );

    PatternStats stats() => PatternStats(
      windowDays: 90,
      ratedDays: 10,
      hardDays: 2,
      ready: true,
      tested: [tested(fructans, TestOutcome.better)],
    );

    test('open: tests, avoid list and intolerances all count', () async {
      statsState = AsyncData(stats());
      final c = make();
      await c.read(patternStatsProvider.future);
      await c.read(avoidedFoodsProvider.future);
      await c.read(intoleranceRulesProvider.future);
      final r = c.read(learnedRecordProvider);
      expect(r.testOf(fructans), isNotNull);
      expect(r.avoided('zwiebel', highGroups: {}), isTrue);
      expect(r.avoided('knoblauch', highGroups: garlicGroups), isTrue);
      expect(r.avoided('milch', highGroups: {'lactose'}), isFalse);
    });

    test('a user switch whose stats load fails: never the previous user\'s '
        'tests (record, learned foods, recipe lines)', () async {
      statsState = AsyncData(stats());
      final user = SwitchableUserId('u1');
      final c = make(user: user);
      c
        ..listen(learnedRecordProvider, (_, _) {})
        ..listen(learnedFoodsProvider, (_, _) {})
        ..listen(recipeLearnedProvider, (_, _) {});
      await c.read(patternStatsProvider.future);
      expect(c.read(learnedRecordProvider).testOf(fructans), isNotNull);

      statsState = AsyncError<PatternStats?>(
        Exception('offline'),
        StackTrace.empty,
      );
      user.set(c, 'u2');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(patternStatsProvider).hasError, isTrue);
      expect(c.read(learnedRecordProvider).testOf(fructans), isNull);
      expect(c.read(learnedFoodsProvider).groupQuiet('fructans'), isFalse);
    });

    test('locked: no tests, avoid list still applies', () async {
      statsState = const AsyncError<PatternStats?>(
        PatternStatsLockedException(),
        StackTrace.empty,
      );
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      c.listen(patternStatsProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      final r = c.read(learnedRecordProvider);
      expect(r.testOf(fructans), isNull);
      expect(r.avoided('zwiebel', highGroups: {}), isTrue);
    });
  });
}

class _Stats extends PatternStatsNotifier {
  _Stats(this._state);
  final AsyncValue<PatternStats?> Function() _state;

  @override
  Future<PatternStats?> build() async {
    ref.watch(currentUserIdProvider);
    final s = _state();
    if (s.hasError) throw s.error!;
    return s.value;
  }
}

class _Avoided extends AvoidedFoodsNotifier {
  _Avoided(this._list);
  final List<AvoidedFood> _list;

  @override
  Future<List<AvoidedFood>> build() async => _list;
}

class _Profile extends ProfileNotifier {
  _Profile(this._profile);
  final UserProfile? _profile;

  @override
  AsyncValue<UserProfile?> build() => AsyncData(_profile);
}
