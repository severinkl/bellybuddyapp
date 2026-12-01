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
import 'package:belly_buddy/widgets/common/date_time_chips.dart';
import 'package:belly_buddy/widgets/common/optional_row.dart';
import 'package:belly_buddy/widgets/common/quick_time_chips.dart';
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
import 'package:belly_buddy/utils/wall_clock.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/layout_checks.dart';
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

      expect(find.text("Wie geht's dir?"), findsOneWidget);
    });

    testWidgets('is one screen: the hint once, Bauchgefühl and Stimmung as '
        'plain headings, every slider and the note open, no „Alles gut"', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text("Wie geht's dir?"), findsOneWidget);
      expect(find.text('Weiter'), findsNothing);
      expect(find.byType(PageView), findsNothing);
      expect(find.byType(Slider), findsNWidgets(9));
      expect(
        find.text(
          'Alles steht auf „gut“ – verschieb nur, was heute anders ist.',
        ),
        findsOneWidget,
      );
      expect(find.text('Bauchgefühl'), findsOneWidget);
      expect(find.text('Stimmung'), findsOneWidget);
      expect(find.text('gestresst'), findsOneWidget);
      expect(find.text('Notiz (optional)'), findsOneWidget);
      expect(find.byKey(NoteField.fieldKey), findsOneWidget);
      expect(find.byType(OptionalRow), findsNothing);
      expect(find.text('Alles gut'), findsNothing);
      expect(find.text('Stimmung (optional)'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Bauchgefühl')).dy,
        lessThan(tester.getTopLeft(find.text('Stimmung')).dy),
      );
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
      // The four symptoms first, then the five mood sliders.
      expect(sliders, hasLength(9));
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

    testWidgets('untouched, the mood is saved at the preset best value', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);

      await saveUntouched(tester);

      final saved = entries.inserted.single;
      for (final key in [
        'bloating',
        'gas',
        'cramps',
        'fullness',
        'stress',
        'happiness',
        'energy',
        'focus',
        'body_feel',
      ]) {
        expect(saved[key], 1, reason: key);
      }
      expect(saved['notes'], isNull);
    });

    testWidgets('a mood slider the user moved is saved, the rest at the '
        'preset best value', (tester) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);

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

    testWidgets('the note field is open from the start; a typed note is '
        'saved, trimmed', (tester) async {
      final entries = FakeEntryRepository();
      await pumpTracker(tester, entries);
      final field = find.byKey(NoteField.fieldKey);
      await tester.ensureVisible(field);
      await tester.pump();
      await tester.enterText(field, '  Stress! ');
      await tester.pump();

      await saveUntouched(tester);
      expect(entries.inserted.single['notes'], 'Stress!');
    });

    testWidgets('the note field is read by its label once', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpTracker(tester, FakeEntryRepository());
      // The field carries it; the visible heading is not read again.
      expect(find.semantics.byLabel(RegExp(r'Notiz \(optional\)')), findsOne);
      handle.dispose();
    });

    testWidgets('with the keyboard up, the note field at the bottom stays '
        'in view above Speichern', (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await pumpTracker(tester, FakeEntryRepository());

      final field = find.byKey(NoteField.fieldKey);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.showKeyboard(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pumpAndSettle();

      final save = tester.getRect(find.text('Speichern'));
      expect(save.bottom, lessThanOrEqualTo(667 - 300));
      expect(tester.getRect(field).bottom, lessThanOrEqualTo(save.top));
      expect(
        tester.getRect(field).top,
        greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
      );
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

    testWidgets('the section headings are headers, nothing to tap', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWithProviders(
        const GutFeelingTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(seconds: 1));

      for (final heading in ['Bauchgefühl', 'Stimmung']) {
        expect(
          tester.getSemantics(find.text(heading)),
          isSemantics(label: heading, isHeader: true, isButton: false),
          reason: heading,
        );
      }
      handle.dispose();
    });

    group('the time in the title bar', () {
      testWidgets('is the date-and-time pill, in the app bar; no chips in '
          'the content', (tester) async {
        await pumpTracker(tester, FakeEntryRepository());
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(DateTimePill),
          ),
          findsOneWidget,
        );
        expect(find.byType(DateTimeChips), findsNothing);
        expect(find.byType(QuickTimeChips), findsNothing);
      });

      testWidgets('a day and time picked there is saved', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final entries = FakeEntryRepository();
        await tester.pumpWithProviders(
          GutFeelingTrackerScreen(initialDate: DateTime(2026, 11, 23)),
          overrides: _overrides(entries),
        );
        await tester.pump(const Duration(milliseconds: 700));

        await tester.tap(find.byKey(DateTimePill.tapKey));
        await tester.pumpAndSettle();
        expect(find.byType(DatePickerDialog), findsOneWidget);
        await tester.tap(find.text('20'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.byType(TimePickerDialog), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        await saveUntouched(tester);
        expect(
          wallClockFromWire(entries.inserted.single['tracked_at'] as String),
          DateTime(2026, 11, 20, 12),
        );
      });

      testWidgets('takes no tap while the entry saves', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final entries = _GatedEntryRepository();
        await tester.pumpWithProviders(
          const GutFeelingTrackerScreen(),
          overrides: _overrides(entries),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await tester.tap(find.text('Speichern'));
        await tester.pump();

        await tester.tap(find.byKey(DateTimePill.tapKey), warnIfMissed: false);
        await tester.pump();
        expect(find.byType(DatePickerDialog), findsNothing);

        entries.gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(entries.inserted, hasLength(1));
      });

      for (final scale in [1.0, 2.0]) {
        testWidgets('on a 360 px phone at text scale $scale the title gives '
            'way; the pill stays whole and tappable', (tester) async {
          tester.view.physicalSize = const Size(720, 1520);
          tester.view.devicePixelRatio = 2;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final errors = await collectFlutterErrors(() async {
            await tester.pumpWithProviders(
              const GutFeelingTrackerScreen(),
              overrides: _overrides(),
            );
            await tester.pump(const Duration(milliseconds: 700));
          });
          expect(verticalOverflows(errors), isEmpty);

          final pill = tester.getRect(find.byKey(DateTimePill.tapKey));
          expect(pill.height, greaterThanOrEqualTo(AppConstants.minTapTarget));
          // Its text grows no further than the clamp: it still fits the
          // title bar's height.
          expect(
            pill.height,
            lessThanOrEqualTo(tester.getRect(find.byType(AppBar)).height),
          );
          if (scale == 1.0) {
            // (At 2.0 the test font's square glyphs are far wider than the
            // app's, so only the height is checked there.)
            expect(errors, isEmpty);
            expect(pill.right, lessThanOrEqualTo(360));
            expect(
              tester.getRect(find.text("Wie geht's dir?")).right,
              lessThanOrEqualTo(pill.left),
            );
          }

          await tester.tap(find.byKey(DateTimePill.tapKey));
          await tester.pumpAndSettle();
          expect(find.byType(DatePickerDialog), findsOneWidget);
        });
      }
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
