// ignore_for_file: invalid_use_of_internal_member
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/providers/drink_tracker_provider.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/trackers/drink/drink_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/drink/widgets/quick_drink_grid.dart';
import 'package:belly_buddy/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/toilet/toilet_tracker_screen.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';
import 'package:belly_buddy/widgets/common/mascot_image.dart';

import '../../helpers/app_host.dart' show germanRouterApp;
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';

const _askTitle = 'Änderungen verwerfen?';

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  FakeEntryRepository? entries,
}) async {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(path: '/t', builder: (_, _) => screen),
    ],
  );
  final List<Override> overrides = [
    entryRepositoryProvider.overrideWithValue(entries ?? FakeEntryRepository()),
    drinkRepositoryProvider.overrideWithValue(
      FakeDrinkRepository()..seedDrinks([testDrink()]),
    ),
    buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
    currentUserIdProvider.overrideWithValue('test-user'),
  ];
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: ProviderContainer.test(overrides: overrides),
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  router.push('/t');
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

/// [screen] as the only route (a notification's `go()` to the tracker),
/// with Home at [RoutePaths.dashboard].
Future<void> _pumpAlone(WidgetTester tester, Widget screen) async {
  final router = GoRouter(
    initialLocation: '/t',
    routes: [
      GoRoute(
        path: RoutePaths.dashboard,
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(path: '/t', builder: (_, _) => screen),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: ProviderContainer.test(
        overrides: [
          entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
          buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
          currentUserIdProvider.overrideWithValue('test-user'),
        ],
      ),
      child: germanRouterApp(router),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.arrow_back));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

final _tomorrow = DateTime.now().add(const Duration(days: 1));

void main() {
  group('Klo', () {
    testWidgets('back without changes pops', (tester) async {
      await _pump(tester, const ToiletTrackerScreen());
      await _back(tester);
      expect(find.text(_askTitle), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('back after moving the slider asks', (tester) async {
      await _pump(tester, const ToiletTrackerScreen());
      await tester.tapAt(
        tester.getTopLeft(find.byType(Slider)) + const Offset(24, 24),
      );
      await tester.pump();
      await _back(tester);
      expect(find.text(_askTitle), findsOneWidget);
      expect(find.text('home-sentinel'), findsNothing);
    });

    testWidgets('a time in the future is refused and not saved', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await _pump(
        tester,
        ToiletTrackerScreen(initialDate: _tomorrow),
        entries: entries,
      );
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(futureTimeMessage), findsOneWidget);
      expect(entries.inserted, isEmpty);
    });
  });

  group('Bauchgefühl', () {
    testWidgets('back without changes pops', (tester) async {
      await _pump(tester, const GutFeelingTrackerScreen());
      await _back(tester);
      expect(find.text(_askTitle), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('back after a slider change asks', (tester) async {
      await _pump(tester, const GutFeelingTrackerScreen());
      final mascot = find.byWidgetPredicate(
        (w) => w is MascotImage && w.assetPath == AppConstants.mascotCramp,
      );
      await tester.ensureVisible(mascot);
      await tester.tap(mascot);
      await tester.pump();
      await _back(tester);
      expect(find.text(_askTitle), findsOneWidget);
    });

    testWidgets('a time in the future is refused and not saved', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await _pump(
        tester,
        GutFeelingTrackerScreen(initialDate: _tomorrow),
        entries: entries,
      );
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(futureTimeMessage), findsOneWidget);
      expect(entries.inserted, isEmpty);
    });
  });

  group('opened as the only route (from a notification)', () {
    Future<void> changeGutFeeling(WidgetTester tester) async {
      final mascot = find.byWidgetPredicate(
        (w) => w is MascotImage && w.assetPath == AppConstants.mascotCramp,
      );
      await tester.ensureVisible(mascot);
      await tester.tap(mascot);
      await tester.pump();
    }

    testWidgets('Bauchgefühl with changes: back asks, Verwerfen goes Home', (
      tester,
    ) async {
      await _pumpAlone(tester, const GutFeelingTrackerScreen());
      await changeGutFeeling(tester);
      await _back(tester);
      expect(find.text(_askTitle), findsOneWidget);
      expect(find.text('home-sentinel'), findsNothing);

      await tester.tap(find.text('Verwerfen'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('Bauchgefühl without changes: back goes Home', (tester) async {
      await _pumpAlone(tester, const GutFeelingTrackerScreen());
      await _back(tester);
      expect(find.text(_askTitle), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });
  });

  group('Getränk', () {
    testWidgets('back without a choice pops', (tester) async {
      await _pump(tester, const DrinkTrackerScreen());
      await _back(tester);
      expect(find.text(_askTitle), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('a time in the future is refused and not saved', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await _pump(
        tester,
        DrinkTrackerScreen(initialTrackedAt: _tomorrow),
        entries: entries,
      );
      await tester.tap(find.byKey(QuickDrinkGrid.tileKey('water-id')));
      await tester.pump();
      await tester.tap(find.text('330 ml'));
      await tester.pump();
      await tester.tap(find.byKey(DrinkTrackerScreen.saveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(futureTimeMessage), findsOneWidget);
      expect(entries.inserted, isEmpty);
    });

    testWidgets('back after changing the time asks', (tester) async {
      await _pump(tester, const DrinkTrackerScreen());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DrinkTrackerScreen)),
      );
      final notifier = container.read(drinkTrackerProvider.notifier);
      final startedAt = container.read(drinkTrackerProvider).trackedAt;
      notifier.setTrackedAt(startedAt.subtract(const Duration(hours: 1)));
      await tester.pump();
      await _back(tester);
      expect(find.text(_askTitle), findsOneWidget);
    });

    testWidgets('back after choosing a drink asks', (tester) async {
      await _pump(tester, const DrinkTrackerScreen());
      await tester.tap(find.byKey(QuickDrinkGrid.tileKey('water-id')));
      await tester.pump();
      await _back(tester);
      expect(find.text(_askTitle), findsOneWidget);
    });
  });
}
