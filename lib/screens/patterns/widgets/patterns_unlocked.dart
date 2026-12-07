import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../services/insights/muster_blocks.dart';
import '../../../widgets/common/bb_card.dart';
import '../../registration/widgets/step_field_label.dart';
import '../../../widgets/common/dietitian_test_offer_card.dart';
import 'avoid_list_section.dart';
import 'day_columns.dart';
import 'first_overview_card.dart';
import 'insight_calendar.dart';
import 'noticed_list.dart';
import 'stats_section.dart';
import 'tolerance_test_card.dart';
import 'your_tests_section.dart';

/// The Muster page once the first patterns unlock: while nothing stands out
/// yet, the first overview ([FirstOverviewCard]); while they rest on few
/// entries ([Insights.thin]), a banner saying so (and how long ago the last
/// entry was, after a week); the last 30 days as a calendar, the good and
/// the hard days with what was often there, and
/// „Fällt mir auf" ([Insights.showNoticed]), then the 90-day comparison
/// „Genauer hingeschaut" ([StatsSection], with the test actions) under the
/// Verträglichkeits-Test card ([ToleranceTestCard]). One block per food
/// ([MusterBlocks]).
class PatternsUnlocked extends StatelessWidget {
  const PatternsUnlocked({super.key, required this.insights});

  final Insights insights;

  @override
  Widget build(BuildContext context) {
    final daysAgo = insights.daysSinceLastEntry;
    final blocks = MusterBlocks.of(insights);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (insights.pick is NothingYetPick) ...[
          FirstOverviewCard(insights: insights),
          AppConstants.gap16,
        ],
        if (insights.thin) ...[
          BbCard(
            color: AppTheme.beige,
            showBorder: false,
            padding: AppConstants.paddingMd,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  InsightCopy.thinBanner(insights.progress.activeDays),
                  style: AppTheme.bodyMutedStyle,
                ),
                if (daysAgo != null &&
                    daysAgo > InsightCopy.lastEntryAgoAfterDays) ...[
                  AppConstants.gap4,
                  Text(
                    InsightCopy.lastEntryAgo(daysAgo),
                    style: AppTheme.bodyMutedStyle,
                  ),
                ],
              ],
            ),
          ),
          AppConstants.gap16,
        ],
        Semantics(
          header: true,
          child: Text(
            InsightCopy.calendarHeader(insights.gutFeelingDays),
            style: AppTheme.bodyMutedStyle,
          ),
        ),
        AppConstants.gap12,
        InsightCalendar(days: insights.calendar),
        AppConstants.gap24,
        const StepFieldLabel(InsightCopy.columnsTitle),
        AppConstants.gap8,
        DayColumns(
          good: insights.goodDays,
          hard: insights.hardDays,
          blocks: blocks,
        ),
        if (insights.showNoticed) ...[
          AppConstants.gap24,
          const StepFieldLabel(InsightCopy.noticedTitle),
          AppConstants.gap8,
          NoticedList(noticed: insights.noticed),
        ],
        AppConstants.gap24,
        const DietitianTestOfferCard(),
        const ToleranceTestCard(),
        StatsSectionWithTests(blocks: blocks),
        const YourTestsSection(),
        const AvoidListSection(),
      ],
    );
  }
}
