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
    this.isLoading = false,
  });

  /// What it started is running: a spinner before [label], no tap.
  final bool isLoading;

  final String label;

  /// Null: disabled (no tap, said so to assistive tech).
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// See [BbTapArea.tapKey].
  final Key? tapKey;

  /// See [BbTapArea.selected]; null: not one of a set.
  final bool? selected;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      style: TextStyle(
        fontSize: AppTheme.fontSizeBody,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: AppTheme.foreground,
      ),
    );
    return BbTapArea(
      tapKey: tapKey,
      label: semanticLabel ?? label,
      selected: selected,
      excludeChild: true,
      onTap: isLoading ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppConstants.spacingMd,
          vertical: AppConstants.spacing10,
        ),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppConstants.radiusXl),
        ),
        child: isLoading
            // Bounded width needed (the label wraps beside the spinner).
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(
                    dimension: AppConstants.iconSizeXs,
                    child: CircularProgressIndicator(
                      strokeWidth: AppConstants.borderWidthLg,
                      color: AppTheme.foreground,
                    ),
                  ),
                  const SizedBox(width: AppConstants.spacingSm),
                  Flexible(child: text),
                ],
              )
            : text,
      ),
    );
  }
}
