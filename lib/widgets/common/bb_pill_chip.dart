import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import 'bb_tap_area.dart';

/// A one-tap pill: [label] on [color], bold while [bold]; one button to
/// assistive tech named [semanticLabel] (default: [label]), [selected]
/// when it is one of a set.
class BbPillChip extends StatelessWidget {
  const BbPillChip({
    super.key,
    required this.label,
    required this.onTap,
    this.semanticLabel,
    this.tapKey,
    this.selected,
    this.color = AppTheme.background,
    this.bold = false,
  });

  final String label;
  final VoidCallback onTap;
  final String? semanticLabel;

  /// See [BbTapArea.tapKey].
  final Key? tapKey;

  /// See [BbTapArea.selected]; null: not one of a set.
  final bool? selected;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return BbTapArea(
      tapKey: tapKey,
      label: semanticLabel ?? label,
      selected: selected,
      excludeChild: true,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppConstants.spacingMd,
          vertical: AppConstants.spacing10,
        ),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppConstants.radiusXl),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: AppTheme.foreground,
          ),
        ),
      ),
    );
  }
}
