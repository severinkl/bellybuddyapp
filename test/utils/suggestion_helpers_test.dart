import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/models/alternative_choice.dart';
import 'package:belly_buddy/models/ingredient_suggestion_group.dart';
import 'package:belly_buddy/models/replacement_ingredient.dart';
import 'package:belly_buddy/services/alternatives/alternative_ranking.dart';
import 'package:belly_buddy/utils/suggestion_helpers.dart';

IngredientSuggestionGroup _group(
  List<String> names, {
  Set<String> skip = const {},
}) => IngredientSuggestionGroup(
  ingredientId: 'i',
  ingredientName: 'Zwiebel',
  mealCount: 1,
  isNew: false,
  suggestionIds: const ['s'],
  replacements: [
    for (final (i, n) in names.indexed)
      RankedReplacement(
        replacement: ReplacementIngredient(id: 'r$i', name: n),
        verdict: skip.contains(n) ? AlternativeChoiceKind.skip : null,
        tier: 4,
      ),
  ],
);

void main() {
  group('SuggestionHelpers.swapLine', () {
    test('names up to two alternatives', () {
      expect(
        SuggestionHelpers.swapLine(_group(['Schnittlauch', 'Lauchgrün'])),
        'Zwiebel → Schnittlauch, Lauchgrün',
      );
      expect(
        SuggestionHelpers.swapLine(_group(['Schnittlauch'])),
        'Zwiebel → Schnittlauch',
      );
    });

    test('more than two: the first two and „ …"', () {
      expect(
        SuggestionHelpers.swapLine(_group(['A', 'B', 'C'])),
        'Zwiebel → A, B …',
      );
    });

    test('skipped ones are left out; none left: just the ingredient', () {
      expect(
        SuggestionHelpers.swapLine(_group(['A', 'B', 'C'], skip: {'A'})),
        'Zwiebel → B, C',
      );
      expect(SuggestionHelpers.swapLine(_group(['A'], skip: {'A'})), 'Zwiebel');
      expect(SuggestionHelpers.swapLine(_group([])), 'Zwiebel');
    });
  });

  group('SuggestionHelpers.buildGroups', () {
    test('empty input returns empty list', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [],
        replacementsData: [],
        mealsData: [],
      );
      expect(groups, isEmpty);
    });

    test('groups rows by detected_ingredient_id', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch', 'image_url': null},
            'meal_id': 'm1',
            'seen_at': '2026-01-01',
            'helptext': 'help',
          },
          {
            'id': 's2',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch', 'image_url': null},
            'meal_id': 'm2',
            'seen_at': '2026-01-01',
            'helptext': 'help',
          },
        ],
        replacementsData: [],
        mealsData: [],
      );
      expect(groups.length, 1);
      expect(groups.first.suggestionIds, ['s1', 's2']);
      expect(groups.first.mealCount, 2);
    });

    test('counts meals per ingredient', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': 'm1',
            'seen_at': null,
          },
          {
            'id': 's2',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': 'm2',
            'seen_at': null,
          },
        ],
        replacementsData: [],
        mealsData: [],
      );
      expect(groups.first.mealCount, 2);
    });

    test('marks group as isNew when any row has null seen_at', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': 'm1',
            'seen_at': '2026-01-01',
          },
          {
            'id': 's2',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': 'm2',
            'seen_at': null,
          },
        ],
        replacementsData: [],
        mealsData: [],
      );
      expect(groups.first.isNew, true);
    });

    test('isNew is false when all rows have seen_at', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': 'm1',
            'seen_at': '2026-01-01',
          },
        ],
        replacementsData: [],
        mealsData: [],
      );
      expect(groups.first.isNew, false);
    });

    test('deduplicates replacements by ingredient ID', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': null,
            'seen_at': null,
          },
          {
            'id': 's2',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': null,
            'seen_at': null,
          },
        ],
        replacementsData: [
          {
            'suggestion_id': 's1',
            'ingredients': {
              'id': 'r1',
              'name': 'Hafermilch',
              'image_url': null,
            },
          },
          {
            'suggestion_id': 's2',
            'ingredients': {
              'id': 'r1',
              'name': 'Hafermilch',
              'image_url': null,
            },
          },
        ],
        mealsData: [],
      );
      expect(groups.first.replacements.length, 1);
      expect(groups.first.replacements.first.name, 'Hafermilch');
    });

    group('the ingredient\'s image', () {
      List<IngredientSuggestionGroup> build(
        String? ownImage,
        List<(String, String?)> replacements,
      ) => SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Tofu', 'image_url': ownImage},
            'meal_id': null,
            'seen_at': null,
          },
        ],
        replacementsData: [
          for (final (i, (name, url)) in replacements.indexed)
            {
              'suggestion_id': 's1',
              'ingredients': {'id': 'r$i', 'name': name, 'image_url': url},
            },
        ],
        mealsData: [],
      );

      test('is its own when it has one', () {
        final groups = build('https://img/tofu.png', [
          ('Tofu (fest, natur)', 'https://img/tofu-fest.png'),
        ]);
        expect(groups.single.ingredientImageUrl, 'https://img/tofu.png');
      });

      test('without one, is that of the same food in a variety', () {
        final groups = build(null, [
          ('Halloumi', 'https://img/halloumi.png'),
          ('Tofu (fest, natur)', 'https://img/tofu-fest.png'),
        ]);
        expect(groups.single.ingredientImageUrl, 'https://img/tofu-fest.png');
      });

      test('is never that of another food', () {
        final groups = build(null, [
          ('Halloumi', 'https://img/halloumi.png'),
          ('Tofuwurst', 'https://img/tofuwurst.png'),
        ]);
        expect(groups.single.ingredientImageUrl, isNull);
      });
    });

    test('indexes meals by ID', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Milch'},
            'meal_id': 'm1',
            'seen_at': null,
          },
        ],
        replacementsData: [],
        mealsData: [
          {
            'id': 'm1',
            'title': 'Frühstück',
            'tracked_at': '2026-01-01T08:00:00',
            'image_url': null,
          },
        ],
      );
      expect(groups.first.meals.length, 1);
      expect(groups.first.meals.first.title, 'Frühstück');
    });

    test('sorts groups alphabetically by ingredient name', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': 'ing1',
            'ingredients': {'name': 'Zucker'},
            'meal_id': null,
            'seen_at': null,
          },
          {
            'id': 's2',
            'detected_ingredient_id': 'ing2',
            'ingredients': {'name': 'Apfel'},
            'meal_id': null,
            'seen_at': null,
          },
        ],
        replacementsData: [],
        mealsData: [],
      );
      expect(groups[0].ingredientName, 'Apfel');
      expect(groups[1].ingredientName, 'Zucker');
    });

    test('skips rows with null detected_ingredient_id', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          {
            'id': 's1',
            'detected_ingredient_id': null,
            'ingredients': {'name': 'Milch'},
            'meal_id': null,
            'seen_at': null,
          },
        ],
        replacementsData: [],
        mealsData: [],
      );
      expect(groups, isEmpty);
    });
  });

  group('a group whose ingredient row is hidden', () {
    // Row level security can hide the detected ingredient's row: the
    // embedded `ingredients` is then null, but the help text and the meal
    // still say which ingredient it is.
    const tofuHelp =
        'Tofu ist eine tolle Proteinquelle für deine vegetarische Bowl. '
        'Weicher oder Seidentofu kann aber Galakto-Oligosaccharide (GOS) '
        'enthalten. Halloumi ist von Natur aus sehr laktosearm.';

    Map<String, dynamic> hiddenRow({String? helptext, String? mealId}) => {
      'id': 's1',
      'detected_ingredient_id': 'ing-tofu',
      'ingredients': null,
      'meal_id': mealId,
      'seen_at': null,
      'helptext': helptext,
    };

    Map<String, dynamic> meal(List<String> ingredients) => {
      'id': 'm1',
      'title': 'Bowl mit gebratenem Tofu, Gemüse und Wachteleiern',
      'tracked_at': '2026-11-23T12:00:00',
      'image_url': null,
      'ingredients': ingredients,
    };

    test('is named after the meal ingredient its help text is about', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [hiddenRow(helptext: tofuHelp, mealId: 'm1')],
        replacementsData: [],
        mealsData: [
          meal(['Reis', 'Wachteleier', 'Tofu', 'Brokkoli']),
        ],
      );

      expect(groups.single.ingredientName, 'Tofu');
      expect(groups.single.meals.single.ingredients, contains('Tofu'));
    });

    test('an ingredient name inside another word does not count', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          hiddenRow(
            helptext: 'Eiweißreich, aber Knoblauch enthält Fruktane.',
            mealId: 'm1',
          ),
        ],
        replacementsData: [],
        mealsData: [
          meal(['Ei', 'Knoblauch']),
        ],
      );

      expect(groups.single.ingredientName, 'Knoblauch');
    });

    test('the fallback help text names it too', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [
          hiddenRow(
            helptext:
                'Knoblauch enthält Fruktane, was bei empfindlichen Personen '
                'Beschwerden auslösen kann. Probiere sanfte Alternativen!',
          ),
        ],
        replacementsData: [],
        mealsData: [],
      );

      expect(groups.single.ingredientName, 'Knoblauch');
    });

    test('without any hint it is an „Unbekannte Zutat", never „Unbekannt"', () {
      final groups = SuggestionHelpers.buildGroups(
        suggestionData: [hiddenRow()],
        replacementsData: [],
        mealsData: [],
      );

      expect(groups.single.ingredientName, 'Unbekannte Zutat');
    });
  });

  group('SuggestionHelpers.buildGroups ranking', () {
    Map<String, dynamic> suggestion(String id, String createdAt) => {
      'id': id,
      'detected_ingredient_id': 'ing1',
      'ingredients': {'name': 'Milch'},
      'meal_id': null,
      'seen_at': null,
      'created_at': createdAt,
    };
    Map<String, dynamic> replacement(String sid, String id, String name) => {
      'suggestion_id': sid,
      'ingredients': {'id': id, 'name': name, 'image_url': null},
    };

    test('buildGroups ranks each group by meals; rerankGroups with the '
        'verdicts', () {
      final built = SuggestionHelpers.buildGroups(
        suggestionData: [
          suggestion('s2', '2026-11-12T09:00:00+00:00'),
          suggestion('s1', '2026-11-05T09:00:00+00:00'),
        ],
        replacementsData: [
          replacement('s1', 'r1', 'Mandelmilch'),
          replacement('s1', 'r2', 'Reismilch'),
          replacement('s2', 'r3', 'Hafermilch'),
          replacement('s2', 'r4', 'Laktosefreie Milch'),
        ],
        mealsData: [],
        // Eaten after the first suggestion (05.11.), before the second.
        recentMeals: [
          (trackedAt: DateTime(2026, 11, 8, 12), ingredients: ['Reismilch']),
        ],
      );
      final groups = rerankGroups(built, [
        AlternativeChoice(
          id: 'c1',
          ingredientId: 'ing1',
          ingredientName: 'Milch',
          replacementId: 'r1',
          replacementName: 'Mandelmilch',
          kind: AlternativeChoiceKind.skip,
          createdAt: DateTime.utc(2026, 11, 6),
          chosenAt: DateTime.utc(2026, 11, 6),
        ),
        AlternativeChoice(
          id: 'c2',
          ingredientId: 'ing1',
          ingredientName: 'Milch',
          replacementId: 'r3',
          replacementName: 'Hafermilch',
          kind: AlternativeChoiceKind.fits,
          createdAt: DateTime.utc(2026, 11, 13),
          chosenAt: DateTime.utc(2026, 11, 13),
        ),
        // Another pairing: no verdict for this group.
        AlternativeChoice(
          id: 'c3',
          ingredientId: 'ing2',
          ingredientName: 'Sahne',
          replacementId: 'r2',
          replacementName: 'Reismilch',
          kind: AlternativeChoiceKind.fits,
          createdAt: DateTime.utc(2026, 11, 13),
          chosenAt: DateTime.utc(2026, 11, 13),
        ),
      ]);

      final ranked = groups.single.replacements;
      expect([for (final r in ranked) r.id], ['r3', 'r2', 'r4', 'r1']);
      expect([for (final r in ranked) r.tier], [0, 1, 2, 4]);
      expect(ranked[1].eatenAfter, 1);
      expect(
        [for (final r in groups.single.visibleReplacements) r.id],
        ['r3', 'r2', 'r4'],
      );
    });
  });
}
