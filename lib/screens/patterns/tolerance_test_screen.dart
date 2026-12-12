import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/insights.dart';
import '../../models/pattern_stats.dart';
import '../../models/tolerance_test.dart';
import '../../providers/current_test_provider.dart';
import '../../providers/pattern_stats_provider.dart';
import '../../providers/patterns_access_provider.dart';
import '../../providers/test_day_provider.dart';
import '../../providers/today_provider.dart';
import '../../providers/tolerance_test_provider.dart';
import '../../router/route_names.dart';
import '../../services/insights/stats_copy.dart';
import '../../services/insights/test_copy.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/settled_value.dart';
import '../../widgets/common/bb_async_state.dart';
import '../../widgets/common/bb_button.dart';
import '../../widgets/common/bb_card.dart';
import '../../widgets/common/bb_tap_area.dart';
import 'widgets/day_class_look.dart';
import '../dashboard/widgets/test_day_card.dart' show TestDayTodo;
import 'widgets/test_phase_dots.dart';
import 'widgets/insight_calendar.dart';
import 'widgets/patterns_plus_locked.dart';
import 'widgets/test_reminders_off_line.dart';
import '../../widgets/common/fodmap_info_sheet.dart';
import 'widgets/test_result_actions.dart';

/// The `extra` of `/patterns/test` that asks for something new to test
/// (the proposal, else the group picker), never the last result
/// („Testen" under „Genauer hingeschaut").
class ToleranceTestPick {
  const ToleranceTestPick();
}

/// The `extra` of `/patterns/test` from a proposal (the Muster card, Home's
/// sheet): [subject]'s intro, started as `proposed`. A bare [TestSubject]
/// (a stats row, the picker, „Nochmal testen") starts as `picked`.
class ToleranceTestProposed {
  const ToleranceTestProposed(this.subject);

  final TestSubject subject;
}

/// The Verträglichkeits-Test (`/patterns/test`, spec §5.4/§5.6).
///
/// An active test always shows (running, or its result once past its
/// end). Otherwise: with a [TestSubject] or [ToleranceTestProposed] as
/// [extra] its intro; without one
/// the last result (completed within 14 days), else the proposal's intro,
/// else a picker of the six FODMAP groups ([ToleranceTestPick] skips the
/// last result). While restrictive, the restrictive text instead of intro
/// and picker. „Test starten" only per [canOfferTest].
///
/// While Plus is locked (or the server says so, 402) it shows the Muster
/// page's Plus lock instead. „Nochmal testen" and the picker replace the
/// page with the intro (never a stack of test pages).
class ToleranceTestScreen extends ConsumerStatefulWidget {
  const ToleranceTestScreen({super.key, this.extra});

  /// A [TestSubject], a [ToleranceTestProposed], a [ToleranceTestPick] or
  /// null.
  final Object? extra;

  static const startKey = Key('tolerance_test_start');
  static const stopKey = Key('tolerance_test_stop');
  static const retestKey = TestResultActions.retestKey;
  static const markerKey = Key('tolerance_test_marker');

  /// The [i]-th day's dot (0-based).
  static Key dotKey(int i) => ValueKey('tolerance_test_day_$i');

  /// The picker's row of the group [key].
  static Key groupKey(String key) => ValueKey('tolerance_test_group_$key');

  @override
  ConsumerState<ToleranceTestScreen> createState() =>
      _ToleranceTestScreenState();
}

