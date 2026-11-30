import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/providers/patterns_access_provider.dart';
import 'package:belly_buddy/providers/recipe_collection_provider.dart';
import 'package:belly_buddy/providers/why_line_provider.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';
import 'package:belly_buddy/services/recipes/recipe_fit.dart';

import '../helpers/fixtures.dart';
import '../helpers/learned_fixtures.dart';

class _FixedInsights extends InsightsNotifier {
  _FixedInsights(this.value);

  final Insights value;

  @override
  Future<Insights> build() async => value;
}

class _NoStats extends PatternStatsNotifier {
  @override
  Future<PatternStats?> build() async => null;
}

Future<String? Function(String)> _whyOf({
  required LearnedFoods learned,
  List<String> intolerances = const [],
  List<Noticed> noticed = const [],
  bool patternsLocked = false,
}) async {
  final container = ProviderContainer(
    overrides: [
      patternsLockedProvider.overrideWithValue(patternsLocked),
      learnedFoodsProvider.overrideWithValue(learned),
      userIntolerancesProvider.overrideWithValue(
        UserIntolerances(testIntoleranceRules(), intolerances),
      ),
      insightsProvider.overrideWith(
        () => _FixedInsights(learnedInsights(noticed: noticed)),
      ),
      patternStatsProvider.overrideWith(_NoStats.new),
    ],
  );
  addTearDown(container.dispose);
  await container.read(insightsProvider.future);
  await container.read(patternStatsProvider.future);
  return container.read(alternativeWhyProvider);
}

void main() {
  test(
    'an intolerance alone never reads as „meidest" (avoid list only)',
    () async {
      // Fructans are covered by the profile's „Fructane": avoided for the
      // ranking, but not on the user's own list.
      final whyOf = await _whyOf(
        learned: learnedFoods(intoleranceGroups: {'fructans'}),
        intolerances: ['Fructane'],
      );
      expect(whyOf('Zwiebel'), 'Weil du Fructane angegeben hast');
    },
  );

  test('on the avoid list: „Weil du … meidest"', () async {
    final whyOf = await _whyOf(
      learned: learnedFoods(avoided: [learnedAvoid(learnedOnion)]),
      noticed: [learnedNoticed('Zwiebel')],
    );
    expect(whyOf('Zwiebel'), 'Weil du Zwiebel meidest');
  });

  test(
    'avoided through its FODMAP group: the group is named, not the food',
    () async {
      final whyOf = await _whyOf(
        learned: learnedFoods(avoided: [learnedAvoid(learnedFructans)]),
      );
      expect(whyOf('Zwiebel'), 'Weil du Fruktane meidest');
    },
  );

  test('a shown „Fällt mir auf" item: „Weil … bei dir auffällt"', () async {
    final whyOf = await _whyOf(
      learned: learnedFoods(),
      noticed: [learnedNoticed('Zwiebel')],
    );
    expect(whyOf('Zwiebeln'), 'Weil Zwiebeln bei dir auffällt');
    expect(whyOf('Reis'), isNull);
  });

  test('Muster locked: only the taste item stands out', () async {
    final whyOf = await _whyOf(
      learned: learnedFoods(),
      noticed: [learnedNoticed('Zwiebel'), learnedNoticed('Knoblauch')],
      patternsLocked: true,
    );
    expect(whyOf('Zwiebel'), 'Weil Zwiebel bei dir auffällt');
    expect(whyOf('Knoblauch'), isNull);
  });
}
