// ignore_for_file: invalid_use_of_internal_member
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/screens/trackers/meal/meal_tracker_screen.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/widgets/buddy/buddy_reaction_view.dart';
import 'package:belly_buddy/widgets/buddy/log_success_hero.dart';
import 'package:belly_buddy/widgets/common/bb_success_overlay.dart';
import 'package:belly_buddy/widgets/common/mascot_image.dart';

import '../../../helpers/fakes.dart';
import '../../../helpers/layout_checks.dart';
import '../../../helpers/outbox_fakes.dart';
import '../../../helpers/riverpod_helpers.dart';
import '../../../helpers/widget_tester_helpers.dart';

List<Override> _overrides({EntryRepository? entries}) => [
  entryRepositoryProvider.overrideWithValue(entries ?? FakeEntryRepository()),
  ingredientRepositoryProvider.overrideWithValue(FakeIngredientRepository()),
  mealMediaRepositoryProvider.overrideWithValue(FakeMealMediaRepository()),
  buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
  currentUserIdProvider.overrideWithValue('test-user'),
];

/// An entry repository whose inserts fail (create-mode save errors).
class _FailingInsertEntryRepository extends FakeEntryRepository {
  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async => throw Exception('insert failed');
}

/// A valid 1×1 transparent PNG.
const _onePixelPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

