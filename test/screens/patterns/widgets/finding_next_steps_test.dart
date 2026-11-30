import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/tolerance_test_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/patterns/widgets/finding_next_steps.dart';

import '../../../helpers/learned_fixtures.dart';

/// The steps for „Zwiebel" on a page; the test page shows its extra, the
/// Alternativen page its uri.
Future<void> _pump(WidgetTester tester, {required bool canTest}) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            const Scaffold(body: FindingNextSteps(name: 'Zwiebel')),
      ),
      GoRoute(
        path: RoutePaths.toleranceTest,
        builder: (_, state) {
          final s = state.extra! as TestSubject;
          return Text('test ${s.kind} ${s.key} ${s.name}');
        },
      ),
      GoRoute(
        path: RoutePaths.ingredientSuggestions,
        builder: (_, state) => Text('alternativen ${state.uri}'),
      ),
    ],
  );
  return tester.pumpWidget(
    ProviderScope(
      overrides: [canOfferTestProvider.overrideWithValue(canTest)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
}

void main() {
  testWidgets('[Testen] opens the test intro for the ingredient (as picked)', (
    tester,
  ) async {
    await _pump(tester, canTest: true);
    await tester.tap(find.byKey(FindingNextSteps.testKey('Zwiebel')));
    await tester.pumpAndSettle();
    expect(find.text('test ingredient zwiebel Zwiebel'), findsOneWidget);
  });

  testWidgets('[Alternativen] opens the Alternativen searched for it', (
    tester,
  ) async {
    await _pump(tester, canTest: true);
    await tester.tap(find.byKey(FindingNextSteps.alternativesKey('Zwiebel')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'alternativen ${RoutePaths.ingredientSuggestionsFor('Zwiebel')}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('no test may be offered: no [Testen]', (tester) async {
    await _pump(tester, canTest: false);
    expect(find.byKey(FindingNextSteps.testKey('Zwiebel')), findsNothing);
    expect(
      find.byKey(FindingNextSteps.alternativesKey('Zwiebel')),
      findsOneWidget,
    );
  });

  testWidgets('the buttons say what they do and are 48 tall', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, canTest: true);
    expect(find.bySemanticsLabel('Zwiebel testen'), findsOneWidget);
    expect(find.bySemanticsLabel('Alternativen zu Zwiebel'), findsOneWidget);
    for (final key in [
      FindingNextSteps.testKey('Zwiebel'),
      FindingNextSteps.alternativesKey('Zwiebel'),
    ]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
    }
    handle.dispose();
  });

  test('Home: steps only for a „Fällt mir auf" pick', () {
    expect(
      homeNextSteps(NoticedPick(learnedNoticed('Zwiebel'))),
      isA<FindingNextSteps>(),
    );
    expect(homeNextSteps(const NothingYetPick()), isNull);
    expect(homeNextSteps(null), isNull);
  });
}
