import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insight_progress.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../widgets/buddy/animated_buddy.dart';
import '../../../widgets/buddy/buddy_actions.dart';
import '../../../widgets/buddy/buddy_controller.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/countdown_boxes.dart';
import '../../registration/widgets/step_field_label.dart';
import 'patterns_preview.dart';

/// The Muster page until the first patterns unlock: the thinking Buddy, the
/// countdown boxes with its line (and the missing Bauchgefühl entries), a
/// hint on what helps most, and a blurred sample of what comes
/// ([PatternsPreview]).
class PatternsLocked extends StatefulWidget {
  const PatternsLocked({
    super.key,
    required this.progress,
    required this.loggedToday,
  });

  final InsightProgress progress;

  /// [Insights.loggedToday]: whether today's entry still counts as a day.
  final bool loggedToday;

  @override
  State<PatternsLocked> createState() => _PatternsLockedState();
}

class _PatternsLockedState extends State<PatternsLocked> {
  /// Thinks once on mount, then idles.
  final _buddy = BuddyController()..play(BuddyAction.think);

  @override
  void dispose() {
    _buddy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    final daysLeft = progress.daysLeft;
    final gutLine = InsightCopy.countdownGutLine(progress.gutFeelingsLeft);
    const lineStyle = TextStyle(
      fontSize: AppTheme.fontSizeBodyLG,
      height: AppTheme.lineHeightBody,
      color: AppTheme.foreground,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BbCard(
          color: AppTheme.primarySoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox.square(
                    dimension: AppConstants.countdownBuddySize,
                    child: AnimatedBuddy(controller: _buddy),
                  ),
                  const SizedBox(width: AppConstants.spacingSm),
                  const Expanded(
                    child: Text(
                      InsightCopy.lockedTitle,
                      style: TextStyle(
                        fontSize: AppTheme.fontSizeTitle,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.foreground,
                      ),
                    ),
                  ),
                ],
              ),
              AppConstants.gap12,
              CountdownBoxes(
                ticked: progress.activeDays,
                todayIndex: countdownTodayIndex(
                  progress,
                  loggedToday: widget.loggedToday,
                ),
              ),
              AppConstants.gap12,
              Text(
                daysLeft > 0
                    ? InsightCopy.countdownLine(daysLeft)
                    : InsightCopy.lockedLine(
                        progress,
                        loggedToday: widget.loggedToday,
                      ),
                style: lineStyle,
              ),
              if (daysLeft > 0 && gutLine != null) ...[
                AppConstants.gap6,
                Text(gutLine, style: lineStyle),
              ],
            ],
          ),
        ),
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
