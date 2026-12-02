import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/data_share.dart';
import '../../../router/route_names.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_card.dart';
import '../share_terms_copy.dart';
import 'share_preview_sheet.dart';
import 'share_terms_form.dart';

/// Under „Zeitraum": a bar ending at „heute" with the shown span in lime,
/// what the window does over time, and when the share ends ([endLine]).
class SharePeriodTimeline extends StatelessWidget {
  const SharePeriodTimeline({super.key, required this.period, this.endLine});

  final SharePeriod period;

  /// „Link endet am …"; null for a share without an end.
  final String? endLine;

  static const barKey = Key('share_timeline_span');

  @override
  Widget build(BuildContext context) {
    final days = sharePeriodDays(period);
    final fraction = switch (period) {
      SharePeriod.days14 => AppConstants.shareTimelineFraction14,
      SharePeriod.days30 => AppConstants.shareTimelineFraction30,
      SharePeriod.all => 1.0,
    };
    final end = endLine;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppConstants.gap12,
        Container(
          height: AppConstants.shareTimelineHeight,
          decoration: BoxDecoration(
            color: AppTheme.muted,
            borderRadius: BorderRadius.circular(AppConstants.radiusFull),
          ),
          alignment: Alignment.centerRight,
          child: FractionallySizedBox(
            key: barKey,
            widthFactor: fraction,
            heightFactor: 1,
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.primary,
                borderRadius: BorderRadius.circular(AppConstants.radiusFull),
              ),
              child: Text(
                days == null ? 'alle Einträge' : 'letzte $days Tage',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeCaption,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryForeground,
                ),
              ),
            ),
          ),
        ),
        AppConstants.gap4,
        Row(
          children: [
            if (days == null)
              const Text('dein Start', style: AppTheme.captionMutedStyle),
            const Spacer(),
            const Text(
              'heute',
              style: TextStyle(
                fontSize: AppTheme.fontSizeCaptionLG,
                fontWeight: FontWeight.w600,
                color: AppTheme.foreground,
              ),
            ),
          ],
        ),
        AppConstants.gap4,
        Text(
          shareWindowCaption(period),
          style: const TextStyle(
            fontSize: AppTheme.fontSizeCaptionLG,
            color: AppTheme.mutedForeground,
            height: AppTheme.lineHeightBody,
          ),
        ),
        if (end != null) ...[
          AppConstants.gap6,
          Row(
            children: [
              const Icon(
                Icons.event_outlined,
                size: AppConstants.iconSizeXs,
                color: AppTheme.primaryText,
              ),
              const SizedBox(width: AppConstants.spacingXs),
              Flexible(
                child: Text(
                  end,
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeCaptionLG,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The live summary under the form ([shareSummaryText] of [controller]'s
/// terms) with the button to the preview.
class ShareSummaryCard extends StatelessWidget {
  const ShareSummaryCard({
    super.key,
    required this.controller,
    required this.viewer,
    required this.endsAt,
  });

  static const previewLabel = 'So sieht es deine Berater:in';

  final ShareTermsController controller;

  /// The dietitian's name; null for a link (anyone with it).
  final String? viewer;

  /// When the share ends; null when it runs until the user ends it.
  final DateTime? endsAt;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => SizedBox(
        width: double.infinity,
        child: BbCard(
          color: AppTheme.primarySoft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                shareSummaryText(
                  viewer: viewer,
                  period: controller.period,
                  endsAt: endsAt,
                  categories: controller.categories,
                ),
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  color: AppTheme.foreground,
                  height: AppTheme.lineHeightBody,
                ),
              ),
              AppConstants.gap12,
              BbButton(
                label: previewLabel,
                isOutlined: true,
                compact: true,
                icon: Icons.visibility_outlined,
                onPressed: controller.categories.any
                    ? () => unawaited(
                        showSharePreviewSheet(
                          context,
                          period: controller.period,
                          categories: controller.categories,
                          displayName: controller.trimmedName,
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// On „Mit Berater:in teilen": a dietitian on Belly Buddy Connect is better
/// reached by their practice code. Replaces the link screen with the
/// connect flow, so back leads to the list.
class PracticeCodeHint extends StatelessWidget {
  const PracticeCodeHint({super.key});

  static const text =
      'Nutzt deine Berater:in Belly Buddy Connect? Dann verbinde dich lieber '
      'mit ihrem Praxis-Code, das ist sicherer und bequemer.';
  static const buttonLabel = 'Mit Praxis-Code verbinden';

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: BbCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              text,
              style: TextStyle(
                fontSize: AppTheme.fontSizeBody,
                color: AppTheme.foreground,
                height: AppTheme.lineHeightBody,
              ),
            ),
            AppConstants.gap12,
            BbButton(
              label: buttonLabel,
              isOutlined: true,
              compact: true,
              onPressed: () =>
                  context.pushReplacement(RoutePaths.dietitianConnect),
            ),
          ],
        ),
      ),
    );
  }
}
