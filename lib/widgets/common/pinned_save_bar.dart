import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import 'bb_button.dart';

/// A tracker's „Speichern", pinned below its scrolling content: [header]
/// (a summary line) above it, and, while saving is not possible yet, [hint]
/// saying why, as a muted line and as the button's semantics hint.
class PinnedSaveBar extends StatelessWidget {
  const PinnedSaveBar({
    super.key,
    this.header,
    this.hint,
    this.hintKey,
    this.hintVisible = true,
    this.buttonKey,
    this.tapKey,
    this.isLoading = false,
    required this.onPressed,
  });

  /// Shown above the hint and the button.
  final Widget? header;

  /// Why saving is not possible yet; null when it is.
  final String? hint;

  /// The key of the hint line.
  final Key? hintKey;

  /// Whether the hint line shows (the button keeps its semantics hint): off
  /// where the same words show elsewhere, as over the keypad.
  final bool hintVisible;

  /// The button's key ([BbButton.key]).
  final Key? buttonKey;

  /// See [BbButton.tapKey].
  final Key? tapKey;

  final bool isLoading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppConstants.spacingLg,
          AppConstants.spacingSm,
          AppConstants.spacingLg,
          AppConstants.spacingMd,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (header != null) ...[header!, AppConstants.gap8],
            if (hint != null && hintVisible) ...[
              Text(
                hint,
                key: hintKey,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  color: AppTheme.mutedForeground,
                ),
              ),
              AppConstants.gap8,
            ],
            BbButton(
              key: buttonKey,
              tapKey: tapKey,
              label: 'Speichern',
              semanticHint: hint,
              isLoading: isLoading,
              onPressed: onPressed,
            ),
          ],
        ),
      ),
    );
  }
}
