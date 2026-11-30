import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/avoided_food.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/avoided_foods_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/current_test_provider.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/patterns/widgets/finding_next_steps.dart';
import 'package:belly_buddy/screens/patterns/widgets/first_overview_card.dart';
import 'package:belly_buddy/screens/patterns/widgets/patterns_taste.dart';
import 'package:belly_buddy/services/insights/insight_copy.dart';
import 'package:belly_buddy/services/insights/test_copy.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';
import 'package:belly_buddy/widgets/common/plus_locked_card.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/purchases_fakes.dart';
import '../../../helpers/riverpod_helpers.dart';

class _Stats extends PatternStatsNotifier {
  _Stats(this.value);

  final PatternStats value;

  @override
  Future<PatternStats?> build() async => value;
}

class _Avoided extends AvoidedFoodsNotifier {
  @override
  Future<List<AvoidedFood>> build() async => [
    AvoidedFood(
      id: 'a1',
      subject: const TestSubject('ingredient', 'kaffee', 'Kaffee'),
      source: AvoidSource.manual,
      createdAt: DateTime(2026, 11, 20, 9),
    ),
  ];
}

final _stats = PatternStats(
  windowDays: 90,
  ratedDays: 40,
  hardDays: 9,
  ready: true,
  tested: [
    TestedItem(
      subject: const TestSubject('group', 'lactose', 'Laktose'),
      outcome: TestOutcome.worse,
      endedOn: DateTime(2026, 11, 20),
    ),
  ],
);

final _three = unlockedInsights(
  noticed: [
    noticedItem('Zwiebel'),
    noticedItem('Knoblauch'),
    noticedItem('Lauch'),
  ],
);

Future<void> _pump(
  WidgetTester tester,
  Insights insights, {
  Map<String, Object> prefs = const {},
  DateTime? unlockedAt,
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  tester.view
    ..physicalSize = const Size(390, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: ListView(children: [PatternsTaste(insights: insights)]),
        ),
      ),
      ...stubRoutes([RoutePaths.plus]),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserIdProvider.overrideWithValue(testUserId),
        buddyClockProvider.overrideWithValue(() => DateTime(2026, 11, 29, 10)),
        insightsProviderSeededWith(insights),
        learnedFoodsProvider.overrideWithValue(LearnedFoods.none),
        patternStatsProvider.overrideWith(() => _Stats(_stats)),
        // Locked: core answers 402, the tests come from the user's rows.
        ownTestsProvider.overrideWith(
          (_) async => [
            toleranceTestFromRow(const {
              'id': 't0',
              'subject_kind': 'group',
              'subject_key': 'lactose',
              'subject_name': 'Laktose',
              'origin': 'picked',
              'status': 'completed',
              'starts_on': '2026-11-01',
              'leave_out_days': 5,
              'reintro_days': 3,
            }, today: DateTime(2026, 11, 29)),
          ],
        ),
        avoidListAvailableProvider.overrideWithValue(true),
        profileProviderSeededWith(
          testUserProfile().copyWith(patternsUnlockedAt: unlockedAt),
        ),
        avoidedFoodsProvider.overrideWith(_Avoided.new),
        ...patternsLockedOverrides,
      ],
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Review Focus 4: the first item in full with its next steps, '
      'the other two as rows without names, the calm Plus card', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, _three);

    expect(
      find.text(
        'Zwiebel · an 4 von 5 schweren Tagen dabei · an guten Tagen: '
        '1 von 6',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(FindingNextSteps.alternativesKey('Zwiebel')),
      findsOneWidget,
    );
    // Tests need Plus: no „Testen" for a locked user.
    expect(find.byKey(FindingNextSteps.testKey('Zwiebel')), findsNothing);
    expect(find.textContaining('Knoblauch'), findsNothing);
    expect(find.textContaining('Lauch'), findsNothing);
    expect(find.text('2 WEITERE MUSTER'), findsOneWidget);
    expect(
      find.bySemanticsLabel('2 weitere Muster, mit Belly Buddy Plus'),
      findsOneWidget,
    );
    expect(find.byType(PlusLockedCard), findsOneWidget);
    expect(find.text('Alle Muster mit Belly Buddy Plus'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('„Deine Tests" and „Meide ich gerade" stay reachable', (
    tester,
  ) async {
    await _pump(tester, _three);
    // Locked: the user's own finished test, name and days, no result badge.
    expect(find.text('Laktose'), findsWidgets);
    expect(find.text(TestCopy.badge(TestOutcome.worse)), findsNothing);
    expect(find.textContaining('Kaffee'), findsWidgets);
  });

  testWidgets('the lock\'s first week: honest that all was free', (
    tester,
  ) async {
    await _pump(tester, _three, unlockedAt: DateTime.utc(2026, 11, 20, 9));
    expect(
      find.textContaining('Bis hier waren alle Muster frei.'),
      findsOneWidget,
    );
  });

  testWidgets('the lock\'s first week, but the Muster unlocked only once '
      'locked: the plain line', (tester) async {
    await _pump(tester, _three, unlockedAt: DateTime.utc(2026, 11, 29, 9));
    expect(find.textContaining('Bis hier'), findsNothing);
    expect(
      find.textContaining('Eine Beobachtung zeig ich dir gratis.'),
      findsOneWidget,
    );
  });

  testWidgets('after the first week: the plain line', (tester) async {
    await _pump(
      tester,
      _three,
      prefs: {
        '${AppConstants.keyPatternsLockedSincePrefix}$testUserId': '2026-11-15',
      },
    );
    expect(find.textContaining('Bis hier'), findsNothing);
    expect(
      find.textContaining('Eine Beobachtung zeig ich dir gratis.'),
      findsOneWidget,
    );
  });

  testWidgets('nothing stands out yet: the first overview, no hidden rows', (
    tester,
  ) async {
    await _pump(tester, unlockedInsights());
    expect(find.byKey(FirstOverviewCard.cardKey), findsOneWidget);
    // No calendar here: the card doesn't point at one.
    expect(find.textContaining('Hier siehst du'), findsNothing);
    expect(find.text(InsightCopy.overviewLineWithoutDays), findsOneWidget);
    expect(find.byKey(PatternsTaste.hiddenKey), findsNothing);
    expect(find.byType(PlusLockedCard), findsOneWidget);
  });

  testWidgets('the Plus card opens /plus', (tester) async {
    await _pump(tester, _three);
    await tester.tap(find.byKey(PlusLockedCard.openKey));
    await tester.pumpAndSettle();
    expect(find.text('page:/plus'), findsOneWidget);
  });
}
