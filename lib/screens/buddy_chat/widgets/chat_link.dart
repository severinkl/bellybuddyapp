import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bb_tap_area.dart';

/// The chat's underlined link in the primary colour („Rückgängig",
/// „Nochmal", „Erinnerungen ansehen"): one button to assistive tech, named
/// [semanticLabel] (default: [label]), disabled while [onTap] is null.
class ChatLink extends StatelessWidget {
  const ChatLink(this.label, {super.key, this.semanticLabel, this.onTap});

  final String label;
  final String? semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return BbTapArea(
      label: semanticLabel ?? label,
      excludeChild: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingSm),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeCaptionLG,
            fontWeight: FontWeight.w700,
            color: AppTheme.primaryText,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
  }
}
