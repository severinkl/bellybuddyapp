import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/services/home_widget/home_widget_data.dart';
import 'package:flutter_test/flutter_test.dart';

BuddyStatus _status({required int streak, required bool todayCounted}) =>
    BuddyStatus(
      state: const BuddyState(),
      hasRow: true,
      streak: streak,
      todayCounted: todayCounted,
    );

void main() {
  final today = DateTime(2026, 12, 2);

  group('HomeWidgetData.from', () {
    test('signed out: no streak, no day', () {
      final d = HomeWidgetData.from(null, today);
      expect(d.streak, 0);
      expect(d.countedDay, isNull);
    });

    test('counted today: today', () {
      final d = HomeWidgetData.from(
        _status(streak: 4, todayCounted: true),
        today,
      );
      expect(d.streak, 4);
      expect(d.countedDay, today);
    });

    test('running streak not yet counted today ends yesterday', () {
      final d = HomeWidgetData.from(
        _status(streak: 3, todayCounted: false),
        today,
      );
      expect(d.countedDay, DateTime(2026, 12, 1));
    });

    test('no streak, nothing today: no day', () {
      final d = HomeWidgetData.from(
        _status(streak: 0, todayCounted: false),
        today,
      );
      expect(d.countedDay, isNull);
    });

    test('toStore writes the keys the native widgets read', () {
      final d = HomeWidgetData(streak: 5, countedDay: today);
      expect(d.toStore(), {
        'streak': 5,
        'countedDay': '2026-12-02',
        'awakeFrom': 600,
        'nightFrom': 1320,
      });
      expect(
        const HomeWidgetData(streak: 0, countedDay: null).toStore(),
        containsPair('countedDay', ''),
      );
    });
  });

  group('rules at render time', () {
    final counted = HomeWidgetData(streak: 6, countedDay: today);
    final yesterday = HomeWidgetData(
      streak: 6,
      countedDay: DateTime(2026, 12, 1),
    );
    final stale = HomeWidgetData(streak: 6, countedDay: DateTime(2026, 11, 29));

    test('lit only when counted today', () {
      expect(widgetLitAt(counted, DateTime(2026, 12, 2, 12)), isTrue);
      expect(widgetLitAt(yesterday, DateTime(2026, 12, 2, 12)), isFalse);
      expect(widgetLitAt(counted, DateTime(2026, 12, 3, 0, 1)), isFalse);
    });

    test('streak kept through today, gone once a day was missed', () {
      expect(widgetStreakAt(counted, DateTime(2026, 12, 2, 12)), 6);
      expect(widgetStreakAt(yesterday, DateTime(2026, 12, 2, 12)), 6);
      expect(widgetStreakAt(counted, DateTime(2026, 12, 3, 23)), 6);
      expect(widgetStreakAt(stale, DateTime(2026, 12, 2, 12)), 0);
      expect(
        widgetStreakAt(
          const HomeWidgetData(streak: 0, countedDay: null),
          DateTime(2026, 12, 2, 12),
        ),
        0,
      );
    });

    test('buddy: content when lit, asleep at night, hungry by day', () {
      expect(
        widgetBuddyAt(counted, DateTime(2026, 12, 2, 23)),
        WidgetBuddy.content,
      );
      expect(
        widgetBuddyAt(yesterday, DateTime(2026, 12, 2, 9, 59)),
        WidgetBuddy.asleep,
      );
      expect(
        widgetBuddyAt(yesterday, DateTime(2026, 12, 2, 10)),
        WidgetBuddy.hungry,
      );
      expect(
        widgetBuddyAt(yesterday, DateTime(2026, 12, 2, 21, 59)),
        WidgetBuddy.hungry,
      );
      expect(
        widgetBuddyAt(yesterday, DateTime(2026, 12, 2, 22)),
        WidgetBuddy.asleep,
      );
    });
  });
}