class _ToleranceTestScreenState extends ConsumerState<ToleranceTestScreen> {
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    ref.read(patternStatsProvider.notifier).refreshOnOpen();
  }

  @override
  Widget build(BuildContext context) {
    final plusLocked = ref.watch(patternsLockedProvider);
    final state = ref.watch(patternStatsProvider);
    // Null while reloading after a user change (maybe another user's).
    final stats = state.currentValue;
    final current = ref.watch(currentTestProvider);
    final Widget body;
    if (plusLocked || state.isLocked) {
      // A test started before the lock may finish; nothing new starts.
      body = _list(
        current != null && _shows(current, widget.extra)
            ? _testView(current, canOffer: false)
            : [const PatternsPlusLocked()],
      );
    } else if (stats != null) {
      body = _list(_content(stats, canOffer: ref.watch(canOfferTestProvider)));
    } else if (state is AsyncData<PatternStats?> && !state.isLoading) {
      body = const SizedBox.shrink(); // no stats (signed out)
    } else if (state.hasError) {
      body = BbErrorState(
        message: StatsCopy.error,
        retryLabel: StatsCopy.retry,
        onRetry: () => ref.read(patternStatsProvider.notifier).refresh(),
      );
    } else {
      body = const BbLoadingState();
    }
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        title: const Text(TestCopy.pageTitle),
        // A reminder opens it without a page below: back goes to Muster.
        leading: context.canPop()
            ? null
            : BackButton(onPressed: () => context.go(RoutePaths.patterns)),
      ),
      body: SafeArea(child: body),
    );
  }

  static Widget _list(List<Widget> children) => ListView(
    padding: AppConstants.paddingMd,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppConstants.spacing12,
        children: children,
      ),
    ],
  );

  List<Widget> _content(PatternStats stats, {required bool canOffer}) {
    final extra = widget.extra;
    // Where the intro came from decides the origin, never the value.
    final (TestSubject? subject, String origin) = switch (extra) {
      final TestSubject s => (s, 'picked'),
      ToleranceTestProposed(:final subject) => (subject, 'proposed'),
      _ => (stats.proposal, 'proposed'),
    };
    final test = ref.watch(currentTestProvider);
    if (test != null && _shows(test, extra)) {
      return _testView(test, canOffer: canOffer);
    }
    if (stats.restrictive) return const [_Restrictive()];
    if (subject != null) {
      return _intro(stats, subject, origin: origin, canOffer: canOffer);
    }
    return _picker();
  }

  /// Whether the page shows [test] for [extra]: an active test always, a
  /// completed one unless a subject or the picker was asked for.
  static bool _shows(ToleranceTestView test, Object? extra) =>
      test.isActive ||
      (test.status == 'completed' &&
          extra is! TestSubject &&
          extra is! ToleranceTestProposed &&
          extra is! ToleranceTestPick);

  // -- Intro ----------------------------------------------------------------

  List<Widget> _intro(
    PatternStats stats,
    TestSubject s, {
    required String origin,
    required bool canOffer,
  }) {
    const leaveOut = ToleranceTestView.defaultLeaveOutDays;
    const reintro = ToleranceTestView.defaultReintroDays;
    final startsOn = addDays(ref.watch(todayProvider), 1);
    final foods = s.kind == 'group' ? _foodsOf(stats, s.key) : const <String>[];
    return [
      _Title(TestCopy.title(s)),
      Text(TestCopy.introBody(s, leaveOut, reintro), style: AppTheme.bodyStyle),
      Text(
        TestCopy.datesLine(startsOn, leaveOut, reintro),
        style: _strongStyle,
      ),
      if (foods.isNotEmpty)
        Text(TestCopy.groupFoods(s, foods), style: AppTheme.bodyStyle),
      const Text(TestCopy.doctor, style: AppTheme.bodyMutedStyle),
      if (canOffer)
        BbButton(
          tapKey: ToleranceTestScreen.startKey,
          label: TestCopy.startAction,
          isLoading: _starting,
          onPressed: () => _start(s, origin),
        ),
    ];
  }

  /// Up to five foods the user ate that carry the group [key]: the shown
  /// ingredients, then the calm ones, in the server's order.
  static List<String> _foodsOf(PatternStats stats, String key) => [
    for (final i in [...stats.ingredients, ...stats.calm])
      if (i.groups.contains(key)) i.name,
  ].take(5).toList();

  Future<void> _start(TestSubject s, String origin) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _starting = true);
    final outcome = await startToleranceTest(ref, s, origin: origin);
    if (!mounted) return;
    setState(() => _starting = false);
    // A conflict reloaded the stats: the running test shows.
    if (outcome == StartOutcome.failed) {
      messenger.showSnackBar(
        const SnackBar(content: Text(TestCopy.startFailed)),
      );
    }
  }

  // -- Running test or result -------------------------------------------------

  List<Widget> _testView(ToleranceTestView t, {required bool canOffer}) {
    final s = t.subject;
    final result = t.result;
    // Over without its result yet: never „Tag 9 von 8".
    if (t.phase == TestPhase.done && result == null) {
      return [
        _Title(TestCopy.title(s)),
        const BbLoadingState(message: TestCopy.evaluating),
      ];
    }
    final header = [
      _Title(TestCopy.title(s)),
      Text(
        TestCopy.datesLine(t.startsOn, t.leaveOutDays, t.reintroDays),
        style: AppTheme.bodyMutedStyle,
      ),
      TestPhaseDots(
        startsOn: t.startsOn,
        leaveOutDays: t.leaveOutDays,
        reintroDays: t.reintroDays,
        today: t.todayDot,
        days: t.days,
        dotKey: ToleranceTestScreen.dotKey,
        markerKey: ToleranceTestScreen.markerKey,
      ),
      const _Legend(),
    ];
    if (t.phase == TestPhase.done && result != null) {
      final lines = TestCopy.resultLines(s, result);
      return [
        ...header,
        Text(lines.first, style: _strongStyle),
        for (final line in lines.skip(1))
          Text(
            line,
            style: line == TestCopy.notMedical || line == TestCopy.doctor
                ? AppTheme.bodyMutedStyle
                : AppTheme.bodyStyle,
          ),
        TestResultActions(test: t, result: result, canOffer: canOffer),
      ];
    }
    final testDay = ref.watch(testDayProvider);
    final notKept = t.days
        .where((d) => d.phase == TestPhase.leaveOut && d.exposed)
        .length;
    final notEaten = t.days
        .where(
          (d) =>
              d.phase == TestPhase.reintro &&
              !d.exposed &&
              d.dayClass != DayClass.none,
        )
        .length;
    return [
      ...header,
      Text(TestCopy.statusOf(t) ?? '', style: _strongStyle),
      if (testDay != null) TestDayTodo(day: testDay),
      if (notKept > 0)
        Text(TestCopy.notKept(notKept, s), style: AppTheme.bodyMutedStyle),
      if (notEaten > 0)
        Text(TestCopy.notEaten(notEaten, s), style: AppTheme.bodyMutedStyle),
      if (t.isActive && t.phase != TestPhase.done)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: ToleranceTestScreen.stopKey,
            onPressed: () => _stop(t.id),
            style: TextButton.styleFrom(minimumSize: AppConstants.minTapSize),
            child: const Text(TestCopy.stopAction),
          ),
        ),
      // Last: empty, it only adds the list's end gap.
      if (t.isActive && t.phase != TestPhase.done) const TestRemindersOffLine(),
    ];
  }

  Future<void> _stop(String id) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        ),
        title: const Text(TestCopy.stopTitle),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppConstants.spacing12,
          children: [
            Text(TestCopy.stopBody, style: AppTheme.bodyStyle),
            Text(TestCopy.doctor, style: AppTheme.bodyMutedStyle),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(minimumSize: AppConstants.minTapSize),
            child: const Text(TestCopy.stopKeep),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              minimumSize: AppConstants.minTapSize,
            ),
            child: const Text(TestCopy.stopConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await stopToleranceTest(ref, id);
    } catch (_) {
      // Logged by the repository (by code only).
      messenger.showSnackBar(
        const SnackBar(content: Text(TestCopy.stopFailed)),
      );
    }
  }

  // -- Picker -----------------------------------------------------------------

  List<Widget> _picker() => [
    const _Title(TestCopy.pickerTitle),
    const Text(TestCopy.pickerLine, style: AppTheme.bodyMutedStyle),
    BbCard(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final g in TestCopy.groups)
            BbTapArea(
              tapKey: ToleranceTestScreen.groupKey(g.key),
              onTap: () =>
                  context.pushReplacement(RoutePaths.toleranceTest, extra: g),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(g.name, style: _strongStyle),
                        if (TestCopy.groupPickerHints[g.key] case final hint?)
                          Text(hint, style: AppTheme.captionMutedStyle),
                      ],
                    ),
                  ),
                  const ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right,
                      color: AppTheme.mutedForeground,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    const FodmapInfoLink(),
  ];

  static const _strongStyle = TextStyle(
    fontSize: AppTheme.fontSizeBody,
    height: AppTheme.lineHeightSnug,
    fontWeight: FontWeight.w600,
    color: AppTheme.foreground,
  );
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: const TextStyle(
        fontSize: AppTheme.fontSizeTitle,
        fontWeight: FontWeight.w700,
        color: AppTheme.foreground,
      ),
    ),
  );
}

class _Restrictive extends StatelessWidget {
  const _Restrictive();

  @override
  Widget build(BuildContext context) => const BbCard(
    child: Text(TestCopy.restrictive, style: AppTheme.bodyStyle),
  );
}

/// „gut · mittel · schwer · kein Eintrag · noch offen · nicht eingehalten /
/// nicht gegessen", each with its mark; the dots say it all to a screen
/// reader, so the legend is excluded.
class _Legend extends StatelessWidget {
  const _Legend();

  static Widget _circle({Color? fill}) => Container(
    width: AppConstants.iconSizeXs,
    height: AppConstants.iconSizeXs,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: fill,
      border: dayNoneBorder,
    ),
  );

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DayClassLegend(
      noneMark: _circle(fill: AppTheme.muted),
      extra: [
        (mark: _circle(), label: TestCopy.legendOpen),
        (
          mark: const SizedBox.square(
            dimension: AppConstants.iconSizeXs,
            child: Center(child: TestDayMarker()),
          ),
          label: TestCopy.legendNotKept,
        ),
      ],
    ),
  );
}
