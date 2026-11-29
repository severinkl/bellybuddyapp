import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../utils/date_format_utils.dart';
import '../../../widgets/common/bb_card.dart';

/// Home's row while a meal draft is kept: „Entwurf: Mahlzeit von 07:45 –
/// fertig machen". A tap reopens the meal tracker with it.
class DraftRow extends StatelessWidget {
  const DraftRow({super.key, required this.trackedAt, required this.onTap});

  static const rowKey = Key('home_draft_row');

  /// The draft's time (wall clock).
  final DateTime trackedAt;
  final VoidCallback onTap;

  static String label(DateTime trackedAt) =>
      'Entwurf: Mahlzeit von ${formatTime(trackedAt)} – fertig machen';

  @override
  Widget build(BuildContext context) {
    final text = label(trackedAt);
    return BbCard(
      key: rowKey,
      onTap: onTap,
      constraints: const BoxConstraints(minHeight: AppConstants.minTapTarget),
      // The card is the button; its label is the row's text.
      child: Semantics(
        label: text,
        excludeSemantics: true,
        child: Row(
          children: [
            const Icon(Icons.edit_note, color: AppTheme.mutedForeground),
            const SizedBox(width: AppConstants.spacingSm),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.foreground,
                ),
              ),
            ),
            const SizedBox(width: AppConstants.spacingSm),
            const Icon(Icons.chevron_right, color: AppTheme.mutedForeground),
          ],
        ),
      ),
    );
  }
}
