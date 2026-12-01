import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/models/progress.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/progress_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/screens/progress/widgets/progress_columns.dart';
import 'package:belly_buddy/screens/progress/widgets/progress_weeks.dart';
import 'package:belly_buddy/screens/progress/progress_screen.dart';
import 'package:belly_buddy/widgets/common/bb_async_state.dart';
import 'package:belly_buddy/services/progress/progress_engine.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';

/// Thursday of the week of 23 Nov 2026; the window starts Monday 7 Sep.
final _now = DateTime(2026, 11, 26, 10);

DateTime _day(int month, int day) => DateTime(2026, month, day, 12);

var _ids = 0;

/// A gut-feeling entry whose score is [v] (1–2 good, 3 medium, 4–5 hard).
GutFeelingEntry _gut(DateTime at, int v) => GutFeelingEntry(
  id: 'g${_ids++}',
  trackedAt: at,
  bloating: v,
  gas: v,
  cramps: v,
  fullness: v,
);

/// [n] consecutive days from [from], one good entry each.
List<GutFeelingEntry> _goodRun(DateTime from, int n) => [
  for (var i = 0; i < n; i++)
    _gut(DateTime(from.year, from.month, from.day + i, 12), 2),
];

Progress _progress({
  List<GutFeelingEntry> guts = const [],
  List<DateTime> other = const [],
  DateTime? now,
}) => computeProgress(
  ProgressSource(gutFeelings: guts, toilets: const [], otherTimes: other),
  now: now ?? _now,
);

/// [p] with its longest streak replaced.
Progress _withLongest(Progress p, int longest) => Progress(
  weeks: p.weeks,
  good: p.good,
  medium: p.medium,
  hard: p.hard,
  activeDays: p.activeDays,
  elapsedDays: p.elapsedDays,
  longestStreak: longest,
  recent: p.recent,
  countFrom: p.countFrom,
);

/// 34 good days: 5 in the week of 16 Nov, 3 in the week before, 26 from
/// 7 Sep; one hard day (24 Nov) and a meal-only day (25 Nov) this week.
Progress _full() => _progress(
  guts: [
    ..._goodRun(_day(11, 16), 5),
    ..._goodRun(_day(11, 9), 3),
    ..._goodRun(_day(9, 7), 26),
    _gut(_day(11, 24), 5),
  ],
  other: [_day(11, 25)],
);

class _FakeProgressNotifier extends ProgressNotifier {
  _FakeProgressNotifier(this.value, {this.error});

  Progress? value;
  final Object? error;
  int refreshes = 0;

  /// While set, a (re)build waits for it; completing it with an error fails
  /// that build.
  Completer<void>? gate;

  @override
  Future<Progress?> build() async {
    ref.watch(_userChange);
    await gate?.future;
    if (error case final e?) throw e;
    return value;
  }

  @override
  Future<void> refresh() async => refreshes++;
}

class _Counter extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// What the fake watches: bumping it rebuilds the notifier as a user change
/// does (a reload, with the previous value).
final _userChange = NotifierProvider<_Counter, int>(_Counter.new);

/// How the Buddy status behaves in [pump].
enum _Buddy { loaded, loading, failed }

