import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../widgets/common/bb_card.dart';

/// On top of the Muster page while it is unlocked but nothing stands out
/// yet ([NothingYetPick]): honest about what is there (the first overview)
/// and what is still missing, with how far the good and hard days are.
class FirstOverviewCard extends StatelessWidget {
  const FirstOverviewCard({super.key, required this.insights});

  static const cardKey = Key('first_overview_card');

  final Insights insights;

  @override
  Widget build(BuildContext context) {
    return BbCard(
      key: cardKey,
      color: AppTheme.beige,
      showBorder: false,
      padding: AppConstants.paddingMd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              InsightCopy.overviewTitle,
              style: TextStyle(
                fontSize: AppTheme.fontSizeTitle,
                fontWeight: FontWeight.w700,
                color: AppTheme.foreground,
              ),
            ),
          ),
          AppConstants.gap6,
          const Text(InsightCopy.overviewLine, style: AppTheme.bodyStyle),
          AppConstants.gap8,
          Text(
            InsightCopy.overviewProgress(insights.goodDays, insights.hardDays),
            style: AppTheme.bodyMutedStyle,
          ),
        ],
      ),
    );
  }
}
