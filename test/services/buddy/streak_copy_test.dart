import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/services/buddy/streak_copy.dart';

void main() {
  test('headline', () {
    expect(StreakCopy.headline(1), 'Tag 1!');
    expect(StreakCopy.headline(5), '5 Tage am Stück!');
    expect(StreakCopy.continueLabel, 'Weiter so!');
  });

  test('every pool has at least 10 lines', () {
    for (final pool in StreakCopy.pools) {
      expect(pool.length, greaterThanOrEqualTo(10));
    }
  });

  test('never about body or weight', () {
    for (final line in StreakCopy.pools.expand((p) => p)) {
      for (final word in ['gewicht', 'dick', 'kalorien', 'abnehm', 'figur']) {
        expect(line.toLowerCase(), isNot(contains(word)), reason: line);
      }
    }
  });

  test('picks the pool by day, calm over all', () {
    expect(StreakCopy.poolFor(1), StreakCopy.first);
    expect(StreakCopy.poolFor(2), StreakCopy.early);
    expect(StreakCopy.poolFor(6), StreakCopy.early);
    expect(StreakCopy.poolFor(7), StreakCopy.milestone);
    expect(StreakCopy.poolFor(8), StreakCopy.long);
    expect(StreakCopy.poolFor(21), StreakCopy.milestone);
    for (var seed = 0; seed < 20; seed++) {
      final line = StreakCopy.celebrationLine(
        5,
        name: 'Bubu',
        rnd: Random(seed),
        calm: true,
      );
      expect(
        StreakCopy.calm.map(
          (l) => l.replaceAll('{streak}', '5').replaceAll('{name}', 'Bubu'),
        ),
        contains(line),
      );
    }
  });

  test('fills name and day', () {
    for (var seed = 0; seed < 30; seed++) {
      final line = StreakCopy.celebrationLine(
        5,
        name: 'Bubu',
        rnd: Random(seed),
      );
      expect(line, isNot(contains('{')));
    }
  });

  test('„Eine Woche!" only on day 7', () {
    for (var seed = 0; seed < 200; seed++) {
      for (final day in [14, 21, 70]) {
        final line = StreakCopy.celebrationLine(
          day,
          name: 'Bubu',
          rnd: Random(seed),
        );
        expect(line, isNot(startsWith(StreakCopy.firstWeekOnly)));
      }
    }
    final day7 = {
      for (var seed = 0; seed < 200; seed++)
        StreakCopy.celebrationLine(7, name: 'Bubu', rnd: Random(seed)),
    };
    expect(day7.any((l) => l.startsWith(StreakCopy.firstWeekOnly)), isTrue);
  });

  test('the streak-lost words', () {
    expect(StreakCopy.lostHeadline(12), 'Unser 12-Tage-Streak ist weg.');
    expect(StreakCopy.record(12), 'Rekord bleibt: 12 Tage');
    expect(
      StreakCopy.lostLine,
      'Egal – dein Bauch geht vor. Ich bin nicht beleidigt. Okay, ein bisschen.',
    );
    expect(StreakCopy.restartLabel, 'Neuer Anlauf');
  });
}
