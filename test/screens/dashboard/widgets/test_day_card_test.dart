import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/widgets/common/fodmap_info_sheet.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/test_day_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/dashboard/widgets/test_day_card.dart';
import 'package:belly_buddy/services/insights/test_copy.dart';
import 'package:belly_buddy/services/insights/test_day.dart';
import 'package:belly_buddy/widgets/common/bb_card.dart';

import '../../../helpers/app_host.dart';

const _zwiebel = TestSubject('ingredient', 'zwiebel', 'Zwiebel');
const _fructans = TestSubject('group', 'fructans', 'Fruktane');

TestDay _day({
  TestSubject subject = _zwiebel,
  TestPhase phase = TestPhase.leaveOut,
  int dayIndex = 3,
  List<String> chips = const ['Zwiebel'],
  bool nudge = false,
}) => TestDay(
  subject: subject,
  startsOn: DateTime(2026, 11, 25),
  dayIndex: dayIndex,
  totalDays: 8,
  leaveOutDays: 5,
  phase: phase,
  avoidChips: chips,
  eveningNudge: nudge,
);

Future<void> _pump(WidgetTester tester, TestDay? day) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(24),
            child: TestDayCard(),
          ),
        ),
      ),
      ...stubRoutes([
        RoutePaths.ingredientSuggestions,
        RoutePaths.gutFeelingTracker,
        RoutePaths.toleranceTest,
      ]),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [testDayProvider.overrideWith((_) => day)],
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
}

BoxDecoration _dot(WidgetTester tester, int i) =>
    tester.widget<Container>(find.byKey(TestDayCard.dotKey(i))).decoration!
        as BoxDecoration;

