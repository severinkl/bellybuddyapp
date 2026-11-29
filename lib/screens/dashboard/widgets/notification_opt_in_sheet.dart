import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/buddy/buddy_ask_sheet.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_drag_handle.dart';
import '../../../widgets/common/bb_icon_tap.dart';
import '../../../widgets/common/mascot_image.dart';

/// The first-run notification opt-in ([NotificationOptInSheet]), the
/// Buddy's cue on Home, over the bottom bar. True for „Aktivieren"; false
/// for ✕ or when dismissed.
Future<bool> showNotificationOptInSheet(BuildContext context) async =>
    await showBuddySheet<bool>(
      context,
      builder: (_) => const NotificationOptInSheet(),
    ) ??
    false;

/// What notifications bring, with „Aktivieren" (pops true) and ✕
/// „Schließen" (pops false).
class NotificationOptInSheet extends StatelessWidget {
  const NotificationOptInSheet({super.key});

  static const activateKey = Key('notification_opt_in_activate');
  static const closeKey = Key('notification_opt_in_close');

  /// The sheet's title.
  static const title = 'Bleib auf dem Laufenden!';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: AppConstants.paddingLg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BbDragHandle(color: AppTheme.border),
            Align(
              alignment: Alignment.topRight,
              child: BbIconTap(
                tapKey: closeKey,
                icon: Icons.close,
                color: AppTheme.mutedForeground,
                semanticLabel: 'Schließen',
                onTap: () => Navigator.pop(context, false),
              ),
            ),
            const MascotImage(
              assetPath: AppConstants.mascotHappy,
              width: AppConstants.mascotSizeMd,
              height: AppConstants.mascotSizeMd,
            ),
            AppConstants.gap16,
            const Text(
              title,
              style: TextStyle(
                fontSize: AppTheme.fontSizeTitle,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            AppConstants.gap12,
            const Text(
              'Erhalte Erinnerungen zum Eintragen, eine tägliche '
              'Zusammenfassung und persönliche Tipps für '
              'dein Wohlbefinden.',
              style: TextStyle(fontSize: AppTheme.fontSizeBody),
              textAlign: TextAlign.center,
            ),
            AppConstants.gap24,
            SizedBox(
              width: double.infinity,
              child: BbButton(
                tapKey: activateKey,
                label: 'Aktivieren',
                onPressed: () => Navigator.pop(context, true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
