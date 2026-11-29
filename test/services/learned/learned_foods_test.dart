import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/fodmap_flags.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';
import 'package:belly_buddy/services/learned/learned_record.dart';

import '../../helpers/learned_fixtures.dart';

void main() {
  test('highGroupsOf: the set flags; none unmapped', () {
    expect(highGroupsOf(const FodmapFlags(fructans: true, fructose: true)), {
      'fructans',
      'fructose',
    });
    expect(highGroupsOf(null), isEmpty);
  });

  group('LearnedFoods', () {
    test('quiet through the only stats group, by any spelling of the key', () {
      final l = learnedFoods(
        tested: [learnedTest(learnedFructans, TestOutcome.better)],
      );
      expect(l.quiet(' Zwiebel '), isTrue);
      expect(l.quiet('Knoblauch'), isFalse);
      expect(l.quietTest('Zwiebel')!.subject, learnedFructans);
      expect(l.quietTest('Knoblauch'), isNull);
    });

    test('quietTest: the ingredient test before the group test', () {
      final l = learnedFoods(
        tested: [
          learnedTest(learnedFructans, TestOutcome.better),
          learnedTest(learnedOnion, TestOutcome.noDifference),
        ],
      );
      expect(l.quietTest('Zwiebel')!.outcome, TestOutcome.noDifference);
    });

    test('avoided: the same food, a group, an intolerance group', () {
      final byFood = learnedFoods(avoided: [learnedAvoid(learnedOnion)]);
      expect(byFood.avoided('Zwiebeln'), isTrue);
      expect(byFood.avoided('rote Zwiebel'), isTrue);
      expect(byFood.avoided('Zwiebelöl'), isFalse);
      expect(byFood.avoided('Reis'), isFalse);
      final byGroup = learnedFoods(avoided: [learnedAvoid(learnedFructans)]);
      expect(byGroup.avoided('Knoblauch'), isTrue);
      expect(byGroup.avoided('Reis'), isFalse);
      expect(
        learnedFoods(intoleranceGroups: {'fructose'}).avoided('Knoblauch'),
        isTrue,
      );
      expect(learnedFoods().avoided('Knoblauch'), isFalse);
    });

    test('inRunningTest: the food, or a food of the tested group', () {
      final food = learnedFoods(runningTest: learnedOnion);
      expect(food.inRunningTest('Zwiebeln'), isTrue);
      expect(food.inRunningTest('Knoblauch'), isFalse);
      final group = learnedFoods(runningTest: learnedFructans);
      expect(group.inRunningTest('Knoblauch'), isTrue);
      expect(group.inRunningTest('Reis'), isFalse);
      expect(learnedFoods().inRunningTest('Zwiebel'), isFalse);
    });

    test('of: groups and the running test from the stats', () {
      ToleranceTestView view(String status, TestPhase phase) =>
          ToleranceTestView(
            id: 't1',
            subject: learnedOnion,
            origin: 'picked',
            status: status,
            phase: phase,
            startsOn: DateTime(2026, 12, 18),
            leaveOutDays: 5,
            reintroDays: 3,
            dayIndex: 3,
            days: const [],
          );
      PatternStats stats(ToleranceTestView? t) => PatternStats(
        windowDays: 90,
        ratedDays: 10,
        hardDays: 3,
        ready: true,
        ingredients: const [
          StatItem(
            kind: 'ingredient',
            key: 'zwiebel',
            name: 'Zwiebel',
            level: StatLevel.noticed,
            exposed: 4,
            exposedHard: 3,
            unexposed: 6,
            unexposedHard: 1,
            groups: ['fructans'],
          ),
        ],
        test: t,
      );
      final running = LearnedFoods.of(
        LearnedRecord.empty,
        stats: stats(view('active', TestPhase.leaveOut)),
        today: learnedToday,
      );
      expect(running.groupsOf('Zwiebel'), {'fructans'});
      expect(running.runningTest, learnedOnion);
      for (final (status, phase) in [
        ('active', TestPhase.done),
        ('completed', TestPhase.done),
      ]) {
        expect(
          LearnedFoods.of(
            LearnedRecord.empty,
            stats: stats(view(status, phase)),
            today: learnedToday,
          ).runningTest,
          isNull,
        );
      }
      expect(
        LearnedFoods.of(
          LearnedRecord.empty,
          stats: null,
          today: learnedToday,
        ).groupsOf('Zwiebel'),
        isEmpty,
      );
    });
  });

  group('learnedPick (Home)', () {
    final onion = learnedNoticed('Zwiebel');
    final garlic = learnedNoticed('Knoblauch');
    final tolerated = learnedFoods(
      tested: [learnedTest(learnedOnion, TestOutcome.better)],
    );

    test('a quiet first item is skipped for the next', () {
      final i = learnedInsights(noticed: [onion, garlic]);
      expect(learnedPick(i, tolerated), NoticedPick(garlic));
      expect(learnedPick(i, learnedFoods()), NoticedPick(onion));
    });

    test('never an uncertain item: then the good days or nothing', () {
      const good = DayColumn(
        days: 5,
        often: [IngredientCount('Reis', 4, of: 5)],
      );
      final i = learnedInsights(
        noticed: [onion, learnedNoticed('Knoblauch', uncertain: true)],
        goodDays: good,
      );
      expect(learnedPick(i, tolerated), const GoodDaysPick(good));
      expect(
        learnedPick(learnedInsights(noticed: [onion]), tolerated),
        const NothingYetPick(),
      );
    });

    test('a test 61 days ago no longer quiets', () {
      final old = learnedFoods(
        tested: [learnedTest(learnedOnion, TestOutcome.better, daysAgo: 61)],
      );
      expect(
        learnedPick(learnedInsights(noticed: [onion, garlic]), old),
        NoticedPick(onion),
      );
    });
  });

  test('quietBadge: the tolerated outcome, none otherwise', () {
    final onion = learnedNoticed('Zwiebel');
    expect(
      quietBadge(
        onion,
        learnedFoods(
          tested: [learnedTest(learnedFructans, TestOutcome.better)],
        ),
      ),
      'getestet: kein Problem',
    );
    expect(
      quietBadge(
        onion,
        learnedFoods(
          tested: [learnedTest(learnedOnion, TestOutcome.noDifference)],
        ),
      ),
      'getestet: kein klarer Unterschied',
    );
    expect(
      quietBadge(
        onion,
        learnedFoods(tested: [learnedTest(learnedOnion, TestOutcome.worse)]),
      ),
      isNull,
    );
  });

  test('firstWhere keeps each part in order', () {
    expect(firstWhere([1, 2, 3, 4, 5], (i) => i.isEven), [2, 4, 1, 3, 5]);
  });
}
