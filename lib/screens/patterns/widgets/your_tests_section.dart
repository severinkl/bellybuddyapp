import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/pattern_stats.dart';
import '../../../models/tolerance_test.dart';
import '../../../providers/pattern_stats_provider.dart';
import '../../../router/route_names.dart';
import '../../../services/insights/test_copy.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/settled_value.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/bb_tap_area.dart';
import '../../registration/widgets/step_field_label.dart';
import 'tolerance_test_card.dart';

/// „Deine Tests" on the Muster page: the finished tests of the last 180
/// days (pattern-stats `tested`, newest first), each with its name, its
/// days and the result badge. The one whose result the test page can show
/// ([PatternStats.test], done with a result) opens it; the others do not
/// tap. Nothing while there are none or the stats are locked/loading.
class YourTestsSection extends ConsumerWidget {
  const YourTestsSection({super.key});

  static Key rowKey(int i) => ValueKey('your_tests_row_$i');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(patternStatsProvider).currentValue;
    if (stats == null || stats.tested.isEmpty) return const SizedBox.shrink();
    final open = _openable(stats);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppConstants.gap24,
        const StepFieldLabel(TestCopy.yourTestsTitle),
        AppConstants.gap8,
        BbCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppConstants.spacingMd,
            vertical: AppConstants.spacingSm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, t) in stats.tested.indexed)
                _TestedRow(
                  key: rowKey(i),
                  item: t,
                  range: _range(t, stats.test),
                  onTap: i == open
                      ? () => context.push(RoutePaths.toleranceTest)
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The index in [PatternStats.tested] of the test [PatternStats.test]
  /// shows as a result (the newest of its subject), else -1.
  static int _openable(PatternStats stats) {
    final shown = stats.test;
    if (shown == null ||
        shown.phase != TestPhase.done ||
        shown.result == null) {
      return -1;
    }
    return stats.tested.indexWhere(
      (t) =>
          t.subject.kind == shown.subject.kind &&
          t.subject.key == shown.subject.key,
    );
  }

  /// Its first and last day. `tested` carries only the end (the day after
  /// the last test day); without the shown test's own dates the default
  /// length (5 + 3 days, the only one the app starts) is assumed.
  static String _range(TestedItem t, ToleranceTestView? shown) {
    final same =
        shown != null &&
        shown.subject.kind == t.subject.kind &&
        shown.subject.key == t.subject.key &&
        shown.resultDay == t.endedOn;
    if (same) {
      return TestCopy.testRange(
        shown.startsOn,
        addDays(shown.startsOn, shown.totalDays - 1),
      );
    }
    const total =
        ToleranceTestView.defaultLeaveOutDays +
        ToleranceTestView.defaultReintroDays;
    return TestCopy.testRange(
      addDays(t.endedOn, -total),
      addDays(t.endedOn, -1),
    );
  }
}

class _TestedRow extends StatelessWidget {
  const _TestedRow({
    super.key,
    required this.item,
    required this.range,
    required this.onTap,
  });

  final TestedItem item;
  final String range;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.subject.name, style: _nameStyle),
              Text(range, style: AppTheme.bodyMutedStyle),
            ],
          ),
        ),
        const SizedBox(width: AppConstants.spacingSm),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TestedBadge(item.outcome),
          ),
        ),
        if (onTap != null)
          const Icon(Icons.chevron_right, color: AppTheme.mutedForeground),
      ],
    );
    final label = TestCopy.testedSemantics(
      item.subject.name,
      range,
      item.outcome,
    );
    if (onTap == null) {
      return Semantics(
        container: true,
        label: label,
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppConstants.minTapTarget,
          ),
          child: row,
        ),
      );
    }
    return BbTapArea(
      onTap: onTap,
      label: label,
      excludeChild: true,
      child: row,
    );
  }

  static const _nameStyle = TextStyle(
    fontSize: AppTheme.fontSizeBody,
    fontWeight: FontWeight.w600,
    color: AppTheme.foreground,
  );
}
