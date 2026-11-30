import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../services/haptic_service.dart';

class BbButton extends StatelessWidget {
  final Key? tapKey;
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isOutlined;
  final bool isDestructive;
  final bool isSecondary;

  /// For a button on the lime success screen: the light secondary fill with
  /// dark text (the lime default would vanish there), and the same look when
  /// disabled, so a done state („gespeichert") stays readable.
  final bool onSuccessScreen;

  /// A pill at least [AppConstants.minTapSize] instead of the theme's
  /// full-width minimum, to sit beside other content in a row.
  final bool compact;
  final IconData? icon;

  /// Drawn before the label in place of an [icon] (a sticker icon).
  final Widget? leading;

  /// Names the button for assistive tech in place of [label] (when the
  /// visible text needs its context, e.g. „Wasser, 250 ml eintragen" for
  /// „Eintragen"); the visible text stays [label].
  final String? semanticLabel;

  /// What assistive tech reads after the name (why the button is off: the
  /// same words as the line shown under it).
  final String? semanticHint;

  const BbButton({
    super.key,
    required this.label,
    this.tapKey,
    this.onPressed,
    this.isLoading = false,
    this.isOutlined = false,
    this.isDestructive = false,
    this.isSecondary = false,
    this.onSuccessScreen = false,
    this.compact = false,
    this.icon,
    this.leading,
    this.semanticLabel,
    this.semanticHint,
  }) : assert(
         icon == null || leading == null,
         'An icon or a leading widget, not both',
       );

  /// Size and shape only, so it fits the elevated and the outlined button.
  static const _compactStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(AppConstants.minTapSize),
    shape: WidgetStatePropertyAll(StadiumBorder()),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: AppConstants.spacingLg),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final effectiveOnPressed = isLoading
        ? null
        : onPressed != null
        ? () {
            HapticService.light();
            onPressed!();
          }
        : null;

    final lead = icon == null
        ? leading
        : Icon(icon, size: AppConstants.iconSizeClose);
    final spoken = semanticLabel;
    final Widget child = isLoading
        // The label stays in semantics while the spinner shows. It merges
        // into the button's own node, which is already a disabled button
        // (repeating those flags here would split it into a second node).
        ? Semantics(
            label: spoken ?? label,
            value: 'lädt',
            child: const ExcludeSemantics(
              child: SizedBox(
                width: AppConstants.iconSizeMd,
                height: AppConstants.iconSizeMd,
                child: CircularProgressIndicator(
                  strokeWidth: AppConstants.borderWidthLg,
                ),
              ),
            ),
          )
        : lead != null
        ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              lead,
              const SizedBox(width: AppConstants.spacingSm),
              // A long label wraps instead of overflowing the button.
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          )
        : Text(label);
    // The spoken name merges into the button's node like the text would.
    final hint = semanticHint;
    final named = (spoken == null && hint == null) || isLoading
        ? child
        : Semantics(
            label: spoken ?? label,
            hint: hint,
            child: ExcludeSemantics(child: child),
          );

    if (isOutlined) {
      final outlineColors = isDestructive
          ? OutlinedButton.styleFrom(
              foregroundColor: AppTheme.destructive,
              side: const BorderSide(color: AppTheme.destructive),
            )
          : null;
      return OutlinedButton(
        key: tapKey,
        onPressed: effectiveOnPressed,
        style: compact ? _compactStyle.merge(outlineColors) : outlineColors,
        child: named,
      );
    }

    final colors = onSuccessScreen
        ? ElevatedButton.styleFrom(
            backgroundColor: AppTheme.secondary,
            foregroundColor: AppTheme.secondaryForeground,
            disabledBackgroundColor: AppTheme.secondary,
            disabledForegroundColor: AppTheme.secondaryForeground,
          )
        : isDestructive
        ? ElevatedButton.styleFrom(
            backgroundColor: AppTheme.destructive,
            foregroundColor: Colors.white,
          )
        : isSecondary
        ? ElevatedButton.styleFrom(
            backgroundColor: AppTheme.secondary,
            foregroundColor: AppTheme.secondaryForeground,
          )
        : null;
    return ElevatedButton(
      key: tapKey,
      onPressed: effectiveOnPressed,
      style: compact ? _compactStyle.merge(colors) : colors,
      child: named,
    );
  }
}
