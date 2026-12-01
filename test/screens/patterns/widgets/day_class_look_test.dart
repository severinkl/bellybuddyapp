import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/screens/patterns/widgets/day_class_look.dart';
import 'package:belly_buddy/screens/patterns/widgets/insight_calendar.dart';

void main() {
  test('dayClassLook gives fill and onFill per class', () {
    expect(dayClassLook(DayClass.good), (
      fill: AppTheme.dayGood,
      onFill: Colors.white,
    ));
    expect(dayClassLook(DayClass.medium), (
      fill: AppTheme.dayMedium,
      onFill: AppTheme.foreground,
    ));
    expect(dayClassLook(DayClass.hard), (
      fill: AppTheme.dayHard,
      onFill: AppTheme.foreground,
    ));
    expect(dayClassLook(DayClass.none), isNull);
  });

  testWidgets('DayClassLegend shows swatches, no smiley icons', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: DayClassLegend(withNoGutFeeling: true)),
      ),
    );
    expect(find.byType(Icon), findsNothing);
    expect(find.byType(DayClassSwatch), findsNWidgets(5));
  });

  testWidgets('DayClassSwatch fills by class, logged, or outlines', (
    tester,
  ) async {
    Color? fillOf(Widget w) =>
        ((tester.widget<Container>(
                  find.descendant(
                    of: find.byWidget(w),
                    matching: find.byType(Container),
                  ),
                )).decoration!
                as BoxDecoration)
            .color;
    const good = DayClassSwatch(dayClass: DayClass.good);
    const logged = DayClassSwatch(dayClass: null, logged: true);
    const none = DayClassSwatch(dayClass: null);
    await tester.pumpWidget(
      const MaterialApp(home: Column(children: [good, logged, none])),
    );
    expect(fillOf(good), AppTheme.dayGood);
    expect(fillOf(logged), AppTheme.dayLoggedNoFeeling);
    expect(fillOf(none), isNull);
  });
}
