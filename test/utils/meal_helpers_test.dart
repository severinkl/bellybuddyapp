import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/utils/meal_helpers.dart';

void main() {
  group('MealHelpers.mergeAnalysis', () {
    test('typed title survives', () {
      final r = MealHelpers.mergeAnalysis(
        currentTitle: 'Mein Frühstück',
        current: const [],
        aiTitle: 'Analysiertes Gericht',
        aiIngredients: const ['Ei'],
      );
      expect(r.title, 'Mein Frühstück');
    });

    test(
      'a padded default title still takes the AI title; AI names trimmed',
      () {
        final r = MealHelpers.mergeAnalysis(
          currentTitle: ' $kDefaultMealTitle ',
          current: const [],
          aiTitle: 'Analysiertes Gericht',
          aiIngredients: const [' Ei '],
        );
        expect(r.title, 'Analysiertes Gericht');
        expect(r.ingredients, ['Ei']);
      },
    );

    test('default title takes the AI title', () {
      final r = MealHelpers.mergeAnalysis(
        currentTitle: kDefaultMealTitle,
        current: const [],
        aiTitle: 'Analysiertes Gericht',
      );
      expect(r.title, 'Analysiertes Gericht');
    });

    test('default title stays without an AI title', () {
      final r = MealHelpers.mergeAnalysis(
        currentTitle: kDefaultMealTitle,
        current: const [],
      );
      expect(r.title, kDefaultMealTitle);
      expect(r.ingredients, isEmpty);
      expect(r.added, 0);
    });

    test('typed first, AI appended, duplicates by key dropped', () {
      final r = MealHelpers.mergeAnalysis(
        currentTitle: kDefaultMealTitle,
        current: const ['Tomate', 'Käse'],
        aiIngredients: const ['tomate', 'Basilikum'],
      );
      expect(r.ingredients, ['Tomate', 'Käse', 'Basilikum']);
    });

    test('added counts only new ones', () {
      final r = MealHelpers.mergeAnalysis(
        currentTitle: kDefaultMealTitle,
        current: const ['Tomate'],
        aiIngredients: const [' TOMATE ', 'Basilikum', 'basilikum', 'Öl'],
      );
      expect(r.added, 2);
      expect(r.ingredients, ['Tomate', 'Basilikum', 'Öl']);
    });
  });
}
