// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:belly_buddy/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/relief_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/services/relief/relief_content.dart';
import 'package:belly_buddy/widgets/common/mood_slider_row.dart';
import 'package:belly_buddy/widgets/common/note_field.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/daily_care.dart';
import 'package:belly_buddy/widgets/buddy/buddy_reaction_view.dart';
import 'package:belly_buddy/utils/gut_feeling_rating.dart';
import 'package:belly_buddy/widgets/buddy/log_success_hero.dart';
import 'package:belly_buddy/widgets/buddy/need_icon.dart';
import 'package:belly_buddy/widgets/common/bb_button.dart';
import 'package:belly_buddy/widgets/common/bb_success_overlay.dart';
import 'package:belly_buddy/widgets/common/mascot_image.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/utils/wall_clock.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/layout_checks.dart';
import '../../../helpers/outbox_fakes.dart';
import '../../../helpers/riverpod_helpers.dart';
import '../../../helpers/widget_tester_helpers.dart';
import '../../../helpers/reduce_motion.dart';

List<Override> _overrides([FakeEntryRepository? entries]) => [
  entryRepositoryProvider.overrideWithValue(entries ?? FakeEntryRepository()),
  buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
  currentUserIdProvider.overrideWithValue('test-user'),
];

void main() {
  group('GutFeelingTrackerScreen', () {
    testWidgets('renders screen appBar title', (tester) async {
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      // Use pump with duration to let entry animations start
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text("Wie geht's deinem Bauch?"), findsOneWidget);
    });

    testWidgets('is one screen: the sliders, no tabs, the Stimmung row '
        'closed', (tester) async {
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text("Wie geht's deinem Bauch?"), findsOneWidget);
      expect(find.text('Weiter'), findsNothing);
      expect(find.byType(PageView), findsNothing);
      expect(find.byType(Slider), findsNWidgets(4));
      expect(find.text('Stimmung (optional)'), findsOneWidget);
      expect(find.text('gestresst'), findsNothing);
    });

    testWidgets('the symptom sliders start at „gar nicht"', (tester) async {
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('gar nicht'), findsWidgets);
      expect(find.text('garnicht'), findsNothing);
    });

    testWidgets('VoiceOver reads each symptom slider by its name and as '
        '„N von 5", not in percent', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      // Past the entry fade-in (hidden from screen readers until shown).
      await tester.pump(const Duration(seconds: 1));

      final sliders = find.semantics
          .byFlag(SemanticsFlag.isSlider)
          .evaluate()
          .toList();
      expect(sliders, hasLength(4));
      for (var i = 0; i < 4; i++) {
        final node = sliders[i];
        expect(node.label, AppConstants.gutFeelingSymptoms[i]);
        expect(node.value, '1 von 5');
        expect(node.increasedValue, '2 von 5');
        expect(node.value, isNot(contains('%')));
      }
      semantics.dispose();
    });

    testWidgets('Speichern is pinned: visible without scrolling at text '
        'scale 1.0 and reachable at 2.0', (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final scale in [1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final errors = await collectFlutterErrors(() async {
          await tester.pumpWithProviders(
            const GutFeelingTrackerScreen(),
            overrides: _overrides(),
          );
          await tester.pump(const Duration(seconds: 1));
        });
        expect(errors, isEmpty, reason: '$scale');

        final save = find.text('Speichern');
        expect(save, findsOneWidget, reason: '$scale');
        expect(
          tester.getRect(save).bottom,
          lessThanOrEqualTo(tester.view.physicalSize.height / 2),
          reason: '$scale',
        );
        expect(find.text('Weiter'), findsNothing);
      }
    });

    testWidgets('successful save emits a Buddy event and shows the reaction', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(overrides: _overrides());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: GutFeelingTrackerScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      // The Buddy animates forever: pump past the overlay intro only.
      await tester.pump(const Duration(milliseconds: 700));

      final event = container.read(buddyEventsProvider);
      expect(event?.kind, EntryKind.gutFeeling);
      // All sliders at their default 1 → spiGut → good.
      expect(event?.sentiment, LogSentiment.good);
      expect(find.text('Eingetragen!'), findsOneWidget);
      final view = tester.widget<BuddyReactionView>(
        find.byType(BuddyReactionView),
      );
      expect(view.kind, EntryKind.gutFeeling);
      expect(view.sentiment, LogSentiment.good);
      expect(find.byType(MascotImage), findsNothing);
    });

    testWidgets('the Bauchgefühl page charges Bauchgefühl', (tester) async {
      SharedPreferences.setMockInitialValues({});
      // A past day's entry is logged at 12:00; the clock reads 12:00 too.
      await tester.pumpWithProviders(
        GutFeelingTrackerScreen(initialDate: DateTime(2026, 11, 23)),
        overrides: [
          ..._overrides(),
          buddyClockProvider.overrideWithValue(
            () => DateTime(2026, 11, 23, 12),
          ),
        ],
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      final meter = tester.widget<ChargingMeter>(find.byType(ChargingMeter));
      expect(meter.need, CareNeed.gutFeeling);
      expect(meter.from, AppConstants.careMeterFloor);
      expect(meter.to, 1.0);
      expect(
        find.descendant(
          of: find.byType(LogSuccessHero),
          matching: find.byType(BuddyReactionView),
        ),
        findsOneWidget,
      );
    });

    Future<ProviderContainer> saveWithLine(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(
        overrides: [
          ..._overrides(),
          buddyClockProvider.overrideWithValue(
            () => DateTime(2026, 11, 23, 12),
          ),
          insightsProviderSeededWith(lockedInsights()),
          careLogProvider.overrideWithValue(const CareLog()),
          buddyProvider.overrideWith(
            () => FakeBuddyNotifier(() => buddyStatus(streak: 4)),
          ),
        ],
      );
      await container.read(insightsProvider.future);
      await container.read(buddyProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: GutFeelingTrackerScreen(initialDate: DateTime(2026, 11, 23)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await pumpPastCharge(tester);
      return container;
    }

    testWidgets("the day's first Bauchgefühl, locked: the Buddy says how far "
        'it is', (tester) async {
      await saveWithLine(tester);

      const line = 'Notiert! Noch 4 Tage, dann schau ich nach ersten Mustern.';
      expect(find.text(line), findsOneWidget);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('fits 375×667 at text scale $scale with the line and the '
          'ignite row', (tester) async {
        tester.view.physicalSize = const Size(750, 1334);
        tester.view.devicePixelRatio = 2;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final errors = await collectFlutterErrors(() => saveWithLine(tester));

        expect(find.byKey(LogSuccessHero.igniteKey), findsOneWidget);
        expect(
          tester
              .widget<LogSuccessHero>(find.byType(LogSuccessHero))
              .moment
              .buddyLine,
          isNotNull,
        );
        expectSuccessPageFits(
          tester,
          errors,
          page: find.byType(BbSuccessOverlay),
        );
      });
    }

    Future<ProviderContainer> pumpTracker(
      WidgetTester tester,
      FakeEntryRepository entries,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(overrides: _overrides(entries));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: GutFeelingTrackerScreen()),
        ),
      );
      // Past the entry animation, so the mascots take taps.
      await tester.pump(const Duration(milliseconds: 700));
      return container;
    }

    Future<void> tapMascot(WidgetTester tester, String asset) async {
      final mascot = find.byWidgetPredicate(
        (w) => w is MascotImage && w.assetPath == asset,
      );
      await tester.ensureVisible(mascot);
      await tester.pump();
      await tester.tap(mascot);
      await tester.pump();
    }

    Future<void> saveUntouched(WidgetTester tester) async {
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
    }

    testWidgets('an untouched Stimmung row saves no mood values', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);

      await saveUntouched(tester);

      final saved = entries.inserted.single;
      for (final key in ['stress', 'happiness', 'energy', 'focus']) {
        expect(saved[key], isNull, reason: key);
      }
      expect(saved['body_feel'], isNull);
      expect(saved['bloating'], 1);
    });

    testWidgets('a mood slider the user moved is saved, the rest at the '
        'preset best value', (tester) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);
      await tester.ensureVisible(find.text('Stimmung (optional)'));
      await tester.tap(find.text('Stimmung (optional)'));
      await tester.pumpAndSettle();

      await tapMascot(tester, AppConstants.mascotStressed);
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      final saved = entries.inserted.single;
      expect(saved['stress'], 5);
      for (final key in ['happiness', 'energy', 'focus', 'body_feel']) {
        expect(saved[key], 1, reason: key);
      }
    });

    testWidgets('a note typed, the Notiz row closed and reopened: the whole '
        'note stays and is saved', (tester) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);
      // The header, not the open field's label of the same text.
      final row = find.text('Notiz (optional)').first;
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      final field = find.byKey(NoteField.fieldKey);
      for (final text in ['S', 'St', 'Stress']) {
        await tester.enterText(field, text);
      }
      await tester.pump();

      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<TextField>(field).controller!.text, 'Stress');
      await tester.enterText(field, 'Stress!');
      await tester.pump();

      await saveUntouched(tester);
      expect(entries.inserted.single['notes'], 'Stress!');
    });

    testWidgets('the Stimmung row opened: every slider is preset to the '
        'best value, shown set, and saved as 1', (tester) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);
      await tester.ensureVisible(find.text('Stimmung (optional)'));
      await tester.tap(find.text('Stimmung (optional)'));
      await tester.pumpAndSettle();
      expect(find.text('nicht eingestellt'), findsNothing);
      expect(
        find.text(
          'Voreingestellt ist das Beste – schieb, was heute anders ist.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      final saved = entries.inserted.single;
      for (final key in [
        'stress',
        'happiness',
        'energy',
        'focus',
        'body_feel',
      ]) {
        expect(saved[key], 1, reason: key);
      }
    });

    testWidgets('the Stimmung row opened and closed again still saves the '
        'mood the user saw', (tester) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);
      for (var i = 0; i < 2; i++) {
        await tester.ensureVisible(find.text('Stimmung (optional)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Stimmung (optional)'));
        await tester.pumpAndSettle();
      }

      await saveUntouched(tester);
      expect(entries.inserted.single['stress'], 1);
    });

    testWidgets('Krämpfe 5 and Völlegefühl 5 make a hard day for the Buddy', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      final container = await pumpTracker(tester, entries);

      await tapMascot(tester, AppConstants.mascotCramp);
      await tapMascot(tester, AppConstants.mascotFullness);
      await saveUntouched(tester);

      expect(entries.inserted.single['cramps'], 5);
      expect(entries.inserted.single['fullness'], 5);
      final event = container.read(buddyEventsProvider);
      expect(event?.sentiment, LogSentiment.bad);
      final view = tester.widget<BuddyReactionView>(
        find.byType(BuddyReactionView),
      );
      expect(view.sentiment, LogSentiment.bad);
      // No celebration after a hard day: the calm success screen.
      final overlay = tester.widget<BbSuccessOverlay>(
        find.byType(BbSuccessOverlay),
      );
      expect(overlay.calm, isTrue);
      expect(overlay.message, isNot(contains('!')));
    });

    testWidgets('after a hard day the calm page lights no „Tag n", even on '
        "today's first entry", (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(
        overrides: [
          ..._overrides(),
          buddyClockProvider.overrideWithValue(
            () => DateTime(2026, 11, 23, 14),
          ),
          buddyProvider.overrideWith(
            () => FakeBuddyNotifier(() => buddyStatus(streak: 4)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(buddyProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: GutFeelingTrackerScreen(initialDate: DateTime(2026, 11, 23)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));

      await tapMascot(tester, AppConstants.mascotCramp);
      await tapMascot(tester, AppConstants.mascotFullness);
      await saveUntouched(tester);

      expect(
        tester.widget<BbSuccessOverlay>(find.byType(BbSuccessOverlay)).calm,
        isTrue,
      );
      // Today's first entry: it does make day 5 …
      expect(
        tester
            .widget<LogSuccessHero>(find.byType(LogSuccessHero))
            .moment
            .ignitesDay,
        5,
      );
      // … but the calm page cheers no progress.
      expect(find.byKey(LogSuccessHero.igniteKey), findsNothing);
      expect(find.text('Tag 5'), findsNothing);
    });

    testWidgets('a good day gets the cheerful success screen', (tester) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);

      await saveUntouched(tester);

      final overlay = tester.widget<BbSuccessOverlay>(
        find.byType(BbSuccessOverlay),
      );
      expect(overlay.calm, isFalse);
    });

    /// The asset the charging circle's belly draws.
    String chargingBelly(WidgetTester tester) {
      final icon = tester.widget<NeedIcon>(
        find.descendant(
          of: find.byType(ChargingMeter),
          matching: find.byType(NeedIcon),
        ),
      );
      return NeedIcon.assetFor(icon.need, gutFeeling: icon.gutFeeling);
    }

    testWidgets('„Schlecht": the calm page\'s charging belly has its mouth', (
      tester,
    ) async {
      await pumpTracker(tester, FakeEntryRepository());

      await tapMascot(tester, AppConstants.mascotCramp);
      await saveUntouched(tester);

      expect(
        tester.widget<BbSuccessOverlay>(find.byType(BbSuccessOverlay)).calm,
        isTrue,
      );
      expect(
        chargingBelly(tester),
        NeedIcon.assetFor(
          CareNeed.gutFeeling,
          gutFeeling: GutFeelingRatingLevel.schlecht,
        ),
      );
    });

    testWidgets('„Sehr gut": the charging belly smiles wide open', (
      tester,
    ) async {
      await pumpTracker(tester, FakeEntryRepository());

      // All symptoms at „gar nicht".
      await saveUntouched(tester);

      expect(
        chargingBelly(tester),
        NeedIcon.assetFor(
          CareNeed.gutFeeling,
          gutFeeling: GutFeelingRatingLevel.spiGut,
        ),
      );
      expect(
        chargingBelly(tester),
        isNot(NeedIcon.assetFor(CareNeed.gutFeeling)),
      );
    });

    testWidgets('on a phone, the Stimmung rows end above Speichern', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1206, 2622); // iPhone 17
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pumpTracker(tester, FakeEntryRepository());
      await tester.ensureVisible(find.text('Stimmung (optional)'));
      await tester.tap(find.text('Stimmung (optional)'));
      await tester.pumpAndSettle();

      final button = find.ancestor(
        of: find.text('Speichern'),
        matching: find.byType(BbButton),
      );
      expect(button, findsOneWidget);
      final buttonTop = tester.getRect(button).top;
      expect(
        tester.getRect(find.byType(SingleChildScrollView)).bottom,
        lessThanOrEqualTo(buttonTop),
        reason: 'the content ends above the pinned button, not under it',
      );
      await tester.ensureVisible(find.text('unwohl'));
      await tester.pump();
      expect(tester.getRect(find.text('unwohl')).bottom, lessThan(buttonTop));
    });

    testWidgets('with disableAnimations the screen enters without animating', (
      tester,
    ) async {
      reduceMotion(tester);
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      for (final content in [find.byType(SingleChildScrollView)]) {
        final fade = tester.widget<FadeTransition>(
          find
              .ancestor(of: content, matching: find.byType(FadeTransition))
              .first,
        );
        final slide = tester.widget<SlideTransition>(
          find
              .ancestor(of: content, matching: find.byType(SlideTransition))
              .first,
        );
        expect(fade.opacity.value, 1);
        expect(slide.position.value, Offset.zero);
      }
    });

    testWidgets('the Stimmung row is an expandable button ≥ 48 high', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(seconds: 1));

      final row = find.text('Stimmung (optional)');
      expect(
        tester.getSemantics(row),
        isSemantics(
          label: 'Stimmung (optional)',
          isButton: true,
          hasExpandedState: true,
          isExpanded: false,
          hasTapAction: true,
        ),
      );
      expect(tester.getSemantics(row).rect.height, greaterThanOrEqualTo(48));

      tester.semantics.tap(find.semantics.byLabel('Stimmung (optional)'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Slider), findsNWidgets(9));
      handle.dispose();
    });

    group('„Alles gut"', () {
      /// The tracker pushed over `page:/from`, so that closing it is visible.
      Future<ProviderContainer> pumpRouted(
        WidgetTester tester,
        FakeEntryRepository entries, {
        List<Override> extra = const [],
      }) async {
        SharedPreferences.setMockInitialValues({});
        final container = ProviderContainer.test(
          overrides: [..._overrides(entries), ...extra],
        );
        final router = GoRouter(
          initialLocation: '/from',
          routes: [
            ...stubRoutes(['/from', RoutePaths.dashboard]),
            GoRoute(
              path: '/track',
              builder: (_, _) => const GutFeelingTrackerScreen(),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: germanRouterApp(router),
          ),
        );
        router.push('/track');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        return container;
      }

      testWidgets('saves all four symptoms at 1 and no mood, then closes '
          'with the undo snack', (tester) async {
        final entries = FakeEntryRepository();
        final container = await pumpRouted(tester, entries);
        // Something set first: „Alles gut" asks before it drops it.
        await tapMascot(tester, AppConstants.mascotCramp);

        await tester.ensureVisible(
          find.byKey(GutFeelingTrackerScreen.allGoodKey),
        );
        await tester.pump();
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pumpAndSettle();
        expect(find.text('Änderungen verwerfen?'), findsOneWidget);
        await tester.tap(find.text('Verwerfen'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));

        final saved = entries.inserted.single;
        for (final key in ['bloating', 'gas', 'cramps', 'fullness']) {
          expect(saved[key], 1, reason: key);
        }
        for (final key in ['stress', 'happiness', 'energy', 'focus']) {
          expect(saved[key], isNull, reason: key);
        }
        expect(saved['body_feel'], isNull);
        expect(container.read(buddyEventsProvider)?.kind, EntryKind.gutFeeling);
        // Closed: the screen below shows the undo snack, no success page.
        expect(find.byType(GutFeelingTrackerScreen), findsNothing);
        expect(find.text('page:/from'), findsOneWidget);
        expect(find.text('Bauchgefühl eingetragen.'), findsOneWidget);
        expect(find.text('Rückgängig'), findsOneWidget);
        expect(find.text('Eingetragen!'), findsNothing);
      });

      testWidgets('with changes, „Weiter bearbeiten" saves nothing and '
          'keeps the input', (tester) async {
        final entries = FakeEntryRepository();
        await pumpRouted(tester, entries);
        await tapMascot(tester, AppConstants.mascotCramp);
        await tester.ensureVisible(
          find.byKey(GutFeelingTrackerScreen.allGoodKey),
        );
        await tester.pump();

        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pumpAndSettle();
        expect(find.text('Änderungen verwerfen?'), findsOneWidget);
        expect(find.text('Deine Änderungen gehen verloren.'), findsOneWidget);
        await tester.tap(find.text('Weiter bearbeiten'));
        await tester.pumpAndSettle();

        expect(entries.inserted, isEmpty);
        expect(find.byType(GutFeelingTrackerScreen), findsOneWidget);
        // Still dirty: leaving asks again.
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pumpAndSettle();
        expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      });

      testWidgets('without changes it saves at once, no question', (
        tester,
      ) async {
        final entries = FakeEntryRepository();
        await pumpRouted(tester, entries);
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        expect(find.text('Änderungen verwerfen?'), findsNothing);
        await tester.pump(const Duration(milliseconds: 700));
        expect(entries.inserted, hasLength(1));
      });

      testWidgets('another time picked is no change to drop: it saves at '
          'that time, no question', (tester) async {
        final entries = FakeEntryRepository();
        await pumpRouted(tester, entries);
        final now = DateTime.now();
        await tester.tap(find.text('vor 1 Std'));
        await tester.pump();

        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        expect(find.text('Änderungen verwerfen?'), findsNothing);
        await tester.pump(const Duration(milliseconds: 700));

        final saved = wallClockFromWire(
          entries.inserted.single['tracked_at'] as String,
        );
        expect(
          saved.difference(now.subtract(const Duration(hours: 1))).abs(),
          lessThan(const Duration(minutes: 2)),
        );
        expect(find.byType(GutFeelingTrackerScreen), findsNothing);
      });

      group('a slow save', () {
        late _GatedEntryRepository entries;
        late GoRouter router;

        Future<void> pumpSlow(WidgetTester tester) async {
          SharedPreferences.setMockInitialValues({});
          entries = _GatedEntryRepository();
          final container = ProviderContainer.test(
            overrides: _overrides(entries),
          );
          addTearDown(container.dispose);
          router = GoRouter(
            initialLocation: '/from',
            routes: [
              ...stubRoutes(['/from', '/other', RoutePaths.dashboard]),
              GoRoute(
                path: '/track',
                builder: (_, _) => const GutFeelingTrackerScreen(),
              ),
            ],
          );
          addTearDown(router.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: germanRouterApp(router),
            ),
          );
          router.push('/track');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));
          await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
          await tester.pump();
        }

        testWidgets('the time chips take no tap while it saves', (
          tester,
        ) async {
          await pumpSlow(tester);

          await tester.tap(find.text('vor 1 Std'), warnIfMissed: false);
          await tester.tap(
            find.bySemanticsLabel('Uhrzeit'),
            warnIfMissed: false,
          );
          await tester.pump();
          expect(find.byType(Dialog), findsNothing);

          entries.gate.complete();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));
          final saved = wallClockFromWire(
            entries.inserted.single['tracked_at'] as String,
          );
          expect(
            saved.difference(DateTime.now()).abs(),
            lessThan(const Duration(minutes: 2)),
          );
        });

        testWidgets('done while another page is on top: that page stays, the '
            'tracker is usable again', (tester) async {
          await pumpSlow(tester);
          router.push('/other');
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));

          entries.gate.complete();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 700));

          expect(entries.inserted, hasLength(1));
          expect(find.text('page:/other'), findsOneWidget);
          router.pop();
          await tester.pumpAndSettle();
          expect(find.byType(GutFeelingTrackerScreen), findsOneWidget);
          expect(
            tester
                .widget<BbButton>(
                  find.byKey(GutFeelingTrackerScreen.allGoodKey),
                )
                .isLoading,
            isFalse,
          );
        });
      });

      testWidgets('a failed save: „Nochmal" saves it once and closes', (
        tester,
      ) async {
        final entries = FakeEntryRepository()..insertFailures = 1;
        await pumpRouted(tester, entries);
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.text(ErrorCopy.actionFailed('Speichern')), findsOneWidget);
        expect(entries.inserted, isEmpty);

        await tester.tap(find.text(ErrorCopy.retryShort));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));

        expect(entries.inserted, hasLength(1));
        expect(find.byType(GutFeelingTrackerScreen), findsNothing);
        expect(find.text('page:/from'), findsOneWidget);
        expect(find.text('Bauchgefühl eingetragen.'), findsOneWidget);
      });

      testWidgets('a failed save on a clean form, then a change: „Nochmal" '
          'asks before it drops the change', (tester) async {
        final entries = FakeEntryRepository()..insertFailures = 1;
        await pumpRouted(tester, entries);
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.text(ErrorCopy.actionFailed('Speichern')), findsOneWidget);

        // Changed while the error shows.
        await tapMascot(tester, AppConstants.mascotCramp);
        await tester.tap(find.text(ErrorCopy.retryShort));
        await tester.pumpAndSettle();

        expect(find.text('Änderungen verwerfen?'), findsOneWidget);
        await tester.tap(find.text('Weiter bearbeiten'));
        await tester.pumpAndSettle();
        expect(entries.inserted, isEmpty);
        expect(find.byType(GutFeelingTrackerScreen), findsOneWidget);
      });

      testWidgets('Rückgängig deletes the entry', (tester) async {
        final entries = FakeEntryRepository();
        await pumpRouted(tester, entries);
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));

        await tester.tap(find.text('Rückgängig'));
        await tester.pump();

        expect(entries.deleted, [
          ('gutFeeling', entries.inserted.single['id']),
        ]);
      });

      testWidgets('never shows the success page while closing', (tester) async {
        final entries = FakeEntryRepository();
        await pumpRouted(tester, entries);
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        // Frame by frame through the save and the pop transition.
        for (var ms = 0; ms < 1500; ms += 16) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(find.byType(BbSuccessOverlay), findsNothing, reason: '$ms ms');
        }
        expect(entries.inserted, hasLength(1));
        expect(find.byType(GutFeelingTrackerScreen), findsNothing);
      });

      testWidgets('a queued save says it is on the phone, with Rückgängig', (
        tester,
      ) async {
        await pumpRouted(
          tester,
          FakeEntryRepository(),
          extra: [entryWriterProvider.overrideWithValue(QueuedEntryWriter())],
        );
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));

        expect(find.text(ErrorCopy.savedOnPhone), findsOneWidget);
        expect(find.text('Bauchgefühl eingetragen.'), findsNothing);
        expect(find.text('Rückgängig'), findsOneWidget);
      });

      testWidgets('a failing Rückgängig shows the error on the screen below', (
        tester,
      ) async {
        final entries = FakeEntryRepository(throwOnDelete: true);
        await pumpRouted(tester, entries);
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.byType(GutFeelingTrackerScreen), findsNothing);

        await tester.tap(find.text('Rückgängig'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(
          find.text(ErrorCopy.actionFailed('Das Rückgängigmachen')),
          findsOneWidget,
        );
      });

      testWidgets('has a semantics label and is ≥ 48 high', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpTracker(tester, FakeEntryRepository());
        final node = tester.getSemantics(
          find.byKey(GutFeelingTrackerScreen.allGoodKey),
        );
        expect(node.label, contains('Alles gut'));
        expect(node.rect.height, greaterThanOrEqualTo(48));
        handle.dispose();
      });

      testWidgets('a time in the future is refused and not saved', (
        tester,
      ) async {
        final entries = FakeEntryRepository();
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWithProviders(
          GutFeelingTrackerScreen(
            initialDate: DateTime.now().add(const Duration(days: 2)),
          ),
          overrides: _overrides(entries),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.tap(find.byKey(GutFeelingTrackerScreen.allGoodKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(entries.inserted, isEmpty);
        expect(find.text('Bauchgefühl eingetragen.'), findsNothing);
      });
    });

    group('Ruhe für den Bauch offer', () {
      final offer = find.text(ReliefCopy.gutFeelingOffer);

      /// The tracker pushed over `page:/from` in a router with `/relief`;
      /// the feature gate is [relief].
      Future<GoRouter> pumpRouted(
        WidgetTester tester, {
        bool relief = true,
        DateTime? initialDate,
        double textScale = 1,
      }) async {
        SharedPreferences.setMockInitialValues({});
        final router = GoRouter(
          initialLocation: '/from',
          routes: [
            ...stubRoutes(['/from', RoutePaths.relief, RoutePaths.dashboard]),
            GoRoute(
              path: '/track',
              builder: (_, _) =>
                  GutFeelingTrackerScreen(initialDate: initialDate),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ..._overrides(),
              reliefEnabledProvider.overrideWithValue(relief),
            ],
            child: germanRouterApp(router, textScale: textScale),
          ),
        );
        router.push('/track');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        return router;
      }

      testWidgets('Krämpfe 5: the success page offers calm; the tap opens '
          '/relief in place of the tracker', (tester) async {
        final router = await pumpRouted(tester);

        await tapMascot(tester, AppConstants.mascotCramp);
        await saveUntouched(tester);

        expect(offer, findsOneWidget);
        await tester.tap(offer);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('page:${RoutePaths.relief}'), findsOneWidget);
        // Not dismissed as well: the tracker was replaced, nothing popped.
        expect(find.text('page:/from'), findsNothing);
        expect(
          find.byType(GutFeelingTrackerScreen, skipOffstage: false),
          findsNothing,
        );
        // Back returns to where the entry was logged from.
        router.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('page:/from'), findsOneWidget);
        expect(find.text('page:${RoutePaths.relief}'), findsNothing);
      });

      testWidgets('the whole pill is the target, edge included', (
        tester,
      ) async {
        await pumpRouted(tester);
        await tapMascot(tester, AppConstants.mascotCramp);
        await saveUntouched(tester);

        final pill = find.ancestor(of: offer, matching: find.byType(Container));
        final rect = tester.getRect(pill.first);
        expect(rect.height, greaterThanOrEqualTo(AppConstants.minTapTarget));
        await tester.tapAt(rect.topCenter + const Offset(0, 3));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('page:${RoutePaths.relief}'), findsOneWidget);
      });

      testWidgets('every symptom at 2: no offer', (tester) async {
        await pumpRouted(tester);

        for (final row in tester.widgetList<MoodSliderRow>(
          find.byType(MoodSliderRow),
        )) {
          row.onChanged(2);
        }
        await tester.pump();
        await saveUntouched(tester);

        expect(find.byType(BbSuccessOverlay), findsOneWidget);
        expect(offer, findsNothing);
      });

      testWidgets('the feature off: Krämpfe 5 offers nothing', (tester) async {
        await pumpRouted(tester, relief: false);

        await tapMascot(tester, AppConstants.mascotCramp);
        await saveUntouched(tester);

        expect(find.byType(BbSuccessOverlay), findsOneWidget);
        expect(offer, findsNothing);
      });

      testWidgets('Krämpfe 5 logged for yesterday: no offer', (tester) async {
        await pumpRouted(
          tester,
          initialDate: DateTime.now().subtract(const Duration(days: 1)),
        );

        await tapMascot(tester, AppConstants.mascotCramp);
        await saveUntouched(tester);

        expect(find.byType(BbSuccessOverlay), findsOneWidget);
        expect(offer, findsNothing);
      });

      for (final scale in [1.0, 1.3]) {
        testWidgets('fits 375×667 at text scale $scale with the offer', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(750, 1334);
          tester.view.devicePixelRatio = 2;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final errors = await collectFlutterErrors(() async {
            await pumpRouted(tester);
            await tapMascot(tester, AppConstants.mascotCramp);
            await saveUntouched(tester);
            await pumpPastCharge(tester);
          });

          expect(offer, findsOneWidget);
          expectSuccessPageFits(
            tester,
            errors,
            page: find.byType(BbSuccessOverlay),
          );
        });
      }

      // At text scale 2 the wrapped offer leaves the Buddy too little room
      // on smaller phones (iPhone 17: 12 px); the largest phone fits.
      testWidgets('fits 440×956 at text scale 2 with the offer', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1320, 2868);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        final errors = await collectFlutterErrors(() async {
          await pumpRouted(tester, textScale: 2);
          await tapMascot(tester, AppConstants.mascotCramp);
          await saveUntouched(tester);
          await pumpPastCharge(tester);
        });

        expect(offer, findsOneWidget);
        expectSuccessPageFits(
          tester,
          errors,
          page: find.byType(BbSuccessOverlay),
        );
      });
    });
  });
}

/// Holds every insert until [gate] completes (a slow network).
class _GatedEntryRepository extends FakeEntryRepository {
  final gate = Completer<void>();

  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    await gate.future;
    return super.insertEntry(table, data, userId: userId, overwrite: overwrite);
  }
}