void main() {
  late GoRouter router;
  late ProviderContainer container;

  Future<_FakeProgressNotifier> pump(
    WidgetTester tester, {
    Progress? progress,
    Object? error,
    int streak = 5,
    _Buddy buddy = _Buddy.loaded,
    Size size = const Size(400, 900),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = _FakeProgressNotifier(progress, error: error);
    container = ProviderContainer.test(
      overrides: [
        progressProvider.overrideWith(() => notifier),
        buddyProvider.overrideWith(
          () => FakeBuddyNotifier(
            () => switch (buddy) {
              _Buddy.loaded => buddyStatus(streak: streak),
              _Buddy.loading => Completer<BuddyStatus?>().future,
              _Buddy.failed => throw Exception('buddy down'),
            },
          ),
        ),
        buddyClockProvider.overrideWithValue(() => _now),
      ],
    );
    router = GoRouter(
      initialLocation: RoutePaths.progress,
      routes: [
        GoRoute(
          path: RoutePaths.progress,
          builder: (_, _) => const ProgressScreen(),
        ),
        ...stubRoutes([RoutePaths.gutFeelingTracker, RoutePaths.me]),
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
    return notifier;
  }

  String location() => router.routerDelegate.currentConfiguration.uri.path;

  testWidgets('no entries: empty state, button opens the gut-feeling tracker', (
    tester,
  ) async {
    await pump(tester, progress: _progress());

    expect(find.text('Dein Verlauf'), findsOneWidget);
    expect(find.byKey(ProgressScreen.emptyKey), findsOneWidget);
    expect(find.text('Dein Verlauf füllt sich bald'), findsOneWidget);
    expect(
      find.text(
        'Trag dein Bauchgefühl ein – dann siehst du hier Woche für Woche, '
        'wie es dir geht.',
      ),
      findsOneWidget,
    );
    expect(find.text('Die letzten 12 Wochen'), findsNothing);

    await tester.tap(find.text('Bauchgefühl eintragen'));
    await tester.pumpAndSettle();

    expect(find.text('page:${RoutePaths.gutFeelingTracker}'), findsOneWidget);
    expect(router.canPop(), isTrue);
  });

  testWidgets('the raster: newest first, labelled, empty weeks collapsed, '
      'no Weitere anzeigen', (tester) async {
    await pump(tester, progress: _full(), size: const Size(400, 6000));

    Finder row(DateTime monday) => find.byKey(ProgressWeeks.weekKey(monday));
    expect(find.text('Woche für Woche'), findsOneWidget);
    expect(find.text('Weitere anzeigen'), findsNothing);
    // Weeks 5 Oct to 2 Nov are empty and fold into one row.
    final shown = [
      DateTime(2026, 11, 23),
      DateTime(2026, 11, 16),
      DateTime(2026, 11, 9),
      DateTime(2026, 9, 28),
    ];
    final tops = [for (final m in shown) tester.getTopLeft(row(m)).dy];
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]));
    }
    expect(row(DateTime(2026, 10, 12)), findsNothing);
    expect(
      find.byKey(ProgressWeeks.emptyRunKey(DateTime(2026, 10, 5))),
      findsOneWidget,
    );
    expect(find.text('5. Okt–8. Nov: nichts eingetragen'), findsOneWidget);
    Finder labelIn(DateTime monday, String text) =>
        find.descendant(of: row(monday), matching: find.text(text));
    expect(labelIn(DateTime(2026, 11, 23), 'Diese Woche'), findsOneWidget);
    expect(labelIn(DateTime(2026, 11, 16), '16.–22. Nov'), findsOneWidget);
    expect(labelIn(DateTime(2026, 9, 28), '28. Sep – 4. Okt'), findsOneWidget);
    // The legend, with the dot of a day without gut feeling.
    expect(find.text('eingetragen, ohne Bauchgefühl'), findsOneWidget);
    expect(find.text('nichts eingetragen'), findsOneWidget);
    expect(find.text('kein Eintrag'), findsNothing);
    // The footer, as on the Muster page.
    expect(
      find.text(
        'ⓘ Beobachtung aus deinen Einträgen, kein medizinischer Befund.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('active days without gut feeling', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      progress: _progress(other: [_day(11, 24), _day(11, 10)]),
      size: const Size(400, 4000),
    );

    expect(find.byKey(ProgressScreen.emptyKey), findsNothing);
    expect(
      find.bySemanticsLabel('24. Nov: eingetragen, ohne Bauchgefühl'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('23. Nov: kein Eintrag'), findsOneWidget);
    // Counted from the first entry (10 Nov) to today (26 Nov).
    expect(
      find.textContaining('an 2 von 17 Tagen eingetragen'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('the weeks start at the first entry\'s week; the summary '
      'counts from that day', (tester) async {
    await pump(
      tester,
      progress: _progress(other: [_day(11, 24), _day(11, 10)]),
      size: const Size(400, 4000),
    );

    expect(
      find.text('Seit 10. Nov · an 2 von 17 Tagen eingetragen'),
      findsOneWidget,
    );
    expect(find.text('Die letzten 12 Wochen'), findsNothing);
    for (final monday in [DateTime(2026, 11, 9), DateTime(2026, 11, 23)]) {
      expect(find.byKey(ProgressWeeks.weekKey(monday)), findsOneWidget);
    }
    expect(
      find.byKey(ProgressWeeks.weekKey(DateTime(2026, 11, 2))),
      findsNothing,
    );
  });

  Finder rich(String text) => find.text(text, findRichText: true);

  testWidgets('headline, a column per week, totals and the streak card', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester, progress: _withLongest(_full(), 3));

    expect(find.text('Dein Bauch ist eher entspannt'), findsOneWidget);
    expect(
      find.text('Die letzten 12 Wochen · an 36 von 81 Tagen eingetragen'),
      findsOneWidget,
    );
    for (var i = 0; i < 12; i++) {
      expect(find.byKey(ProgressColumns.columnKey(i)), findsOneWidget);
    }
    // Oldest left; the last column's month says „jetzt".
    expect(
      tester.getTopLeft(find.byKey(ProgressColumns.columnKey(0))).dx,
      lessThan(tester.getTopLeft(find.byKey(ProgressColumns.columnKey(11))).dx),
    );
    expect(find.text('jetzt'), findsOneWidget);
    expect(find.text('Sep'), findsOneWidget);
    expect(
      find.bySemanticsLabel('16.–22. Nov: 5 gut, 0 mittel, 0 schwer'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Diese Woche: 0 gut, 0 mittel, 1 schwer'),
      findsOneWidget,
    );
    expect(rich('34 gut'), findsOneWidget);
    expect(rich('0 mittel'), findsOneWidget);
    expect(rich('1 schwer'), findsOneWidget);
    // Current = the Buddy's streak; Rekord = max(3, 5).
    expect(find.text('Tage Streak'), findsOneWidget);
    expect(find.text('Tage Rekord'), findsOneWidget);
    expect(find.text('5'), findsNWidgets(2));
    expect(find.byIcon(Icons.local_fire_department), findsOneWidget);
    handle.dispose();

    await pump(tester, progress: _withLongest(_full(), 9), streak: 0);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(find.text('Startet mit deinem nächsten Eintrag'), findsOneWidget);
    expect(find.byIcon(Icons.local_fire_department), findsOneWidget);

    await pump(tester, progress: _withLongest(_full(), 0), streak: 0);
    expect(find.text('Noch kein Rekord'), findsOneWidget);
    expect(find.text('Tage Rekord'), findsNothing);
  });

  testWidgets('week columns are tappable for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, progress: _full());

    final node = tester.getSemantics(find.byKey(ProgressColumns.columnKey(5)));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    final before = tester.widget<ProgressWeeks>(find.byType(ProgressWeeks));
    tester.semantics.tap(find.semantics.byPredicate((n) => n.id == node.id));
    await tester.pump();
    final after = tester.widget<ProgressWeeks>(find.byType(ProgressWeeks));
    expect(after.selected, 5);
    expect(before.selected, isNot(5));
    handle.dispose();
  });

  testWidgets('tapping a column selects its week; the current week first', (
    tester,
  ) async {
    await pump(tester, progress: _full());

    Color? fillOf(int i) =>
        (tester
                    .widget<Container>(
                      find
                          .descendant(
                            of: find.byKey(ProgressColumns.columnKey(i)),
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration)
            .color;

    expect(fillOf(11), AppTheme.secondary);
    expect(fillOf(10), isNull);
    await tester.tap(find.byKey(ProgressColumns.columnKey(10)));
    await tester.pump();
    expect(fillOf(10), AppTheme.secondary);
    expect(fillOf(11), isNull);
  });

  testWidgets('the selected week stays the same Monday when the window '
      'shifts', (tester) async {
    final guts = [..._goodRun(_day(9, 7), 26), _gut(_day(11, 24), 5)];
    final before = _progress(guts: guts);
    final after = _progress(guts: guts, now: _now.add(const Duration(days: 7)));
    final picked = before.weeks[5].monday;
    expect(after.weeks.indexWhere((w) => w.monday == picked), 4);

    final notifier = await pump(tester, progress: before);
    await tester.tap(find.byKey(ProgressColumns.columnKey(5)));
    await tester.pump();

    notifier.value = after;
    container.read(_userChange.notifier).bump();
    await tester.pumpAndSettle();

    Color? fillOf(int i) =>
        (tester
                    .widget<Container>(
                      find
                          .descendant(
                            of: find.byKey(ProgressColumns.columnKey(i)),
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration)
            .color;
    expect(fillOf(4), AppTheme.secondary);
    expect(fillOf(5), isNull);
    expect(fillOf(11), isNull);

    // A Monday that left the window: back to the current week.
    notifier.value = _progress(
      guts: [...guts, _gut(DateTime(2027, 2, 17, 12), 2)],
      now: _now.add(const Duration(days: 7 * 12)),
    );
    container.read(_userChange.notifier).bump();
    await tester.pumpAndSettle();
    // Only the entry's week is left, so the current week is the only column.
    expect(find.byKey(ProgressColumns.columnKey(1)), findsNothing);
    expect(fillOf(0), AppTheme.secondary);
  });

  testWidgets('month labels never overlap, at 320 px and text scale 2', (
    tester,
  ) async {
    await pump(
      tester,
      progress: _full(),
      size: const Size(320, 900),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);

    final rects = [
      for (var i = 0; i < 12; i++)
        if (find.byKey(ProgressColumns.monthKey(i)).evaluate().isNotEmpty)
          tester.getRect(find.byKey(ProgressColumns.monthKey(i))),
    ]..sort((a, b) => a.left.compareTo(b.left));
    expect(find.text('jetzt'), findsOneWidget);
    expect(rects.length, greaterThanOrEqualTo(2));
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].left, greaterThanOrEqualTo(rects[i - 1].right));
    }
    final columns = tester.getRect(find.byKey(ProgressColumns.columnKey(0)));
    final last = tester.getRect(find.byKey(ProgressColumns.columnKey(11)));
    expect(rects.last.right, lessThanOrEqualTo(last.right + 0.01));
    expect(rects.first.left, greaterThanOrEqualTo(columns.left - 0.01));
  });

  testWidgets('no current streak half while the Buddy has no value', (
    tester,
  ) async {
    for (final buddy in [_Buddy.loading, _Buddy.failed]) {
      await pump(tester, progress: _withLongest(_full(), 9), buddy: buddy);
      expect(find.text('Tage Streak'), findsNothing);
      expect(find.byIcon(Icons.local_fire_department), findsNothing);
      expect(find.text('Tage Rekord'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
    }
  });

  testWidgets('a reload shows loading, not the previous data; an error '
      'with a previous value shows the error', (tester) async {
    final notifier = await pump(tester, progress: _full());
    expect(
      find.text('Die letzten 12 Wochen · an 36 von 81 Tagen eingetragen'),
      findsOneWidget,
    );

    final gate = notifier.gate = Completer<void>();
    container.read(_userChange.notifier).bump();
    await tester.pump();
    expect(find.byType(BbLoadingState), findsOneWidget);
    expect(
      find.text('Die letzten 12 Wochen · an 36 von 81 Tagen eingetragen'),
      findsNothing,
    );

    gate.completeError(Exception('down'));
    await tester.pump();
    await tester.pump();
    expect(
      find.text('Dein Verlauf konnte gerade nicht geladen werden.'),
      findsOneWidget,
    );
    expect(find.text('Die letzten 12 Wochen'), findsNothing);
  });

  testWidgets('trend: the line below two weeks with means, the chart from 2', (
    tester,
  ) async {
    await pump(
      tester,
      progress: _progress(guts: _goodRun(_day(11, 23), 3)),
      size: const Size(400, 4000),
    );
    expect(find.text('Beschwerden pro Woche'), findsOneWidget);
    expect(find.textContaining('zeige ich dir, sobald'), findsOneWidget);
    expect(find.text('Blähbauch'), findsNothing);

    // Entries of 3 days in each of the last two weeks.
    final guts = [
      for (final d in [23, 24, 25]) _gut(_day(11, d), 2),
      for (final d in [16, 17, 18]) _gut(_day(11, d), 3),
    ];
    await pump(
      tester,
      progress: _progress(guts: guts),
      size: const Size(400, 4000),
    );
    expect(find.text('Blähbauch'), findsOneWidget);
    expect(find.textContaining('zeige ich dir, sobald'), findsNothing);
  });

  testWidgets('error shows retry, retry calls refresh', (tester) async {
    final notifier = await pump(tester, error: Exception('down'));

    expect(
      find.text('Dein Verlauf konnte gerade nicht geladen werden.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Nochmal versuchen'));
    await tester.pump();

    expect(notifier.refreshes, 1);
  });

  testWidgets('pull to refresh calls refresh', (tester) async {
    final notifier = await pump(tester, progress: _full());

    await tester.fling(
      find.text('Dein Bauch ist eher entspannt'),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(notifier.refreshes, 1);
  });

  testWidgets('future days have no cell semantics', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, progress: _full(), size: const Size(400, 4000));

    expect(find.bySemanticsLabel('24. Nov: schwer'), findsOneWidget);
    expect(find.bySemanticsLabel('26. Nov: kein Eintrag'), findsOneWidget);
    for (final day in [27, 28, 29]) {
      expect(find.bySemanticsLabel(RegExp('^$day\\. Nov')), findsNothing);
    }
    handle.dispose();
  });

  testWidgets('/progress opens in the app from a cold start, not gated', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer.test(
      overrides: [
        ...baseOverrides(),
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
    container.read(routerProvider).go(RoutePaths.progress);
    await tester.pumpAndSettle();

    expect(find.byType(ProgressScreen), findsOneWidget);
    expect(find.byKey(ProgressScreen.emptyKey), findsOneWidget);
  });

  group('back', () {
    testWidgets('opened without a page below, back goes to Ich', (
      tester,
    ) async {
      await pump(tester, progress: _full());

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(location(), RoutePaths.me);
    });
  });

  testWidgets('fits 375×667 at text scale 1.3', (tester) async {
    await pump(
      tester,
      progress: _withLongest(_full(), 12),
      size: const Size(375, 667),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
