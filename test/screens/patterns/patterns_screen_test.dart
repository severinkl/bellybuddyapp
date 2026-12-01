import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/insight_source.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/plus_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/patterns/patterns_screen.dart';
import 'package:belly_buddy/screens/patterns/widgets/insight_calendar.dart';
import 'package:belly_buddy/screens/patterns/widgets/patterns_locked.dart';
import 'package:belly_buddy/screens/patterns/widgets/patterns_plus_locked.dart';
import 'package:belly_buddy/screens/patterns/widgets/patterns_preview.dart';
import 'package:belly_buddy/screens/patterns/widgets/patterns_taste.dart';
import 'package:belly_buddy/screens/patterns/widgets/patterns_unlocked.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/widgets/buddy/animated_buddy.dart';
import 'package:belly_buddy/widgets/common/countdown_boxes.dart';
import 'package:belly_buddy/widgets/common/insight_progress_row.dart';
import 'package:belly_buddy/widgets/common/plus_locked_card.dart';

import '../../helpers/app_lifecycle.dart';
import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/purchases_fakes.dart';

/// The app's clock, pinned: the entries ([_entries]) lie before it, in the
/// insights' window on any date.
final _now = DateTime(2026, 11, 23, 14);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeEntryRepository entries, {
  Size size = const Size(390, 844),
  double textScale = 1,
  DateTime Function()? clock,
  List<Override> plus = const [],
  FakeProfileRepository? profiles,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer.test(
    overrides: [
      ...baseOverrides(entries: entries, profiles: profiles),
      buddyClockProvider.overrideWithValue(clock ?? () => _now),
      ...plus,
    ],
  );
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const PatternsScreen()),
      ...stubRoutes([RoutePaths.progress, RoutePaths.plus]),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router, textScale: textScale),
    ),
  );
  await tester.pumpAndSettle();
  if (profiles != null) {
    await container.read(profileProvider.notifier).fetchProfile();
    await tester.pumpAndSettle();
  }
  return container;
}

FakeEntryRepository _entries(int days, int gut) => FakeEntryRepository()
  ..insightSource = insightSourceFor(
    activeDays: days,
    gutFeelings: gut,
    now: _now,
  );

const _hintGut =
    'Trag abends kurz dein Bauchgefühl ein, das hilft mir am meisten.';
const _hintKeep = 'Trag weiter ein – jeder Tag mit Einträgen zählt.';

