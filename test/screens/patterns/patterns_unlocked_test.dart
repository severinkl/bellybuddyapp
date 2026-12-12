import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/providers/avoided_foods_provider.dart';
import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/insight_progress.dart';
import 'package:belly_buddy/models/insight_rules.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/screens/patterns/patterns_screen.dart';
import 'package:belly_buddy/screens/patterns/widgets/first_overview_card.dart';
import 'package:belly_buddy/screens/patterns/widgets/day_class_look.dart';
import 'package:belly_buddy/screens/patterns/widgets/insight_calendar.dart';
import 'package:belly_buddy/screens/patterns/widgets/stats_section.dart';
import 'package:belly_buddy/services/insights/insight_copy.dart';
import 'package:belly_buddy/services/insights/stats_copy.dart';

import '../../helpers/app_host.dart';

/// Serves a fixed [Insights] value instead of computing one.
class _FixedInsights extends InsightsNotifier {
  _FixedInsights(this.value);

  final Insights value;

  @override
  Future<Insights> build() async => value;
}

/// Serves a fixed [PatternStats] value instead of fetching one.
class _FixedStats extends PatternStatsNotifier {
  _FixedStats(this.value);

  final PatternStats value;

  @override
  Future<PatternStats?> build() async => value;
}

const _notReady = PatternStats(
  windowDays: 90,
  ratedDays: 9,
  hardDays: 2,
  ready: false,
);

/// The Muster page showing [insights] (and [stats] in „Genauer
/// hingeschaut"), on a view tall enough to build all
/// of it by default.
Future<void> _pump(
  WidgetTester tester,
  Insights insights, {
  Size size = const Size(390, 3200),
  double textScale = 1,
  PatternStats stats = _notReady,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const PatternsScreen())],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The avoid list's section stays out (it needs a signed-in profile).
        avoidListAvailableProvider.overrideWithValue(false),
        insightsProvider.overrideWith(() => _FixedInsights(insights)),
        patternStatsProvider.overrideWith(() => _FixedStats(stats)),
      ],
      child: germanRouterApp(router, textScale: textScale),
    ),
  );
  await tester.pumpAndSettle();
}

/// The window from 25.10.2026 (a Sunday) to 23.11.2026, each day's class
/// from [classOf] by its index.
List<InsightDay> _calendar(DayClass Function(int i) classOf) => [
  for (var i = 0; i < InsightRules.windowDays; i++)
    InsightDay(day: DateTime(2026, 10, 25 + i), dayClass: classOf(i)),
];

/// 21 days with a gut feeling (7 of every 10), cycling hard, good, medium:
/// 25. Okt and 18. Nov are hard, 26. Okt good, 27. Okt medium, 1. Nov
/// without an entry.
DayClass _mixed(int i) => i % 10 >= 7
    ? DayClass.none
    : const [DayClass.hard, DayClass.good, DayClass.medium][i % 3];

const _zwiebel = Noticed(
  name: 'Zwiebel',
  hard: 4,
  hardDays: 5,
  good: 1,
  goodDays: 6,
);

const _lauch = Noticed(
  name: 'Lauch',
  hard: 2,
  hardDays: 5,
  good: 0,
  goodDays: 6,
  uncertain: true,
);

Insights _insights({
  List<InsightDay>? calendar,
  DayColumn goodDays = const DayColumn(
    days: 4,
    often: [IngredientCount('Reis', 3, of: 4)],
  ),
  DayColumn hardDays = const DayColumn(days: 2),
  List<Noticed> noticed = const [],
  InsightPick pick = const NothingYetPick(),
}) => Insights(
  progress: const InsightProgress(activeDays: 24, gutFeelingEntries: 25),
  calendar: calendar ?? _calendar(_mixed),
  goodDays: goodDays,
  hardDays: hardDays,
  noticed: noticed,
  pick: pick,
);

/// Every day cell, by its semantics („25. Okt: schwer").
final _dayCells = find.bySemanticsLabel(RegExp(r'^\d{1,2}\. (Okt|Nov): '));

const _footer =
    'ⓘ Beobachtung aus deinen Einträgen, kein medizinischer Befund.';
const _definitions =
    'Schwerer Tag = Bauchgefühl „Schlecht"; guter Tag = „Gut" oder '
    '„Sehr gut".';

