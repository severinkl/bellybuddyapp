import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/screens/dashboard/widgets/care_ring.dart';
import 'package:belly_buddy/screens/dashboard/widgets/home_flame.dart';
import 'package:belly_buddy/widgets/buddy/buddy.dart';
import 'package:belly_buddy/widgets/buddy/buddy_flame_stage.dart';

import '../../helpers/ambient_animations.dart';

void main() {
  group('buddyPlacesIn', () {
    test('centres his square in the whole width', () {
      final (:buddy, :middle) = buddyPlacesIn(const Size(300, 300), 222);
      expect(middle, const Rect.fromLTRB(0, 0, 300, 300));
      expect(
        buddy,
        Rect.fromCenter(center: middle.center, width: 222, height: 222),
      );
    });

    test('between side columns, narrower where the middle is', () {
      final (:buddy, :middle) = buddyPlacesIn(
        const Size(300, 300),
        222,
        sideColumn: 60,
      );
      expect(middle, const Rect.fromLTRB(60, 0, 240, 300));
      expect(buddy.width, 180);
      expect(buddy.height, 222);
      expect(buddy.center, middle.center);
    });
  });

  group('BuddyFlameStage', () {
    tickBuddiesInTests();

    testWidgets('the flame behind him, his bubble on his head', (tester) async {
      final controller = BuddyController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: BuddyFlameStage(
                  controller: controller,
                  streak: 5,
                  lit: true,
                  diameter: 300,
                ),
              ),
            ),
          ),
        ),
      );
      controller.say('Hallo', duration: null);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(AppConstants.animNormal);
      await tester.pump(AppConstants.buddyBubbleTypeMax);

      expect(find.byType(HomeFlame), findsOneWidget);
      expect(tester.widget<HomeFlame>(find.byType(HomeFlame)).lit, isTrue);
      expect(find.byType(AnimatedBuddy), findsOneWidget);
      expect(
        tester.widget<AnimatedBuddy>(find.byType(AnimatedBuddy)).interactive,
        isFalse,
      );
      final stage = tester.getRect(find.byType(BuddyFlameStage));
      expect(stage.height, 300);
      final buddy = tester.getRect(find.byType(AnimatedBuddy));
      expect(buddy.width, CareRing.buddySideFor(300));
      expect(buddy.center.dx, closeTo(stage.center.dx, 0.01));
      final bubble = tester.getRect(find.byType(BuddyBubbleSlot));
      expect(
        bubble.bottom,
        closeTo(buddy.top + BuddyLayout(buddy.size).headTop, 0.01),
      );
      expect(find.text('Hallo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
