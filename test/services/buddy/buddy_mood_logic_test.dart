import 'dart:math';

import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/services/buddy/buddy_copy.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/services/buddy/daily_care.dart';
import 'package:belly_buddy/utils/gut_feeling_rating.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

GutFeelingEntry _gut(int v) =>
    testGutFeelingEntry(bloating: v, gas: v, cramps: v, fullness: v);

void main() {
  DateTime at(int h, [int m = 0]) => DateTime(2026, 11, 22, h, m);

  group('deriveBuddyMood', () {
    test('nothing today: sleepy until 10:00, then hungry', () {
      expect(
        deriveBuddyMood(const CareLog(), at(9, 59), hardDay: false),
        BuddyMood.sleepy,
      );
      expect(
        deriveBuddyMood(const CareLog(), at(10), hardDay: false),
        BuddyMood.hungry,
      );
    });

    test('every meter at 70 % or more -> energetic', () {
      final log = CareLog(
        lastMealAt: at(13, 30),
        lastDrinkAt: at(13, 30),
        lastGutFeelingAt: at(8),
      );
      expect(deriveBuddyMood(log, at(14), hardDay: false), BuddyMood.energetic);
    });

    test('the lowest at 35 % or more -> happy; under it by day -> hungry, '
        'late -> sleepy', () {
      final log = CareLog(
        lastMealAt: at(13),
        lastDrinkAt: at(12),
        lastGutFeelingAt: at(8),
      );
      expect(deriveBuddyMood(log, at(14), hardDay: false), BuddyMood.happy);

      final thirsty = CareLog(
        lastMealAt: at(13),
        lastDrinkAt: at(10),
        lastGutFeelingAt: at(8),
      );
      expect(
        deriveBuddyMood(thirsty, at(14), hardDay: false),
        BuddyMood.hungry,
      );
      expect(
        deriveBuddyMood(thirsty, at(22, 30), hardDay: false),
        BuddyMood.sleepy,
      );
    });

    test('only Klo this morning -> still sleepy', () {
      expect(
        deriveBuddyMood(CareLog(lastToiletAt: at(7)), at(8), hardDay: false),
        BuddyMood.sleepy,
      );
    });

    test("yesterday's late drink still counts", () {
      final log = CareLog(
        lastDrinkAt: DateTime(2026, 11, 21, 21, 30),
        lastMealAt: at(7),
        lastGutFeelingAt: at(7, 15),
      );
      expect(
        deriveBuddyMood(log, at(7, 30), hardDay: false),
        BuddyMood.energetic,
      );
    });
  });

  group('the Buddy on a hard day', () {
    final full = CareLog(
      lastMealAt: at(13, 30),
      lastDrinkAt: at(13, 30),
      lastGutFeelingAt: at(8),
    );

    test('every meter full and a hard day -> empathetic, not energetic', () {
      expect(
        deriveBuddyMood(full, at(14), hardDay: true),
        BuddyMood.empathetic,
      );
      expect(
        deriveBuddyMood(full, at(14), hardDay: false),
        BuddyMood.energetic,
      );
    });

    test('a low meter on a hard day -> empathetic, never hungry', () {
      final thirsty = CareLog(lastMealAt: at(13), lastDrinkAt: at(10));
      expect(
        deriveBuddyMood(thirsty, at(14), hardDay: true),
        BuddyMood.empathetic,
      );
    });

    test('CareNow: a bad gut level or a hard Klo today counts, '
        "yesterday's 23:59 does not", () {
      final bad = testGutFeelingEntry(
        bloating: 5,
        gas: 5,
        cramps: 5,
        fullness: 5,
      );
      expect(sentimentForGutFeeling(bad), LogSentiment.bad);
      expect(
        CareNow.at(CareLog(hardAt: at(9)), at(14)).mood,
        BuddyMood.empathetic,
      );
      expect(
        CareNow.at(
          CareLog(
            lastMealAt: at(13, 30),
            lastDrinkAt: at(13, 30),
            lastGutFeelingAt: at(8),
            hardAt: DateTime(2026, 11, 21, 23, 59),
          ),
          at(14),
        ).mood,
        BuddyMood.energetic,
      );
    });

    test('CareLog.fromEntries takes a schlecht gut feeling and a hard Klo '
        'of the loaded day, not a neutral one', () {
      CareLog from(EntriesState s) =>
          CareLog.fromEntries(s, at(0), now: at(14));
      final badGut = testGutFeelingEntry(
        bloating: 5,
        gas: 5,
        cramps: 5,
        fullness: 5,
        trackedAt: at(9),
      );
      expect(from(EntriesState(gutFeelings: [badGut])).hardAt, at(9));
      expect(
        from(
          EntriesState(
            toiletEntries: [testToiletEntry(stoolType: 5, trackedAt: at(11))],
          ),
        ).hardAt,
        at(11),
      );
      expect(
        from(
          EntriesState(
            toiletEntries: [testToiletEntry(stoolType: 3, trackedAt: at(11))],
          ),
        ).hardAt,
        isNull,
      );
    });
  });

  group('the Buddy after a „mittel" Bauchgefühl (calm)', () {
    final full = CareLog(
      lastMealAt: at(13, 30),
      lastDrinkAt: at(13, 30),
      lastGutFeelingAt: at(8),
    );

    test('content or full of energy -> calm (zen), never cheering', () {
      expect(
        deriveBuddyMood(full, at(14), hardDay: false, calm: true),
        BuddyMood.zen,
      );
      final content = CareLog(
        lastMealAt: at(13),
        lastDrinkAt: at(12),
        lastGutFeelingAt: at(8),
      );
      expect(
        deriveBuddyMood(content, at(14), hardDay: false, calm: true),
        BuddyMood.zen,
      );
    });

    test('a low meter still asks (hungry by day, sleepy late); a hard day '
        'stays empathetic', () {
      final thirsty = CareLog(
        lastMealAt: at(13),
        lastDrinkAt: at(10),
        lastGutFeelingAt: at(8),
      );
      expect(
        deriveBuddyMood(thirsty, at(14), hardDay: false, calm: true),
        BuddyMood.hungry,
      );
      expect(
        deriveBuddyMood(thirsty, at(22, 30), hardDay: false, calm: true),
        BuddyMood.sleepy,
      );
      expect(
        deriveBuddyMood(full, at(14), hardDay: true, calm: true),
        BuddyMood.empathetic,
      );
    });

    test('CareNow: while today\'s latest Bauchgefühl is „mittel"', () {
      CareLog withLevel(GutFeelingRatingLevel level) => CareLog(
        lastMealAt: at(13, 30),
        lastDrinkAt: at(13, 30),
        lastGutFeelingAt: at(13),
        lastGutFeelingLevel: level,
      );
      expect(
        CareNow.at(withLevel(GutFeelingRatingLevel.mittel), at(14)).mood,
        BuddyMood.zen,
      );
      expect(
        CareNow.at(withLevel(GutFeelingRatingLevel.gut), at(14)).mood,
        BuddyMood.energetic,
      );
      // A medium symptom (3 of 5) makes the entry „mittel".
      expect(
        CareLog.fromEntries(
          EntriesState(
            gutFeelings: [testGutFeelingEntry(bloating: 3, trackedAt: at(13))],
          ),
          at(0),
          now: at(14),
        ).lastGutFeelingLevel,
        GutFeelingRatingLevel.mittel,
      );
    });

    test('a „mittel" Bauchgefühl of yesterday, before the new day loads, '
        'calms nothing after midnight', () {
      CareLog log({required DateTime fedAt}) => CareLog(
        lastMealAt: fedAt,
        lastDrinkAt: fedAt,
        lastGutFeelingAt: DateTime(2026, 11, 21, 23, 45),
        lastGutFeelingLevel: GutFeelingRatingLevel.mittel,
      );
      final evening = DateTime(2026, 11, 21, 23, 50);
      expect(CareNow.at(log(fedAt: evening), evening).mood, BuddyMood.zen);
      expect(
        CareNow.at(log(fedAt: at(0, 20)), at(0, 30)).mood,
        BuddyMood.energetic,
      );
    });

    test('his calm lines never say all is well', () {
      for (final line in BuddyCopy.mood[BuddyMood.zen]!) {
        expect(
          line,
          isNot(
            matches(
              RegExp('alles gut|glücklich|richtig gut', caseSensitive: false),
            ),
          ),
        );
      }
    });
  });

  group('careNeedOf', () {
    test('each entry kind fills its need', () {
      expect(careNeedOf(EntryKind.meal), CareNeed.food);
      expect(careNeedOf(EntryKind.drink), CareNeed.drink);
      expect(careNeedOf(EntryKind.gutFeeling), CareNeed.gutFeeling);
      expect(careNeedOf(EntryKind.toilet), CareNeed.toilet);
    });
  });

  group('sentiment', () {
    test('gut feeling levels', () {
      expect(sentimentForGutFeeling(_gut(1)), LogSentiment.good);
      expect(sentimentForGutFeeling(_gut(2)), LogSentiment.good);
      expect(sentimentForGutFeeling(_gut(3)), LogSentiment.neutral);
      expect(sentimentForGutFeeling(_gut(5)), LogSentiment.bad);
    });

    test('gut feeling follows the worst symptom, not the average', () {
      final hardDay = testGutFeelingEntry(
        bloating: 1,
        gas: 1,
        cramps: 5,
        fullness: 5,
      );
      expect(sentimentForGutFeeling(hardDay), LogSentiment.bad);
      final reaction = reactionFor(
        EntryKind.gutFeeling,
        sentimentForGutFeeling(hardDay),
        name: 'Bubu',
        rnd: Random(1),
      );
      expect(reaction.action, BuddyAction.hug);
      expect(reaction.moodAfter, BuddyMood.empathetic);

      expect(
        sentimentForGutFeeling(
          testGutFeelingEntry(bloating: 3, gas: 1, cramps: 1, fullness: 1),
        ),
        LogSentiment.neutral,
      );
    });

    test('a bad mood alone keeps the gut feeling good', () {
      final calmGut = testGutFeelingEntry(
        bloating: 1,
        gas: 1,
        cramps: 1,
        fullness: 1,
      ).copyWith(stress: 5, happiness: 5, energy: 5, focus: 5, bodyFeel: 5);
      expect(sentimentForGutFeeling(calmGut), LogSentiment.good);
    });

    test('stool types 1-5', () {
      LogSentiment s(int t) =>
          sentimentForToilet(testToiletEntry(stoolType: t));
      expect(s(1), LogSentiment.bad);
      expect(s(2), LogSentiment.neutral);
      expect(s(3), LogSentiment.good);
      expect(s(4), LogSentiment.neutral);
      expect(s(5), LogSentiment.bad);
    });
  });

  group('reactionFor', () {
    final rnd = Random(1);
    BuddyReaction r(EntryKind k, LogSentiment s) =>
        reactionFor(k, s, name: 'Bubu', rnd: rnd);

    test('every kind x sentiment has a non-empty line', () {
      for (final k in EntryKind.values) {
        for (final s in LogSentiment.values) {
          final reaction = r(k, s);
          expect(reaction.line, isNotEmpty);
          expect(reaction.line, isNot(contains('{')));
        }
      }
    });

    test('a meal: he eats, then is in love, with a line of the meal pool', () {
      final meal = r(EntryKind.meal, LogSentiment.good);
      expect(meal.action, BuddyAction.eat);
      expect(meal.moodAfter, BuddyMood.inLove);
      expect(
        BuddyCopy.meal.map((l) => BuddyCopy.fill(l, name: 'Bubu')),
        contains(meal.line),
      );
    });

    test('actions', () {
      expect(r(EntryKind.meal, LogSentiment.bad).action, BuddyAction.eat);
      expect(r(EntryKind.drink, LogSentiment.good).action, BuddyAction.drink);
      expect(r(EntryKind.toilet, LogSentiment.good).action, BuddyAction.relief);
      expect(
        r(EntryKind.toilet, LogSentiment.neutral).action,
        BuddyAction.relief,
      );
      final tb = r(EntryKind.toilet, LogSentiment.bad);
      expect(tb.action, BuddyAction.hug);
      expect(tb.moodAfter, BuddyMood.empathetic);
      expect(
        r(EntryKind.gutFeeling, LogSentiment.good).action,
        BuddyAction.celebrate,
      );
      expect(
        r(EntryKind.gutFeeling, LogSentiment.neutral).action,
        BuddyAction.nodYes,
      );
      final gb = r(EntryKind.gutFeeling, LogSentiment.bad);
      expect(gb.action, BuddyAction.hug);
      expect(gb.moodAfter, BuddyMood.empathetic);
    });
  });

  group('moodLine', () {
    test('every mood has a line without leftover placeholders', () {
      for (final m in BuddyCopy.mood.keys) {
        for (var i = 0; i < 20; i++) {
          final line = moodLine(
            m,
            name: 'Bubu',
            streak: 4,
            now: at(9),
            rnd: Random(i),
          );
          expect(line, isNotEmpty);
          expect(line, isNot(contains('{')));
        }
      }
    });

    test('quotes the streak only from 2 days on', () {
      Set<String> lines(BuddyMood m, int streak) => {
        for (var i = 0; i < 40; i++)
          moodLine(
            m,
            name: 'Bubu',
            streak: streak,
            now: at(14),
            rnd: Random(i),
          ),
      };
      for (final m in [BuddyMood.happy, BuddyMood.energetic]) {
        for (final streak in [0, 1]) {
          final pool = lines(m, streak);
          expect(pool, isNotEmpty);
          expect(pool.any((l) => l.contains('$streak Tage')), isFalse);
        }
        expect(lines(m, 2).any((l) => l.contains('2 Tage')), isTrue);
      }
    });

    test('sleepy splits morning and night lines', () {
      Set<String> lines(DateTime now) => {
        for (var i = 0; i < 40; i++)
          moodLine(
            BuddyMood.sleepy,
            name: 'Bubu',
            streak: 1,
            now: now,
            rnd: Random(i),
          ),
      };
      final morning = lines(at(8));
      final night = lines(at(23));
      expect(morning.any((l) => l.contains('Guten Morgen')), isTrue);
      expect(morning.any((l) => l.contains('Gute Nacht')), isFalse);
      expect(night.any((l) => l.contains('Gute Nacht')), isTrue);
      expect(night.any((l) => l.contains('Guten Morgen')), isFalse);
      expect(night.every((l) => !l.contains('{')), isTrue);
      expect(lines(at(2)).any((l) => l.contains('Guten Morgen')), isFalse);
      expect(lines(at(2)).any((l) => l.contains('Gute Nacht')), isTrue);
      expect(lines(at(5)).any((l) => l.contains('Guten Morgen')), isTrue);
    });
  });
}
