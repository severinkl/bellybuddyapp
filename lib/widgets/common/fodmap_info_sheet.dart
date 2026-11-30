import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/pattern_stats.dart';
import '../../services/insights/insight_copy.dart';
import '../../services/insights/stats_copy.dart';
import '../../services/insights/test_copy.dart';
import '../../utils/partition_first.dart';
import 'bb_drag_handle.dart';
import 'bb_bottom_sheet.dart';

/// Opens „Was heißt das?" ([FodmapInfoSheet]): the six FODMAP groups and
/// the three badges in plain words, the asked [groupKey] (a FODMAP key)
/// and [level] first.
///
/// [twice]: asked from a „Fällt mir auf" row's „erst 2-mal dabei" badge,
/// which leads the badges.
Future<void> showFodmapInfo(
  BuildContext context, {
  String? groupKey,
  StatLevel? level,
  bool twice = false,
}) => showBbModalSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: AppTheme.background,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(
      top: Radius.circular(AppConstants.radiusXl),
    ),
  ),
  builder: (_) =>
      FodmapInfoSheet(groupKey: groupKey, level: level, twice: twice),
);

/// „Was heißt das?": what each FODMAP group is ([TestCopy.groupExplain])
/// and what each badge says ([StatsCopy.badgeExplain]), each as „Name
/// Erklärung"; the asked group and badge lead their lists. Scrolls, so
/// it reads at any text size.
class FodmapInfoSheet extends StatelessWidget {
  const FodmapInfoSheet({
    super.key,
    this.groupKey,
    this.level,
    this.twice = false,
  });

  final String? groupKey;
  final StatLevel? level;

  /// „Fällt mir auf"'s „erst 2-mal dabei" explained first.
  final bool twice;

  static const closeKey = Key('fodmap_info_close');

  /// The „erst 2-mal dabei" line.
  static const twiceKey = Key('fodmap_info_twice');

  /// The group [key]'s line.
  static Key groupKeyOf(String key) => Key('fodmap_info_group_$key');

  /// The badge [level]'s line.
  static Key levelKeyOf(StatLevel level) => Key('fodmap_info_level_$level');

  @override
  Widget build(BuildContext context) {
    final asked = switch (level) {
      StatLevel.strong => StatLevel.noticed,
      final l => l,
    };
    final groups = partitionFirst(TestCopy.groups, (g) => g.key == groupKey);
    final levels = partitionFirst(StatsCopy.explainedLevels, (l) => l == asked);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppConstants.spacingMd,
          AppConstants.spacingSm,
          AppConstants.spacingMd,
          AppConstants.spacingMd,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const BbDragHandle(color: AppTheme.border),
            AppConstants.gap12,
            Semantics(
              header: true,
              child: const Text(TestCopy.whatMeans, style: _titleStyle),
            ),
            AppConstants.gap16,
            const _Heading(TestCopy.groupsHeading),
            AppConstants.gap8,
            for (final g in groups)
              _Line(
                key: groupKeyOf(g.key),
                name: g.name,
                text: ' ${TestCopy.groupExplain[g.key]}',
              ),
            AppConstants.gap16,
            const _Heading(StatsCopy.badgesHeading),
            AppConstants.gap8,
            if (twice)
              const _Line(
                key: twiceKey,
                name: InsightCopy.uncertain,
                text: ': ${InsightCopy.uncertainExplain}',
              ),
            for (final l in levels)
              _Line(
                key: levelKeyOf(l),
                name: StatsCopy.badge(l),
                text: ': ${StatsCopy.badgeExplain(l)}',
              ),
            AppConstants.gap8,
            OutlinedButton(
              key: closeKey,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Schließen'),
            ),
          ],
        ),
      ),
    );
  }

  static const _titleStyle = TextStyle(
    fontSize: AppTheme.fontSizeTitle,
    fontWeight: FontWeight.w600,
    color: AppTheme.foreground,
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: const TextStyle(
        fontSize: AppTheme.fontSizeBodyLG,
        fontWeight: FontWeight.w600,
        color: AppTheme.foreground,
      ),
    ),
  );
}

/// „**Fruktane** stecken z. B. …", read as one line.
class _Line extends StatelessWidget {
  const _Line({super.key, required this.name, required this.text});

  final String name;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppConstants.spacingSm),
    child: Text.rich(
      TextSpan(
        style: AppTheme.bodyStyle,
        children: [
          TextSpan(
            text: name,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: text),
        ],
      ),
    ),
  );
}

/// The „Was heißt das?" button next to a FODMAP group name or badge: an
/// info icon with a 48-point target, read as „Was heißt das?".
class FodmapInfoButton extends StatelessWidget {
  const FodmapInfoButton({
    super.key,
    this.groupKey,
    this.level,
    this.twice = false,
  });

  final String? groupKey;
  final StatLevel? level;

  /// Asked from „erst 2-mal dabei" ([FodmapInfoSheet.twice]).
  final bool twice;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: TestCopy.whatMeans,
    constraints: const BoxConstraints(
      minWidth: AppConstants.minTapTarget,
      minHeight: AppConstants.minTapTarget,
    ),
    icon: const Icon(
      Icons.info_outline,
      size: AppConstants.iconSizeSm,
      color: AppTheme.mutedForeground,
    ),
    onPressed: () =>
        showFodmapInfo(context, groupKey: groupKey, level: level, twice: twice),
  );
}

/// „Was heißt das?" as a text link under a list of the groups (the test's
/// group picker); opens [showFodmapInfo].
class FodmapInfoLink extends StatelessWidget {
  const FodmapInfoLink({super.key, this.groupKey});

  final String? groupKey;

  static const linkKey = Key('fodmap_info_link');

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      key: linkKey,
      style: TextButton.styleFrom(minimumSize: AppConstants.minTapSize),
      onPressed: () => showFodmapInfo(context, groupKey: groupKey),
      icon: const Icon(Icons.info_outline, size: AppConstants.iconSizeSm),
      label: const Text(TestCopy.whatMeans),
    ),
  );
}

/// FODMAP words as they appear in reasons („wegen Laktose"): the six
/// groups' short names and the intolerance table's spellings, by FODMAP
/// key; „FODMAPs" (all of them) has none.
abstract final class FodmapNames {
  static const _keys = <String, String?>{
    'fruktane': 'fructans',
    'fructane': 'fructans',
    'gos': 'gos',
    'laktose': 'lactose',
    'fruktose': 'fructose',
    'fructose': 'fructose',
    'sorbit': 'sorbitol',
    'mannit': 'mannitol',
    'fodmaps': null,
  };

  /// Whether [name] is a FODMAP word.
  static bool isFodmap(String name) =>
      _keys.containsKey(name.trim().toLowerCase());

  /// The FODMAP key of [name]; null for „FODMAPs" or another word.
  static String? keyOf(String name) => _keys[name.trim().toLowerCase()];
}
