// ignore_for_file: invalid_use_of_internal_member
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/insight_progress.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/providers/journey_rewards_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/dashboard/widgets/insight_card.dart';
import 'package:belly_buddy/screens/dashboard/widgets/patterns_more_link.dart';
import 'package:belly_buddy/screens/dashboard/widgets/journey_dots.dart';
import 'package:belly_buddy/screens/dashboard/widgets/journey_reward_line.dart';
import 'package:belly_buddy/widgets/common/countdown_boxes.dart';
import 'package:belly_buddy/widgets/common/insight_progress_row.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/fixtures.dart';

/// The card on a Home-like scrolling page, with `/patterns` stubbed; not
/// [scrolling], it must fit the screen as it is. A [JourneyRewardLineView]
/// as the [journeyReward] shows [line].
Future<GoRouter> _pump(
  WidgetTester tester,
  AsyncValue<Insights> insights, {
  double textScale = 1,
  bool? journey = false,
  Widget? journeyReward,
  String? line,
  bool scrolling = true,
  InsightPick? pick,
  Widget? nextSteps,
  Widget? more,
}) async {
  final card = InsightCard(
    insights: insights,
    journey: journey,
    journeyReward: journeyReward,
    pick: pick,
    nextSteps: nextSteps,
    more: more,
  );
  const padding = EdgeInsets.all(AppConstants.spacingLg);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: scrolling
              ? SingleChildScrollView(padding: padding, child: card)
              : Padding(
                  padding: padding,
                  child: Align(alignment: Alignment.topCenter, child: card),
                ),
        ),
      ),
      ...stubRoutes([RoutePaths.patterns, RoutePaths.plus]),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (line != null) journeyRewardLineProvider.overrideWithValue(line),
      ],
      child: germanRouterApp(router, textScale: textScale),
    ),
  );
  return router;
}

Insights _insights(
  InsightProgress progress, [
  InsightPick pick = const NothingYetPick(),
  List<JourneyDay> journey = const [],
]) => Insights(
  journey: journey,
  progress: progress,
  calendar: const [],
  goodDays: const DayColumn(days: 0),
  hardDays: const DayColumn(days: 0),
  noticed: const [],
  pick: pick,
);

AsyncValue<Insights> _locked(int days, int gutFeelings) =>
    AsyncData(lockedInsights(activeDays: days, gutFeelings: gutFeelings));

const _unlocked = InsightProgress(activeDays: 12, gutFeelingEntries: 11);

const _zwiebel = Noticed(
  name: 'Zwiebel',
  hard: 4,
  hardDays: 5,
  good: 1,
  goodDays: 6,
);

AsyncValue<Insights> _noticed([Noticed noticed = _zwiebel]) =>
    AsyncData(_insights(_unlocked, NoticedPick(noticed)));

AsyncValue<Insights> _goodDays([
  List<String> names = const ['Haferflocken', 'Reis', 'Karotte'],
]) => AsyncData(
  _insights(
    _unlocked,
    GoodDaysPick(
      DayColumn(
        days: 6,
        often: [for (final n in names) IngredientCount(n, 3, of: 6)],
      ),
    ),
  ),
);

final AsyncValue<Insights> _nothingYet = AsyncData(_insights(_unlocked));

const _nothingYetLine =
    'Noch fällt mir nichts Eindeutiges auf – trag weiter ein, dann sehe ich '
    'mehr.';

final _card = find.byKey(InsightCard.cardKey);

/// The card's „Muster ansehen" button (its tappable part).
final _button = find
    .descendant(of: _card, matching: find.byType(InkWell))
    .first;

/// The whole card lies on the 375×667 screen.
void _expectOnScreen(WidgetTester tester) {
  final card = tester.getRect(_card);
  expect(card.left, greaterThanOrEqualTo(0));
  expect(card.right, lessThanOrEqualTo(375));
  expect(card.bottom, lessThanOrEqualTo(667));
}

Future<void> _expectOpensPatterns(WidgetTester tester) async {
  await tester.tap(_card);
  await tester.pumpAndSettle();
  expect(find.text('page:${RoutePaths.patterns}'), findsOneWidget);
}

AsyncValue<Insights> _journeyInsights(int days, int gutFeelings) => AsyncData(
  _insights(
    InsightProgress(activeDays: days, gutFeelingEntries: gutFeelings),
    const NothingYetPick(),
    [
      for (var i = 0; i < days; i++)
        JourneyDay(DateTime(2026, 11, 17 + i), gutFeeling: i < gutFeelings),
    ],
  ),
);

