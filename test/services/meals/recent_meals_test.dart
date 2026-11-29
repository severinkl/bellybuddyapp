import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/services/meals/recent_meals.dart';
import 'package:belly_buddy/services/reminder_copy.dart';

int _id = 0;

MealEntry _meal(String title, DateTime at, [List<String>? ingredients]) =>
    MealEntry(
      id: 'm${_id++}',
      trackedAt: at,
      title: title,
      ingredients: ingredients ?? ['Reis'],
    );

void main() {
  // A Friday at 12:30: the midday slot.
  final now = DateTime(2026, 11, 27, 12, 30);
  DateTime daysAgo(int d, int hour) =>
      DateTime(now.year, now.month, now.day - d, hour);

  group('slots (the reminders\' timeSlotForHour, spec §8 bounds)', () {
    test('a meal at 10:59 is morning, at 11:00 midday', () {
      final at11 = DateTime(2026, 11, 27, 11);
      final ranked = rankRecentMeals([
        _meal('Frühstück', DateTime(2026, 11, 26, 10, 59)),
        _meal('Mittag', DateTime(2026, 11, 25, 11)),
      ], at11);
      expect(ranked.map((m) => (m.title, m.slotCount)), [
        ('Mittag', 1),
        ('Frühstück', 0),
      ]);
      expect(timeSlotForHour(10), TimeSlot.morning);
      expect(timeSlotForHour(16), TimeSlot.midday);
      expect(timeSlotForHour(17), TimeSlot.evening);
    });
  });

  group('rankRecentMeals', () {
    test('how often in now\'s slot beats recency', () {
      final ranked = rankRecentMeals([
        _meal('Pizza', daysAgo(0, 19)), // newest, evening
        _meal('Bowl', daysAgo(1, 12)),
        _meal('Bowl', daysAgo(2, 13)),
        _meal('Suppe', daysAgo(1, 11)),
      ], now);
      expect(ranked.map((m) => m.title), ['Bowl', 'Suppe', 'Pizza']);
      expect(ranked.first.slotCount, 2);
      expect(ranked.last.slotCount, 0);
    });

    test('a tie in the slot goes to the one eaten last', () {
      final ranked = rankRecentMeals([
        _meal('Alt', daysAgo(5, 12)),
        _meal('Neu', daysAgo(1, 12)),
      ], now);
      expect(ranked.map((m) => m.title), ['Neu', 'Alt']);
    });

    test('meals are distinct by title (any case) and ingredient set', () {
      final ranked = rankRecentMeals([
        _meal('Bowl', daysAgo(1, 12), ['Reis', 'Tofu']),
        _meal('bowl ', daysAgo(2, 12), ['tofu', 'Reis']),
        _meal('Bowl', daysAgo(3, 12), ['Reis', 'Huhn']),
      ], now);
      expect(ranked, hasLength(2));
      // The newest of a kind names it.
      expect(ranked.first.title, 'Bowl');
      expect(ranked.first.ingredients, ['Reis', 'Tofu']);
      expect(ranked.first.slotCount, 2);
      expect(ranked.last.ingredients, ['Reis', 'Huhn']);
    });

    test('at most max (3 by default)', () {
      final meals = [for (var i = 0; i < 5; i++) _meal('M$i', daysAgo(i, 12))];
      expect(rankRecentMeals(meals, now), hasLength(3));
      expect(rankRecentMeals(meals, now, max: 4), hasLength(4));
    });

    test('only the last 14 days count; meals without ingredients are left '
        'out', () {
      final ranked = rankRecentMeals([
        _meal('Alt', daysAgo(15, 12)),
        _meal('Leer', daysAgo(1, 12), const []),
        _meal('Bowl', daysAgo(13, 12)),
      ], now);
      expect(ranked.map((m) => m.title), ['Bowl']);
    });

    test('usual from 3 times in the slot', () {
      final ranked = rankRecentMeals([
        for (var d = 1; d <= 3; d++) _meal('Bowl', daysAgo(d, 12)),
        _meal('Suppe', daysAgo(1, 13)),
        _meal('Suppe', daysAgo(2, 13)),
        _meal('Suppe', daysAgo(3, 19)),
      ], now);
      expect(ranked.first.title, 'Bowl');
      expect(ranked.first.usual, isTrue);
      expect(ranked.last.title, 'Suppe');
      expect(ranked.last.usual, isFalse);
    });

    test('nothing eaten: empty', () {
      expect(rankRecentMeals(const [], now), isEmpty);
    });
  });

  test('RecentMeal.summary names the first three ingredients', () {
    const meal = RecentMeal(
      title: 'Bowl',
      ingredients: ['Reis', 'Tofu', 'Brokkoli', 'Sesam'],
      slotCount: 0,
    );
    expect(meal.summary, 'Reis, Tofu und Brokkoli');
  });
}
