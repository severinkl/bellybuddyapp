import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/tolerance_test.dart';
import '../../../providers/current_test_provider.dart';
import '../../../router/route_names.dart';
import '../../../services/insights/test_copy.dart';
import '../../../utils/date_format_utils.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/bb_tap_area.dart';
import '../../registration/widgets/step_field_label.dart';
import 'tolerance_test_card.dart';

/// „Deine Tests" on the Muster page: the finished tests of the last 180
/// days ([testHistoryProvider], newest first), each with its name, its days
/// and the result badge when known (the pattern stats carry results; while
/// the Muster are locked the user's own rows list name and days only). The
/// one whose result the test page can show ([currentTestProvider], done
/// with a result) opens it; the others do not tap. Nothing while there are
/// none or they load.
class YourTestsSection extends ConsumerWidget {
  const YourTestsSection({super.key});

  static Key rowKey(int i) => ValueKey('your_tests_row_$i');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tested = ref.watch(testHistoryProvider);
    if (tested == null || tested.isEmpty) return const SizedBox.shrink();
    final current = ref.watch(currentTestProvider);
    final open = _openable(tested, current);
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
              for (final (i, t) in tested.indexed)
                _TestedRow(
                  key: rowKey(i),
                  item: t,
                  range: _range(t, current),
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

  /// The index in [tested] of the test [shown] is with its result (the
  /// newest of its subject), else -1.
  static int _openable(List<TestHistoryItem> tested, ToleranceTestView? shown) {
    if (shown == null ||
        shown.phase != TestPhase.done ||
        shown.result == null) {
      return -1;
    }
    return tested.indexWhere((t) => t.subject.sameAs(shown.subject));
  }

  /// Its first and last day when [shown] is this test; else only its last
  /// day (`tested` carries just `ended_on`, the day after the last test
  /// day).
  static String _range(TestHistoryItem t, ToleranceTestView? shown) {
    final same =
        shown != null &&
        shown.subject.sameAs(t.subject) &&
        shown.resultDay == t.endedOn;
    if (same) {
      return TestCopy.testRange(
        shown.startsOn,
        addDays(shown.startsOn, shown.totalDays - 1),
      );
    }
    return TestCopy.testUntil(addDays(t.endedOn, -1));
  }
}

class _TestedRow extends StatelessWidget {
  const _TestedRow({
    super.key,
    required this.item,
    required this.range,
    required this.onTap,
  });

  final TestHistoryItem item;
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
        if (item.outcome case final o?) ...[
          const SizedBox(width: AppConstants.spacingSm),
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TestedBadge(o),
            ),
          ),
        ],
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
