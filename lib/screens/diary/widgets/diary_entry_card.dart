import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/diary_provider.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/gut_feeling_rating.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/mascot_image.dart';
import 'meal_thumbnail.dart';

String mascotForRating(GutFeelingRatingLevel level) => switch (level) {
  GutFeelingRatingLevel.spiGut => AppConstants.mascotCool,
  GutFeelingRatingLevel.gut => AppConstants.mascotEnergetic,
  GutFeelingRatingLevel.mittel => AppConstants.mascotHappy,
  GutFeelingRatingLevel.schlecht => AppConstants.mascotSad,
};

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

  static const severityKey = Key('diary_card_severity');
  static const pendingLabel = 'noch nicht gesendet';

  /// A Bauchgefühl's worst symptom in words; null for the other kinds and
  /// when the subtitle already says it („Alles gut").
  String? get _severityLine {
    if (entry.data case GutFeelingDiaryData(:final gutFeeling)) {
      final line = gutFeelingCardLine(gutFeeling);
      return line == entry.subtitle ? null : line;
    }
    return null;
  }

  Color get _color => switch (entry.type) {
    DiaryEntryType.meal => AppTheme.primary,
    DiaryEntryType.toilet => AppTheme.info,
    DiaryEntryType.gutFeeling => AppTheme.warning,
    DiaryEntryType.drink => AppTheme.success,
    DiaryEntryType.note => AppTheme.mutedForeground,
  };

  Widget get _leadingWidget {
    if (entry.data case MealDiaryData(:final meal) when !pending) {
      if (meal.imageUrl != null) {
        return MealThumbnail(imageUrl: meal.imageUrl!);
      }
    }
    if (entry.data case GutFeelingDiaryData(:final gutFeeling)) {
      final rating = calculateGutFeelingRating(gutFeeling);
      return MascotImage(
        assetPath: mascotForRating(rating.level),
        width: AppConstants.iconBadgeSm,
        height: AppConstants.iconBadgeSm,
      );
    }
    if (entry.type == DiaryEntryType.toilet) {
      return Container(
        width: AppConstants.iconBadgeSm,
        height: AppConstants.iconBadgeSm,
        decoration: BoxDecoration(
          color: _color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(AppConstants.radiusIcon),
        ),
        child: Center(
          child: SvgPicture.asset(
            AppConstants.toiletPaperSvg,
            width: 22,
            height: 22,
            excludeFromSemantics: true,
          ),
        ),
      );
    }
    final icon = switch (entry.type) {
      DiaryEntryType.meal => Icons.restaurant,
      DiaryEntryType.toilet => Icons.wc,
      DiaryEntryType.gutFeeling => Icons.favorite,
      DiaryEntryType.drink => Icons.water_drop_outlined,
      DiaryEntryType.note => Icons.sticky_note_2_outlined,
    };
    return Container(
      width: AppConstants.iconBadgeSm,
      height: AppConstants.iconBadgeSm,
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppConstants.radiusIcon),
      ),
      child: Icon(icon, color: _color, size: 20),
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
                  if (_severityLine case final line?)
                    Text(
                      line,
                      key: severityKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppTheme.fontSizeCaptionLG,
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
