import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/screens/dashboard/widgets/home_flame.dart';
import 'package:belly_buddy/screens/streak/streak_lost_screen.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';
import 'package:belly_buddy/services/buddy/streak_copy.dart';
import 'package:belly_buddy/widgets/buddy/buddy.dart';
import 'package:belly_buddy/widgets/buddy/smoke_wisp.dart';

import '../../helpers/reduce_motion.dart';

void main() {
  late int done;

  setUp(() => done = 0);

  Future<void> pumpScreen(
    WidgetTester tester, {
    StreakLoss loss = const StreakLoss(run: 12, record: 15),
    Size size = const Size(402, 874),
  }) async {
    tester.view
      ..physicalSize = size * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: StreakLostScreen(loss: loss, onDone: () => done++),
      ),
    );
    await tester.pump();
  }

  BuddyController buddy(WidgetTester tester) =>
      tester.widget<AnimatedBuddy>(find.byType(AnimatedBuddy)).controller;

  Future<void> tapRestart(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(StreakLostScreen.restartKey));
    await tester.tap(find.byKey(StreakLostScreen.restartKey));
    await tester.pump();
  }

  testWidgets('shows the headline, the record, „Neuer Anlauf" and one smoke '
      'wisp over an ember; the Buddy is sad and says his line', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Unser 12-Tage-Streak ist weg.'), findsOneWidget);
    expect(find.text('Rekord bleibt: 15 Tage'), findsOneWidget);
    expect(find.text('Neuer Anlauf'), findsOneWidget);
    expect(find.byType(SmokeWisp), findsOneWidget);
    expect(tester.widget<HomeFlame>(find.byType(HomeFlame)).lit, isFalse);
    expect(buddy(tester).mood, BuddyMood.sad);
    expect(buddy(tester).bubble, StreakCopy.lostLine);
    // No buying back, no offers.
    expect(find.textContaining('€'), findsNothing);
    expect(find.textContaining('Saver'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('„Neuer Anlauf": the hug plays, then onDone once', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tapRestart(tester);
    expect(buddy(tester).currentAction, BuddyAction.hug);
    expect(done, 0);
    // A second tap while he hugs does nothing.
    await tester.tap(find.byKey(StreakLostScreen.restartKey));
    await tester.pump(buddyActionDuration(BuddyAction.hug));
    expect(done, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(done, 1);
  });

  testWidgets('reduced motion: onDone at once, and nothing loops', (
    tester,
  ) async {
    reduceMotion(tester);
    await pumpScreen(tester);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(buddy(tester).bubble, StreakCopy.lostLine);
    await tapRestart(tester);
    expect(done, 1);
    expect(buddy(tester).currentAction, isNot(BuddyAction.hug));
  });

  testWidgets('semantics: the headline is a header, the button is named', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpScreen(tester);
    expect(
      tester.getSemantics(find.byKey(StreakLostScreen.headlineKey)),
      isSemantics(label: 'Unser 12-Tage-Streak ist weg.', isHeader: true),
    );
    expect(find.bySemanticsLabel('Neuer Anlauf'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester, size: const Size(375, 667));
    expect(tester.takeException(), isNull);
    await tapRestart(tester);
    await tester.pump(buddyActionDuration(BuddyAction.hug));
    expect(done, 1);
  });

  testWidgets('the smoke wisp shrinks with the stage on a small phone', (
    tester,
  ) async {
    await pumpScreen(tester);
    final big = tester.getSize(find.byType(SmokeWisp)).height;
    await pumpScreen(tester, size: const Size(375, 667));
    final small = tester.getSize(find.byType(SmokeWisp)).height;
    expect(small, lessThan(big));
  });
}
