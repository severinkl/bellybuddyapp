import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/fodmap_flags.dart';
import 'package:belly_buddy/models/recipe.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/services/learned/why_line.dart';
import 'package:belly_buddy/services/recipes/recipe_fit.dart';
import 'package:belly_buddy/services/recipes/recipe_learned.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/learned_fixtures.dart';

final _rules = testIntoleranceRules();

final _reis = testLine('Reis');
final _haferdrink = testLine('Haferdrink');
final _zwiebel = testLine(
  'Zwiebel',
  fodmaps: const FodmapFlags(fructans: true),
);
final _quark = testLine('Quark', fodmaps: const FodmapFlags(lactose: true));

RecipeFit _fit(
  List<RecipeIngredient> lines, {
  List<String> intolerances = const [],
  List<TestSubject> avoided = const [],
  String? diet,
  Set<String> dietTags = const {'vegan', 'vegetarisch'},
}) => UserIntolerances(_rules, intolerances).fit(
  testRecipe(ingredients: lines, dietTags: dietTags),
  diet: diet,
  learned: RecipeLearned.of(
    learnedFoods(avoided: [for (final s in avoided) learnedAvoid(s)]),
  ),
);

void main() {
  group('alternativeWhy: avoided > noticed > intolerance', () {
    test('avoided wins over everything', () {
      expect(
        alternativeWhy(
          ingredient: 'Zwiebel',
          avoided: true,
          noticed: true,
          intolerance: 'Fructane',
        ),
        'Weil du Zwiebel meidest',
      );
    });

    test('noticed before an intolerance', () {
      expect(
        alternativeWhy(
          ingredient: 'Zwiebel',
          avoided: false,
          noticed: true,
          intolerance: 'Fructane',
        ),
        'Weil Zwiebel bei dir auffällt',
      );
    });

    test('an intolerance names what the user stated, not the food', () {
      expect(
        alternativeWhy(
          ingredient: 'Quark',
          avoided: false,
          noticed: false,
          intolerance: 'Laktose',
        ),
        'Weil du Laktose angegeben hast',
      );
    });

    test('nothing holds: no line', () {
      expect(
        alternativeWhy(ingredient: 'Reis', avoided: false, noticed: false),
        isNull,
      );
    });
  });

  group('recipeWhy', () {
    test('a „Passt für mich" alternative in it comes first', () {
      expect(
        recipeWhy(
          _fit([_reis, _haferdrink], avoided: [learnedOnion]),
          fitsNames: ['Haferdrink'],
        ),
        'Weil Haferdrink bei dir gut ankam',
      );
    });

    test('else „Ohne …" for an avoided food it is without', () {
      expect(
        recipeWhy(_fit([_reis], avoided: [learnedOnion]), fitsNames: []),
        'Ohne Zwiebel, das du meidest',
      );
    });

    test('an avoided group reads „die du meidest"', () {
      expect(
        recipeWhy(_fit([_reis], avoided: [learnedFructans]), fitsNames: []),
        'Ohne Fruktane, die du meidest',
      );
    });

    test('never for a recipe with an avoided line', () {
      expect(
        recipeWhy(
          _fit([_zwiebel, _haferdrink], avoided: [learnedOnion]),
          fitsNames: ['Haferdrink'],
        ),
        isNull,
      );
    });

    test('never for a recipe with a line against an intolerance', () {
      expect(
        recipeWhy(
          _fit([_quark, _haferdrink], intolerances: ['Laktose']),
          fitsNames: ['Haferdrink'],
        ),
        isNull,
      );
    });

    test('never against the diet', () {
      expect(
        recipeWhy(
          _fit([_haferdrink], diet: 'vegan', dietTags: const {}),
          fitsNames: ['Haferdrink'],
        ),
        isNull,
      );
    });

    test('nothing learned: no line', () {
      expect(recipeWhy(_fit([_reis]), fitsNames: []), isNull);
    });
  });
}
