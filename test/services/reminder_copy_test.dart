import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/services/reminder_copy.dart';

void main() {
  group('timeSlotForHour', () {
    test('maps boundary hours correctly (night wraps into evening)', () {
      expect(timeSlotForHour(0), TimeSlot.evening);
      expect(timeSlotForHour(4), TimeSlot.evening);
      expect(timeSlotForHour(5), TimeSlot.morning);
      expect(timeSlotForHour(10), TimeSlot.morning);
      expect(timeSlotForHour(11), TimeSlot.midday);
      expect(timeSlotForHour(16), TimeSlot.midday);
      expect(timeSlotForHour(17), TimeSlot.evening);
      expect(timeSlotForHour(22), TimeSlot.evening);
      expect(timeSlotForHour(23), TimeSlot.evening);
    });
  });

  group('ReminderCopy.pickMealBody', () {
    test('morning hour returns a line from the morning meal pool', () {
      final body = ReminderCopy.pickMealBody(7, Random(42));
      expect(ReminderCopy.mealPools[TimeSlot.morning]!, contains(body));
    });

    test('midday hour returns a line from the midday meal pool', () {
      final body = ReminderCopy.pickMealBody(13, Random(42));
      expect(ReminderCopy.mealPools[TimeSlot.midday]!, contains(body));
    });

    test('evening hour returns a line from the evening meal pool', () {
      final body = ReminderCopy.pickMealBody(20, Random(42));
      expect(ReminderCopy.mealPools[TimeSlot.evening]!, contains(body));
    });

    test('night hour (23) draws from the evening meal pool', () {
      final body = ReminderCopy.pickMealBody(23, Random(42));
      expect(ReminderCopy.mealPools[TimeSlot.evening]!, contains(body));
    });
  });

  group('previews', () {
    test('a fixed Buddy-voiced line from the real pools, with his name', () {
      final meal = ReminderCopy.previewMealBody(18, 'Bauchi');
      expect(
        meal,
        "🍲 Bauchi hat den Löffel schon gezückt. Was gab's zum Abendessen?",
      );
      expect(ReminderCopy.previewMealBody(18, 'Bauchi'), meal);
    });
  });

  test('says „Abendessen", not the northern „Abendbrot"', () {
    final pools = [ReminderCopy.mealPools, ReminderCopy.buddyMealPools];
    for (final pool in pools) {
      for (final line in pool.values.expand((l) => l)) {
        expect(line, isNot(contains('Abendbrot')));
      }
    }
  });

  group('pool integrity', () {
    test('every meal pool is non-empty', () {
      for (final entry in ReminderCopy.mealPools.entries) {
        expect(
          entry.value,
          isNotEmpty,
          reason: 'meal pool for ${entry.key} is empty',
        );
      }
    });

    test('no meal line appears in more than one slot', () {
      final all = ReminderCopy.mealPools.values.expand((p) => p).toList();
      expect(all.toSet().length, all.length);
    });
  });

  group('Buddy pools', () {
    test('meal: >=4 per slot, name substituted, no placeholders', () {
      for (final slot in TimeSlot.values) {
        expect(
          ReminderCopy.buddyMealPools[slot]!.length,
          greaterThanOrEqualTo(4),
        );
      }
      for (var hour = 0; hour < 24; hour++) {
        for (var seed = 0; seed < 20; seed++) {
          final body = ReminderCopy.pickMealBody(
            hour,
            Random(seed),
            buddyName: 'Pünktchen',
          );
          expect(body, contains('Pünktchen'));
          expect(body, isNot(contains('{')));
          expect(body, isNot(matches(RegExp(r'\d+ Tage'))));
        }
      }
    });

    test('without a name the classic pools are used', () {
      final meal = ReminderCopy.pickMealBody(12, Random(1));
      expect(ReminderCopy.mealPools[TimeSlot.midday], contains(meal));
    });
  });

  group('cheeky pools', () {
    test('every slot has at least 6 lines', () {
      for (final pools in [
        ReminderCopy.mealPools,
        ReminderCopy.buddyMealPools,
      ]) {
        for (final slot in TimeSlot.values) {
          expect(pools[slot]!.length, greaterThanOrEqualTo(6), reason: '$slot');
        }
      }
    });

    test('every body fits 100 characters with a 20-character name', () {
      const name = 'Maximilian Bauchwohl';
      expect(name.length, 20);
      final bodies = [
        for (final pool in ReminderCopy.mealPools.values) ...pool,
        for (final pool in ReminderCopy.buddyMealPools.values)
          for (final line in pool) line.replaceAll('{name}', name),
        ReminderCopy.eveningGutFeeling,
        ReminderCopy.eveningReview,
        ReminderCopy.eveningAhead,
        ReminderCopy.weeklyRecap,
      ];
      for (final body in bodies) {
        expect(body.length, lessThanOrEqualTo(100), reason: body);
      }
    });

    test('no line mentions Gewicht, dick, Kalorien', () {
      final banned = RegExp(r'gewicht|\bdick|kalorie', caseSensitive: false);
      final all = [
        for (final pool in ReminderCopy.mealPools.values) ...pool,
        for (final pool in ReminderCopy.buddyMealPools.values) ...pool,
        ReminderCopy.eveningGutFeeling,
        ReminderCopy.eveningReview,
        ReminderCopy.eveningAhead,
        ReminderCopy.weeklyRecap,
      ];
      for (final line in all) {
        expect(line, isNot(matches(banned)), reason: line);
      }
    });
  });
}
