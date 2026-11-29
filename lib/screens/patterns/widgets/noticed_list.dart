import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../providers/learned_record_provider.dart';
import '../../../services/insights/insight_copy.dart';
import '../../../services/learned/learned_foods.dart';
import '../../../models/pattern_stats.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/fodmap_info_sheet.dart';
import 'finding_next_steps.dart';

/// „Fällt mir auf": a row per item, the „noch unsicher" ones last with
/// their badge, one a tolerated test quiets muted with its „getestet"
/// badge ([quietBadge]); or that nothing stands out yet. Every row not
/// quieted leads somewhere: [FindingNextSteps] under it.
class NoticedList extends ConsumerWidget {
  const NoticedList({super.key, required this.noticed});

  /// [Insights.noticed].
  final List<Noticed> noticed;

  /// The „Was heißt das?" of the uncertain row [name].
  static Key infoKey(String name) => Key('noticed_info_$name');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final learned = ref.watch(learnedFoodsProvider);
    return BbCard(
      child: noticed.isEmpty
          ? const Text(InsightCopy.nothingYet, style: AppTheme.bodyMutedStyle)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppConstants.spacing12,
              children: [
                for (final n in noticed)
                  if (quietBadge(n, learned) case final tested?)
                    _NoticedRow(n, tested: tested)
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppConstants.spacingSm,
                      children: [
                        _NoticedRow(n),
                        FindingNextSteps(name: n.name),
                      ],
                    ),
              ],
            ),
    );
  }
}

/// „Zwiebel · an 4 von 5 schweren Tagen dabei · an guten Tagen: 1 von 6",
/// read with its badges: „noch unsicher" when uncertain, [tested] (muted
/// row) when a tolerated test quiets it.
class _NoticedRow extends StatelessWidget {
  const _NoticedRow(this.noticed, {this.tested});

  final Noticed noticed;

  /// „getestet: kein Problem"; null when not quiet.
  final String? tested;

  @override
  Widget build(BuildContext context) {
    final muted = noticed.uncertain || tested != null;
    final text = Text(
      InsightCopy.noticedRow(noticed),
      style: muted ? AppTheme.bodyMutedStyle : AppTheme.bodyStyle,
    );
    if (!muted) return text;
    final row = MergeSemantics(
      child: Wrap(
        spacing: AppConstants.spacingSm,
        runSpacing: AppConstants.spacingXs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          text,
          if (noticed.uncertain) const _Badge(InsightCopy.uncertain),
          if (tested case final t?) _Badge(t),
        ],
      ),
    );
    if (!noticed.uncertain) return row;
    // The uncertain badge explained, outside the merged row.
    return Row(
      children: [
        Expanded(child: row),
        FodmapInfoButton(
          key: NoticedList.infoKey(noticed.name),
          level: StatLevel.unsure,
        ),
      ],
    );
  }
}

/// A small pill: „noch unsicher", „getestet: kein Problem".
class _Badge extends StatelessWidget {
  const _Badge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacingSm,
        vertical: AppConstants.spacing2,
      ),
      decoration: BoxDecoration(
        color: AppTheme.muted,
        borderRadius: BorderRadius.circular(AppConstants.radiusFull),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: AppTheme.fontSizeCaption,
          fontWeight: FontWeight.w600,
          color: AppTheme.foreground,
        ),
      ),
    );
  }
}
