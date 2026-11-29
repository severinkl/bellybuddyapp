import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/patterns/widgets/your_tests_section.dart';
import 'package:belly_buddy/services/insights/test_copy.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';

import '../../../helpers/app_host.dart';

const _zwiebel = TestSubject('ingredient', 'zwiebel', 'Zwiebel');
const _lactose = TestSubject('group', 'lactose', 'Laktose');

class _FakeStats extends PatternStatsNotifier {
  _FakeStats(this.answer);

  final Object answer;

  @override
  Future<PatternStats?> build() async {
    final a = answer;
    if (a is PatternStats) return a;
    throw a;
  }
}

PatternStats _stats({
  List<TestedItem> tested = const [],
  ToleranceTestView? test,
}) => PatternStats(
  windowDays: 90,
  ratedDays: 40,
  hardDays: 9,
  ready: true,
  tested: tested,
  test: test,
);

/// Lactose: 18–25 Nov, result day 26 Nov, its result still shown.
final _shownLactose = ToleranceTestView(
  id: 't2',
  subject: _lactose,
  origin: 'picked',
  status: 'completed',
  phase: TestPhase.done,
  startsOn: DateTime(2026, 11, 18),
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: 9,
  days: const [],
  result: const TestResult(
    goodWithout: 4,
    countedWithout: 5,
    goodWith: 1,
    countedWith: 3,
    outcome: TestOutcome.worse,
  ),
);

final _tested = [
  TestedItem(
    subject: _lactose,
    outcome: TestOutcome.worse,
    endedOn: DateTime(2026, 11, 26),
  ),
  TestedItem(
    subject: _zwiebel,
    outcome: TestOutcome.better,
    endedOn: DateTime(2026, 9, 10),
  ),
];

Future<void> _pump(WidgetTester tester, Object stats) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            Scaffold(body: ListView(children: const [YourTestsSection()])),
      ),
      ...stubRoutes([RoutePaths.toleranceTest]),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [patternStatsProvider.overrideWith(() => _FakeStats(stats))],
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('no finished tests: nothing', (tester) async {
    await _pump(tester, _stats());
    expect(find.text('DEINE TESTS'), findsNothing);
  });

  testWidgets('locked stats: nothing', (tester) async {
    await _pump(tester, const PatternStatsLockedException());
    expect(find.text('DEINE TESTS'), findsNothing);
  });

  testWidgets('newest first, each with its days and result badge', (
    tester,
  ) async {
    await _pump(tester, _stats(tested: _tested, test: _shownLactose));
    expect(find.text('DEINE TESTS'), findsOneWidget);
    expect(find.text('Laktose'), findsOneWidget);
    // The shown test's own dates.
    expect(find.text('18. Nov – 25. Nov'), findsOneWidget);
    expect(find.text(TestCopy.badge(TestOutcome.worse)), findsOneWidget);
    // Without its own dates: the default 5 + 3 days before its end.
    expect(find.text('Zwiebel'), findsOneWidget);
    expect(find.text('2. Sep – 9. Sep'), findsOneWidget);
    expect(find.text('getestet: kein Problem'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Laktose')).dy,
      lessThan(tester.getTopLeft(find.text('Zwiebel')).dy),
    );
  });

  testWidgets('the test whose result is shown opens it; an older one does '
      'not tap', (tester) async {
    await _pump(tester, _stats(tested: _tested, test: _shownLactose));
    // Not a button: nothing to hit.
    await tester.tap(
      find.byKey(YourTestsSection.rowKey(1)),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.toleranceTest}'), findsNothing);
    await tester.tap(find.byKey(YourTestsSection.rowKey(0)));
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.toleranceTest}'), findsOneWidget);
  });

  testWidgets('a running test elsewhere: no row opens', (tester) async {
    final running = ToleranceTestView(
      id: 't3',
      subject: _zwiebel,
      origin: 'picked',
      status: 'active',
      phase: TestPhase.leaveOut,
      startsOn: DateTime(2026, 11, 28),
      leaveOutDays: 5,
      reintroDays: 3,
      dayIndex: 2,
      days: const [],
    );
    await _pump(tester, _stats(tested: _tested, test: running));
    await tester.tap(
      find.byKey(YourTestsSection.rowKey(0)),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.toleranceTest}'), findsNothing);
  });

  testWidgets('rows are at least 48 high and read as one', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _stats(tested: _tested, test: _shownLactose));
    for (final i in [0, 1]) {
      expect(
        tester.getSize(find.byKey(YourTestsSection.rowKey(i))).height,
        greaterThanOrEqualTo(48),
      );
    }
    expect(
      find.bySemanticsLabel(
        'Zwiebel, 2. Sep – 9. Sep, ${TestCopy.badge(TestOutcome.better)}',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });
}
