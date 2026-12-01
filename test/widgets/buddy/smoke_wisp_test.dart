import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/widgets/buddy/smoke_wisp.dart';

import '../../helpers/reduce_motion.dart';

void main() {
  SmokeWispPainter painter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find.descendant(
                  of: find.byType(SmokeWisp),
                  matching: find.byType(CustomPaint),
                ),
              )
              .painter!
          as SmokeWispPainter;

  Future<void> pumpWisp(WidgetTester tester) =>
      tester.pumpWidget(const MaterialApp(home: Center(child: SmokeWisp())));

  testWidgets('a curl rises and loops', (tester) async {
    await pumpWisp(tester);
    expect(
      tester.getSize(find.byType(SmokeWisp)).height,
      AppConstants.smokeWispHeight,
    );
    final start = painter(tester).progress.value;
    await tester.pump(AppConstants.smokeWispRise * 0.25);
    final later = painter(tester).progress.value;
    expect(later, isNot(start));
    // A full rise later it is where it was: it loops.
    await tester.pump(AppConstants.smokeWispRise);
    expect(painter(tester).progress.value, closeTo(later, 1e-6));
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion: still, mid-rise, no frames', (tester) async {
    reduceMotion(tester);
    await pumpWisp(tester);
    await tester.pumpAndSettle();
    expect(painter(tester).progress.value, SmokeWispPainter.still);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a custom height', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: SmokeWisp(height: 60))),
    );
    expect(tester.getSize(find.byType(SmokeWisp)).height, 60);
  });
}
