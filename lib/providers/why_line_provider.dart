import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/alternative_choice.dart';
import '../models/pattern_stats.dart';
import '../services/learned/why_line.dart';
import '../services/recipes/recipe_fit.dart';
import '../utils/food_words.dart';
import '../utils/settled_value.dart';
import 'alternative_choices_provider.dart';
import 'learned_record_provider.dart';
import 'patterns_access_provider.dart';
import 'recipe_collection_provider.dart';

/// The names of the „Passt für mich" alternatives, each once, newest
/// first; empty while the choices load or failed.
final fitAlternativeNamesProvider = Provider<List<String>>((ref) {
  final choices = ref.watch(alternativeChoicesProvider).value ?? const [];
  return {
    for (final c in choices)
      if (c.kind == AlternativeChoiceKind.fits) c.replacementName,
  }.toList();
});

/// The foods that stand out for the user: the shown „Fällt mir auf" items
/// (settled, unlocked insights; only the taste while the Muster are
/// locked, [shownInsightsProvider]) and the strong or noticed ingredients
/// of the pattern stats (none while locked, [shownPatternStatsProvider]);
/// none a tolerated test quiets. The same sources as [recipeLearnedProvider].
final _standingOutProvider = Provider<List<FoodName>>((ref) {
  final insights = ref.watch(shownInsightsProvider);
  final stats = ref.watch(shownPatternStatsProvider)?.currentValue;
  final learned = ref.watch(learnedFoodsProvider);
  final names = [
    if (insights != null && insights.unlocked && insights.showNoticed)
      for (final n in insights.noticed) n.name,
    for (final i in stats?.ingredients ?? const <StatItem>[])
      if (i.level == StatLevel.strong || i.level == StatLevel.noticed) i.name,
  ];
  return [
    for (final n in names)
      if (!learned.quiet(n)) FoodName(n),
  ];
});

/// [alternativeWhy] for an Alternativen ingredient by name: on the avoid
/// list, standing out, or under one of the profile's intolerances (by its
/// catalogue FODMAP groups).
final alternativeWhyProvider = Provider<String? Function(String ingredient)>((
  ref,
) {
  final learned = ref.watch(learnedFoodsProvider);
  final standingOut = ref.watch(_standingOutProvider);
  final intolerances = ref.watch(userIntolerancesProvider);
  return (ingredient) {
    final food = FoodName(ingredient);
    return alternativeWhy(
      ingredient: ingredient,
      avoidedAs: learned.avoidEntryOf(ingredient)?.subject.name,
      noticed: standingOut.any(food.isSame),
      intolerance: intolerances.coveringGroups(learned.groupsOf(ingredient)),
    );
  };
});

/// [recipeWhy] with the user's „Passt für mich" alternatives.
final recipeWhyProvider = Provider<String? Function(RecipeFit fit)>((ref) {
  final fitsNames = ref.watch(fitAlternativeNamesProvider);
  return (fit) => recipeWhy(fit, fitsNames: fitsNames);
});