void main() {
  testWidgets('/patterns opens from a cold start and is not gated', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 860)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer.test(
      overrides: [
        ...baseOverrides(entries: _entries(2, 1)),
        buddyClockProvider.overrideWithValue(() => _now),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AppTestHost(),
      ),
    );
    await tester.pumpAndSettle();
    container.read(routerProvider).go(RoutePaths.patterns);
    await tester.pumpAndSettle();
    expect(find.byType(PatternsScreen), findsOneWidget);
    expect(find.text('Ich sammle noch!'), findsOneWidget);
  });

  group('back', () {
    Future<ProviderContainer> openApp(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(400, 860)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer.test(
        overrides: [
          ...baseOverrides(entries: _entries(2, 1)),
          buddyClockProvider.overrideWithValue(() => _now),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    final appBar = find.descendant(
      of: find.byType(PatternsScreen),
      matching: find.byType(AppBar),
    );
    final back = find.descendant(
      of: find.byType(PatternsScreen),
      matching: find.byType(BackButton),
    );
    String location(ProviderContainer c) =>
        c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

    testWidgets('from a cold start, the back button goes Home', (tester) async {
      final container = await openApp(tester);
      container.read(routerProvider).go(RoutePaths.patterns);
      await tester.pumpAndSettle();

      expect(tester.widget<AppBar>(appBar).leading, isA<BackButton>());
      await tester.tap(back);
      await tester.pumpAndSettle();

      expect(find.byType(PatternsScreen), findsNothing);
      expect(location(container), RoutePaths.dashboard);
    });

    testWidgets('pushed from Home, the default back arrow pops', (
      tester,
    ) async {
      final container = await openApp(tester);
      unawaited(container.read(routerProvider).push(RoutePaths.patterns));
      await tester.pumpAndSettle();

      expect(tester.widget<AppBar>(appBar).leading, isNull);
      await tester.tap(back);
      await tester.pumpAndSettle();

      expect(find.byType(PatternsScreen), findsNothing);
      expect(location(container), RoutePaths.dashboard);
    });
  });

  group('locked', () {
    testWidgets('2 days, 1 gut feeling: countdown, Buddy, gut hint, preview', (
      tester,
    ) async {
      await _pump(tester, _entries(2, 1));

      expect(find.text('Muster'), findsOneWidget);
      expect(find.text('Ich sammle noch!'), findsOneWidget);
      expect(
        find.text('Noch 5 Tage, dann sehe ich erste Muster in deinem Bauch.'),
        findsOneWidget,
      );
      expect(
        find.text('Und ich brauch noch 2× dein Bauchgefühl.'),
        findsOneWidget,
      );
      for (var i = 0; i < 7; i++) {
        expect(find.byKey(CountdownBoxes.boxKey(i)), findsOneWidget);
      }
      expect(
        find.descendant(
          of: find.byType(PatternsLocked),
          matching: find.byType(AnimatedBuddy),
        ),
        findsOneWidget,
      );
      expect(find.byType(InsightProgressBars), findsNothing);
      expect(find.text(_hintGut), findsOneWidget);
      expect(find.text(_hintKeep), findsNothing);
      expect(find.byType(ImageFiltered), findsOneWidget);
      // The sample, through the preview the day-6 reward shows too.
      expect(
        find.descendant(
          of: find.byType(PatternsPreview),
          matching: find.byType(ImageFiltered),
        ),
        findsOneWidget,
      );
      // Labelled without „Beispiel" (the blur shows it is a sample).
      expect(find.text('Das siehst du dann'.toUpperCase()), findsOneWidget);
      expect(find.textContaining('BEISPIEL'), findsNothing);
      expect(
        find.text(
          'ⓘ Beobachtung aus deinen Einträgen, kein medizinischer Befund.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('7 days, 1 gut feeling: gut-feeling line and hint', (
      tester,
    ) async {
      await _pump(tester, _entries(7, 1));

      expect(
        find.text(
          'Noch 2 Bauchgefühl-Einträge, dann zeig ich dir erste Muster.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Und ich brauch'), findsNothing);
      expect(find.text(_hintGut), findsOneWidget);
    });

    testWidgets('gut feelings done, days missing: the keep-going hint', (
      tester,
    ) async {
      await _pump(tester, _entries(3, 3));

      expect(find.text(_hintKeep), findsOneWidget);
      expect(find.text(_hintGut), findsNothing);
    });

    testWidgets('preview is marked as Beispiel and excluded from semantics', (
      tester,
    ) async {
      await _pump(tester, _entries(2, 1));

      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.label == 'Vorschau mit Beispielwerten',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ImageFiltered),
          matching: find.byType(ExcludeSemantics),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byType(ImageFiltered),
          matching: find.byType(ExcludeSemantics),
        ),
        findsWidgets,
      );
    });
  });

  group('Belly Buddy Plus (Muster free until journey day 14)', () {
    final open = plusOpenOverrides;
    final switchOff = plusSwitchOffOverrides;

    testWidgets('locked from journey day 14: the taste view with the calm '
        'Plus card', (tester) async {
      await _pump(tester, _entries(7, 3), plus: patternsLockedOverrides);

      expect(find.byType(PatternsTaste), findsOneWidget);
      expect(find.byType(PatternsUnlocked), findsNothing);
      expect(find.byType(PatternsLocked), findsNothing);
      expect(find.byType(PatternsPlusLocked), findsNothing);
      expect(find.text('Alle Muster mit Belly Buddy Plus'), findsOneWidget);
      // When the Muster unlocked is unknown here (no profile): the neutral
      // line, never „Bis hier waren alle Muster frei".
      expect(find.textContaining('Bis hier'), findsNothing);
      expect(
        find.textContaining('Eine Beobachtung zeig ich dir gratis.'),
        findsOneWidget,
      );
      // No day definitions under the footer while locked.
      expect(find.textContaining('Schwerer Tag = '), findsNothing);
    });

    testWidgets('locked, the button opens /plus', (tester) async {
      await _pump(tester, _entries(7, 3), plus: patternsLockedOverrides);

      await tester.ensureVisible(find.byKey(PlusLockedCard.openKey));
      await tester.tap(find.byKey(PlusLockedCard.openKey));
      await tester.pumpAndSettle();

      expect(find.text('page:/plus'), findsOneWidget);
    });

    testWidgets('Plus locked before journey day 14: the Muster are free', (
      tester,
    ) async {
      await _pump(tester, _entries(7, 3), plus: plusLockedAtDay(13));

      expect(find.byType(PatternsUnlocked), findsOneWidget);
      expect(find.byType(PatternsTaste), findsNothing);
      expect(find.byType(PlusLockedCard), findsNothing);
    });

    testWidgets('Plus locked, journey day unknown: free (the server gates '
        'its data)', (tester) async {
      await _pump(
        tester,
        _entries(7, 3),
        plus: [plusAccessProvider.overrideWithValue(PlusAccess.locked)],
      );

      expect(find.byType(PatternsUnlocked), findsOneWidget);
      expect(find.byType(PatternsTaste), findsNothing);
    });

    testWidgets('locked before day 7: still PatternsLocked', (tester) async {
      await _pump(tester, _entries(2, 1), plus: patternsLockedOverrides);

      expect(find.byType(PatternsLocked), findsOneWidget);
      expect(find.byType(PatternsTaste), findsNothing);
      expect(find.text('Ich sammle noch!'), findsOneWidget);
    });

    for (final (name, overrides) in [
      ('open', open),
      ('switch off', switchOff),
    ]) {
      testWidgets('$name after the unlock: PatternsUnlocked', (tester) async {
        await _pump(tester, _entries(7, 3), plus: overrides);

        expect(find.byType(PatternsUnlocked), findsOneWidget);
        expect(find.byType(PatternsTaste), findsNothing);
        expect(find.byType(PlusLockedCard), findsNothing);
      });

      testWidgets('$name before day 7: PatternsLocked', (tester) async {
        await _pump(tester, _entries(2, 1), plus: overrides);

        expect(find.byType(PatternsLocked), findsOneWidget);
        expect(find.byType(PlusLockedCard), findsNothing);
      });
    }
  });

  group('the „Dein Verlauf" link', () {
    const link = 'Deinen Verlauf ansehen ›';

    Future<void> tapLink(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.text(link), 200);
      await tester.tap(find.text(link));
      await tester.pumpAndSettle();
      expect(find.text('page:${RoutePaths.progress}'), findsOneWidget);
    }

    testWidgets('locked: under the footer, pushes /progress', (tester) async {
      await _pump(tester, _entries(2, 1));
      expect(find.text('Ich sammle noch!'), findsOneWidget);
      await tester.scrollUntilVisible(find.text(link), 200);
      expect(
        tester.getTopLeft(find.text(link)).dy,
        greaterThan(
          tester
              .getTopLeft(
                find.text(
                  'ⓘ Beobachtung aus deinen Einträgen, kein medizinischer '
                  'Befund.',
                ),
              )
              .dy,
        ),
      );
      await tapLink(tester);
    });

    testWidgets('unlocked: under the day definitions, pushes /progress', (
      tester,
    ) async {
      await _pump(tester, _entries(7, 3));
      expect(find.text('Ich sammle noch!'), findsNothing);
      await tester.scrollUntilVisible(find.text(link), 200);
      expect(
        tester.getTopLeft(find.text(link)).dy,
        greaterThan(
          tester.getTopLeft(find.textContaining('Schwerer Tag =')).dy,
        ),
      );
      await tapLink(tester);
    });
  });

  testWidgets('error shows retry, which refreshes', (tester) async {
    final entries = _entries(2, 1)..insightSourceError = Exception('down');
    await _pump(tester, entries);

    expect(
      find.text('Muster konnten gerade nicht geladen werden.'),
      findsOneWidget,
    );
    expect(find.text('Ich sammle noch!'), findsNothing);

    entries.insightSourceError = null;
    await tester.tap(find.text('Nochmal versuchen'));
    await tester.pumpAndSettle();

    expect(
      find.text('Muster konnten gerade nicht geladen werden.'),
      findsNothing,
    );
    expect(find.text('Ich sammle noch!'), findsOneWidget);
  });

  testWidgets('pull-to-refresh fetches again', (tester) async {
    final entries = _entries(2, 1);
    await _pump(tester, entries);
    final before = entries.insightSourceCalls;

    await tester.fling(
      find.byType(Scrollable).first,
      const Offset(0, 300),
      1000,
    );
    await tester.pumpAndSettle();

    expect(entries.insightSourceCalls, greaterThan(before));
  });

  testWidgets('back in the foreground on a new day, the page computes the '
      'insights again, without Home', (tester) async {
    var now = DateTime(2026, 11, 23, 23, 50);
    final entries = _entries(2, 1);
    await _pump(tester, entries, clock: () => now);
    expect(entries.insightSourceCalls, 1);

    // The device slept past midnight; its timer stood still.
    now = DateTime(2026, 11, 24, 7);
    returnFromBackground();
    await tester.pumpAndSettle();

    expect(entries.insightSourceCalls, 2);
    expect(entries.insightSourceRequests.last.now, now);
  });

  testWidgets('fits 375×667 at text scale 1.3', (tester) async {
    await _pump(
      tester,
      _entries(2, 1),
      size: const Size(375, 667),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    // Scrolls to the footer.
    await tester.scrollUntilVisible(
      find.textContaining('kein medizinischer Befund'),
      200,
    );
    expect(tester.takeException(), isNull);
  });

  group('stays unlocked (patterns_unlocked_at)', () {
    FakeProfileRepository unlockedProfile() => FakeProfileRepository()
      ..seedProfile(
        testUserProfile().copyWith(
          patternsUnlockedAt: DateTime.utc(2026, 11, 1),
        ),
      );
    const banner2 =
        'Deine Muster stützen sich gerade auf wenige Einträge: 2 Tage mit '
        'Einträgen in den letzten 30 Tagen. Je mehr du einträgst, desto '
        'genauer werden sie.';
    final bannerFinder = find.textContaining(
      'Deine Muster stützen sich gerade auf wenige Einträge',
    );
    final lastEntryFinder = find.textContaining('Dein letzter Eintrag ist');

    for (final (name, overrides) in [
      ('Plus off', plusSwitchOffOverrides),
      ('Plus open', plusOpenOverrides),
    ]) {
      testWidgets('$name, under the rule again: unlocked with the thin '
          'banner on top', (tester) async {
        await _pump(
          tester,
          _entries(2, 1),
          plus: overrides,
          profiles: unlockedProfile(),
        );

        expect(find.byType(PatternsUnlocked), findsOneWidget);
        expect(find.byType(PatternsLocked), findsNothing);
        expect(find.text(banner2), findsOneWidget);
        // The last entry was yesterday.
        expect(lastEntryFinder, findsNothing);
        expect(
          tester.getTopLeft(find.text(banner2)).dy,
          lessThan(tester.getTopLeft(find.byType(InsightCalendar)).dy),
        );
      });
    }

    testWidgets('Plus locked: the Plus lock, not the 7-day lock', (
      tester,
    ) async {
      await _pump(
        tester,
        _entries(2, 1),
        plus: patternsLockedOverrides,
        profiles: unlockedProfile(),
      );

      expect(find.byType(PatternsTaste), findsOneWidget);
      expect(find.byType(PatternsLocked), findsNothing);
      expect(find.text('Ich sammle noch!'), findsNothing);
      expect(bannerFinder, findsNothing);
    });

    testWidgets('the last entry 12 days ago: said below the banner', (
      tester,
    ) async {
      final entries = FakeEntryRepository()
        ..insightSource = InsightSource(
          meals: const [],
          gutFeelings: const [],
          activityTimes: [DateTime(2026, 11, 11, 9)],
        );
      await _pump(
        tester,
        entries,
        plus: plusSwitchOffOverrides,
        profiles: unlockedProfile(),
      );

      expect(
        find.text(
          'Deine Muster stützen sich gerade auf wenige Einträge: 1 Tag mit '
          'Einträgen in den letzten 30 Tagen. Je mehr du einträgst, desto '
          'genauer werden sie.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Dein letzter Eintrag ist 12 Tage her.'),
        findsOneWidget,
      );
    });

    group('nothing in 30 days, the last entry 40 days back', () {
      FakeEntryRepository away() =>
          FakeEntryRepository()
            ..latestBefore = LatestEntries(meal: DateTime(2026, 10, 14, 19));

      testWidgets('Plus open: the thin banner with 0 days and the last '
          'entry', (tester) async {
        await _pump(
          tester,
          away(),
          plus: plusOpenOverrides,
          profiles: unlockedProfile(),
        );

        expect(find.byType(PatternsUnlocked), findsOneWidget);
        expect(
          find.text(
            'Deine Muster stützen sich gerade auf wenige Einträge: 0 Tage mit '
            'Einträgen in den letzten 30 Tagen. Je mehr du einträgst, desto '
            'genauer werden sie.',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Dein letzter Eintrag ist 40 Tage her.'),
          findsOneWidget,
        );
      });

      testWidgets('Plus on and locked: the Plus lock', (tester) async {
        await _pump(
          tester,
          away(),
          plus: patternsLockedOverrides,
          profiles: unlockedProfile(),
        );

        expect(find.byType(PatternsTaste), findsOneWidget);
        expect(find.byType(PatternsLocked), findsNothing);
        expect(bannerFinder, findsNothing);
        expect(lastEntryFinder, findsNothing);
      });
    });

    testWidgets('within the rule: no banner', (tester) async {
      await _pump(
        tester,
        _entries(7, 3),
        plus: plusSwitchOffOverrides,
        profiles: unlockedProfile(),
      );

      expect(find.byType(PatternsUnlocked), findsOneWidget);
      expect(bannerFinder, findsNothing);
    });

    testWidgets('never unlocked, under the rule: still PatternsLocked', (
      tester,
    ) async {
      await _pump(
        tester,
        _entries(2, 1),
        plus: plusSwitchOffOverrides,
        profiles: FakeProfileRepository()..seedProfile(testUserProfile()),
      );

      expect(find.byType(PatternsLocked), findsOneWidget);
      expect(bannerFinder, findsNothing);
    });
  });
}
