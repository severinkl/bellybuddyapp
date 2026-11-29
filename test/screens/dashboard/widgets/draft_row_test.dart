// ignore_for_file: invalid_use_of_internal_member
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/meal_draft_provider.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/dashboard/widgets/draft_row.dart';
import 'package:belly_buddy/screens/trackers/meal/meal_tracker_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/outbox_fakes.dart';
import '../../../helpers/reduce_motion.dart';

final _at = DateTime(2026, 11, 29, 7, 45);

void main() {
  testWidgets('the text, one button labelled with it, a 48 px target', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DraftRow(trackedAt: _at, onTap: () => taps++),
        ),
      ),
    );

    const text = 'Entwurf: Mahlzeit von 07:45 – fertig machen';
    expect(find.text(text), findsOneWidget);
    final node = tester.getSemantics(find.byKey(DraftRow.rowKey));
    expect(node.label, text);
    expect(node, isSemantics(isButton: true, hasTapAction: true));
    expect(
      tester.getSize(find.byKey(DraftRow.rowKey)).height,
      greaterThanOrEqualTo(AppConstants.minTapTarget),
    );
    await tester.tap(find.byKey(DraftRow.rowKey));
    expect(taps, 1);
    handle.dispose();
  });

  group('on Home', () {
    setUp(
      () => SharedPreferences.setMockInitialValues({
        AppConstants.keyNotificationModalShown: true,
      }),
    );

    Future<ProviderContainer> pumpHome(
      WidgetTester tester,
      FakeMealDraftStore store,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      reduceMotion(tester);
      final c = ProviderContainer.test(
        overrides: [
          ...baseOverrides(),
          mealDraftStoreProvider.overrideWith((ref) async => store),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const AppTestHost()),
      );
      await tester.pumpAndSettle();
      c.read(routerProvider).go(RoutePaths.dashboard);
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('no draft: no row', (tester) async {
      await pumpHome(tester, FakeMealDraftStore());
      expect(find.byType(DraftRow), findsNothing);
    });

    testWidgets('a tap opens the tracker with the draft, not analysed', (
      tester,
    ) async {
      final store = FakeMealDraftStore(
        MealTrackerState(
          title: 'Frühstück',
          ingredients: const ['Hafer'],
          trackedAt: _at,
        ),
      );
      final c = await pumpHome(tester, store);

      expect(
        find.text('Entwurf: Mahlzeit von 07:45 – fertig machen'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(DraftRow.rowKey));
      await tester.tap(find.byKey(DraftRow.rowKey));
      await tester.pumpAndSettle();

      expect(find.byType(MealTrackerScreen), findsOneWidget);
      final state = c.read(mealTrackerProvider);
      expect(state.title, 'Frühstück');
      expect(state.ingredients, ['Hafer']);
      expect(state.trackedAt, _at);
      expect(state.isAnalyzing, isFalse);
      expect(find.text('Frühstück'), findsWidgets);
    });
  });
}
