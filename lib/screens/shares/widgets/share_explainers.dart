import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/data_share.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_card.dart';
import '../share_terms_copy.dart';
import 'share_preview_sheet.dart';
import 'share_terms.dart';

/// Under „Zeitraum": a bar ending at „heute" with the shown span in lime,
/// a marker after it when the share ends ([endLine], its tooltip), and
/// what the window does over time. The date itself is the summary's.
class SharePeriodTimeline extends StatelessWidget {
  const SharePeriodTimeline({super.key, required this.period, this.endLine});

  final SharePeriod period;

  /// „Link endet am …"; null for a share without an end.
  final String? endLine;

  @override
  Widget build(BuildContext context) {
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
        Row(
          children: [
            Expanded(
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: AppConstants.shareTimelineHeight,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.muted,
                  borderRadius: BorderRadius.circular(AppConstants.radiusFull),
                ),
                alignment: Alignment.centerRight,
                child: FractionallySizedBox(
                  widthFactor: fraction,
                  child: Container(
                    alignment: Alignment.center,
                    constraints: const BoxConstraints(
                      minHeight: AppConstants.shareTimelineHeight,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spacingSm,
                      vertical: AppConstants.spacingXs,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(
                        AppConstants.radiusFull,
                      ),
                    ),
                    child: Text(
                      period.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.captionStrongStyle,
                    ),
                  ),
                ),
              ),
            ),
            if (end != null) ...[
              const SizedBox(width: AppConstants.spacingXs),
              Tooltip(
                message: end,
                child: const Icon(
                  Icons.event_busy_outlined,
                  size: AppConstants.iconSizeSm,
                  color: AppTheme.primaryText,
                ),
              ),
            ],
          ],
        ),
        AppConstants.gap4,
        Row(
          children: [
            if (period.days == null)
              const Text('dein Start', style: AppTheme.captionMutedStyle),
            const Spacer(),
            const Text('heute', style: AppTheme.captionStrongStyle),
          ],
        ),
        AppConstants.gap4,
        Text(shareWindowCaption(period), style: AppTheme.captionMutedStyle),
      ],
    );
  }
}

/// The live summary under the form ([shareSummaryText] of [controller]'s
/// terms; not rebuilt on the name) with the button to the preview.
class ShareSummaryCard extends StatelessWidget {
  const ShareSummaryCard({
    super.key,
    required this.controller,
    required this.viewer,
    required this.endsAt,
    this.pointToShares = false,
  });

  static const previewLabel = 'So sieht es deine Berater:in';

  final ShareTermsController controller;

  /// The dietitian's name; null for a link (anyone with it).
  final String? viewer;

  /// When the share ends; null when it runs until the user ends it.
  final DateTime? endsAt;

  /// Whether the summary says the share ends under „Deine Freigaben"
  /// ([shareSummaryText]).
  final bool pointToShares;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.termsChanged,
      builder: (context, _) {
        final categories = controller.categories;
        final period = controller.period;
        return SizedBox(
          width: double.infinity,
          child: BbCard(
            color: AppTheme.primarySoft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shareSummaryText(
                    viewer: viewer,
                    period: period,
                    endsAt: endsAt,
                    categories: categories,
                    pointToShares: pointToShares,
                  ),
                  style: AppTheme.bodyRelaxedStyle,
                ),
                AppConstants.gap12,
                BbButton(
                  label: previewLabel,
                  isOutlined: true,
                  compact: true,
                  icon: Icons.visibility_outlined,
                  onPressed: categories.any
                      ? () => unawaited(
                          showSharePreviewSheet(
                            context,
                            period: period,
                            categories: categories,
                            displayName: controller.trimmedName,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
