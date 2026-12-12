import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/widgets/common/fodmap_info_sheet.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/avoided_food.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/avoided_foods_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/patterns_access_provider.dart';
import 'package:belly_buddy/providers/plus_provider.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';
import 'package:belly_buddy/repositories/tolerance_test_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/patterns/tolerance_test_screen.dart';
import 'package:belly_buddy/screens/patterns/widgets/test_result_actions.dart';
import 'package:belly_buddy/services/insights/test_copy.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/common/bb_async_state.dart';
import 'package:belly_buddy/widgets/common/plus_locked_card.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/riverpod_helpers.dart';

const _zwiebel = TestSubject('ingredient', 'zwiebel', 'Zwiebel');
const _fructans = TestSubject('group', 'fructans', 'Fruktane');

/// Today in these tests: Friday, 27 Nov 2026.
final _now = DateTime(2026, 11, 27, 12);

StatItem _item(
  String key,
  String name, {
  List<String> groups = const [],
  StatLevel level = StatLevel.noticed,
}) => StatItem(
  kind: 'ingredient',
  key: key,
  name: name,
  level: level,
  exposed: 10,
  exposedHard: 6,
  unexposed: 30,
  unexposedHard: 3,
  groups: groups,
);

ToleranceTestView _test({
  String status = 'active',
  TestPhase phase = TestPhase.leaveOut,
  int dayIndex = 3,
  List<TestDayView> days = const [],
  TestResult? result,
}) => ToleranceTestView(
  id: 't1',
  subject: _zwiebel,
  origin: 'picked',
  status: status,
  phase: phase,
  // Consistent with today (27 Nov): day 3 started on 25 Nov; an over test's
  // result day is today.
  startsOn: phase == TestPhase.done
      ? DateTime(2026, 11, 19)
      : DateTime(2026, 11, 28 - dayIndex),
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: dayIndex,
  days: days,
  result: result,
);

PatternStats _stats({
  ToleranceTestView? test,
  TestSubject? proposal,
  bool restrictive = false,
  List<StatItem> ingredients = const [],
  List<StatItem> calm = const [],
}) => PatternStats(
  windowDays: 90,
  ratedDays: 41,
  hardDays: 9,
  ready: true,
  ingredients: ingredients,
  calm: calm,
  test: test,
  proposal: proposal,
  restrictive: restrictive,
);

class _FakeRepo implements ToleranceTestRepository {
  _FakeRepo(this.service);

  final FakePatternStatsService service;
  final starts = <({TestSubject subject, String origin, DateTime startsOn})>[];
  final stops = <String>[];
  Object? startError;

  /// What the stats show after a start.
  PatternStats? afterStart;

  @override
  Future<void> start(
    TestSubject s, {
    required String origin,
    required DateTime startsOn,
  }) async {
    if (afterStart != null) service.stats = afterStart!;
    if (startError != null) throw startError!;
    starts.add((subject: s, origin: origin, startsOn: startsOn));
  }

  @override
  Future<void> stop(String id) async {
    stops.add(id);
    service.stats = _stats();
  }

  @override
  Future<void> complete(String id) async {}
}

/// The avoid list in memory: records [avoid] calls; [ok] false = not
/// written.
class _FakeAvoided extends AvoidedFoodsNotifier {
  _FakeAvoided([this.initial = const []]);

  final List<AvoidedFood> initial;
  final calls = <({TestSubject s, AvoidSource source, String? testId})>[];
  bool ok = true;

  @override
  Future<List<AvoidedFood>> build() async => initial;

  /// When set, [avoid] waits for it (the row is in the list meanwhile, as
  /// the real notifier's optimistic add).
  Completer<void>? gate;

  @override
  Future<bool> avoid(
    TestSubject s, {
    AvoidSource source = AvoidSource.manual,
    String? testId,
  }) async {
    calls.add((s: s, source: source, testId: testId));
    final before = state.value ?? const <AvoidedFood>[];
    state = AsyncData([
      AvoidedFood(
        id: 'a${calls.length}',
        subject: s,
        source: source,
        testId: testId,
        createdAt: DateTime.utc(2026, 11, 27),
      ),
      ...before,
    ]);
    await gate?.future;
    if (!ok) state = AsyncData(before);
    return ok;
  }
}

/// A stats service whose fetch waits for [gate].
class _HeldService extends FakePatternStatsService {
  final gate = Completer<void>();

  @override
  Future<PatternStats> fetch() async {
    await gate.future;
    return super.fetch();
  }
}

