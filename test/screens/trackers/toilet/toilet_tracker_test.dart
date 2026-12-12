// ignore_for_file: invalid_use_of_internal_member

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:belly_buddy/screens/trackers/toilet/toilet_tracker_screen.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/buddy/buddy_reaction_view.dart';
import 'package:belly_buddy/widgets/buddy/log_success_hero.dart';
import 'package:belly_buddy/widgets/buddy/need_meter.dart';
import 'package:belly_buddy/widgets/common/bb_success_overlay.dart';
import 'package:belly_buddy/widgets/common/consistency_scale.dart';
import 'package:belly_buddy/widgets/common/mascot_image.dart';

import '../../../helpers/fakes.dart';
import '../../../helpers/outbox_fakes.dart';
import '../../../helpers/riverpod_helpers.dart';

List<Override> _overrides({FakeEntryRepository? entries}) => [
  entryRepositoryProvider.overrideWithValue(entries ?? FakeEntryRepository()),
  buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
  currentUserIdProvider.overrideWithValue('test-user'),
];

void main() {
  group('ToiletTrackerScreen', () {
    testWidgets('renders screen title', (tester) async {
      await tester.pumpWithProviders(
        const ToiletTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text("Wie war's am Klo?"), findsOneWidget);
    });

    testWidgets('renders Konsistenz? label', (tester) async {
      await tester.pumpWithProviders(
        const ToiletTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text('Konsistenz?'), findsOneWidget);
    });

    testWidgets('shows the five labelled steps, 3 „Normal" selected', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const ToiletTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.byType(Slider), findsNothing);
      for (final label in ['Sehr hart', 'Hart', 'Normal', 'Weich', 'Flüssig']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.bySemanticsLabel('Normal, 3 von 5'), findsOneWidget);
    });

    testWidgets('tapping 4 „Weich" stores consistency 4', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final entries = FakeEntryRepository();
      final container = ProviderContainer.test(
        overrides: _overrides(entries: entries),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ToiletTrackerScreen()),
        ),
      );

      await tester.tap(find.text('Weich'));
      await tester.pump();
      expect(
        tester.widget<ConsistencyScale>(find.byType(ConsistencyScale)).value,
        4,
      );
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.inserted.single['stool_type'], 4);
    });

    testWidgets('renders speichern button', (tester) async {
      await tester.pumpWithProviders(
        const ToiletTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text('Speichern'), findsOneWidget);
    });

    testWidgets('Speichern is pinned: on screen without scrolling with the '
        'note open at text scale 2.0', (tester) async {
      tester.view.physicalSize = const Size(750, 1334);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      await tester.pumpWithProviders(
        const ToiletTrackerScreen(),
        overrides: _overrides(),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Notiz (optional)'));
      await tester.tap(find.text('Notiz (optional)'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      // Back to the top: Speichern must not depend on the scroll offset.
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, 2000),
      );
      await tester.pumpAndSettle();

      final save = find.text('Speichern');
      expect(save, findsOneWidget);
      final screen = Offset.zero & (tester.view.physicalSize / 2);
      final rect = tester.getRect(save);
      expect(screen.contains(rect.topLeft), isTrue, reason: '$rect');
      expect(screen.contains(rect.bottomRight), isTrue, reason: '$rect');
    });

    testWidgets('successful save emits a Buddy event and shows the reaction', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(overrides: _overrides());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ToiletTrackerScreen()),
        ),
      );

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      // The Buddy animates forever: pump past the overlay intro only.
      await tester.pump(const Duration(milliseconds: 700));

      final event = container.read(buddyEventsProvider);
      expect(event?.kind, EntryKind.toilet);
      // Default stool type 3 ("normal").
      expect(event?.sentiment, LogSentiment.good);
      expect(find.text('Eingetragen!'), findsOneWidget);
      final view = tester.widget<BuddyReactionView>(
        find.byType(BuddyReactionView),
      );
      expect(view.kind, EntryKind.toilet);
      expect(view.sentiment, LogSentiment.good);
      expect(find.byType(MascotImage), findsNothing);
      expect(
        tester.widget<BbSuccessOverlay>(find.byType(BbSuccessOverlay)).calm,
        isFalse,
      );
    });

    testWidgets('a saved entry says nothing about the phone', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWithProviders(
        const ToiletTrackerScreen(),
        overrides: _overrides(),
      );

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('Eingetragen!'), findsOneWidget);
      expect(find.text(ErrorCopy.savedOnPhone), findsNothing);
      expect(find.text('Klo-Eintrag ist in deinem Tagebuch.'), findsOneWidget);
    });

    testWidgets('an entry that waits in the outbox says so, and the Buddy '
        'still reacts', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(
        overrides: [
          ..._overrides(),
          entryWriterProvider.overrideWithValue(QueuedEntryWriter()),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ToiletTrackerScreen()),
        ),
      );

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('Eingetragen!'), findsOneWidget);
      expect(
        find.text(
          'Gespeichert auf deinem Handy. Ich schick\'s, sobald du wieder '
          'online bist.',
        ),
        findsOneWidget,
      );
      expect(container.read(buddyEventsProvider)?.kind, EntryKind.toilet);
    });

    testWidgets('a failed save offers „Nochmal", which saves it', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final entries = FakeEntryRepository()..insertFailures = 1;
      final container = ProviderContainer.test(
        overrides: _overrides(entries: entries),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ToiletTrackerScreen()),
        ),
      );

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text(ErrorCopy.actionFailed('Speichern')), findsOneWidget);
      expect(entries.inserted, isEmpty);

      await tester.tap(find.text(ErrorCopy.retryShort));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(entries.inserted, hasLength(1));
      expect(find.text('Eingetragen!'), findsOneWidget);
    });

    testWidgets('the Klo success page has no circle', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWithProviders(
        const ToiletTrackerScreen(),
        overrides: _overrides(),
      );

      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.byType(LogSuccessHero), findsOneWidget);
      expect(find.byType(ChargingMeter), findsNothing);
      expect(find.byType(NeedMeter), findsNothing);
      expect(
        find.descendant(
          of: find.byType(LogSuccessHero),
          matching: find.byType(BuddyReactionView),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a hard one (sehr hart) gets the calm success screen', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer.test(overrides: _overrides());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: ToiletTrackerScreen()),
        ),
      );

      // The scale's first step: 1, „Sehr hart".
      await tester.tap(find.text('Sehr hart'));
      await tester.pump();
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(container.read(buddyEventsProvider)?.sentiment, LogSentiment.bad);
      expect(find.text('Eingetragen.'), findsOneWidget);
      expect(
        tester.widget<BbSuccessOverlay>(find.byType(BbSuccessOverlay)).calm,
        isTrue,
      );
    });

    testWidgets("the calm page lights no „Tag n\", even on today's first "
        'entry', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final day = DateTime(2026, 11, 23);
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
          child: MaterialApp(home: ToiletTrackerScreen(initialDate: day)),
        ),
      );

      await tester.tap(find.text('Sehr hart'));
      await tester.pump();
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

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
      expect(find.text('Tag 5'), findsNothing);
    });
  });
}