void main() {
  testWidgets('nothing without a test day', (tester) async {
    await _pump(tester, null);
    expect(find.byType(BbCard), findsNothing);
    expect(find.text(TestCopy.todayWithout), findsNothing);
  });

  testWidgets('day 3: title, phase status, „Heute ohne:" with the chip; '
      'dots filled up to yesterday, today ringed, in two groups with '
      'dates', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _day());
    expect(find.text('Verträglichkeits-Test: Zwiebel'), findsOneWidget);
    expect(find.text('Tag 3 von 5 ohne Zwiebel'), findsOneWidget);
    expect(find.text('Tag 3 von 8'), findsNothing);
    expect(find.text('Heute ohne:'), findsOneWidget);
    expect(find.text('Zwiebel'), findsOneWidget);
    expect(find.text('Was kann ich stattdessen essen?'), findsOneWidget);
    expect(find.text('5 Tage weglassen\n25. Nov – 29. Nov'), findsOneWidget);
    expect(find.text('3 Tage wieder essen\n30. Nov – 2. Dez'), findsOneWidget);

    for (var i = 0; i < 2; i++) {
      expect(_dot(tester, i).color, AppTheme.primary);
    }
    expect(_dot(tester, 2).border!.top.color, AppTheme.primary);
    expect(_dot(tester, 2).color, AppTheme.primarySoft);
    expect(_dot(tester, 3).color, isNull);
    expect(find.byKey(TestDayCard.dotKey(7)), findsOneWidget);
    expect(find.byKey(TestDayCard.dotKey(8)), findsNothing);
    // The two groups: the reintroduction dots start right of the gap.
    final gap =
        tester.getTopLeft(find.byKey(TestDayCard.dotKey(5))).dx -
        tester.getTopRight(find.byKey(TestDayCard.dotKey(4))).dx;
    final step =
        tester.getTopLeft(find.byKey(TestDayCard.dotKey(1))).dx -
        tester.getTopRight(find.byKey(TestDayCard.dotKey(0))).dx;
    expect(gap, greaterThan(step));

    expect(
      find.bySemanticsLabel(
        'Tag 3 von 5 ohne Zwiebel. Ohne: 25. Nov – 29. Nov · Mit: 30. Nov – '
        '2. Dez',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Heute ohne: Zwiebel'), findsOneWidget);
    expect(find.text(TestCopy.eveningNudge), findsNothing);
    handle.dispose();
  });

  testWidgets('„Was kann ich stattdessen essen?" opens Alternativen for the '
      'ingredient', (tester) async {
    await _pump(tester, _day());
    final instead = find.byKey(TestDayTodo.insteadKey);
    expect(tester.getSize(instead).height, greaterThanOrEqualTo(48));
    await tester.tap(instead);
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.ingredientSuggestions}'), findsOne);
    final router = GoRouter.of(tester.element(find.byType(Scaffold).last));
    expect(
      router.state.uri.toString(),
      RoutePaths.ingredientSuggestionsFor('Zwiebel'),
    );
  });

  testWidgets('a group: its foods as chips; „stattdessen" opens all '
      'Alternativen', (tester) async {
    await _pump(
      tester,
      _day(subject: _fructans, chips: ['Weizenbrot', 'Zwiebel', 'Knoblauch']),
    );
    expect(find.text('Tag 3 von 5 ohne Fruktane'), findsOneWidget);
    final handle = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel('Heute ohne: Weizenbrot, Zwiebel, Knoblauch'),
      findsOneWidget,
    );
    handle.dispose();
    for (final c in ['Weizenbrot', 'Zwiebel', 'Knoblauch']) {
      expect(find.text(c), findsOneWidget);
    }
    await tester.tap(find.byKey(TestDayTodo.insteadKey));
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(Scaffold).last));
    expect(router.state.uri.toString(), RoutePaths.ingredientSuggestions);
  });

  testWidgets('day 6: „Tag 1 von 3 wieder mit Zwiebel", „Heute wieder mit: '
      'Zwiebel", no „stattdessen"', (tester) async {
    await _pump(
      tester,
      _day(phase: TestPhase.reintro, dayIndex: 6, chips: const []),
    );
    expect(find.text('Tag 1 von 3 wieder mit Zwiebel'), findsOneWidget);
    expect(find.text('Heute wieder mit: Zwiebel'), findsOneWidget);
    expect(find.byKey(TestDayTodo.insteadKey), findsNothing);
    for (var i = 0; i < 5; i++) {
      expect(_dot(tester, i).color, AppTheme.primary);
    }
    expect(_dot(tester, 5).border!.top.color, AppTheme.primary);
  });

  testWidgets('reintroduction of a group: the heading and its foods read with '
      'a separator', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      _day(
        subject: _fructans,
        phase: TestPhase.reintro,
        dayIndex: 6,
        chips: ['Weizenbrot', 'Zwiebel'],
      ),
    );
    expect(find.text('Heute wieder mit: Fruktanen'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Heute wieder mit: Fruktanen, zum Beispiel Weizenbrot, Zwiebel',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('the evening nudge opens the Bauchgefühl entry', (tester) async {
    await _pump(tester, _day(nudge: true));
    expect(
      find.text(
        'Trag heute Abend noch dein Bauchgefühl ein, dann zählt der Tag.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(TestDayTodo.nudgeKey));
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.gutFeelingTracker}'), findsOneWidget);
  });

  testWidgets('the result day: all dots filled, „Ergebnis ansehen" opens the '
      'test', (tester) async {
    await _pump(
      tester,
      _day(phase: TestPhase.done, dayIndex: 8, chips: const []),
    );
    expect(find.text(TestCopy.doneCard), findsOneWidget);
    expect(find.textContaining('Tag '), findsNothing);
    expect(find.text(TestCopy.todayWithout), findsNothing);
    for (var i = 0; i < 8; i++) {
      expect(_dot(tester, i).color, AppTheme.primary);
    }
    await tester.tap(find.byKey(TestDayCard.resultKey));
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.toleranceTest}'), findsOneWidget);
  });

  testWidgets('the title opens the test', (tester) async {
    await _pump(tester, _day());
    final open = find.byKey(TestDayCard.openKey);
    expect(tester.getSize(open).height, greaterThanOrEqualTo(48));
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.toleranceTest}'), findsOneWidget);
  });

  testWidgets('fits a 320 px phone at 200 % text', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(24),
              child: TestDayCard(),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testDayProvider.overrideWith(
            (_) => _day(subject: _fructans, chips: ['Weizenbrot', 'Zwiebel']),
          ),
        ],
        child: germanRouterApp(router, textScale: 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a group\'s name is explained: „Was heißt das?" opens the '
      'sheet with that group first; an ingredient has none', (tester) async {
    await _pump(tester, _day(subject: _fructans, chips: ['Zwiebel']));
    final info = find.byKey(TestDayCard.infoKey);
    expect(tester.getSize(info).height, greaterThanOrEqualTo(48));
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.byType(FodmapInfoSheet), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(FodmapInfoSheet.groupKeyOf('fructans'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(FodmapInfoSheet.groupKeyOf('gos'))).dy,
      ),
    );
  });

  testWidgets('an ingredient test: no „Was heißt das?"', (tester) async {
    await _pump(tester, _day());
    expect(find.byKey(TestDayCard.infoKey), findsNothing);
  });
}