/// „Fällt mir auf" as its section label draws it.
final _noticedTitle = find.text(InsightCopy.noticedTitle.toUpperCase());

StatItem _stat(
  String kind,
  String key,
  String name,
  StatLevel level, {
  String? nestedIn,
}) => StatItem(
  kind: kind,
  key: key,
  name: name,
  level: level,
  exposed: 40,
  exposedHard: 18,
  unexposed: 20,
  unexposedHard: 2,
  nestedIn: nestedIn,
);

void main() {
  group('W1: the first overview', () {
    testWidgets('nothing stands out yet: on top, what is there and how far '
        'the good and hard days are', (tester) async {
      await _pump(
        tester,
        _insights(
          goodDays: const DayColumn(days: 2),
          hardDays: const DayColumn(days: 2),
        ),
      );
      expect(find.byKey(FirstOverviewCard.cardKey), findsOneWidget);
      expect(find.text('Deine erste Übersicht'), findsOneWidget);
      expect(find.text('Bisher: 2 gute und 2 schwere Tage.'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(FirstOverviewCard.cardKey)).dy,
        lessThan(tester.getTopLeft(find.byType(InsightCalendar)).dy),
      );
    });

    testWidgets('with a finding: no overview card', (tester) async {
      await _pump(
        tester,
        _insights(
          hardDays: const DayColumn(days: 5),
          noticed: const [_zwiebel],
          pick: const NoticedPick(_zwiebel),
        ),
      );
      expect(find.byKey(FirstOverviewCard.cardKey), findsNothing);
    });
  });

  group('calendar', () {
    testWidgets('each day reads its date and class, e.g. „23. Nov: gut"', (
      tester,
    ) async {
      await _pump(tester, _insights());
      // Pins InsightCopy.daySemantics: day, short month, class word.
      final cell = InsightDay(
        day: DateTime(2026, 11, 23),
        dayClass: DayClass.good,
      );
      expect(InsightCopy.daySemantics(cell), '23. Nov: gut');
      for (final label in [
        '25. Okt: schwer',
        '26. Okt: gut',
        '27. Okt: mittel',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      expect(find.bySemanticsLabel('1. Nov: kein Bauchgefühl'), findsOneWidget);
    });

    testWidgets('has 30 day cells aligned to weekdays', (tester) async {
      await _pump(tester, _insights());

      expect(_dayCells, findsNWidgets(InsightRules.windowDays));
      for (final name in ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So']) {
        expect(find.text(name), findsOneWidget);
      }
      // 25.10.2026 is a Sunday: 6 blanks before it, then Monday's row.
      final first = find.bySemanticsLabel('25. Okt: schwer');
      expect(first, findsOneWidget);
      expect(
        tester.getCenter(first).dx,
        moreOrLessEquals(tester.getCenter(find.text('So')).dx),
      );
      final monday = find.bySemanticsLabel('26. Okt: gut');
      expect(
        tester.getCenter(monday).dx,
        moreOrLessEquals(tester.getCenter(find.text('Mo')).dx),
      );
      expect(
        tester.getCenter(monday).dy,
        greaterThan(tester.getCenter(first).dy),
      );
      // Today, the last day, is a Monday again.
      expect(
        tester.getCenter(find.bySemanticsLabel('23. Nov: kein Bauchgefühl')).dx,
        moreOrLessEquals(tester.getCenter(find.text('Mo')).dx),
      );
    });

    testWidgets('classes are fills with the day number, no icons', (
      tester,
    ) async {
      await _pump(tester, _insights());

      Color? fillOf(String label) {
        final box = tester.widget<Container>(
          find
              .descendant(
                of: find.bySemanticsLabel(label),
                matching: find.byType(Container),
              )
              .first,
        );
        return (box.decoration! as BoxDecoration).color;
      }

      expect(fillOf('18. Nov: schwer'), AppTheme.dayHard);
      expect(fillOf('26. Okt: gut'), AppTheme.dayGood);
      expect(fillOf('27. Okt: mittel'), AppTheme.dayMedium);
      final none = find.bySemanticsLabel('1. Nov: kein Bauchgefühl');
      expect(none, findsOneWidget);
      expect(fillOf('1. Nov: kein Bauchgefühl'), isNull);
      expect(
        find.descendant(of: none, matching: find.byType(Icon)),
        findsNothing,
      );
      expect(
        find.descendant(of: none, matching: find.text('1')),
        findsOneWidget,
      );
      final good = find.descendant(
        of: find.bySemanticsLabel('26. Okt: gut'),
        matching: find.text('26'),
      );
      expect(tester.widget<Text>(good).style?.color, Colors.white);
    });

    testWidgets('the legend names every class with its swatch', (tester) async {
      await _pump(tester, _insights());

      for (final (label, dayClass) in [
        ('gut', DayClass.good),
        ('mittel', DayClass.medium),
        ('schwer', DayClass.hard),
      ]) {
        expect(find.text(label), findsOneWidget);
        // The legend entry's own row: its swatch, then its label.
        final entry = find
            .ancestor(of: find.text(label), matching: find.byType(Row))
            .first;
        final swatch = find.descendant(
          of: entry,
          matching: find.byType(DayClassSwatch),
        );
        expect(swatch, findsOneWidget);
        expect(tester.widget<DayClassSwatch>(swatch).dayClass, dayClass);
      }
      expect(find.text('kein Bauchgefühl'), findsOneWidget);
    });

    testWidgets('header counts gut-feeling days', (tester) async {
      await _pump(tester, _insights());
      expect(
        find.text('Letzte 30 Tage · 21 Tage mit Bauchgefühl'),
        findsOneWidget,
      );
    });

    testWidgets('header, singular', (tester) async {
      await _pump(
        tester,
        _insights(
          calendar: _calendar((i) => i == 3 ? DayClass.good : DayClass.none),
        ),
      );
      expect(
        find.text('Letzte 30 Tage · 1 Tag mit Bauchgefühl'),
        findsOneWidget,
      );
    });
  });

  group('good and hard days', () {
    testWidgets('a shown column lists „oft dabei", a hidden one too few', (
      tester,
    ) async {
      await _pump(tester, _insights());

      expect(
        find.text('Deine guten und schweren Tage'.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('4 gute Tage'), findsOneWidget);
      expect(find.text('oft dabei:'), findsOneWidget);
      expect(find.text('Reis · an 3 von 4 guten Tagen'), findsOneWidget);
      expect(find.text('Noch zu wenige gute Tage'), findsNothing);

      expect(find.text('2 schwere Tage'), findsOneWidget);
      expect(find.text('Noch zu wenige schwere Tage'), findsOneWidget);
    });

    testWidgets('hard items read „an n von m schweren Tagen"', (tester) async {
      await _pump(
        tester,
        _insights(
          goodDays: const DayColumn(days: 2),
          hardDays: const DayColumn(
            days: 5,
            often: [IngredientCount('Zwiebel', 4, of: 5)],
          ),
        ),
      );

      expect(find.text('Noch zu wenige gute Tage'), findsOneWidget);
      expect(find.text('5 schwere Tage'), findsOneWidget);
      expect(find.text('Zwiebel · an 4 von 5 schweren Tagen'), findsOneWidget);
    });

    testWidgets('singular titles', (tester) async {
      await _pump(
        tester,
        _insights(
          goodDays: const DayColumn(days: 1),
          hardDays: const DayColumn(days: 1),
        ),
      );

      expect(find.text('1 guter Tag'), findsOneWidget);
      expect(find.text('1 schwerer Tag'), findsOneWidget);
    });

    testWidgets('a shown column with nothing often there says so', (
      tester,
    ) async {
      await _pump(
        tester,
        _insights(
          goodDays: const DayColumn(days: InsightRules.minColumnDays),
          hardDays: const DayColumn(days: InsightRules.minColumnDays),
        ),
      );

      expect(find.text('Noch nichts, das oft dabei war.'), findsNWidgets(2));
      expect(find.text('oft dabei:'), findsNothing);
    });

    testWidgets('a column emptied by staples says it left them out', (
      tester,
    ) async {
      await _pump(
        tester,
        _insights(
          goodDays: const DayColumn(days: 4, staplesLeftOut: true),
          hardDays: const DayColumn(
            days: 4,
            often: [IngredientCount('Zwiebel', 3, of: 4)],
            staplesLeftOut: true,
          ),
        ),
      );

      expect(find.text(InsightCopy.nothingOften), findsNothing);
      expect(find.text(InsightCopy.staplesLeftOut), findsNWidgets(2));
      expect(find.text('Zwiebel · an 3 von 4 schweren Tagen'), findsOneWidget);
    });
  });

  group('Fällt mir auf', () {
    testWidgets('comes before the good and hard days', (tester) async {
      await _pump(
        tester,
        _insights(
          hardDays: const DayColumn(days: 5),
          noticed: const [_zwiebel],
        ),
      );

      final columns = find.text(InsightCopy.columnsTitle.toUpperCase());
      expect(columns, findsOneWidget);
      expect(
        tester.getTopLeft(_noticedTitle).dy,
        lessThan(tester.getTopLeft(columns).dy),
      );
    });

    testWidgets('rows and the uncertain badge', (tester) async {
      await _pump(
        tester,
        _insights(
          hardDays: const DayColumn(days: 5),
          noticed: const [_zwiebel, _lauch],
        ),
      );

      expect(_noticedTitle, findsOneWidget);
      expect(
        find.text(
          'Zwiebel · an 4 von 5 schweren Tagen dabei · an guten Tagen: '
          '1 von 6',
        ),
        findsOneWidget,
      );
      expect(find.text(InsightCopy.noticedRow(_zwiebel)), findsOneWidget);
      expect(find.text(InsightCopy.noticedRow(_lauch)), findsOneWidget);
      expect(find.text('erst 2-mal dabei'), findsOneWidget);
      // The badge belongs to Lauch's row and is read with it.
      expect(
        tester.getSemantics(find.text(InsightCopy.noticedRow(_lauch))).label,
        contains('erst 2-mal dabei'),
      );
      expect(
        tester.getSemantics(find.text(InsightCopy.noticedRow(_zwiebel))).label,
        isNot(contains('erst 2-mal dabei')),
      );
      expect(find.text(InsightCopy.nothingYet), findsNothing);
    });

    testWidgets('nothing yet at 3 hard days without items', (tester) async {
      await _pump(
        tester,
        _insights(hardDays: const DayColumn(days: InsightRules.minHardDays)),
      );

      expect(_noticedTitle, findsOneWidget);
      expect(find.text(InsightCopy.nothingYet), findsOneWidget);
    });

    testWidgets('no section below 3 hard days', (tester) async {
      await _pump(
        tester,
        _insights(
          hardDays: const DayColumn(days: InsightRules.minHardDays - 1),
        ),
      );

      expect(_noticedTitle, findsNothing);
      expect(find.text(InsightCopy.noticedTitle), findsNothing);
      expect(find.text(InsightCopy.nothingYet), findsNothing);
    });
  });

  group('W4b: one block per food', () {
    // The walk's day 30: Zwiebel in „Fällt mir auf", the hard column and
    // the 90-day comparison; Karotte in the good column and „Bei dir
    // unauffällig".
    const zwiebel = Noticed(
      name: 'Zwiebel',
      hard: 9,
      hardDays: 12,
      good: 3,
      goodDays: 18,
    );
    final stats = PatternStats(
      windowDays: 90,
      ratedDays: 60,
      hardDays: 20,
      ready: true,
      ingredients: [
        _stat('ingredient', 'zwiebel', 'Zwiebel', StatLevel.strong),
        _stat('ingredient', 'paprika', 'Paprika', StatLevel.unsure),
      ],
      calm: [
        _stat('ingredient', 'karotte', 'Karotte', StatLevel.calm),
        _stat('ingredient', 'petersilie', 'Petersilie', StatLevel.calm),
        _stat('ingredient', 'zwiebel', 'Zwiebel', StatLevel.calm),
      ],
    );

    testWidgets('„Fällt mir auf" holds the numbers; the others name it or '
        'leave it out', (tester) async {
      await _pump(
        tester,
        _insights(
          goodDays: const DayColumn(
            days: 18,
            often: [IngredientCount('Karotte', 13, of: 18)],
          ),
          hardDays: const DayColumn(
            days: 12,
            often: [
              IngredientCount('Zwiebel', 9, of: 12),
              IngredientCount('Zucchini', 6, of: 12),
            ],
          ),
          noticed: const [zwiebel],
          pick: const NoticedPick(zwiebel),
        ),
        stats: stats,
      );

      expect(find.text(InsightCopy.noticedRow(zwiebel)), findsOneWidget);
      // Hard column: Zucchini with its numbers, Zwiebel by name only.
      expect(find.text('Zwiebel · an 9 von 12 schweren Tagen'), findsNothing);
      expect(
        find.text('Zucchini · an 6 von 12 schweren Tagen'),
        findsOneWidget,
      );
      expect(
        find.text(InsightCopy.inNoticedLine(const ['Zwiebel'])),
        findsOneWidget,
      );
      expect(find.text('Karotte · an 13 von 18 guten Tagen'), findsOneWidget);

      // 90 days: Zwiebel's row stays (badge, actions) in short form, its
      // own 90-day figure kept.
      expect(
        find.byKey(StatsSection.rowKey('ingredient', 'zwiebel')),
        findsOneWidget,
      );
      expect(
        find.text(StatsCopy.rowLine(stats.ingredients.first)),
        findsNothing,
      );
      expect(
        find.text(StatsCopy.shortRowLine(stats.ingredients.first)),
        findsOneWidget,
      );
      expect(
        find.text('90 Tage: nach 18 von 40 Tagen damit ein schwerer Tag'),
        findsOneWidget,
      );
      expect(
        find.text(StatsCopy.rowLine(stats.ingredients.last)),
        findsOneWidget,
      );

      // „Bei dir unauffällig": Karotte is only in the good column, so it
      // stays; a „Fällt mir auf" food would go.
      expect(find.text(StatsCopy.calmLine(stats.calm[0])), findsOneWidget);
      expect(find.text(StatsCopy.calmLine(stats.calm[1])), findsOneWidget);
      expect(find.text(StatsCopy.calmLine(stats.calm[2])), findsNothing);
    });

    testWidgets('a column whose items all moved still says they were often '
        'there', (tester) async {
      await _pump(
        tester,
        _insights(
          hardDays: const DayColumn(
            days: 12,
            often: [IngredientCount('Zwiebel', 9, of: 12)],
          ),
          noticed: const [zwiebel],
          pick: const NoticedPick(zwiebel),
        ),
      );

      expect(find.text('oft dabei:'), findsNWidgets(2));
      expect(
        find.text(InsightCopy.inNoticedLine(const ['Zwiebel'])),
        findsOneWidget,
      );
      expect(find.text(InsightCopy.nothingOften), findsNothing);
    });
  });

  testWidgets('footer lines present', (tester) async {
    await _pump(tester, _insights());

    expect(find.text(_footer), findsOneWidget);
    expect(find.text(_definitions), findsOneWidget);
  });

  testWidgets('fits 375×667 at text scale 1.3', (tester) async {
    const names = [
      'Vollkornweizenbrot',
      'Knoblauchbaguette',
      'Frühlingszwiebeln',
      'Haferflockenmüsli',
      'Kichererbsencurry',
      'Sauerkrautsaft',
      'Blumenkohlpüree',
      'Rindfleischbrühe',
    ];
    DayColumn column(int days) => DayColumn(
      days: days,
      often: [
        for (final n in names.take(5)) IngredientCount(n, days - 1, of: days),
      ],
    );
    await _pump(
      tester,
      _insights(
        goodDays: column(14),
        hardDays: column(13),
        noticed: [
          for (final n in names.take(5))
            Noticed(name: n, hard: 12, hardDays: 13, good: 10, goodDays: 14),
          for (final n in names.skip(5))
            Noticed(
              name: n,
              hard: 2,
              hardDays: 13,
              good: 0,
              goodDays: 14,
              uncertain: true,
            ),
        ],
      ),
      size: const Size(375, 667),
      textScale: 1.3,
      stats: PatternStats(
        windowDays: 90,
        ratedDays: 60,
        hardDays: 20,
        ready: true,
        groups: [_stat('group', 'fructans', 'Fruktane', StatLevel.strong)],
        ingredients: [
          for (final n in names.take(3))
            _stat('ingredient', n, n, StatLevel.noticed, nestedIn: 'fructans'),
          for (final n in names.skip(3).take(3))
            _stat('ingredient', n, n, StatLevel.unsure),
        ],
        calm: [_stat('ingredient', 'reis', 'Rindfleischbrühe', StatLevel.calm)],
      ),
    );
    expect(tester.takeException(), isNull);
    // Fällt mir auf's three, then the comparison's three.
    expect(find.text('erst 2-mal dabei'), findsNWidgets(3));
    expect(find.text('noch unsicher'), findsNWidgets(3));

    // Scrolls to the footer.
    await tester.scrollUntilVisible(find.text(_definitions), 200);
    expect(tester.takeException(), isNull);
  });
}
