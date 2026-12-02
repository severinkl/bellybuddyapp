import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/data_share.dart';
import '../../../providers/buddy_provider.dart';
import '../../../providers/share_preview_provider.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';
import '../../../widgets/common/bb_card.dart';
import '../../diary/widgets/meal_thumbnail.dart';
import '../share_preview_lines.dart';
import '../share_terms_copy.dart';
import 'share_terms.dart';

/// Opens „So sieht es deine Berater:in": the user's latest day with an
/// entry as the share [categories] shows it.
Future<void> showSharePreviewSheet(
  BuildContext context, {
  required SharePeriod period,
  required ShareCategories categories,
  required String displayName,
}) => showBbBottomSheet<void>(
  context: context,
  builder: (context, scroll) => SharePreviewSheet(
    period: period,
    categories: categories,
    displayName: displayName,
    scrollController: scroll,
  ),
);

/// The latest day with an entry, rendered like the dietitian's view:
/// switched-off categories are absent and named in „nicht geteilt: …".
class SharePreviewSheet extends ConsumerWidget {
  const SharePreviewSheet({
    super.key,
    required this.period,
    required this.categories,
    required this.displayName,
    this.scrollController,
  });

  final SharePeriod period;
  final ShareCategories categories;
  final String displayName;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(sharePreviewDayProvider);
    final now = ref.read(buddyClockProvider)();
    final hidden = notSharedCategoryWords(categories);
    return ListView(
      controller: scrollController,
      padding: AppConstants.paddingMd,
      children: [
        const Text(
          'So sieht es deine Berater:in',
          style: AppTheme.cardTitleStyle,
        ),
        AppConstants.gap4,
        Text(
          '${period.label} · ${shareWindowCaption(period)}',
          style: AppTheme.captionMutedStyle,
        ),
        if (displayName.isNotEmpty) ...[
          AppConstants.gap4,
          Text(
            'Angezeigt als: $displayName',
            style: AppTheme.captionMutedStyle,
          ),
        ],
        AppConstants.gap16,
        switch (preview) {
          AsyncData(:final value) => _day(value, now),
          AsyncError() => Text(
            ErrorCopy.loadFailed('Dein letzter Tag'),
            style: AppTheme.bodyRelaxedStyle,
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
        if (categories.patterns) ...[
          AppConstants.gap12,
          Text(
            categories.showsPatterns
                ? 'Dazu: Muster aus den letzten $sharePatternDays Tagen und '
                      '$shareProfileWords.'
                : 'Dazu: $shareProfileWords.',
            style: AppTheme.bodyRelaxedStyle,
          ),
        ],
        if (hidden.isNotEmpty) ...[
          AppConstants.gap12,
          Text(
            'nicht geteilt: ${hidden.join(', ')}',
            style: AppTheme.captionMutedStyle,
          ),
        ],
      ],
    );
  }

  Widget _day(SharePreviewDay? preview, DateTime now) {
    if (preview == null) {
      return const Text(
        'Du hast noch keine Einträge. Sobald du etwas einträgst, erscheint es '
        'hier.',
        style: AppTheme.bodyRelaxedStyle,
      );
    }
    final first = period.firstDay(now);
    final outside = first != null && preview.day.isBefore(first);
    final lines = sharePreviewLines(preview.entries, categories);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          formatDateWeekdayLong(preview.day),
          style: AppTheme.cardTitleStyle,
        ),
        AppConstants.gap8,
        if (outside)
          const Text(
            'Dieser Tag liegt vor dem Zeitraum: deine Berater:in sieht ihn '
            'nicht.',
            style: AppTheme.bodyRelaxedStyle,
          )
        else if (lines.isEmpty)
          const Text(
            'An diesem Tag gibt es nichts, das du teilst.',
            style: AppTheme.bodyRelaxedStyle,
          )
        else
          BbCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, line) in lines.indexed) ...[
                  if (i > 0) const Divider(height: 1, color: AppTheme.border),
                  _LineRow(line),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow(this.line);

  final SharePreviewLine line;

  @override
  Widget build(BuildContext context) {
    final notes = line.notes;
    final image = line.imageUrl;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacing12,
        vertical: AppConstants.spacing10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${line.time}  ',
                  style: AppTheme.captionMutedStyle,
                ),
                TextSpan(text: line.kind),
              ],
            ),
            style: AppTheme.captionStrongStyle,
          ),
          AppConstants.gap4,
          Text(line.detail, style: AppTheme.bodyRelaxedStyle),
          if (notes != null) ...[
            AppConstants.gap4,
            Text('Notiz: $notes', style: AppTheme.captionMutedStyle),
          ],
          if (image != null) ...[
            AppConstants.gap8,
            MealThumbnail(imageUrl: image),
          ],
        ],
      ),
    );
  }
}
