import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import 'card_frame.dart';

/// A card's heading row: [heading] and, with [dismissTooltip], a close
/// button ([onDismiss]; disabled while null).
class ChatCardHeader extends StatelessWidget {
  const ChatCardHeader(
    this.heading, {
    super.key,
    this.dismissTooltip,
    this.onDismiss,
  });

  final String heading;
  final String? dismissTooltip;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: ChatCardHeading(heading)),
        if (dismissTooltip case final tooltip?)
          IconButton(
            onPressed: onDismiss,
            tooltip: tooltip,
            icon: const Icon(
              Icons.close,
              size: AppConstants.iconSizeSm,
              color: AppTheme.mutedForeground,
            ),
          ),
      ],
    );
  }
}

/// A resolved card's line: [icon] (a check unless told otherwise), [text]
/// and an optional [trailing] link.
class ChatCardDoneLine extends StatelessWidget {
  const ChatCardDoneLine(
    this.text, {
    super.key,
    this.icon = Icons.check_circle,
    this.iconColor = AppTheme.primaryText,
    this.trailing,
  });

  final String text;
  final IconData icon;
  final Color iconColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacingSm),
      child: Row(
        children: [
          Icon(icon, size: AppConstants.iconSizeXs, color: iconColor),
          const SizedBox(width: AppConstants.spacing6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeCaptionLG,
                fontWeight: FontWeight.w600,
                color: AppTheme.foreground,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A line under a card's content that assistive tech reads out when it
/// appears: why a tap did not go through ([error], destructive) or what
/// is needed first.
class ChatCardNotice extends StatelessWidget {
  const ChatCardNotice(this.text, {super.key, this.error = true});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacingSm),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: TextStyle(
            fontSize: AppTheme.fontSizeCaption,
            color: error ? AppTheme.destructive : AppTheme.foreground,
          ),
        ),
      ),
    );
  }
}
