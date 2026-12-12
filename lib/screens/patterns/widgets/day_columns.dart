import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../services/insights/muster_blocks.dart';
import '../../../widgets/common/bb_card.dart';
import 'day_class_look.dart';

/// „Deine guten und schweren Tage": a card for each, stacked, with what was
/// often there before them. A food [blocks] places in „Fällt mir auf" is
/// named there without its numbers.
class DayColumns extends StatelessWidget {
  const DayColumns({
    super.key,
    required this.good,
    required this.hard,
    this.blocks = MusterBlocks.none,
  });

  final DayColumn good;
  final DayColumn hard;
  final MusterBlocks blocks;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppConstants.spacing10,
      children: [
        _ColumnCard(good, blocks.column(good), hard: false),
        _ColumnCard(hard, blocks.column(hard), hard: true),
      ],
    );
  }
}

/// „6 gute Tage", then „oft dabei:" and its items, or why there are none.
class _ColumnCard extends StatelessWidget {
  const _ColumnCard(this.column, this.listed, {required this.hard});

  final DayColumn column;
  final MusterColumn listed;
  final bool hard;

  @override
  Widget build(BuildContext context) {
    return BbCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: AppConstants.spacingSm,
            children: [
              // The title says which column it is.
              ExcludeSemantics(
                child: DayClassSwatch(
                  dayClass: hard ? DayClass.hard : DayClass.good,
                ),
              ),
              Expanded(
                child: Text(
                  InsightCopy.columnTitle(column, hard: hard),
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeSubtitle,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.foreground,
                  ),
                ),
              ),
            ],
          ),
          AppConstants.gap8,
          if (!column.shown)
            Text(
              InsightCopy.tooFewDays(hard: hard),
              style: AppTheme.bodyMutedStyle,
            )
          else if (column.often.isEmpty)
            Text(
              column.staplesLeftOut
                  ? InsightCopy.staplesLeftOut
                  : InsightCopy.nothingOften,
              style: AppTheme.bodyMutedStyle,
            )
          else ...[
            const Text(InsightCopy.oftenLabel, style: AppTheme.bodyMutedStyle),
            for (final item in listed.rows)
              Padding(
                padding: const EdgeInsets.only(top: AppConstants.spacingXs),
                child: Text(
                  InsightCopy.oftenRow(item, hard: hard),
                  style: AppTheme.bodyStyle,
                ),
              ),
            if (listed.inNoticed.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppConstants.spacingXs),
                child: Text(
                  InsightCopy.inNoticedLine(listed.inNoticed),
                  style: AppTheme.bodyMutedStyle,
                ),
              ),
            if (column.staplesLeftOut)
              const Padding(
                padding: EdgeInsets.only(top: AppConstants.spacingXs),
                child: Text(
                  InsightCopy.staplesLeftOut,
                  style: AppTheme.bodyMutedStyle,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
