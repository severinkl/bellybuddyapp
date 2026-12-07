import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../utils/error_copy.dart';
import 'chat_link.dart';

/// A quiet line above the input: why the last turn failed, with „Nochmal“
/// ([onRetry]), or that the device is offline (no action). [onRetry] is
/// the line's one action; its words are [actionLabel] („Nochmal“ unless
/// told otherwise, e.g. „Einstellungen“).
class ChatNotice extends StatelessWidget {
  const ChatNotice({
    super.key,
    required this.text,
    this.onRetry,
    this.actionLabel = ErrorCopy.retryShort,
    this.stacked = false,
    this.actionEnabled = true,
  });

  /// The input's hint while the device is offline.
  static const offline =
      'Du bist gerade offline. Sobald du wieder Netz hast, bin ich da.';

  final String text;
  final VoidCallback? onRetry;

  /// The action's words; [onRetry] is the action.
  final String actionLabel;

  /// The action sits below the text (a long action word at large text).
  final bool stacked;

  /// False: the action shows but cannot be tapped (a reply runs).
  final bool actionEnabled;

  @override
  Widget build(BuildContext context) {
    final onRetry = this.onRetry;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacingMd,
        AppConstants.spacingXs,
        AppConstants.spacingSm,
        0,
      ),
      child: _layout(
        Semantics(
          liveRegion: true,
          child: Text(
            text,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeCaptionLG,
              color: AppTheme.mutedForeground,
            ),
          ),
        ),
        onRetry == null
            ? null
            : ChatLink(actionLabel, onTap: actionEnabled ? onRetry : null),
      ),
    );
  }

  Widget _layout(Widget message, Widget? action) {
    if (!stacked) {
      return Row(
        children: [
          Expanded(child: message),
          ?action,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [message, ?action],
    );
  }
}
