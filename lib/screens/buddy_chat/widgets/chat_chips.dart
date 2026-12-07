import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bb_pill_chip.dart';

/// The reply chips under the Belly Buddy's opener (texts from the server);
/// tapping one sends its text ([onTap]; null: shown, not tappable, e.g.
/// while offline).
class ChatChips extends StatelessWidget {
  const ChatChips({super.key, required this.chips, required this.onTap});

  final List<String> chips;
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppConstants.spacingSm,
      runSpacing: AppConstants.spacingSm,
      children: [
        for (final chip in chips)
          BbPillChip(
            label: chip,
            bold: true,
            color: AppTheme.background,
            onTap: switch (onTap) {
              final onTap? => () => onTap(chip),
              null => null,
            },
          ),
      ],
    );
  }
}
