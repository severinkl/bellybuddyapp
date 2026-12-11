import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../services/haptic_service.dart';
import '../../config/constants.dart';

class BbSelectionButton extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onPressed;
  final Widget? leading;
  final double? height;
  final Key? selectionKey;

  /// A muted line under [label] (only beside a [leading] widget).
  final String? subtitle;

  /// Whether this button is one of a group where only one can be picked
  /// (a radio-like group to assistive tech); false for multiple choice.
  final bool singleChoice;

  const BbSelectionButton({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onPressed,
    this.leading,
    this.height,
    this.selectionKey,
    this.subtitle,
    this.singleChoice = true,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: OutlinedButton(
          key: selectionKey,
          onPressed: () {
            HapticService.selection();
            onPressed();
          },
          style: OutlinedButton.styleFrom(
            backgroundColor: isSelected
                ? AppTheme.primary.withValues(alpha: 0.1)
                : null,
            side: BorderSide(
              color: isSelected ? AppTheme.primary : AppTheme.border,
              width: isSelected ? 2 : 1,
            ),
            padding: leading != null
                ? const EdgeInsets.symmetric(horizontal: 16, vertical: 16)
                : null,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppConstants.radiusLg),
            ),
          ),
          // Merges into the button's own node (already a button), which
          // then carries the selection.
          child: Semantics(
            selected: isSelected,
            inMutuallyExclusiveGroup: singleChoice,
            child: leading != null
                ? Row(
                    children: [
                      leading!,
                      const SizedBox(width: AppConstants.spacing12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: AppTheme.fontSizeSubtitle,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: AppTheme.foreground,
                              ),
                            ),
                            if (subtitle != null)
                              Text(
                                subtitle!,
                                style: AppTheme.captionMutedStyle,
                              ),
                          ],
                        ),
                      ),
                    ],
                  )
                : Text(
                    label,
                    style: TextStyle(
                      fontSize: AppTheme.fontSizeSubtitle,
                      fontWeight: isSelected
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: AppTheme.foreground,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
