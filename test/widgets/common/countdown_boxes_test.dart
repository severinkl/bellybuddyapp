import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/insight_progress.dart';
import 'package:belly_buddy/widgets/common/countdown_boxes.dart';

import '../../helpers/ambient_animations.dart';

InsightProgress _p(int days) =>
    InsightProgress(activeDays: days, gutFeelingEntries: 0);

Widget _host({bool reduced = false, int today = 3}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduced),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: CountdownBoxes(ticked: 3, todayIndex: today)),
  ),
);

double _check(WidgetTester tester, int i) {
  final paint = tester.widget<CustomPaint>(
    find.byKey(CountdownBoxes.checkKey(i)),
  );
  return (paint.painter! as CountdownCheckPainter).progress;
}

void main() {
  tearDown(disableAmbientAnimationsForTests);

  test('countdownTodayIndex', () {
    expect(countdownTodayIndex(_p(3), loggedToday: false), 3);
    expect(countdownTodayIndex(_p(3), loggedToday: true), 2);
    expect(countdownTodayIndex(_p(7), loggedToday: true), 6);
    expect(countdownTodayIndex(_p(7), loggedToday: false), isNull);
    expect(countdownTodayIndex(_p(0), loggedToday: true), isNull);
  });

  testWidgets('7 boxes; the checks draw one after another, today pulses', (
    tester,
  ) async {
    CountdownBoxes.pulseEnabled = true;
    await tester.pumpWidget(_host());
    for (var i = 0; i < 7; i++) {
      expect(find.byKey(CountdownBoxes.boxKey(i)), findsOneWidget);
    }
    expect(find.byKey(CountdownBoxes.checkKey(3)), findsNothing);
    expect(_check(tester, 0), 0);

    await tester.pump(const Duration(milliseconds: 150));
    expect(_check(tester, 0), closeTo(0.5, 0.01));
    expect(_check(tester, 1), closeTo(0.1, 0.01));
    expect(_check(tester, 2), 0);

    await tester.pump(const Duration(milliseconds: 150));
    expect(_check(tester, 0), closeTo(1, 0.001));
    expect(_check(tester, 1), closeTo(0.6, 0.01));
    expect(_check(tester, 2), closeTo(0.2, 0.01));

    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 3; i++) {
      expect(_check(tester, i), 1);
    }
    // Today's box keeps pulsing.
    expect(tester.hasRunningAnimations, isTrue);
    final scale = find.ancestor(
      of: find.byKey(CountdownBoxes.boxKey(3)),
      matching: find.byType(ScaleTransition),
    );
    final before = tester.widget<ScaleTransition>(scale).scale.value;
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<ScaleTransition>(scale).scale.value, isNot(before));
  });

  testWidgets('today already logged: its box is done, nothing pulses', (
    tester,
  ) async {
    CountdownBoxes.pulseEnabled = true;
    await tester.pumpWidget(_host(today: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ScaleTransition), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('reduced motion: all checks drawn at once, nothing loops', (
    tester,
  ) async {
    CountdownBoxes.pulseEnabled = true;
    await tester.pumpWidget(_host(reduced: true));
    for (var i = 0; i < 3; i++) {
      expect(_check(tester, i), 1);
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
