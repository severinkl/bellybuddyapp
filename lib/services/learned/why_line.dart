import '../../utils/food_words.dart';
import '../recipes/recipe_fit.dart';

/// The „Weil …" lines (spec §9): one per alternative or recipe, saying
/// why it is there, like Wissen's „Weil …".
abstract final class WhyCopy {
  /// [x] is on the avoid list („Meide ich gerade"): the entry's name, a
  /// food or a FODMAP group („Weil du Fruktane meidest").
  static String avoided(String x) => 'Weil du $x meidest';

  /// [x] stands out in the user's entries.
  static String noticed(String x) => 'Weil $x bei dir auffällt';

  /// [x] is one of the profile's intolerances.
  static String intolerance(String x) => 'Weil du $x angegeben hast';

  /// The recipe has [y], a „Passt für mich" alternative.
  static String fits(String y) => 'Weil $y bei dir gut ankam';

  /// The recipe is without [x] (a food or a FODMAP group), which the user
  /// avoids; no article, which would need each food's gender.
  static String without(String x) => 'Ohne $x – meidest du gerade';
}

/// Why the alternatives of [ingredient] are offered, in the spec's order:
/// the user avoids it ([avoidedAs]: the avoid-list entry's name, the food
/// or its FODMAP group), else it stands out ([noticed]), else it falls
/// under the profile intolerance [intolerance] (its name, „Laktose"); null
/// when none holds.
String? alternativeWhy({
  required String ingredient,
  String? avoidedAs,
  required bool noticed,
  String? intolerance,
}) {
  if (avoidedAs != null) return WhyCopy.avoided(avoidedAs);
  if (noticed) return WhyCopy.noticed(ingredient);
  if (intolerance != null) return WhyCopy.intolerance(intolerance);
  return null;
}

/// Why [fit]'s recipe suits the user, or null: never for a recipe with a
/// line the user avoids or doesn't tolerate (kritisch) or one against their
/// diet. First a line that is a „Passt für mich" alternative ([fitsNames],
/// by food: [RecipeIngredient.isFood]) → „Weil Haferdrink bei dir gut
/// ankam"; else, when every line could be judged ([RecipeFit.passtZuMir]),
/// the first avoid-list entry → „Ohne Zwiebel – meidest du gerade".
String? recipeWhy(RecipeFit fit, {required List<String> fitsNames}) {
  if (!fit.checked || fit.kritischCount > 0 || fit.offDiet != null) {
    return null;
  }
  for (final name in fitsNames) {
    final food = FoodName(name);
    for (final line in fit.recipe.ingredients) {
      if (line.isFood(food)) return WhyCopy.fits(name);
    }
  }
  if (!fit.passtZuMir) return null;
  final avoided = fit.learned.avoidList.firstOrNull;
  if (avoided == null) return null;
  return WhyCopy.without(avoided.name);
}
