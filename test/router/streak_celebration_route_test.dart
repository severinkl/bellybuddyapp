import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/dashboard/dashboard_screen.dart';
import 'package:belly_buddy/screens/streak/streak_celebration_screen.dart';
import 'package:belly_buddy/screens/streak/streak_lost_screen.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';

import '../helpers/app_host.dart';
import '../helpers/fixtures.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    // The goal was asked before: „Weiter so!" closes at once.
    SharedPreferences.setMockInitialValues({
      '${AppConstants.keyStreakGoalAskedPrefix}$testUserId': true,
    });
    final container = ProviderContainer.test(overrides: baseOverrides());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AppTestHost(),
      ),
    );
    await tester.pumpAndSettle();
    container.read(routerProvider).go(RoutePaths.dashboard);
    await tester.pumpAndSettle();
    return container;
  }

  /// The top route's path.
  String? location(ProviderContainer c) => c
      .read(routerProvider)
      .routerDelegate
      .currentConfiguration
      .lastOrNull
      ?.matchedLocation;

  testWidgets('without a celebration (a deep link) it is Home', (tester) async {
    final container = await pumpApp(tester);
    container.read(routerProvider).go(RoutePaths.streakCelebration);
    await tester.pumpAndSettle();
    expect(location(container), RoutePaths.dashboard);
    expect(find.byType(StreakCelebrationScreen), findsNothing);
  });

  testWidgets('pushed over Home, „Weiter so!" goes back to it', (tester) async {
    final container = await pumpApp(tester);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    unawaited(
      container
          .read(routerProvider)
          .push(
            RoutePaths.streakCelebration,
            extra: StreakCelebration(day: 3, today: today, weekBefore: {}),
          ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(StreakCelebrationScreen), findsOneWidget);
    expect(location(container), RoutePaths.streakCelebration);

    await tester.tap(find.byKey(StreakCelebrationScreen.continueKey));
    await tester.pumpAndSettle();
    expect(find.byType(StreakCelebrationScreen), findsNothing);
    expect(location(container), RoutePaths.dashboard);
    expect(find.byType(DashboardScreen), findsOneWidget);
  });

  testWidgets('streak lost without a loss (a deep link) is Home', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    container.read(routerProvider).go(RoutePaths.streakLost);
    await tester.pumpAndSettle();
    expect(location(container), RoutePaths.dashboard);
    expect(find.byType(StreakLostScreen), findsNothing);
  });

  testWidgets('streak lost pushed over Home, „Neuer Anlauf" goes back to it', (
    tester,
  ) async {
    final container = await pumpApp(tester);
    unawaited(
      container
          .read(routerProvider)
          .push(
            RoutePaths.streakLost,
            extra: const StreakLoss(run: 12, record: 15),
          ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(location(container), RoutePaths.streakLost);
    expect(find.text('Rekord bleibt: 15 Tage'), findsOneWidget);

    await tester.tap(find.byKey(StreakLostScreen.restartKey));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(StreakLostScreen), findsNothing);
    expect(location(container), RoutePaths.dashboard);
  });
}
