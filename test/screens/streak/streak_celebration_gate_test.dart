import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/home_cover_provider.dart';
import 'package:belly_buddy/providers/streak_celebration_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy/streak_goal_picker.dart';
import 'package:belly_buddy/screens/streak/streak_celebration_gate.dart';
import 'package:belly_buddy/screens/streak/streak_celebration_screen.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart' show WriteResult;
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/trackers/entry_logger.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';

/// The real clock: an entry ahead of it is refused.
final _now = DateTime.now();

/// Today on [_now] (a celebration of another day is dropped).
final _today = DateTime(_now.year, _now.month, _now.day);

final loggerKey = GlobalKey<_LoggerState>();

class _Insights extends InsightsNotifier {
  @override
  Future<Insights> build() async => lockedInsights();
}

/// A bare tracker page that logs through [EntryLogger].
class _Logger extends ConsumerStatefulWidget {
  const _Logger({super.key});

  @override
  ConsumerState<_Logger> createState() => _LoggerState();
}

class _LoggerState extends ConsumerState<_Logger> with EntryLogger<_Logger> {
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Text('page:logger'));
}

/// Logs each push of the celebration's page.
class _PushLog extends NavigatorObserver {
  _PushLog(this.pushes);

  final List<String> pushes;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name?.contains('streak-celebration') ?? false) {
      pushes.add('celebration');
    }
  }
}

StreakCelebration _celebration() =>
    StreakCelebration(day: 5, today: _today, weekBefore: const {});

