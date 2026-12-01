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
import 'package:belly_buddy/screens/streak/streak_celebration_gate.dart';
import 'package:belly_buddy/screens/streak/streak_celebration_screen.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';

final _today = DateTime(2026, 12, 1);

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
      streakLostPath,
    ]) {
      test('never over $path', () {
        expect(streakCelebrationMayShow(path: path, popupOpen: false), isFalse);
      });
    }

    for (final path in [
      RoutePaths.dashboard,
      RoutePaths.diary,
      RoutePaths.patterns,
      RoutePaths.me,
    ]) {
      test('over $path', () {
        expect(streakCelebrationMayShow(path: path, popupOpen: false), isTrue);
        expect(streakCelebrationMayShow(path: path, popupOpen: true), isFalse);
      });
    }
  });

  group('StreakCelebrationGate', () {
    late ProviderContainer container;
    late GoRouter router;
    late List<String> pushes;

    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<void> pump(WidgetTester tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      pushes = [];
      container = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue('u1'),
          buddyProvider.overrideWith(
            () => FakeBuddyNotifier(() => buddyStatus(streak: 5)),
          ),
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
                ]),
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
      expect(container.read(homeCoveredProvider.notifier).popupOpen, isTrue);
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
  });
}
