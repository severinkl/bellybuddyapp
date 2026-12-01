import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/progress.dart';
import 'package:belly_buddy/screens/progress/widgets/progress_weeks.dart';

final _today = DateTime(2026, 11, 26, 10);

ProgressWeek _week(DateTime monday, {int active = 0}) => ProgressWeek(
  monday: monday,
  days: [
    for (var i = 0; i < 7; i++)
      ProgressDay(
        day: DateTime(monday.year, monday.month, monday.day + i),
        dayClass: i < active ? DayClass.good : DayClass.none,
        active: i < active,
        future: false,
      ),
  ],
  good: active,
  medium: 0,
  hard: 0,
  activeDays: active,
  elapsedDays: 7,
);

/// Oldest first: 2 empty, 1 filled, 3 empty, 1 filled (current).
List<ProgressWeek> _weeks() => [
  _week(DateTime(2026, 10, 12)),
  _week(DateTime(2026, 10, 19)),
  _week(DateTime(2026, 10, 26), active: 3),
  _week(DateTime(2026, 11, 2)),
  _week(DateTime(2026, 11, 9)),
  _week(DateTime(2026, 11, 16)),
  _week(DateTime(2026, 11, 23), active: 2),
];

Future<void> _pump(
  WidgetTester tester, {
  int selected = -1,
  double width = 400,
  double scale = 1.0,
  List<ProgressWeek>? weeks,
}) async {
  tester.view.physicalSize = Size(width, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ProgressWeeks(
              weeks: weeks ?? _weeks(),
              today: _today,
              selected: selected,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('empty runs at the start and in the middle collapse', (
    tester,
  ) async {
    await _pump(tester, selected: 6);

    expect(find.text('12.–25. Okt: nichts eingetragen'), findsOneWidget);
    expect(find.text('2.–22. Nov: nichts eingetragen'), findsOneWidget);
    for (final m in [
      DateTime(2026, 10, 12),
      DateTime(2026, 10, 19),
      DateTime(2026, 11, 2),
      DateTime(2026, 11, 9),
      DateTime(2026, 11, 16),
    ]) {
      expect(find.byKey(ProgressWeeks.weekKey(m)), findsNothing);
    }
    expect(find.byKey(ProgressWeeks.weekKey(DateTime(2026, 10, 26))), findsOne);
    expect(find.text('Woche für Woche'), findsOneWidget);
    expect(find.text('Weitere anzeigen'), findsNothing);
  });

  testWidgets('the selected week is highlighted, the others are not', (
    tester,
  ) async {
    await _pump(tester, selected: 2);

    BoxDecoration deco(DateTime m) =>
        tester
                .widget<Container>(find.byKey(ProgressWeeks.weekKey(m)))
                .decoration!
            as BoxDecoration;
    Text label(DateTime m, String t) => tester.widget<Text>(
      find.descendant(
        of: find.byKey(ProgressWeeks.weekKey(m)),
        matching: find.text(t),
      ),
    );
    expect(deco(DateTime(2026, 10, 26)).color, AppTheme.secondary);
    expect(
      label(DateTime(2026, 10, 26), '26. Okt – 1. Nov').style!.fontWeight,
      FontWeight.w700,
    );
    expect(deco(DateTime(2026, 11, 23)).color, isNull);
    expect(
      label(DateTime(2026, 11, 23), 'Diese Woche').style!.fontWeight,
      isNot(FontWeight.w700),
    );
  });

  testWidgets('an empty selected week keeps its own row', (tester) async {
    await _pump(tester, selected: 4);

    expect(find.byKey(ProgressWeeks.weekKey(DateTime(2026, 11, 9))), findsOne);
    expect(find.text('2.–8. Nov: nichts eingetragen'), findsOneWidget);
    expect(find.text('16.–22. Nov: nichts eingetragen'), findsOneWidget);
  });

  testWidgets('the current week stays even when empty and unselected', (
    tester,
  ) async {
    final weeks = _weeks().sublist(0, 6)..add(_week(DateTime(2026, 11, 23)));
    await _pump(tester, selected: 2, weeks: weeks);

    expect(find.byKey(ProgressWeeks.weekKey(DateTime(2026, 11, 23))), findsOne);
    expect(find.text('Diese Woche'), findsOneWidget);
  });

  testWidgets('the legend shows only the two non-class marks', (tester) async {
    await _pump(tester, selected: 6);

    expect(find.text('eingetragen, ohne Bauchgefühl'), findsOneWidget);
    expect(find.text('nichts eingetragen'), findsOneWidget);
    expect(find.text('gut'), findsNothing);
    expect(find.text('kein Eintrag'), findsNothing);
  });

  testWidgets('day semantics stay per day', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, selected: 6);

    expect(find.bySemanticsLabel('23. Nov: gut'), findsOneWidget);
    expect(find.bySemanticsLabel('25. Nov: kein Eintrag'), findsOneWidget);
    handle.dispose();
  });

  for (final (width, scale) in [(320.0, 1.3), (320.0, 2.0)]) {
    testWidgets('no overflow at $width px, text scale $scale', (tester) async {
      await _pump(tester, selected: 6, width: width, scale: scale);

      expect(tester.takeException(), isNull);
    });
  }
}