void main() {
  group('streakCelebrationMayShow', () {
    for (final path in [
      RoutePaths.mealTracker,
      '/meal-tracker/abc',
      '/meal-tracker/abc/repeat',
      RoutePaths.drinkTracker,
      RoutePaths.toiletTracker,
      RoutePaths.gutFeelingTracker,
      RoutePaths.loading,
      RoutePaths.welcome,
      RoutePaths.auth,
      RoutePaths.registration,
      RoutePaths.healthConsent,
      RoutePaths.buddyOnboarding,
      RoutePaths.upgradeRequired,
      RoutePaths.streakCelebration,
      RoutePaths.streakLost,
      RoutePaths.patternsUnlocked,
      RoutePaths.plus,
    ]) {
      test('never over $path', () {
        expect(streakCelebrationMayShow(path: path, busy: false), isFalse);
      });
    }

    for (final path in [
      RoutePaths.dashboard,
      RoutePaths.diary,
      RoutePaths.patterns,
      RoutePaths.me,
    ]) {
      test('over $path', () {
        expect(streakCelebrationMayShow(path: path, busy: false), isTrue);
        expect(streakCelebrationMayShow(path: path, busy: true), isFalse);
      });
    }
  });

  group('StreakCelebrationGate', () {
    late ProviderContainer container;
    late GoRouter router;
    late List<String> pushes;

    setUp(() => SharedPreferences.setMockInitialValues({}));

    /// [goal]: the Buddy's streak goal (set: no goal ask after „Weiter
    /// so!"); [status]: the Buddy's status instead (default: a 4-day run).
    Future<void> pump(
      WidgetTester tester, {
      int? goal = 14,
      BuddyStatus Function()? status,
    }) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      pushes = [];
      container = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue('u1'),
          buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
          entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
          insightsProvider.overrideWith(_Insights.new),
          buddyProvider.overrideWith(
            () => FakeBuddyNotifier(
              status ?? () => buddyStatus(streak: 4, goal: goal),
            ),
          ),
          buddyClockProvider.overrideWithValue(() => _now),
          careNowProvider.overrideWithValue(CareNow.at(const CareLog(), _now)),
          routerProvider.overrideWith((ref) {
            final r = GoRouter(
              navigatorKey: navigatorKey,
              initialLocation: RoutePaths.dashboard,
              observers: [
                HomeCoverObserver(
                  () => ref.read(homeCoveredProvider.notifier),
                  navigators: [navigatorKey],
                ),
                _PushLog(pushes),
              ],
              routes: [
                ...stubRoutes([
                  RoutePaths.dashboard,
                  RoutePaths.diary,
                  RoutePaths.mealTracker,
                  RoutePaths.drinkTracker,
                  RoutePaths.patternsUnlocked,
                  RoutePaths.streakLost,
                ]),
                GoRoute(
                  path: RoutePaths.toiletTracker,
                  builder: (_, _) => _Logger(key: loggerKey),
                ),
                GoRoute(
                  path: RoutePaths.streakCelebration,
                  name: RouteNames.streakCelebration,
                  builder: (_, state) => StreakCelebrationScreen(
                    celebration: state.extra! as StreakCelebration,
                  ),
                ),
              ],
            );
            ref.onDispose(r.dispose);
            return r;
          }),
        ],
      );
      router = container.read(routerProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (_, child) => StreakCelebrationGate(child: child!),
          ),
        ),
      );
      await tester.pump();
    }

    String? top() =>
        router.routerDelegate.currentConfiguration.lastOrNull?.matchedLocation;

    Future<void> offer() async {
      await container
          .read(streakCelebrationProvider.notifier)
          .offer(_celebration());
    }

    /// Waits out the settle delay.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump(AppConstants.streakCelebrationSettle);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(AppConstants.animMedium);
    }

    /// Plays the celebration through and taps „Weiter so!".
    Future<void> finish(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(StreakCelebrationScreen.continueKey));
      await tester.pumpAndSettle();
    }

    testWidgets('pending on Home → pushed after the settle delay', (
      tester,
    ) async {
      await pump(tester);
      await offer();
      await tester.pump(
        AppConstants.streakCelebrationSettle - const Duration(milliseconds: 50),
      );
      expect(top(), RoutePaths.dashboard);
      await settle(tester);
      expect(top(), RoutePaths.streakCelebration);
      expect(find.byType(StreakCelebrationScreen), findsOneWidget);
      expect(container.read(streakCelebrationProvider), isNull);
      await finish(tester);
    });

    testWidgets("pending while a tracker's success page is up → nothing; "
        'after it pops → pushed', (tester) async {
      await pump(tester);
      unawaited(router.push(RoutePaths.mealTracker));
      await tester.pumpAndSettle();
      await offer();
      await settle(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(top(), RoutePaths.mealTracker);
      expect(pushes, isEmpty);
      expect(container.read(streakCelebrationProvider), isNotNull);

      router.pop();
      await tester.pump();
      await settle(tester);
      expect(top(), RoutePaths.streakCelebration);
      await finish(tester);
      expect(top(), RoutePaths.dashboard);
    });

    testWidgets('meal success → „Trinken eintragen" → drink success → closes '
        'both → pushed once on Home', (tester) async {
      await pump(tester);
      unawaited(router.push(RoutePaths.mealTracker));
      await tester.pumpAndSettle();
      await offer();
      // „Trinken eintragen" on the meal's success page.
      unawaited(router.push(RoutePaths.drinkTracker));
      await tester.pumpAndSettle();
      await settle(tester);
      expect(pushes, isEmpty);

      // The drink's page closes, then the meal's.
      router.pop();
      await tester.pump(const Duration(milliseconds: 100));
      router.pop();
      await tester.pump();
      await settle(tester);
      expect(pushes, ['celebration']);
      expect(top(), RoutePaths.streakCelebration);

      await finish(tester);
      expect(top(), RoutePaths.dashboard);
      expect(find.text('page:${RoutePaths.dashboard}'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(pushes, ['celebration']);
    });

    testWidgets('a sheet open over Home → waits until it closes', (
      tester,
    ) async {
      await pump(tester);
      final context = tester.element(find.text('page:${RoutePaths.dashboard}'));
      final sheet = showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 200, child: Text('sheet')),
      );
      await tester.pumpAndSettle();
      expect(container.read(homeCoveredProvider.notifier).busy, isTrue);
      await offer();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(pushes, isEmpty);

      Navigator.of(tester.element(find.text('sheet'))).pop();
      await sheet;
      await tester.pumpAndSettle();
      await settle(tester);
      expect(pushes, ['celebration']);
      await finish(tester);
    });

    testWidgets('„Weiter so!" returns to the page it covered', (tester) async {
      await pump(tester);
      router.go(RoutePaths.diary);
      await tester.pumpAndSettle();
      await offer();
      await settle(tester);
      expect(top(), RoutePaths.streakCelebration);
      await finish(tester);
      expect(top(), RoutePaths.diary);
      expect(find.text('page:${RoutePaths.diary}'), findsOneWidget);
    });

    testWidgets('no goal yet: the goal sheet after „Weiter so!", then back '
        'to the page it covered', (tester) async {
      await pump(tester, goal: null);
      router.go(RoutePaths.diary);
      await tester.pumpAndSettle();
      await offer();
      await settle(tester);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(StreakCelebrationScreen.continueKey));
      await tester.pumpAndSettle();
      expect(find.byType(StreakGoalPicker), findsOneWidget);
      expect(top(), RoutePaths.streakCelebration);

      await tester.ensureVisible(find.byKey(StreakGoalChooser.laterKey));
      await tester.tap(find.byKey(StreakGoalChooser.laterKey));
      await tester.pumpAndSettle();
      expect(find.byType(StreakGoalPicker), findsNothing);
      expect(top(), RoutePaths.diary);
      expect(find.text('page:${RoutePaths.diary}'), findsOneWidget);
    });

    testWidgets('never twice: a second offer the same day → one push', (
      tester,
    ) async {
      await pump(tester);
      await offer();
      await settle(tester);
      await finish(tester);
      expect(pushes, ['celebration']);

      await offer();
      expect(container.read(streakCelebrationProvider), isNull);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(pushes, ['celebration']);
      expect(top(), RoutePaths.dashboard);
    });

    testWidgets('idle while inactive (the splash)', (tester) async {
      await pump(tester);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (_, child) =>
                StreakCelebrationGate(active: false, child: child!),
          ),
        ),
      );
      await offer();
      await settle(tester);
      expect(pushes, isEmpty);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: (_, child) => StreakCelebrationGate(child: child!),
          ),
        ),
      );
      await settle(tester);
      expect(pushes, ['celebration']);
      await finish(tester);
    });

    testWidgets('never over „Muster frei!": waits until it closes', (
      tester,
    ) async {
      await pump(tester);
      unawaited(router.push(RoutePaths.patternsUnlocked));
      await tester.pumpAndSettle();
      await offer();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(pushes, isEmpty);
      expect(top(), RoutePaths.patternsUnlocked);

      router.pop();
      await tester.pumpAndSettle();
      await settle(tester);
      expect(pushes, ['celebration']);
      await finish(tester);
    });

    testWidgets('a flow from Home open → waits until it is done', (
      tester,
    ) async {
      await pump(tester);
      final flow = Completer<void>();
      final done = container
          .read(homeCoveredProvider.notifier)
          .whileOpen(() => flow.future);
      await offer();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(pushes, isEmpty);

      flow.complete();
      await done;
      await settle(tester);
      expect(pushes, ['celebration']);
      await finish(tester);
    });

    testWidgets('in the background → on resume', (tester) async {
      await pump(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await offer();
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(pushes, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(pushes, ['celebration']);
      await finish(tester);
    });

    testWidgets('celebration showing → „Rückgängig" → it closes, the day is '
        'freed, the next first entry offers it again', (tester) async {
      await pump(tester);
      // What today's first entry is captured against.
      await container.read(insightsProvider.future);
      await container.read(buddyProvider.future);
      const key = '${AppConstants.keyStreakCelebratedPrefix}u1';
      var deleted = 0;

      // A one-tap log on the tracker, which then closes.
      Future<void> logAndClose() async {
        unawaited(router.push(RoutePaths.toiletTracker));
        await tester.pumpAndSettle();
        // As the reload after the undo has it: today no longer counts.
        (container.read(buddyProvider.notifier) as FakeBuddyNotifier).push(
          buddyStatus(streak: 4),
        );
        final logger = loggerKey.currentState!;
        expect(
          await logger.logEntry(
            kind: EntryKind.toilet,
            trackedAt: _now,
            save: () async => WriteResult.sent,
          ),
          isTrue,
        );
        logger.offerUndo(
          message: 'Klo eingetragen.',
          delete: () async => deleted++,
          what: 'Klo',
        );
        router.pop();
        await tester.pump();
      }

      await logAndClose();
      await settle(tester);
      expect(top(), RoutePaths.streakCelebration);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(key), formatIsoDate(_now));

      // The undo SnackBar shows over the celebration too.
      await tester.pumpAndSettle();
      final undo = find.descendant(
        of: find.byType(StreakCelebrationScreen),
        matching: find.text('Rückgängig'),
      );
      expect(undo, findsOneWidget);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(deleted, 1);
      expect(find.byType(StreakCelebrationScreen), findsNothing);
      expect(top(), RoutePaths.dashboard);
      expect(prefs.containsKey(key), isFalse);
      expect(
        container.read(streakCelebrationProvider.notifier).celebratedOn(_now),
        isFalse,
      );

      await logAndClose();
      expect(container.read(streakCelebrationProvider)?.day, 5);
      await settle(tester);
      expect(pushes, ['celebration', 'celebration']);
      await finish(tester);
      // Let the undo SnackBar go.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });

    group('after a break (streak-lost page pending)', () {
      BuddyStatus broken() => buddyStatus(
        goal: 14,
        brokenRun: 12,
        announcements: const [BuddyAnnouncement.streakBroken],
      );

      /// Home's cue: the lost page over Home, marked shown once up, then
      /// „Neuer Anlauf" closes it.
      Future<void> homeShowsLostPage(WidgetTester tester) async {
        unawaited(router.push(RoutePaths.streakLost));
        await tester.pumpAndSettle();
        await container.read(buddyProvider.notifier).markAnnouncementsShown(
          const [BuddyAnnouncement.streakBroken],
        );
        await settle(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(pushes, isEmpty, reason: 'never over the lost page');
        expect(top(), RoutePaths.streakLost);
        router.pop();
        await tester.pump();
        await settle(tester);
      }

      testWidgets('a reminder push opens the tracker → log → the tracker '
          'closes: held (also on another tab) until the lost page was '
          'shown, then „Tag 1!"', (tester) async {
        await pump(tester, status: broken);
        await container.read(insightsProvider.future);
        await container.read(buddyProvider.future);
        // The push's tap: the tracker straight away.
        router.go(RoutePaths.toiletTracker);
        await tester.pumpAndSettle();
        expect(
          await loggerKey.currentState!.logEntry(
            kind: EntryKind.toilet,
            trackedAt: _now,
            save: () async => WriteResult.sent,
          ),
          isTrue,
        );
        await tester.pump();
        expect(container.read(streakCelebrationProvider)?.day, 1);
        // As the Buddy's reload after the log has it: the break stays
        // until its page was shown.
        (container.read(buddyProvider.notifier) as FakeBuddyNotifier).push(
          broken(),
        );

        // The tracker closes onto Home's tab, then the user looks at the
        // Tagebuch first.
        router.go(RoutePaths.diary);
        await tester.pumpAndSettle();
        await settle(tester);
        await tester.pump(const Duration(seconds: 2));
        expect(pushes, isEmpty);
        router.go(RoutePaths.dashboard);
        await tester.pumpAndSettle();
        await settle(tester);
        await tester.pump(const Duration(seconds: 2));
        expect(pushes, isEmpty);
        expect(container.read(streakCelebrationProvider), isNotNull);

        await homeShowsLostPage(tester);
        expect(pushes, ['celebration']);
        expect(top(), RoutePaths.streakCelebration);
        await finish(tester);
        expect(top(), RoutePaths.dashboard);
      });

      testWidgets('on Home: the lost page first, then „Tag 1!"', (
        tester,
      ) async {
        await pump(tester, status: broken);
        await container.read(buddyProvider.future);
        await container
            .read(streakCelebrationProvider.notifier)
            .offer(
              StreakCelebration(day: 1, today: _today, weekBefore: const {}),
            );
        await settle(tester);
        await tester.pump(const Duration(seconds: 2));
        expect(pushes, isEmpty);

        await homeShowsLostPage(tester);
        expect(pushes, ['celebration']);
        await finish(tester);
      });

      testWidgets('the break without its run (Home drops the cue): not held', (
        tester,
      ) async {
        await pump(
          tester,
          status: () => buddyStatus(
            goal: 14,
            announcements: const [BuddyAnnouncement.streakBroken],
          ),
        );
        await container.read(buddyProvider.future);
        await offer();
        await settle(tester);
        expect(pushes, ['celebration']);
        await finish(tester);
      });
    });
  });
}