void main() {
  group('MealTrackerScreen', () {
    testWidgets('an unnamed meal shows the question as the page title', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const MealTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text(MealTrackerScreen.appBarTitle), findsOneWidget);
      expect(find.text('Neue Mahlzeit'), findsNothing);
    });

    testWidgets('renders Speichern button', (tester) async {
      await tester.pumpWithProviders(
        const MealTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text('Speichern'), findsOneWidget);
    });

    testWidgets('the form has no Trinken eintragen button', (tester) async {
      await tester.pumpWithProviders(
        const MealTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text('Trinken eintragen'), findsNothing);
    });

    testWidgets('an unnamed meal has no edit icon next to the title', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const MealTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.byIcon(Icons.edit), findsNothing);
    });

    testWidgets('tapping save with the default title opens the naming sheet', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const MealTrackerScreen(),
        overrides: _overrides(),
      );
      // Two pumps: one for the first build, one for the post-frame callback
      // in MealTrackerScreen.initState that calls notifier.reset(). Seeding
      // the ingredient before that callback fires would be wiped.
      await tester.pump();
      await tester.pump();

      // _canSave requires at least one ingredient — seed via provider to
      // avoid driving the whole ingredient search UI.
      final element = tester.element(find.byType(MealTrackerScreen));
      ProviderScope.containerOf(
        element,
      ).read(mealTrackerProvider.notifier).addIngredient('Tomate');
      await tester.pump();

      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      // Sheet slide-in (~250ms). Fixed-duration pumps avoid the
      // autofocus-cursor-blink hang that breaks pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Gib deiner Mahlzeit einen Namen'), findsOneWidget);
    });

    for (final queued in [false, true]) {
      testWidgets(
        queued
            ? 'a meal that waits in the outbox says so and offers no recipe'
            : 'a sent meal says nothing about the phone and offers a recipe',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          await tester.pumpWithProviders(
            const MealTrackerScreen(),
            overrides: [
              ..._overrides(),
              if (queued)
                entryWriterProvider.overrideWithValue(QueuedEntryWriter()),
            ],
          );
          await tester.pump();
          await tester.pump();
          final container = ProviderScope.containerOf(
            tester.element(find.byType(MealTrackerScreen)),
          );
          container.read(mealTrackerProvider.notifier)
            ..addIngredient('Tomate')
            ..setTitle('Tomatensalat');
          await tester.pump();

          await tester.ensureVisible(
            find.byKey(MealTrackerScreen.mealEditSaveKey),
          );
          await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));

          expect(find.text('Eingetragen!'), findsOneWidget);
          expect(
            find.text(ErrorCopy.savedOnPhone),
            queued ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Als Rezept speichern'),
            queued ? findsNothing : findsOneWidget,
          );
          expect(container.read(buddyEventsProvider)?.kind, EntryKind.meal);
        },
      );
    }

    testWidgets(
      'successful save emits a Buddy event and shows the eating Buddy above '
      'the success actions',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWithProviders(
          const MealTrackerScreen(),
          overrides: _overrides(),
        );
        // First build + the post-frame reset() in initState.
        await tester.pump();
        await tester.pump();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
        );
        final photo = Uint8List.fromList(_onePixelPng);
        // Backdated: the event carries the entry's time, not the save's.
        final lastNight = DateTime(2026, 11, 21, 20);
        container.read(mealTrackerProvider.notifier)
          ..addIngredient('Tomate')
          ..setTitle('Tomatensalat')
          ..setImage(photo, 'salat.jpg')
          ..setTrackedAt(lastNight);
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
        await tester.pump();
        // The Buddy animates forever: pump past the overlay intro only.
        await tester.pump(const Duration(milliseconds: 700));

        final event = container.read(buddyEventsProvider);
        expect(event?.kind, EntryKind.meal);
        expect(event?.sentiment, LogSentiment.good);
        expect(event?.trackedAt, lastNight);
        expect(find.text('Eingetragen!'), findsOneWidget);
        final view = tester.widget<BuddyReactionView>(
          find.byType(BuddyReactionView),
        );
        expect(view.kind, EntryKind.meal);
        expect(view.foodImageBytes, same(photo));
        expect(find.byType(MascotImage), findsNothing);
        expect(find.text('Trinken eintragen'), findsOneWidget);
        expect(find.text('Als Rezept speichern'), findsOneWidget);
      },
    );

    testWidgets(
      'success screen: „Trinken eintragen" is one button with a 48 px target',
      (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWithProviders(
          const MealTrackerScreen(),
          overrides: _overrides(),
        );
        await tester.pump();
        await tester.pump();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
        );
        container.read(mealTrackerProvider.notifier)
          ..addIngredient('Tomate')
          ..setTitle('Tomatensalat');
        await tester.pump();
        await tester.ensureVisible(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));

        final node = tester.getSemantics(find.text('Trinken eintragen'));
        expect(node.label, 'Trinken eintragen');
        expect(node, isSemantics(isButton: true, hasTapAction: true));
        expect(
          node.rect.height,
          greaterThanOrEqualTo(AppConstants.minTapTarget),
        );
        expect(
          node.rect.width,
          greaterThanOrEqualTo(AppConstants.minTapTarget),
        );
        handle.dispose();
      },
    );

    testWidgets('failed save emits no Buddy event and stays on the form', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const MealTrackerScreen(),
        overrides: _overrides(entries: _FailingInsertEntryRepository()),
      );
      await tester.pump();
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
      );
      container.read(mealTrackerProvider.notifier)
        ..addIngredient('Tomate')
        ..setTitle('Tomatensalat');
      await tester.pump();

      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(container.read(buddyEventsProvider), isNull);
      expect(find.byType(BuddyReactionView), findsNothing);
      expect(
        find.text('Speichern hat nicht geklappt. Versuch es bitte nochmal.'),
        findsOneWidget,
      );
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('the meal page fits 375×667 at text scale $scale with its '
          'circle, ignite row, actions and callout', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(750, 1334);
        tester.view.devicePixelRatio = 2;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final now = DateTime(2026, 11, 23, 14);

        final errors = await collectFlutterErrors(() async {
          await tester.pumpWithProviders(
            const MealTrackerScreen(),
            overrides: [
              ..._overrides(),
              buddyClockProvider.overrideWithValue(() => now),
              // Today's first entry: the tallest page, with the ignite row.
              buddyProvider.overrideWith(
                () => FakeBuddyNotifier(() => buddyStatus(streak: 4)),
              ),
            ],
          );
          await tester.pump();
          await tester.pump();
          final container = ProviderScope.containerOf(
            tester.element(find.byType(MealTrackerScreen)),
          );
          await container.read(buddyProvider.future);
          container.read(mealTrackerProvider.notifier)
            ..addIngredient('Tomate')
            ..setTitle('Tomatensalat')
            ..setTrackedAt(now);
          await tester.pump();
          await tester.ensureVisible(
            find.byKey(MealTrackerScreen.mealEditSaveKey),
          );
          await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
          await tester.pump();
          await pumpPastCharge(tester);
        });

        expect(find.byType(ChargingMeter), findsOneWidget);
        expect(find.byType(BuddyReactionView), findsOneWidget);
        expect(find.text('Trinken eintragen'), findsOneWidget);
        expect(find.text('Als Rezept speichern'), findsOneWidget);
        expect(find.text('Tippen zum Fortfahren'), findsOneWidget);
        expectSuccessPageFits(
          tester,
          errors,
          page: find.byType(BbSuccessOverlay),
        );
      });
    }
  });
}
