import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bb_tap_area.dart';

/// A fact the Belly Buddy just remembered: „Gemerkt: {fact}“ with
/// „Rückgängig“ ([onUndo]).
class ChatMemoryLine extends StatelessWidget {
  const ChatMemoryLine({super.key, required this.fact, required this.onUndo});

  static const undoLabel = 'Rückgängig';

  final String fact;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.bookmark_outline,
          size: AppConstants.iconSizeXs,
          color: AppTheme.mutedForeground,
        ),
        const SizedBox(width: AppConstants.spacing6),
        Expanded(
          child: Text(
            'Gemerkt: $fact',
            style: const TextStyle(
              fontSize: AppTheme.fontSizeCaptionLG,
              color: AppTheme.mutedForeground,
            ),
          ),
        ),
        BbTapArea(
          label: '$undoLabel: $fact vergessen',
          excludeChild: true,
          onTap: onUndo,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppConstants.spacingSm),
            child: Text(
              undoLabel,
              style: TextStyle(
                fontSize: AppTheme.fontSizeCaptionLG,
                fontWeight: FontWeight.w700,
                color: AppTheme.primaryText,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