void main() {
  group('InsightCard journey', () {
    testWidgets("a journey user's locked card: line, dots, counters, opens "
        'Muster', (tester) async {
      await _pump(tester, _journeyInsights(2, 1), journey: true);

      expect(
        find.text(
          'Ich sammle, was du isst und wie’s deinem Bauch danach geht.',
        ),
        findsOneWidget,
      );
      expect(find.byType(JourneyDots), findsOneWidget);
      expect(find.text('2 von 7 Tagen'), findsOneWidget);
      expect(find.text('Bauchgefühl 1 von 3'), findsOneWidget);
      expect(find.byType(InsightProgressBars), findsNothing);
      expect(find.text('MUSTER IN 5 TAGEN'), findsOneWidget);
      expect(find.byKey(CountdownBoxes.boxKey(0)), findsNothing);
      expect(find.text('MUSTER ›'), findsOneWidget);

      await _expectOpensPatterns(tester);
    });

    testWidgets('the counters set exactly their counts in w600', (
      tester,
    ) async {
      await _pump(tester, _journeyInsights(2, 3), journey: true);

      List<String> strong(String text) {
        final rich = tester.widget<RichText>(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == text,
          ),
        );
        final out = <String>[];
        rich.text.visitChildren((span) {
          if (span is TextSpan &&
              span.text != null &&
              span.style?.fontWeight == FontWeight.w600) {
            out.add(span.text!);
          }
          return true;
        });
        return out;
      }

      expect(strong('2 von 7 Tagen'), ['2', '7']);
      expect(strong('Bauchgefühl 3 von 3 ✓'), ['3', '3']);
    });

    testWidgets('without the journey: the title and the countdown boxes', (
      tester,
    ) async {
      await _pump(tester, _journeyInsights(2, 1), journey: false);

      expect(find.byType(JourneyDots), findsNothing);
      expect(find.byType(InsightProgressBars), findsNothing);
      expect(find.text('MUSTER IN 5 TAGEN'), findsOneWidget);
      for (var i = 0; i < 7; i++) {
        expect(find.byKey(CountdownBoxes.boxKey(i)), findsOneWidget);
      }
    });

    testWidgets('undecided: hidden', (tester) async {
      await _pump(tester, _journeyInsights(2, 1), journey: null);

      expect(_card, findsNothing);
    });

    testWidgets('ever unlocked, under the rule again: no journey card, the '
        'unlocked card', (tester) async {
      const progress = InsightProgress(activeDays: 2, gutFeelingEntries: 1);
      final insights = Insights(
        progress: progress,
        calendar: const [],
        goodDays: const DayColumn(days: 0),
        hardDays: const DayColumn(days: 0),
        noticed: const [],
        pick: const NothingYetPick(),
        journey: [
          JourneyDay(DateTime(2026, 11, 17), gutFeeling: true),
          JourneyDay(DateTime(2026, 11, 18), gutFeeling: false),
        ],
        everUnlocked: true,
      );
      await _pump(tester, AsyncData(insights), journey: true);

      expect(find.byType(JourneyDots), findsNothing);
      expect(find.byType(InsightProgressRow), findsNothing);
      expect(_card, findsOneWidget);
    });

    testWidgets('unlocked ignores the journey', (tester) async {
      await _pump(tester, _noticed(), journey: true);

      expect(find.byType(JourneyDots), findsNothing);
      expect(find.text('Fällt mir auf'.toUpperCase()), findsOneWidget);
    });

    testWidgets("a reward shows below the counters, outside the card's "
        'button', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        _journeyInsights(2, 1),
        journey: true,
        journeyReward: const Text('R'),
      );

      final reward = tester.getRect(find.text('R'));
      final counters = tester.getRect(find.text('2 von 7 Tagen'));
      expect(reward.top, greaterThanOrEqualTo(counters.bottom));
      // Inside the card.
      expect(tester.getRect(_card).contains(reward.center), isTrue);

      final button = find.semantics.byLabel(RegExp('^Muster ansehen'));
      expect(button, findsOne);
      final card = button.evaluate().single;
      expect(card.label, contains('2 von 7 Tagen'));
      expect(card.label, isNot(contains('R')));
      final own = tester.getSemantics(find.text('R'));
      expect(own.label, 'R');
      expect(own.id, isNot(card.id));
      handle.dispose();
    });

    testWidgets("tapping the reward doesn't open Muster; the card still "
        'does', (tester) async {
      await _pump(
        tester,
        _journeyInsights(2, 1),
        journey: true,
        journeyReward: const Text('R'),
      );

      await tester.tap(find.text('R'));
      await tester.pumpAndSettle();
      expect(find.text('page:${RoutePaths.patterns}'), findsNothing);

      await tester.tap(find.byType(JourneyDots));
      await tester.pumpAndSettle();
      expect(find.text('page:${RoutePaths.patterns}'), findsOneWidget);
    });

    testWidgets('fits 375×667 at 1.3 with 7 days and a line', (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pump(
        tester,
        _journeyInsights(7, 1),
        journey: true,
        journeyReward: const JourneyRewardLineView(),
        line: 'Heute wartet: Eine Vorschau auf deine Muster',
        textScale: 1.3,
        scrolling: false,
      );

      expect(tester.takeException(), isNull);
      expect(find.byKey(JourneyRewardLineView.lineKey), findsOneWidget);
      expect(
        find.text('Heute wartet: Eine Vorschau auf deine Muster'),
        findsOneWidget,
      );
      _expectOnScreen(tester);
      expect(
        tester.getRect(find.byKey(JourneyRewardLineView.lineKey)).bottom,
        lessThanOrEqualTo(tester.getRect(_card).bottom),
      );
    });

    testWidgets('fits 375×667 at text scale 1.3 with 7 days', (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pump(
        tester,
        _journeyInsights(7, 1),
        journey: true,
        textScale: 1.3,
        scrolling: false,
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(JourneyDots), findsOneWidget);
      _expectOnScreen(tester);
    });
  });

  group('InsightCard', () {
    testWidgets('locked shows progress and opens Muster', (tester) async {
      await _pump(tester, _locked(2, 1));

      expect(_card, findsOneWidget);
      // Drawn in the uppercase label style.
      expect(find.text('MUSTER IN 5 TAGEN'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(
        find.text('Noch 5 Tage mit Einträgen, dann zeig ich dir erste Muster.'),
        findsOneWidget,
      );
      expect(find.byType(InsightProgressBars), findsNothing);
      for (var i = 0; i < 7; i++) {
        expect(find.byKey(CountdownBoxes.boxKey(i)), findsOneWidget);
      }
      expect(find.text('MUSTER ›'), findsOneWidget);
      // Nothing observed yet, so no finding to disclaim.
      expect(find.text('kein Befund'), findsNothing);

      await _expectOpensPatterns(tester);
    });

    testWidgets('locked: the last day missing and none today (W2)', (
      tester,
    ) async {
      await _pump(tester, _locked(6, 3));

      expect(
        find.text('Trag heute noch etwas ein, dann zeig ich dir erste Muster.'),
        findsOneWidget,
      );
    });

    testWidgets('locked: the last day missing, today counted already', (
      tester,
    ) async {
      final today = DateTime(2026, 11, 29);
      await _pump(
        tester,
        AsyncData(
          Insights(
            progress: const InsightProgress(
              activeDays: 6,
              gutFeelingEntries: 3,
            ),
            calendar: [InsightDay(day: today, dayClass: DayClass.none)],
            goodDays: const DayColumn(days: 0),
            hardDays: const DayColumn(days: 0),
            noticed: const [],
            pick: const NothingYetPick(),
            journey: [JourneyDay(today, gutFeeling: false)],
          ),
        ),
      );

      expect(
        find.text('Noch 1 Tag mit Einträgen, dann zeig ich dir erste Muster.'),
        findsOneWidget,
      );
    });

    testWidgets('locked: days done, gut feelings missing', (tester) async {
      await _pump(tester, _locked(9, 1));
      expect(
        find.text(
          'Noch 2 Bauchgefühl-Einträge, dann zeig ich dir erste Muster.',
        ),
        findsOneWidget,
      );
      // All 7 boxes are ticked, never an 8th.
      expect(find.byKey(CountdownBoxes.boxKey(7)), findsNothing);

      await _pump(tester, _locked(9, 2));
      expect(
        find.text(
          'Noch 1 Bauchgefühl-Eintrag, dann zeig ich dir erste Muster.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('noticed pick', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _noticed());

      expect(find.text('FÄLLT MIR AUF'), findsOneWidget);
      expect(
        tester.getSemantics(_button).label,
        contains('Fällt mir auf'),
        reason: 'the header is read as written, not spelled in capitals',
      );
      expect(
        find.text('Zwiebel war an 4 von 5 schweren Tagen dabei.'),
        findsOneWidget,
      );
      expect(find.text('an guten Tagen: 1 von 6'), findsOneWidget);
      expect(find.text('kein Befund'), findsOneWidget);
      expect(find.text('MUSTER ›'), findsOneWidget);
      // Unlocked: no lock, no bars.
      expect(find.byIcon(Icons.lock_outline), findsNothing);
      expect(find.text('Tage mit Einträgen'), findsNothing);
      handle.dispose();

      await _expectOpensPatterns(tester);
    });

    testWidgets('noticed pick without good days', (tester) async {
      await _pump(
        tester,
        _noticed(
          const Noticed(
            name: 'Zwiebel',
            hard: 3,
            hardDays: 3,
            good: 0,
            goodDays: 0,
          ),
        ),
      );

      expect(find.text('an guten Tagen: noch keine'), findsOneWidget);
    });

    testWidgets('good-days pick', (tester) async {
      await _pump(tester, _goodDays());

      expect(find.text('DEINE GUTEN TAGE'), findsOneWidget);
      expect(
        find.text("An guten Tagen gab's oft Haferflocken, Reis und Karotte."),
        findsOneWidget,
      );
      expect(find.text('6 gute Tage in den letzten 30'), findsOneWidget);
      expect(find.text('kein Befund'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsNothing);

      await _expectOpensPatterns(tester);
    });

    testWidgets('nothing yet', (tester) async {
      await _pump(tester, _nothingYet);

      expect(
        find.text('Was ich über deinen Bauch lerne'.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text(_nothingYetLine), findsOneWidget);
      expect(find.text('kein Befund'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsNothing);
      expect(find.text('Tage mit Einträgen'), findsNothing);

      await _expectOpensPatterns(tester);
    });

    testWidgets('hidden while loading, after an error without a value, and '
        'while reloading for another user', (tester) async {
      await _pump(tester, const AsyncLoading<Insights>());
      expect(_card, findsNothing);

      await _pump(
        tester,
        AsyncError<Insights>(Exception('offline'), StackTrace.empty),
      );
      expect(_card, findsNothing);

      // After a user change the state keeps the previous user's value while
      // the next user's insights load, and when that load fails.
      final previous = _noticed();
      await _pump(
        tester,
        const AsyncLoading<Insights>().copyWithPrevious(
          previous,
          isRefresh: false,
        ),
      );
      expect(_card, findsNothing);
      expect(find.textContaining('Zwiebel'), findsNothing);

      await _pump(
        tester,
        AsyncError<Insights>(
          Exception('offline'),
          StackTrace.empty,
        ).copyWithPrevious(previous),
      );
      expect(_card, findsNothing);
      expect(find.textContaining('Zwiebel'), findsNothing);
    });

    group('a double tap opens Muster once', () {
      Future<void> expectOneMusterPage(
        WidgetTester tester,
        GoRouter router,
      ) async {
        await tester.pumpAndSettle();
        expect(find.text('page:${RoutePaths.patterns}'), findsOneWidget);
        // One back leads to the card again.
        router.pop();
        await tester.pumpAndSettle();
        expect(find.text('page:${RoutePaths.patterns}'), findsNothing);
        expect(_card, findsOneWidget);
      }

      testWidgets('both taps before the next frame', (tester) async {
        final router = await _pump(tester, _locked(2, 1));

        await tester.tap(_card);
        await tester.tap(_card);

        await expectOneMusterPage(tester, router);
      });

      testWidgets('back on the card, a tap opens Muster again', (tester) async {
        final router = await _pump(tester, _locked(2, 1));
        await tester.tap(_card);
        await tester.tap(_card);
        await expectOneMusterPage(tester, router);

        await _expectOpensPatterns(tester);
      });
    });

    group('fits 375×667 at text scale 1.3', () {
      final states = <String, AsyncValue<Insights>>{
        'locked': _locked(2, 1),
        'locked, gut feelings missing': _locked(9, 1),
        'noticed': _noticed(
          const Noticed(
            name: 'Vollkornweizenbrot',
            hard: 12,
            hardDays: 14,
            good: 10,
            goodDays: 15,
          ),
        ),
        'good days': _goodDays([
          'Vollkornweizenbrot',
          'Haferflocken',
          'Süßkartoffel',
          'Kokosjoghurt',
          'Karotte',
        ]),
        'nothing yet': _nothingYet,
      };
      for (final MapEntry(key: name, value: insights) in states.entries) {
        testWidgets(name, (tester) async {
          tester.view.physicalSize = const Size(375, 667);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await _pump(tester, insights, textScale: 1.3, scrolling: false);

          expect(_card, findsOneWidget);
          expect(tester.takeException(), isNull);
          _expectOnScreen(tester);
        });
      }
    });

    group('semantics', () {
      testWidgets('the card is a button „Muster ansehen" that reads its '
          'text', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, _noticed());

        expect(
          tester.getSemantics(_button),
          isSemantics(
            label:
                'Muster ansehen\n'
                'Fällt mir auf\n'
                'Zwiebel war an 4 von 5 schweren Tagen dabei.\n'
                'an guten Tagen: 1 von 6\n'
                'kein Befund',
            isButton: true,
            hasTapAction: true,
          ),
        );
        handle.dispose();
      });

      testWidgets('locked: the boxes are silent, the line speaks', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, _locked(2, 1));

        expect(
          tester.getSemantics(_button),
          isSemantics(
            label:
                'Muster ansehen\n'
                'Muster in 5 Tagen\n'
                'Noch 5 Tage mit Einträgen, dann zeig ich dir erste Muster.',
            isButton: true,
            hasTapAction: true,
          ),
        );
        handle.dispose();
      });

      testWidgets('the semantic tap opens Muster', (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, _goodDays());

        tester.semantics.tap(find.semantics.byLabel(RegExp('^Muster ansehen')));
        await tester.pumpAndSettle();

        expect(find.text('page:${RoutePaths.patterns}'), findsOneWidget);
        handle.dispose();
      });
    });
  });

  testWidgets('a learned pick replaces the insights\' (quiet item skipped)', (
    tester,
  ) async {
    const garlic = Noticed(
      name: 'Knoblauch',
      hard: 3,
      hardDays: 5,
      good: 0,
      goodDays: 6,
    );
    await _pump(tester, _noticed(), pick: const NoticedPick(garlic));
    expect(
      find.text('Knoblauch war an 3 von 5 schweren Tagen dabei.'),
      findsOneWidget,
    );
    expect(find.textContaining('Zwiebel'), findsNothing);
  });

  group('next steps', () {
    const steps = Key('steps');
    Widget stepsButton() => TextButton(
      key: steps,
      onPressed: () {},
      child: const Text('Alternativen'),
    );

    testWidgets('unlocked: under the pick, its own button (a tap on it does '
        'not open Muster)', (tester) async {
      final router = await _pump(tester, _noticed(), nextSteps: stepsButton());
      expect(find.byKey(steps), findsOneWidget);
      await tester.tap(find.byKey(steps));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/');
      // The pick itself still opens Muster.
      await tester.tap(find.text(InsightCopyProbe.zwiebelHeadline));
      await tester.pumpAndSettle();
      expect(find.text('page:${RoutePaths.patterns}'), findsOneWidget);
    });

    testWidgets('locked: never shown', (tester) async {
      await _pump(tester, _locked(3, 1), nextSteps: stepsButton());
      expect(find.byKey(steps), findsNothing);
    });
  });

  group('variant B (Muster locked from journey day 14)', () {
    testWidgets('the taste with its next steps and „+ 2 weitere mit Belly '
        'Buddy Plus" opening /plus', (tester) async {
      final router = await _pump(
        tester,
        _noticed(),
        nextSteps: const Text('steps'),
        more: const PatternsMoreLink(count: 2),
      );
      expect(find.text(InsightCopyProbe.zwiebelHeadline), findsOneWidget);
      expect(find.text('steps'), findsOneWidget);
      final more = find.text('+ 2 weitere mit Belly Buddy Plus ›');
      expect(more, findsOneWidget);
      expect(
        tester.getSize(find.byKey(PatternsMoreLink.tapKey)).height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(router.state.uri.path, RoutePaths.plus);
    });

    testWidgets('never under a locked (pre-day-7) card', (tester) async {
      await _pump(
        tester,
        _locked(3, 1),
        more: const PatternsMoreLink(count: 2),
      );
      expect(find.byKey(PatternsMoreLink.tapKey), findsNothing);
    });

    test('orNull: none without hidden items', () {
      expect(PatternsMoreLink.orNull(null), isNull);
      expect(PatternsMoreLink.orNull(0), isNull);
      expect(PatternsMoreLink.orNull(2), isA<PatternsMoreLink>());
    });
  });
}

/// The Zwiebel pick's headline as the card says it.
abstract final class InsightCopyProbe {
  static const zwiebelHeadline = 'Zwiebel war an 4 von 5 schweren Tagen dabei.';
}
