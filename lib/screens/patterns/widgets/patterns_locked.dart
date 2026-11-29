import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insight_progress.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/insight_progress_row.dart';
import '../../registration/widgets/step_field_label.dart';
import 'patterns_preview.dart';

/// The Muster page until the first patterns unlock: the Buddy's line, both
/// progress bars, a hint on what helps most, and a blurred sample of what
/// comes ([PatternsPreview]).
class PatternsLocked extends StatelessWidget {
  const PatternsLocked({
    super.key,
    required this.progress,
    required this.loggedToday,
  });

  final InsightProgress progress;

  /// [Insights.loggedToday]: whether today's entry still counts as a day.
  final bool loggedToday;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BbCard(
          color: AppTheme.primarySoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                InsightCopy.lockedTitle,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeTitle,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.foreground,
                ),
              ),
              AppConstants.gap6,
              Text(
                InsightCopy.lockedLine(progress, loggedToday: loggedToday),
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  height: AppTheme.lineHeightBody,
                  color: AppTheme.foreground,
                ),
              ),
            ],
          ),
        ),
        AppConstants.gap20,
        const StepFieldLabel(InsightCopy.progressSection),
        AppConstants.gap12,
        InsightProgressBars(progress),
        AppConstants.gap12,
        Text(
          progress.gutFeelingsLeft > 0
              ? InsightCopy.gutHint
              : InsightCopy.keepGoingHint,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeBody,
            height: AppTheme.lineHeightBody,
            color: AppTheme.mutedForeground,
          ),
        ),
        AppConstants.gap24,
        const StepFieldLabel(InsightCopy.previewLabel),
        AppConstants.gap8,
        const PatternsPreview(),
      ],
    );
  }
}
