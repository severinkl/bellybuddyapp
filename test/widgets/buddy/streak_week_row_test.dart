import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/widgets/buddy/streak_flame.dart';
import 'package:belly_buddy/widgets/buddy/streak_week_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/reduce_motion.dart';

Widget _wrap(Widget c) => MaterialApp(
  theme: AppTheme.theme,
  home: Scaffold(
    body: Center(child: SizedBox(width: 360, child: c)),
  ),
);

/// Wednesday, 25 November 2026, mid-afternoon.
final _wednesday = DateTime(2026, 11, 25, 15, 30);

void main() {
  testWidgets('shows Mo–So of the current week with a flame per active day', (
    t,
  ) async {
    await t.pumpWidget(
      _wrap(
        StreakWeekRow(
          activeDays: {
            DateTime(2026, 11, 22), // last week's Sunday: not shown
            DateTime(2026, 11, 23), // Monday
            DateTime(2026, 11, 25, 9), // today, any time of day
          },
          today: _wednesday,
        ),
      ),
    );

    for (final day in ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So']) {
      expect(find.text(day), findsOneWidget);
    }
    expect(find.byType(StreakFlame), findsNWidgets(2));
    expect(t.takeException(), isNull);
  });

  testWidgets('active days show a still flame mark', (t) async {
    await t.pumpWidget(
      _wrap(
        StreakWeekRow(
          activeDays: {DateTime(2026, 11, 23), DateTime(2026, 11, 24)},
          today: _wednesday,
        ),
      ),
    );

    final flames = t.widgetList<StreakFlame>(find.byType(StreakFlame));
    expect(flames, hasLength(2));
    for (final flame in flames) {
      expect(flame.lit, isTrue);
      expect(flame.height, AppConstants.streakFlameMarkHeight);
    }
    // Marks: only painted, they never move.
    expect(t.hasRunningAnimations, isFalse);
    expect(
      find.descendant(
        of: find.byType(StreakFlame),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    expect(find.text('🔥'), findsNothing);
  });

  testWidgets('marks today and reads the active days out', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(
      _wrap(
        StreakWeekRow(
          activeDays: {DateTime(2026, 11, 23), DateTime(2026, 11, 25)},
          today: _wednesday,
        ),
      ),
    );

    expect(find.byKey(StreakWeekRow.todayKey), findsOneWidget);
    expect(
      find.bySemanticsLabel('Diese Woche eingetragen: Montag, Mittwoch'),
      findsOneWidget,
    );
    h.dispose();
  });

  testWidgets('no activity this week', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(
      _wrap(StreakWeekRow(activeDays: const {}, today: _wednesday)),
    );

    expect(find.byType(StreakFlame), findsNothing);
    expect(
      find.bySemanticsLabel('Diese Woche noch kein Eintrag'),
      findsOneWidget,
    );
    h.dispose();
  });

  group('a day added while shown pops', () {
    double todayScale(WidgetTester t) => t
        .widget<ScaleTransition>(
          find.descendant(
            of: find.byKey(StreakWeekRow.todayKey),
            matching: find.byType(ScaleTransition),
          ),
        )
        .scale
        .value;

    Widget row(Set<DateTime> active) =>
        _wrap(StreakWeekRow(activeDays: active, today: _wednesday));

    final before = {DateTime(2026, 11, 23)};
    final after = {...before, DateTime(2026, 11, 25)};

    testWidgets('once, 0.6 → 1.1 → 1', (t) async {
      await t.pumpWidget(row(before));
      expect(todayScale(t), 1);
      await t.pumpWidget(row(after));
      expect(todayScale(t), closeTo(0.6, 1e-6));
      // Past its peak (60 % of the pop), over full size.
      await t.pump(AppConstants.streakWeekPop * 0.6);
      expect(todayScale(t), closeTo(1.1, 1e-6));
      await t.pump(AppConstants.streakWeekPop * 0.4);
      expect(todayScale(t), 1);
      await t.pump(const Duration(milliseconds: 16));
      // Shown again unchanged: no second pop.
      await t.pumpWidget(row(after));
      expect(todayScale(t), 1);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('not on the first build', (t) async {
      await t.pumpWidget(row(after));
      expect(todayScale(t), 1);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('not with reduced motion', (t) async {
      reduceMotion(t);
      await t.pumpWidget(row(before));
      await t.pumpWidget(row(after));
      expect(todayScale(t), 1);
      expect(t.hasRunningAnimations, isFalse);
    });
  });
}
