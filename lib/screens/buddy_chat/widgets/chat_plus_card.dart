import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_card.dart';

/// The German words of the quota in the chat.
abstract final class ChatQuotaCopy {
  /// Under the input while the taster runs low: „Noch 3 Nachrichten …".
  static String tasterLine(int left) => left == 1
      ? 'Noch 1 Nachricht zum Ausprobieren'
      : 'Noch $left Nachrichten zum Ausprobieren';

  static const plusLine =
      'Mit Belly Buddy Plus kannst du jeden Tag mit mir schreiben.';
  static const plusButton = 'Plus ansehen';
  static const dayLimit =
      'Für heute haben wir genug geplaudert. Morgen bin ich wieder für dich '
      'da.';
}

/// What takes the input's place while the taster is used up: one line and
/// „Plus ansehen" ([onOpenPlus] opens the paywall). The app's other Plus
/// prompts are `PlusLockedCard`s; this one has no title and its own button
/// words, so it is built from the same parts.
class ChatPlusCard extends StatelessWidget {
  const ChatPlusCard({super.key, required this.onOpenPlus});

  static const openKey = Key('chat_plus_open');

  final VoidCallback onOpenPlus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _padding,
      child: BbCard(
        color: AppTheme.primarySoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: const Text(
                ChatQuotaCopy.plusLine,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  height: AppTheme.lineHeightBody,
                  color: AppTheme.foreground,
                ),
              ),
            ),
            AppConstants.gap16,
            BbButton(
              tapKey: openKey,
              label: ChatQuotaCopy.plusButton,
              onPressed: onOpenPlus,
            ),
          ],
        ),
      ),
    );
  }
}

/// What takes the input's place once today's messages are used up.
class ChatDayLimit extends StatelessWidget {
  const ChatDayLimit({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _padding,
      child: Semantics(
        liveRegion: true,
        child: const Text(
          ChatQuotaCopy.dayLimit,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppTheme.fontSizeBodyLG,
            height: AppTheme.lineHeightBody,
            color: AppTheme.mutedForeground,
          ),
        ),
      ),
    );
  }
}

/// The same margins as the input bar's.
const _padding = EdgeInsets.fromLTRB(
  AppConstants.spacing10,
  AppConstants.spacingSm,
  AppConstants.spacing10,
  AppConstants.spacing12,
);

/// The quiet countdown under the input bar.
class ChatTasterLine extends StatelessWidget {
  const ChatTasterLine({super.key, required this.left});

  final int left;

  @override
  Widget build(BuildContext context) {
    return Text(
      ChatQuotaCopy.tasterLine(left),
      style: const TextStyle(
        fontSize: AppTheme.fontSizeCaptionLG,
        color: AppTheme.mutedForeground,
      ),
    );
  }
}