/// A stats service whose fetches after the first never answer (another
/// user's stats loading).
class _HangsAfterFirst extends FakePatternStatsService {
  @override
  Future<PatternStats> fetch() =>
      calls == 0 ? super.fetch() : Completer<PatternStats>().future;
}

Future<_FakeRepo> _pump(
  WidgetTester tester,
  PatternStats stats, {
  Object? extra,
  bool plusLocked = false,
  int? journeyDays = 14,
  FakePatternStatsService? service,
  SwitchableUserId? user,
  FakeNotificationRepository? notifications,
  UserProfile? profile,
  bool avoidAvailable = false,
  _FakeAvoided? avoided,
  Size viewSize = const Size(402, 2400),
  ToleranceTests? tests,
}) async {
  tester.view
    ..physicalSize = viewSize
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final svc = service ?? FakePatternStatsService(stats: stats);
  svc
    ..stats = stats
    ..tests = tests;
  final repo = _FakeRepo(svc);
  final router = GoRouter(
    initialLocation: RoutePaths.toleranceTest,
    initialExtra: extra,
    routes: [
      GoRoute(
        path: RoutePaths.toleranceTest,
        builder: (_, s) => ToleranceTestScreen(extra: s.extra),
      ),
      ...stubRoutes([
        RoutePaths.patterns,
        RoutePaths.plus,
        RoutePaths.ingredientSuggestions,
        RoutePaths.collection,
      ]),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        user?.override ?? currentUserIdProvider.overrideWithValue('u1'),
        buddyClockProvider.overrideWithValue(() => _now),
        plusAccessProvider.overrideWithValue(
          plusLocked ? PlusAccess.locked : PlusAccess.open,
        ),
        journeyDaysProvider.overrideWithValue(journeyDays),
        patternStatsServiceProvider.overrideWithValue(svc),
        toleranceTestRepositoryProvider.overrideWithValue(repo),
        // This device allows notifications unless a test says otherwise.
        notificationRepositoryProvider.overrideWithValue(
          notifications ?? FakeNotificationRepository(),
        ),
        profileRepositoryProvider.overrideWithValue(
          FakeProfileRepository()..seedProfile(profile ?? testUserProfile()),
        ),
        profileProviderSeededWith(profile ?? testUserProfile()),
        avoidListAvailableProvider.overrideWithValue(avoidAvailable),
        avoidedFoodsProvider.overrideWith(() => avoided ?? _FakeAvoided()),
      ],
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

final _start = find.byKey(ToleranceTestScreen.startKey);

void main() {
  group('test reminders off on this device', () {
    const line = 'Erinnerungen für deinen Test sind auf diesem Handy aus.';

    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('the OS forbids them: the line with „Einschalten", which '
        'takes the opt-in path', (tester) async {
      final os = FakeNotificationRepository()
        ..permission = NotificationPermission.notDetermined;
      await _pump(tester, _stats(test: _test()), notifications: os);

      expect(find.text(line), findsOneWidget);
      await tester.tap(find.text('Einschalten'));
      await tester.pumpAndSettle();
      expect(os.requests, 1);
      expect(find.text(line), findsNothing);
    });

    testWidgets('allowed: no line', (tester) async {
      await _pump(tester, _stats(test: _test()));
      expect(find.text(line), findsNothing);
    });

    testWidgets('the test reminders off: no line', (tester) async {
      await _pump(
        tester,
        _stats(test: _test()),
        notifications: FakeNotificationRepository()
          ..permission = NotificationPermission.denied,
        profile: testUserProfile().copyWith(testReminders: false),
      );
      expect(find.text(line), findsNothing);
    });

    testWidgets('no running test: no line', (tester) async {
      await _pump(
        tester,
        _stats(),
        extra: _zwiebel,
        notifications: FakeNotificationRepository()
          ..permission = NotificationPermission.denied,
      );
      expect(find.text(line), findsNothing);
    });
  });

  testWidgets('an active test over without its result yet: being evaluated, '
      'not the running view', (tester) async {
    await _pump(
      tester,
      _stats(test: _test(phase: TestPhase.done, dayIndex: 8)),
    );
    expect(find.text('Ich werte deinen Test gerade aus.'), findsOneWidget);
    expect(find.text('Tag 9 von 8'), findsNothing);
    expect(find.byKey(ToleranceTestScreen.stopKey), findsNothing);
    expect(_start, findsNothing);
  });

  testWidgets('reloading after a user change: loading, not the previous '
      'user\'s test', (tester) async {
    final user = SwitchableUserId('u1');
    await _pump(
      tester,
      _stats(test: _test()),
      service: _HangsAfterFirst(),
      user: user,
    );
    expect(find.byKey(ToleranceTestScreen.stopKey), findsOneWidget);

    user.set(
      ProviderScope.containerOf(
        tester.element(find.byType(ToleranceTestScreen)),
      ),
      'u2',
    );
    await tester.pump();
    expect(find.byKey(ToleranceTestScreen.stopKey), findsNothing);
    expect(find.byType(BbLoadingState), findsOneWidget);
  });

  testWidgets('opening the page within 30 s of a fetch does not refetch; '
      'the first load is not fetched twice', (tester) async {
    final svc = FakePatternStatsService();
    await _pump(tester, _stats(), service: svc);
    expect(svc.calls, 1);

    GoRouter.of(
      tester.element(find.byType(ToleranceTestScreen)),
    ).push(RoutePaths.toleranceTest);
    await tester.pumpAndSettle();

    expect(svc.calls, 1);
  });

  testWidgets('intro shows both phases with dates starting tomorrow and '
      'starts the test', (tester) async {
    final repo = await _pump(tester, _stats(), extra: _zwiebel);

    expect(find.text(TestCopy.title(_zwiebel)), findsOneWidget);
    expect(find.text(TestCopy.introBody(_zwiebel, 5, 3)), findsOneWidget);
    expect(
      find.text('Ohne: 28. Nov – 2. Dez · Mit: 3. Dez – 5. Dez'),
      findsOneWidget,
    );
    expect(find.text(TestCopy.doctor), findsOneWidget);
    expect(tester.getSize(_start).height, greaterThanOrEqualTo(48));

    repo.afterStart = _stats(test: _test(dayIndex: 0));
    await tester.tap(_start);
    await tester.pumpAndSettle();

    expect(repo.starts, hasLength(1));
    expect(repo.starts.single.subject, _zwiebel);
    expect(repo.starts.single.origin, 'picked');
    expect(repo.starts.single.startsOn, DateTime(2026, 11, 28));
    // The running test, no intro any more.
    expect(_start, findsNothing);
    expect(find.byKey(ToleranceTestScreen.stopKey), findsOneWidget);
  });

  testWidgets('without a subject the proposal is the intro, started as '
      '„proposed"', (tester) async {
    final repo = await _pump(tester, _stats(proposal: _zwiebel));
    expect(find.text(TestCopy.title(_zwiebel)), findsOneWidget);
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(repo.starts.single.origin, 'proposed');
  });

  testWidgets('the origin follows the entry point, not the value', (
    tester,
  ) async {
    // From a stats row: picked, even though it is the proposal too.
    var repo = await _pump(tester, _stats(proposal: _zwiebel), extra: _zwiebel);
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(repo.starts.single.origin, 'picked');

    // From the card's proposal.
    repo = await _pump(
      tester,
      _stats(),
      extra: const ToleranceTestProposed(_zwiebel),
    );
    expect(find.text(TestCopy.title(_zwiebel)), findsOneWidget);
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(repo.starts.single.origin, 'proposed');
  });

  testWidgets('group intro lists up to five eaten foods of that group', (
    tester,
  ) async {
    await _pump(
      tester,
      _stats(
        ingredients: [
          _item('zwiebel', 'Zwiebel', groups: ['fructans', 'gos']),
          _item('milch', 'Milch', groups: ['lactose']),
          _item('knoblauch', 'Knoblauch', groups: ['fructans']),
          _item('lauch', 'Lauch', groups: ['fructans']),
          _item('roggenbrot', 'Roggenbrot', groups: ['fructans']),
        ],
        calm: [
          _item(
            'weizenbrot',
            'Weizenbrot',
            groups: ['fructans'],
            level: StatLevel.calm,
          ),
          _item(
            'nudeln',
            'Nudeln',
            groups: ['fructans'],
            level: StatLevel.calm,
          ),
        ],
      ),
      extra: _fructans,
    );
    expect(
      find.text(
        'Lebensmittel mit Fruktanen sind bei dir zum Beispiel: Zwiebel, '
        'Knoblauch, Lauch, Roggenbrot, Weizenbrot.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a group nobody ate has no foods line', (tester) async {
    await _pump(tester, _stats(), extra: _fructans);
    expect(find.textContaining('sind bei dir zum Beispiel'), findsNothing);
    expect(_start, findsOneWidget);
  });

  testWidgets('running test: one dot per day, a marker on a not-kept day, '
      '„kein Eintrag" grey', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      _stats(
        test: _test(
          days: [
            TestDayView(
              day: DateTime(2026, 11, 25),
              phase: TestPhase.leaveOut,
              dayClass: DayClass.good,
              exposed: false,
            ),
            TestDayView(
              day: DateTime(2026, 11, 26),
              phase: TestPhase.leaveOut,
              dayClass: DayClass.hard,
              exposed: true,
            ),
            TestDayView(
              day: DateTime(2026, 11, 27),
              phase: TestPhase.leaveOut,
              dayClass: DayClass.none,
              exposed: false,
            ),
          ],
        ),
      ),
    );

    expect(find.text(TestCopy.title(_zwiebel)), findsOneWidget);
    // The phase, not „Tag 3 von 8" (W6).
    expect(find.text('Tag 3 von 5 ohne Zwiebel'), findsOneWidget);
    expect(find.text('Tag 3 von 8'), findsNothing);
    // The same guide as Home's card: the chip and „stattdessen".
    expect(find.text(TestCopy.todayWithout), findsOneWidget);
    expect(find.bySemanticsLabel('Heute ohne: Zwiebel'), findsOneWidget);
    expect(find.text(TestCopy.insteadAction), findsOneWidget);
    // Two groups with their dates; today ringed.
    expect(find.text('5 Tage weglassen\n25. Nov – 29. Nov'), findsOneWidget);
    expect(find.text('3 Tage wieder essen\n30. Nov – 2. Dez'), findsOneWidget);
    final gap =
        tester.getTopLeft(find.byKey(ToleranceTestScreen.dotKey(5))).dx -
        tester.getTopRight(find.byKey(ToleranceTestScreen.dotKey(4))).dx;
    final step =
        tester.getTopLeft(find.byKey(ToleranceTestScreen.dotKey(1))).dx -
        tester.getTopRight(find.byKey(ToleranceTestScreen.dotKey(0))).dx;
    expect(gap, greaterThan(step));
    for (var i = 0; i < 8; i++) {
      expect(find.byKey(ToleranceTestScreen.dotKey(i)), findsOneWidget);
    }
    expect(find.byKey(ToleranceTestScreen.dotKey(8)), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(ToleranceTestScreen.dotKey(1)),
        matching: find.byKey(ToleranceTestScreen.markerKey),
      ),
      findsOneWidget,
    );
    expect(find.byKey(ToleranceTestScreen.markerKey), findsOneWidget);
    expect(
      find.bySemanticsLabel('26. Nov: schwer, nicht eingehalten'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('27. Nov: kein Eintrag, heute'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('28. Nov: noch offen'), findsOneWidget);
    final none = tester.widget<Container>(
      find
          .descendant(
            of: find.byKey(ToleranceTestScreen.dotKey(2)),
            matching: find.byType(Container),
          )
          .first,
    );
    expect((none.decoration! as BoxDecoration).color, AppTheme.muted);
    // Today (27 Nov) is ringed.
    expect(
      (none.decoration! as BoxDecoration).border!.top.color,
      AppTheme.primary,
    );
    expect(find.text(TestCopy.notKept(1, _zwiebel)), findsOneWidget);
    expect(_start, findsNothing);
    handle.dispose();
  });

  testWidgets('reintroduction: „Tag 1 von 3 wieder mit Zwiebel" and „Heute '
      'wieder mit", no „stattdessen"', (tester) async {
    await _pump(
      tester,
      _stats(test: _test(phase: TestPhase.reintro, dayIndex: 6)),
    );
    expect(find.text('Tag 1 von 3 wieder mit Zwiebel'), findsOneWidget);
    expect(find.text('Heute wieder mit: Zwiebel'), findsOneWidget);
    expect(find.text(TestCopy.insteadAction), findsNothing);
  });

  testWidgets('a long test (7 + 5 days) fits a 320 px phone', (tester) async {
    await _pump(
      tester,
      _stats(
        test: ToleranceTestView(
          id: 't1',
          subject: _zwiebel,
          origin: 'picked',
          status: 'active',
          phase: TestPhase.leaveOut,
          startsOn: DateTime(2026, 11, 25),
          leaveOutDays: 7,
          reintroDays: 5,
          dayIndex: 3,
          days: const [],
        ),
      ),
      viewSize: const Size(320, 2400),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Tag 3 von 7 ohne Zwiebel'), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      expect(find.byKey(ToleranceTestScreen.dotKey(i)), findsOneWidget);
    }
    // Every dot inside the page.
    expect(
      tester.getRect(find.byKey(ToleranceTestScreen.dotKey(11))).right,
      lessThanOrEqualTo(320),
    );
  });

  testWidgets('stop: dialog, „Beenden" stops, „Weitermachen" keeps', (
    tester,
  ) async {
    final repo = await _pump(tester, _stats(test: _test()));
    final stop = find.byKey(ToleranceTestScreen.stopKey);
    expect(tester.getSize(stop).height, greaterThanOrEqualTo(48));

    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.text(TestCopy.stopTitle), findsOneWidget);
    expect(find.text(TestCopy.stopBody), findsOneWidget);
    expect(find.text(TestCopy.doctor), findsOneWidget);
    await tester.tap(find.text(TestCopy.stopKeep));
    await tester.pumpAndSettle();
    expect(repo.stops, isEmpty);
    expect(find.text(TestCopy.stopTitle), findsNothing);
    expect(stop, findsOneWidget);

    await tester.tap(stop);
    await tester.pumpAndSettle();
    await tester.tap(find.text(TestCopy.stopConfirm));
    await tester.pumpAndSettle();
    expect(repo.stops, ['t1']);
    // Stopped: no partial result, back to choosing.
    expect(stop, findsNothing);
    expect(find.text(TestCopy.pickerTitle), findsOneWidget);
  });

  testWidgets('restrictive: the page shows the restrictive text and no start '
      'button', (tester) async {
    await _pump(tester, _stats(restrictive: true));
    expect(find.text(TestCopy.restrictive), findsOneWidget);
    expect(_start, findsNothing);
    expect(find.text(TestCopy.pickerTitle), findsNothing);
  });

  testWidgets('restrictive with a subject: no intro, no start button', (
    tester,
  ) async {
    await _pump(tester, _stats(restrictive: true), extra: _zwiebel);
    expect(find.text(TestCopy.restrictive), findsOneWidget);
    expect(_start, findsNothing);
  });

  testWidgets('a start conflict reloads and shows the running test', (
    tester,
  ) async {
    final repo = await _pump(tester, _stats(), extra: _zwiebel);
    repo
      ..startError = const TestConflict()
      ..afterStart = _stats(test: _test());
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(find.text('Tag 3 von 5 ohne Zwiebel'), findsOneWidget);
    expect(find.byKey(ToleranceTestScreen.stopKey), findsOneWidget);
    expect(find.text(TestCopy.startFailed), findsNothing);
  });

  testWidgets('a failed start says so and keeps the intro', (tester) async {
    final repo = await _pump(tester, _stats(), extra: _zwiebel);
    repo.startError = Exception('offline');
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(find.text(TestCopy.startFailed), findsOneWidget);
    expect(_start, findsOneWidget);
  });

  testWidgets('no start before the stats have loaded', (tester) async {
    final held = _HeldService();
    await _pump(tester, _stats(), extra: _zwiebel, service: held);
    expect(_start, findsNothing);
    held.gate.complete();
    await tester.pumpAndSettle();
    expect(_start, findsOneWidget);
  });

  testWidgets('Muster locked (journey day 14, no Plus): the Plus card, no '
      'test content', (tester) async {
    await _pump(tester, _stats(proposal: _zwiebel), plusLocked: true);
    expect(find.byType(PlusLockedCard), findsOneWidget);
    expect(_start, findsNothing);
    expect(find.text(TestCopy.title(_zwiebel)), findsNothing);
  });

  testWidgets('Muster locked with a test from the free days running: it may '
      'finish (its day, phase, days and stop), no Plus card', (tester) async {
    final repo = await _pump(
      tester,
      _stats(proposal: _zwiebel),
      plusLocked: true,
      tests: ToleranceTests(
        test: _test(
          days: [
            TestDayView(
              day: DateTime(2026, 11, 25),
              phase: TestPhase.leaveOut,
              dayClass: DayClass.good,
              exposed: true,
            ),
          ],
        ),
      ),
    );
    expect(find.byType(PlusLockedCard), findsNothing);
    expect(find.text(TestCopy.title(_zwiebel)), findsOneWidget);
    expect(find.text('Tag 3 von 5 ohne Zwiebel'), findsOneWidget);
    // Its days, from tolerance-tests.
    expect(find.text(TestCopy.notKept(1, _zwiebel)), findsOneWidget);
    await tester.tap(find.byKey(ToleranceTestScreen.stopKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text(TestCopy.stopConfirm));
    await tester.pumpAndSettle();
    expect(repo.stops, ['t1']);
  });

  testWidgets('Muster locked, the test from the free days over: its result '
      'from tolerance-tests, no start', (tester) async {
    const result = TestResult(
      goodWithout: 4,
      countedWithout: 5,
      goodWith: 1,
      countedWith: 3,
      outcome: TestOutcome.worse,
    );
    await _pump(
      tester,
      _stats(proposal: _zwiebel),
      plusLocked: true,
      tests: ToleranceTests(
        test: _test(status: 'completed', phase: TestPhase.done, result: result),
      ),
    );
    for (final line in TestCopy.resultLines(_zwiebel, result)) {
      expect(find.text(line), findsOneWidget);
    }
    expect(find.byType(PlusLockedCard), findsNothing);
    expect(_start, findsNothing);
    expect(find.byKey(ToleranceTestScreen.retestKey), findsNothing);
  });

  testWidgets('Plus locked before journey day 14: the test is free', (
    tester,
  ) async {
    await _pump(
      tester,
      _stats(proposal: _zwiebel),
      plusLocked: true,
      journeyDays: 13,
    );
    expect(find.byType(PlusLockedCard), findsNothing);
    expect(find.text(TestCopy.title(_zwiebel)), findsOneWidget);
  });

  testWidgets('without proposal: the six groups; a group opens its intro', (
    tester,
  ) async {
    await _pump(tester, _stats());
    expect(find.text(TestCopy.pickerTitle), findsOneWidget);
    for (final g in TestCopy.groups) {
      final row = find.byKey(ToleranceTestScreen.groupKey(g.key));
      expect(row, findsOneWidget);
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
      expect(
        find.descendant(
          of: row,
          matching: find.text(TestCopy.groupPickerHints[g.key]!),
        ),
        findsOneWidget,
      );
    }
    await tester.tap(find.byKey(ToleranceTestScreen.groupKey('lactose')));
    await tester.pumpAndSettle();
    expect(find.text('Verträglichkeits-Test: Laktose'), findsOneWidget);
    expect(_start, findsOneWidget);
    // Replaced, not stacked.
    expect(
      find.byType(ToleranceTestScreen, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('the group picker explains the groups: „Was heißt das?"', (
    tester,
  ) async {
    await _pump(tester, _stats());
    await tester.ensureVisible(find.byKey(FodmapInfoLink.linkKey));
    await tester.tap(find.byKey(FodmapInfoLink.linkKey));
    await tester.pumpAndSettle();
    expect(find.byType(FodmapInfoSheet), findsOneWidget);
  });

  testWidgets('a finished test shows its result with both notes; unclear '
      'offers „Nochmal testen"', (tester) async {
    const result = TestResult(
      goodWithout: 1,
      countedWithout: 2,
      goodWith: 1,
      countedWith: 1,
      outcome: TestOutcome.unclear,
    );
    await _pump(
      tester,
      _stats(
        test: _test(status: 'completed', phase: TestPhase.done, result: result),
      ),
    );
    for (final line in TestCopy.resultLines(_zwiebel, result)) {
      expect(find.text(line), findsOneWidget);
    }
    await tester.tap(find.byKey(ToleranceTestScreen.retestKey));
    await tester.pumpAndSettle();
    expect(find.text(TestCopy.introBody(_zwiebel, 5, 3)), findsOneWidget);
    expect(_start, findsOneWidget);
    // Replaced, not stacked.
    expect(
      find.byType(ToleranceTestScreen, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('active past its end: the result, no start, no stop', (
    tester,
  ) async {
    const result = TestResult(
      goodWithout: 1,
      countedWithout: 1,
      goodWith: 0,
      countedWith: 0,
      outcome: TestOutcome.unclear,
    );
    await _pump(
      tester,
      _stats(
        test: _test(phase: TestPhase.done, dayIndex: 8, result: result),
      ),
      extra: _fructans,
    );
    expect(
      find.text(TestCopy.resultHeadline(_zwiebel, result)),
      findsOneWidget,
    );
    expect(find.byKey(ToleranceTestScreen.retestKey), findsNothing);
    expect(find.byKey(ToleranceTestScreen.stopKey), findsNothing);
    expect(_start, findsNothing);
  });

  testWidgets('„Testen" from the closing line skips the last result', (
    tester,
  ) async {
    const result = TestResult(
      goodWithout: 4,
      countedWithout: 5,
      goodWith: 1,
      countedWith: 3,
      outcome: TestOutcome.worse,
    );
    await _pump(
      tester,
      _stats(
        test: _test(status: 'completed', phase: TestPhase.done, result: result),
      ),
      extra: const ToleranceTestPick(),
    );
    expect(find.text(TestCopy.pickerTitle), findsOneWidget);
    expect(find.text(TestCopy.resultHeadline(_zwiebel, result)), findsNothing);
  });

  group('acting on a result', () {
    TestResult resultOf(TestOutcome o) => TestResult(
      goodWithout: 4,
      countedWithout: 5,
      goodWith: 1,
      countedWith: 3,
      outcome: o,
    );
    PatternStats finished(TestOutcome o) => _stats(
      test: _test(
        status: 'completed',
        phase: TestPhase.done,
        result: resultOf(o),
      ),
    );
    final avoidBtn = find.byKey(TestResultActions.avoidKey);
    final dontBtn = find.byKey(TestResultActions.dontAvoidKey);
    final alternatives = find.text(TestCopy.alternativesLink(_zwiebel));
    final recipes = find.text(TestCopy.recipesLink(_zwiebel));

    for (final o in [TestOutcome.worse, TestOutcome.slightlyWorse]) {
      testWidgets('${o.wire}: „Erstmal meiden" / „Nicht meiden" and both '
          'links', (tester) async {
        await _pump(tester, finished(o), avoidAvailable: true);
        expect(find.text(TestCopy.avoidAction), findsOneWidget);
        expect(find.text(TestCopy.dontAvoidAction), findsOneWidget);
        expect(alternatives, findsOneWidget);
        expect(recipes, findsOneWidget);
        expect(find.byKey(ToleranceTestScreen.retestKey), findsNothing);
      });
    }

    testWidgets('„Erstmal meiden" avoids with source test and the test id, '
        'then says what follows', (tester) async {
      final avoided = _FakeAvoided();
      await _pump(
        tester,
        finished(TestOutcome.worse),
        avoidAvailable: true,
        avoided: avoided,
      );
      await tester.tap(avoidBtn);
      await tester.pumpAndSettle();
      expect(avoided.calls.single.s, _zwiebel);
      expect(avoided.calls.single.source, AvoidSource.test);
      expect(avoided.calls.single.testId, 't1');
      expect(find.text(TestCopy.avoided(_zwiebel)), findsOneWidget);
      expect(avoidBtn, findsNothing);
      expect(dontBtn, findsNothing);
      expect(
        find.text(
          'Okay. Ich markiere Zwiebel jetzt in Rezepten und zeig dir '
          'Alternativen.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('removed from the list meanwhile (e.g. in Profil): the '
        'confirmation goes, the buttons come back', (tester) async {
      final avoided = _FakeAvoided();
      await _pump(
        tester,
        finished(TestOutcome.worse),
        avoidAvailable: true,
        avoided: avoided,
      );
      await tester.tap(avoidBtn);
      await tester.pumpAndSettle();
      expect(find.text(TestCopy.avoided(_zwiebel)), findsOneWidget);
      avoided.state = const AsyncData([]);
      await tester.pumpAndSettle();
      expect(find.text(TestCopy.avoided(_zwiebel)), findsNothing);
      expect(avoidBtn, findsOneWidget);
    });

    testWidgets('a failed avoid brings the buttons back and says so', (
      tester,
    ) async {
      final avoided = _FakeAvoided()..ok = false;
      await _pump(
        tester,
        finished(TestOutcome.worse),
        avoidAvailable: true,
        avoided: avoided,
      );
      await tester.tap(avoidBtn);
      await tester.pumpAndSettle();
      expect(avoidBtn, findsOneWidget);
      expect(find.text(TestCopy.avoided(_zwiebel)), findsNothing);
      expect(find.text(ErrorCopy.generic), findsOneWidget);
    });

    testWidgets('„Nicht meiden" hides the buttons and stores nothing', (
      tester,
    ) async {
      final avoided = _FakeAvoided();
      await _pump(
        tester,
        finished(TestOutcome.slightlyWorse),
        avoidAvailable: true,
        avoided: avoided,
      );
      await tester.tap(dontBtn);
      await tester.pumpAndSettle();
      expect(avoidBtn, findsNothing);
      expect(avoided.calls, isEmpty);
      expect(alternatives, findsOneWidget);
    });

    testWidgets('already avoided: no buttons', (tester) async {
      await _pump(
        tester,
        finished(TestOutcome.worse),
        avoidAvailable: true,
        avoided: _FakeAvoided([
          AvoidedFood(
            id: 'x',
            subject: _zwiebel,
            source: AvoidSource.manual,
            createdAt: DateTime.utc(2026, 11, 1),
          ),
        ]),
      );
      expect(avoidBtn, findsNothing);
      expect(alternatives, findsOneWidget);
    });

    testWidgets('avoid list not open (policy): no avoid buttons, the links '
        'stay', (tester) async {
      await _pump(tester, finished(TestOutcome.worse));
      expect(avoidBtn, findsNothing);
      expect(dontBtn, findsNothing);
      expect(alternatives, findsOneWidget);
      expect(recipes, findsOneWidget);
    });

    testWidgets('unclear: only „Nochmal testen"', (tester) async {
      await _pump(tester, finished(TestOutcome.unclear), avoidAvailable: true);
      expect(find.byKey(ToleranceTestScreen.retestKey), findsOneWidget);
      expect(avoidBtn, findsNothing);
      expect(alternatives, findsNothing);
      expect(recipes, findsNothing);
    });

    for (final o in [TestOutcome.better, TestOutcome.noDifference]) {
      testWidgets('${o.wire}: no actions', (tester) async {
        await _pump(tester, finished(o), avoidAvailable: true);
        expect(avoidBtn, findsNothing);
        expect(alternatives, findsNothing);
        expect(find.byKey(ToleranceTestScreen.retestKey), findsNothing);
      });
    }

    testWidgets('„Alternativen zu" opens Alternativen searching the '
        'ingredient; „Rezepte ohne" the collection', (tester) async {
      await _pump(tester, finished(TestOutcome.worse));
      await tester.tap(alternatives);
      await tester.pumpAndSettle();
      expect(find.text('page:${RoutePaths.ingredientSuggestions}'), findsOne);
      final router = GoRouter.of(
        tester.element(find.text('page:${RoutePaths.ingredientSuggestions}')),
      );
      expect(
        router.state.uri.toString(),
        RoutePaths.ingredientSuggestionsFor('Zwiebel'),
      );
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(recipes);
      await tester.pumpAndSettle();
      final page = find.text('page:${RoutePaths.collection}');
      expect(page, findsOne);
      // Without the subject, pushed: back returns to the result.
      expect(
        GoRouter.of(tester.element(page)).state.uri.toString(),
        RoutePaths.collectionWithout(
          kind: 'ingredient',
          key: _zwiebel.key,
          name: _zwiebel.name,
        ),
      );
      GoRouter.of(tester.element(page)).pop();
      await tester.pumpAndSettle();
      expect(recipes, findsOneWidget);
    });

    testWidgets('while „Erstmal meiden" is stored: the button is busy, no '
        'confirmation yet; it comes once stored', (tester) async {
      final avoided = _FakeAvoided()..gate = Completer<void>();
      await _pump(
        tester,
        finished(TestOutcome.worse),
        avoidAvailable: true,
        avoided: avoided,
      );
      await tester.tap(avoidBtn);
      await tester.pump();
      expect(avoidBtn, findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(TestCopy.avoided(_zwiebel)), findsNothing);
      avoided.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(TestCopy.avoided(_zwiebel)), findsOneWidget);
      expect(avoidBtn, findsNothing);
    });

    testWidgets('„Nochmal" from the snack after leaving the page: no error, '
        'no second avoid', (tester) async {
      final avoided = _FakeAvoided()..ok = false;
      await _pump(
        tester,
        finished(TestOutcome.worse),
        avoidAvailable: true,
        avoided: avoided,
      );
      await tester.tap(avoidBtn);
      await tester.pumpAndSettle();
      final retry = find.text(ErrorCopy.retryShort);
      expect(retry, findsOneWidget);
      GoRouter.of(
        tester.element(find.byType(ToleranceTestScreen)),
      ).go(RoutePaths.patterns);
      await tester.pumpAndSettle();
      expect(find.byType(ToleranceTestScreen), findsNothing);
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(avoided.calls, hasLength(1));
    });

    testWidgets('avoid buttons are 48 high', (tester) async {
      await _pump(tester, finished(TestOutcome.worse), avoidAvailable: true);
      expect(tester.getSize(avoidBtn).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(dontBtn).height, greaterThanOrEqualTo(48));
      expect(
        tester.getSize(find.byKey(TestResultActions.alternativesKey)).height,
        greaterThanOrEqualTo(48),
      );
    });
  });
}
