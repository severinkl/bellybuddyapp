import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/screens/buddy/streak_goal_picker.dart';
import 'package:belly_buddy/screens/dashboard/widgets/home_flame.dart';
import 'package:belly_buddy/screens/dashboard/widgets/home_streak_badge.dart';
import 'package:belly_buddy/screens/streak/streak_celebration_screen.dart';
import 'package:belly_buddy/services/buddy/buddy_copy.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';
import 'package:belly_buddy/services/buddy/streak_copy.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/buddy/buddy.dart';
import 'package:belly_buddy/widgets/buddy/streak_week_row.dart';

import '../../helpers/fakes.dart';
import '../../helpers/reduce_motion.dart';
import '../../helpers/riverpod_helpers.dart';

/// Tuesday, 1 December 2026.
final _today = DateTime(2026, 12, 1);
final _monday = DateTime(2026, 11, 30);

StreakCelebration _celebration({int day = 5, bool calm = false}) =>
    StreakCelebration(
      day: day,
      today: _today,
      weekBefore: {_monday},
      calm: calm,
    );

/// Every line of [pool], filled for [day] and „Bubu".
List<String> _filled(List<String> pool, int day) => [
  for (final line in pool) BuddyCopy.fill(line, name: 'Bubu', streak: day),
];

void main() {
  late int done;

  setUp(() {
    done = 0;
    SharedPreferences.setMockInitialValues({});
  });

  /// The Buddy's notifier of the last [pumpScreen] (records saved goals).
  late FakeBuddyNotifier buddyNotifier;

  /// [signedIn]: a user is signed in (else the goal is never asked);
  /// [goal]: the Buddy's streak goal.
  Future<void> pumpScreen(
    WidgetTester tester,
    StreakCelebration celebration, {
    bool signedIn = false,
    int? goal,
  }) async {
    tester.view
      ..physicalSize = const Size(402, 874) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // A fresh scope each time: only the saved flags carry over.
        key: UniqueKey(),
        overrides: [
          buddyProvider.overrideWith(
            () => buddyNotifier = FakeBuddyNotifier(
              () => buddyStatus(streak: 4, goal: goal),
            ),
          ),
          if (signedIn) SwitchableUserId().override,
        ],
        child: MaterialApp(
          theme: AppTheme.theme,
          home: StreakCelebrationScreen(
            celebration: celebration,
            onDone: () => done++,
            random: Random(1),
          ),
        ),
      ),
    );
  }

  BuddyController buddy(WidgetTester tester) =>
      tester.widget<AnimatedBuddy>(find.byType(AnimatedBuddy)).controller;

  Set<DateTime> activeDays(WidgetTester tester) =>
      tester.widget<StreakWeekRow>(find.byType(StreakWeekRow)).activeDays;

  bool lit(WidgetTester tester) =>
      tester.widget<HomeFlame>(find.byType(HomeFlame)).lit;

  double buttonOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byKey(StreakCelebrationScreen.continueKey),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  /// Plays the whole entrance and its last transitions.
  Future<void> runEntrance(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Taps „Weiter so!" (where it is, shown or not).
  Future<void> tapContinue(WidgetTester tester) async {
    await tester.tap(
      find.byKey(StreakCelebrationScreen.continueKey),
      warnIfMissed: false,
    );
    await tester.pump();
  }

  testWidgets('the entrance runs in order', (tester) async {
    await pumpScreen(tester, _celebration());
    expect(find.text('4 Tage am Stück!'), findsOneWidget);
    expect(lit(tester), isFalse);
    expect(activeDays(tester), {_monday});
    expect(buttonOpacity(tester), 0);
    expect(
      find.byKey(StreakCelebrationScreen.continueKey).hitTestable(),
      findsNothing,
    );

    await tester.pump(const Duration(milliseconds: 1000));
    expect(lit(tester), isTrue);
    expect(buddy(tester).currentAction, BuddyAction.celebrate);
    expect(find.text('4 Tage am Stück!'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('5 Tage am Stück!'), findsOneWidget);
    expect(find.text('4 Tage am Stück!'), findsNothing);
    expect(activeDays(tester), {_monday});

    await tester.pump(const Duration(milliseconds: 200));
    expect(activeDays(tester), {_monday, _today});
    expect(buddy(tester).bubble, isNull);

    await tester.pump(const Duration(milliseconds: 400));
    expect(_filled(StreakCopy.early, 5), contains(buddy(tester).bubble));
    expect(buttonOpacity(tester), 0);

    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 500));
    expect(buttonOpacity(tester), 1);
    expect(
      find.byKey(StreakCelebrationScreen.continueKey).hitTestable(),
      findsOneWidget,
    );
    await tapContinue(tester);
    expect(done, 1);
  });

  testWidgets('day 1 reads „Tag 1!" from the start (never „0 Tage")', (
    tester,
  ) async {
    await pumpScreen(tester, _celebration(day: 1));
    expect(find.text('Tag 1!'), findsOneWidget);
    expect(find.text('0 Tage am Stück!'), findsNothing);
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.textContaining('0 Tage'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Tag 1!'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(_filled(StreakCopy.first, 1), contains(buddy(tester).bubble));
  });

  testWidgets('a tap skips the entrance', (tester) async {
    await pumpScreen(tester, _celebration());
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(200, 600));
    await tester.pump();
    expect(lit(tester), isTrue);
    expect(activeDays(tester), {_monday, _today});
    expect(buddy(tester).bubble, isNotNull);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('5 Tage am Stück!'), findsOneWidget);
    expect(buttonOpacity(tester), 1);
    // The skipped steps never run again.
    final line = buddy(tester).bubble;
    await tester.pump(const Duration(seconds: 4));
    expect(buddy(tester).bubble, line);
    await tapContinue(tester);
    expect(done, 1);
  });

  testWidgets('reduced motion shows the end state at once', (tester) async {
    reduceMotion(tester);
    await pumpScreen(tester, _celebration());
    expect(find.text('5 Tage am Stück!'), findsOneWidget);
    expect(activeDays(tester), {_monday, _today});
    expect(lit(tester), isTrue);
    expect(buddy(tester).bubble, isNotNull);
    expect(buttonOpacity(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);
    await tapContinue(tester);
    expect(done, 1);
  });

  testWidgets('calm plays no celebrate', (tester) async {
    await pumpScreen(tester, _celebration(calm: true));
    final controller = buddy(tester);
    expect(controller.mood, BuddyMood.empathetic);
    final played = <BuddyAction?>{};
    for (var ms = 0; ms < 4000; ms += 100) {
      await tester.pump(const Duration(milliseconds: 100));
      played.add(controller.currentAction);
    }
    expect(played, isNot(contains(BuddyAction.celebrate)));
    expect(played, contains(BuddyAction.nodYes));
    expect(_filled(StreakCopy.calm, 5), contains(controller.bubble));
  });

  testWidgets('no badge, no share', (tester) async {
    await pumpScreen(tester, _celebration());
    await runEntrance(tester);
    expect(find.byType(HomeStreakBadge), findsNothing);
    expect(find.textContaining('Teilen'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('„Weiter so!" calls onDone once', (tester) async {
    await pumpScreen(tester, _celebration());
    await runEntrance(tester);
    await tapContinue(tester);
    await tapContinue(tester);
    expect(done, 1);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester, _celebration());
    tester.view
      ..physicalSize = const Size(375, 667) * 2
      ..devicePixelRatio = 2;
    await runEntrance(tester);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(StreakCelebrationScreen.continueKey));
    await tapContinue(tester);
    expect(done, 1);
  });

  testWidgets('semantics: the headline is a header, the button is named', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(tester, _celebration());
    await runEntrance(tester);
    expect(
      tester.getSemantics(find.byKey(StreakCelebrationScreen.headlineKey)),
      isSemantics(label: '5 Tage am Stück!', isHeader: true),
    );
    expect(find.bySemanticsLabel('Weiter so!'), findsOneWidget);
    handle.dispose();
  });

  group('the goal ask', () {
    /// Plays the entrance and taps „Weiter so!", then lets the sheet open.
    Future<void> continueToSheet(WidgetTester tester) async {
      await runEntrance(tester);
      await tapContinue(tester);
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> tapInSheet(WidgetTester tester, Key key) async {
      await tester.ensureVisible(find.byKey(key));
      await tester.pump();
      await tester.tap(find.byKey(key));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    bool selected(WidgetTester tester, int goal) =>
        tester
            .widget<StreakGoalPicker>(find.byType(StreakGoalPicker))
            .selected ==
        goal;

    testWidgets('no goal yet: „Weiter so!" opens the goal sheet titled '
        '„Wie viele Tage schaffen wir zusammen?" with 14 preselected', (
      tester,
    ) async {
      await pumpScreen(tester, _celebration(), signedIn: true);
      await continueToSheet(tester);
      expect(find.text(StreakCopy.goalAskTitle), findsOneWidget);
      expect(
        find.text('Wie viele Tage schaffen wir zusammen?'),
        findsOneWidget,
      );
      expect(selected(tester, 14), isTrue);
      expect(find.byKey(StreakGoalChooser.laterKey), findsOneWidget);
      expect(find.text('Später'), findsOneWidget);
      expect(done, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('picking 30 saves 30 and closes', (tester) async {
      await pumpScreen(tester, _celebration(), signedIn: true);
      await continueToSheet(tester);
      await tester.tap(find.text('30 Tage'));
      await tester.pump(const Duration(milliseconds: 300));
      await tapInSheet(tester, StreakGoalChooser.confirmKey);
      expect(buddyNotifier.goals, [30]);
      expect(done, 1);
    });

    testWidgets('a failing save of the picked goal shows the SnackBar of '
        '„Dein Streak"', (tester) async {
      await pumpScreen(tester, _celebration(), signedIn: true);
      await continueToSheet(tester);
      buddyNotifier.failGoal = true;
      await tester.tap(find.text('30 Tage'));
      await tester.pump(const Duration(milliseconds: 300));
      await tapInSheet(tester, StreakGoalChooser.confirmKey);
      expect(buddyNotifier.goals, [30]);
      expect(done, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(ErrorCopy.actionFailed('Speichern')), findsOneWidget);
    });

    testWidgets('„Später" saves nothing, closes, and the next celebration '
        'does not ask again', (tester) async {
      await pumpScreen(tester, _celebration(), signedIn: true);
      await continueToSheet(tester);
      await tapInSheet(tester, StreakGoalChooser.laterKey);
      expect(buddyNotifier.goals, isEmpty);
      expect(done, 1);

      // Another day, a fresh start of the app: the saved flag holds.
      await pumpScreen(tester, _celebration(day: 6), signedIn: true);
      await continueToSheet(tester);
      expect(find.byType(StreakGoalPicker), findsNothing);
      expect(done, 2);
    });

    testWidgets('a dismissed sheet counts as asked', (tester) async {
      await pumpScreen(tester, _celebration(), signedIn: true);
      await continueToSheet(tester);
      // Swiped away (or the back gesture).
      Navigator.of(tester.element(find.byType(StreakGoalPicker))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(StreakGoalPicker), findsNothing);
      expect(buddyNotifier.goals, isEmpty);
      expect(done, 1);

      await pumpScreen(tester, _celebration(day: 6), signedIn: true);
      await continueToSheet(tester);
      expect(find.byType(StreakGoalPicker), findsNothing);
      expect(done, 2);
    });

    testWidgets('after a calm celebration: closes without a sheet; the next '
        'celebration asks', (tester) async {
      await pumpScreen(tester, _celebration(calm: true), signedIn: true);
      await continueToSheet(tester);
      expect(find.byType(StreakGoalPicker), findsNothing);
      expect(done, 1);

      await pumpScreen(tester, _celebration(day: 6), signedIn: true);
      await continueToSheet(tester);
      expect(find.byType(StreakGoalPicker), findsOneWidget);
    });

    testWidgets('with a goal set: closes without a sheet', (tester) async {
      await pumpScreen(tester, _celebration(), signedIn: true, goal: 30);
      await continueToSheet(tester);
      expect(find.byType(StreakGoalPicker), findsNothing);
      expect(done, 1);
    });
  });
}
