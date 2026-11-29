import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/tolerance_test.dart';
import '../../../providers/test_day_provider.dart';
import '../../../router/route_names.dart';
import '../../../services/insights/test_copy.dart';
import '../../../services/insights/test_day.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/bb_tap_area.dart';
import '../../../widgets/common/fodmap_info_sheet.dart';
import '../../patterns/widgets/test_phase_dots.dart';

/// Home's card while a tolerance test runs ([testDayProvider]), under the
/// hero (spec §9 „Guided test"): the test's title (a tap opens the test),
/// the phase status („Tag 3 von 5 ohne Zwiebel") over the dots in two
/// groups, then what today asks for ([TestDayTodo]). On the result day it
/// says the test is done and opens the result. Nothing without a test day;
/// its own gap below, so nothing is left then.
class TestDayCard extends ConsumerWidget {
  const TestDayCard({super.key});

  /// „Was heißt das?" next to a group's name.
  static const infoKey = Key('test_day_info');

  static const openKey = Key('test_day_card_open');
  static const dotsKey = Key('test_day_card_dots');
  static const resultKey = Key('test_day_card_result');

  /// The [i]-th day's dot (0-based).
  static Key dotKey(int i) => ValueKey('test_day_card_dot_$i');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(testDayProvider);
    if (day == null) return const SizedBox.shrink();
    final status = day.status;
    final dates = TestCopy.datesLine(
      day.startsOn,
      day.leaveOutDays,
      day.reintroDays,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingMd),
      child: BbCard(
        padding: AppConstants.paddingMd,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppConstants.spacing12,
          children: [
            Row(
              children: [
                Expanded(
                  child: BbTapArea(
                    tapKey: openKey,
                    label: TestCopy.openTestSemantics(day.subject),
                    excludeChild: true,
                    onTap: () => context.push(RoutePaths.toleranceTest),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            TestCopy.title(day.subject),
                            style: _titleStyle,
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          color: AppTheme.mutedForeground,
                        ),
                      ],
                    ),
                  ),
                ),
                // A group's name explained („Was heißt das?").
                if (day.subject.kind == 'group')
                  FodmapInfoButton(key: infoKey, groupKey: day.subject.key),
              ],
            ),
            // The status and the dots are one node: „Tag 3 von 5 ohne
            // Zwiebel. Ohne: 25. Nov – 29. Nov · Mit: …".
            Semantics(
              key: dotsKey,
              container: true,
              label: status == null
                  ? dates
                  : TestCopy.dotsSemantics(status, dates),
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppConstants.spacingSm,
                children: [
                  if (status != null) Text(status, style: _strongStyle),
                  TestPhaseDots(
                    startsOn: day.startsOn,
                    leaveOutDays: day.leaveOutDays,
                    reintroDays: day.reintroDays,
                    today: day.todayDot ?? day.totalDays,
                    dotKey: dotKey,
                    dotSize: AppConstants.testDayHomeDotSize,
                  ),
                ],
              ),
            ),
            if (day.phase == TestPhase.done) ...[
              const Text(TestCopy.doneCard, style: AppTheme.bodyStyle),
              BbButton(
                tapKey: resultKey,
                label: TestCopy.doneAction,
                compact: true,
                onPressed: () => context.push(RoutePaths.toleranceTest),
              ),
            ] else
              TestDayTodo(day: day),
          ],
        ),
      ),
    );
  }

  static const _titleStyle = TextStyle(
    fontSize: AppTheme.fontSizeSubtitle,
    fontWeight: FontWeight.w700,
    color: AppTheme.foreground,
  );
}

/// What a test day asks for, on Home's card and the running test screen:
/// in the leave-out phase „Heute ohne:" with the chips and „Was kann ich
/// stattdessen essen?" (Alternativen for an ingredient, all of them for a
/// group, whose name matches no ingredient); in the reintroduction phase
/// „Heute wieder mit: Zwiebel" (a group with its foods); after 18:00
/// without a Bauchgefühl today the nudge with „Bauchgefühl eintragen".
/// Nothing on the result day.
class TestDayTodo extends StatelessWidget {
  const TestDayTodo({super.key, required this.day});

  final TestDay day;

  static const insteadKey = Key('test_day_instead');
  static const nudgeKey = Key('test_day_nudge');
  static const chipsKey = Key('test_day_chips');

  @override
  Widget build(BuildContext context) {
    final s = day.subject;
    final (String? heading, bool instead) = switch (day.phase) {
      TestPhase.leaveOut => (TestCopy.todayWithout, true),
      TestPhase.reintro => (TestCopy.todayWith(s), false),
      TestPhase.done => (null, false),
    };
    if (heading == null) return const SizedBox.shrink();
    final chips = day.avoidChips;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppConstants.spacing12,
      children: [
        Semantics(
          key: chipsKey,
          container: true,
          label: TestCopy.chipsSemantics(heading, chips),
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppConstants.spacingSm,
            children: [
              Text(heading, style: _strongStyle),
              if (chips.isNotEmpty)
                Wrap(
                  spacing: AppConstants.spacingSm,
                  runSpacing: AppConstants.spacingSm,
                  children: [for (final c in chips) _Chip(c)],
                ),
            ],
          ),
        ),
        if (instead)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: BbButton(
              tapKey: insteadKey,
              label: TestCopy.insteadAction,
              isOutlined: true,
              compact: true,
              onPressed: () => context.push(
                s.kind == 'ingredient'
                    ? RoutePaths.ingredientSuggestionsFor(s.name)
                    : RoutePaths.ingredientSuggestions,
              ),
            ),
          ),
        if (day.eveningNudge) ...[
          const Text(TestCopy.eveningNudge, style: AppTheme.bodyStyle),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: BbButton(
              tapKey: nudgeKey,
              label: TestCopy.eveningNudgeAction,
              compact: true,
              onPressed: () => context.push(RoutePaths.gutFeelingTracker),
            ),
          ),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppConstants.spacing12,
      vertical: AppConstants.spacingXs,
    ),
    decoration: BoxDecoration(
      color: AppTheme.primarySoft,
      borderRadius: BorderRadius.circular(AppConstants.radiusFull),
    ),
    child: Text(label, style: AppTheme.bodyStyle),
  );
}

const _strongStyle = TextStyle(
  fontSize: AppTheme.fontSizeBody,
  height: AppTheme.lineHeightSnug,
  fontWeight: FontWeight.w600,
  color: AppTheme.foreground,
);
