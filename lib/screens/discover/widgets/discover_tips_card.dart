import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/recommendation.dart';
import '../../../widgets/common/bb_card.dart';
import '../../recommendations/widgets/recommendation_card.dart';
import '../../registration/widgets/step_field_label.dart';
import 'discover_section.dart';

/// A tip set (the newest with tips, `newestTipSetProvider`): its ISO week,
/// „Alle N lesen", the week's focus tip in a box and up to two more tips as
/// lines (an older set without focus: up to three lines), and „Neu" while
/// it is unseen (the set `unseenTipSetProvider` follows, as Home's row and
/// the Buddy do).
class DiscoverTipsCard extends StatelessWidget {
  const DiscoverTipsCard({super.key, required this.set, required this.onTap});

  static const cardKey = Key('discover_tips');

  /// The tips the card lists, the focus one included.
  static const maxTips = 3;

  final Recommendation set;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final items = set.itemsFocusFirst.take(maxTips).toList();
    final focus = set.isLetter && items.isNotEmpty ? items.first : null;
    final lines = focus == null ? items : items.skip(1).toList();
    return BbCard(
      key: cardKey,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (set.seenAt == null) ...[
                const DiscoverPill('Neu'),
                const SizedBox(width: AppConstants.spacingSm),
              ],
              Expanded(
                child: Text(
                  set.weekLabel ?? 'Deine Tipps',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeSubtitle,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.foreground,
                  ),
                ),
              ),
              Text(
                set.recommendations.length == 1
                    ? 'Lesen'
                    : 'Alle ${set.recommendations.length} lesen',
                style: AppTheme.captionMutedStyle,
              ),
              const Icon(Icons.chevron_right, color: AppTheme.mutedForeground),
            ],
          ),
          if (focus != null) ...[
            AppConstants.gap12,
            Container(
              padding: AppConstants.paddingSm,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppConstants.radiusMd),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      StepFieldLabel.capitals(RecommendationCard.focusLabel),
                      semanticsLabel: RecommendationCard.focusLabel,
                      style: StepFieldLabel.style,
                    ),
                  ),
                  AppConstants.gap4,
                  Text(focus.headline, style: _headlineStyle),
                ],
              ),
            ),
          ],
          for (final item in lines) ...[
            AppConstants.gap8,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('•  ', style: _lineStyle),
                Expanded(
                  child: Text(
                    item.headline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _lineStyle,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static const _headlineStyle = TextStyle(
    fontSize: AppTheme.fontSizeBodyLG,
    fontWeight: FontWeight.w600,
    color: AppTheme.foreground,
  );

  static const _lineStyle = TextStyle(
    fontSize: AppTheme.fontSizeBody,
    color: AppTheme.foreground,
    height: AppTheme.lineHeightBody,
  );
}
