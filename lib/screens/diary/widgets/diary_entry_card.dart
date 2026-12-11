import 'package:material_ui/material_ui.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/diary_provider.dart';
import '../../../services/buddy/daily_care.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/gut_feeling_rating.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/buddy/need_icon.dart';
import 'meal_thumbnail.dart';

class DiaryEntryCard extends StatelessWidget {
  final DiaryEntry entry;
  final VoidCallback onTap;

  /// Waiting in the outbox: marked „noch nicht gesendet" with a cloud, a
  /// meal without its photo (it may not be uploaded yet).
  final bool pending;

  const DiaryEntryCard({
    super.key,
    required this.entry,
    required this.onTap,
    this.pending = false,
  });

  static const pendingLabel = 'noch nicht gesendet';

  /// The tile's background: the kind's soft Home care colour.
  Color get _tileColor => switch (entry.type) {
    DiaryEntryType.meal => AppTheme.careFoodSoft,
    DiaryEntryType.toilet => AppTheme.careLooSoft,
    DiaryEntryType.gutFeeling => AppTheme.careGutSoft,
    DiaryEntryType.drink => AppTheme.careWaterSoft,
    DiaryEntryType.note => AppTheme.noteEntry.withValues(alpha: 0.15),
  };

  /// The Home care need an entry kind belongs to; null for a note.
  CareNeed? get _need => switch (entry.type) {
    DiaryEntryType.meal => CareNeed.food,
    DiaryEntryType.toilet => CareNeed.toilet,
    DiaryEntryType.gutFeeling => CareNeed.gutFeeling,
    DiaryEntryType.drink => CareNeed.drink,
    DiaryEntryType.note => null,
  };

  Widget get _leadingWidget {
    if (entry.data case MealDiaryData(:final meal) when !pending) {
      if (meal.imageUrl != null) {
        return MealThumbnail(imageUrl: meal.imageUrl!);
      }
    }
    final need = _need;
    return Container(
      width: AppConstants.iconBadgeSm,
      height: AppConstants.iconBadgeSm,
      decoration: BoxDecoration(
        color: _tileColor,
        borderRadius: BorderRadius.circular(AppConstants.radiusIcon),
      ),
      child: Center(
        child: need == null
            ? const Icon(
                AppConstants.noteEntryIcon,
                color: AppTheme.noteEntry,
                size: AppConstants.iconSizeClose,
              )
            : NeedIcon(
                need,
                size: AppConstants.iconSizeMd,
                gutFeeling: switch (entry.data) {
                  GutFeelingDiaryData(:final gutFeeling) =>
                    calculateGutFeelingRating(gutFeeling).level,
                  _ => null,
                },
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingSm),
      child: BbCard(
        onTap: onTap,
        child: Row(
          children: [
            _leadingWidget,
            const SizedBox(width: AppConstants.spacing12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeBodyLG,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.foreground,
                    ),
                  ),
                  Text(
                    entry.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeCaptionLG,
                      color: AppTheme.mutedForeground,
                    ),
                  ),
                  if (pending) const _PendingMarker(),
                ],
              ),
            ),
            Text(
              formatTime(entry.trackedAt),
              style: const TextStyle(
                fontSize: AppTheme.fontSizeCaptionLG,
                color: AppTheme.mutedForeground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// „noch nicht gesendet" with a small cloud: the entry waits on the phone.
class _PendingMarker extends StatelessWidget {
  const _PendingMarker();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.cloud_off_outlined,
          size: AppConstants.iconSizeXs,
          color: AppTheme.mutedForeground,
        ),
        SizedBox(width: AppConstants.spacingXs),
        Text(
          DiaryEntryCard.pendingLabel,
          style: TextStyle(
            fontSize: AppTheme.fontSizeCaption,
            color: AppTheme.mutedForeground,
          ),
        ),
      ],
    );
  }
}
