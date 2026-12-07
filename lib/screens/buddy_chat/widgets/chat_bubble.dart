import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';

/// One message of the chat: the user's on the right in the primary colour,
/// the Belly Buddy's on the left on the card colour, its corner towards
/// the sender squared. The text is selectable (copy through the
/// selection's menu); message actions (delete, report) go into that menu
/// through [SelectableText.contextMenuBuilder].
class ChatBubble extends StatelessWidget {
  const ChatBubble({super.key, required this.text, required this.fromUser});

  final String text;
  final bool fromUser;

  /// Round corners, the one towards the sender squared.
  static BorderRadius shapeFor({required bool fromUser}) {
    const round = Radius.circular(AppConstants.radiusLg);
    const square = Radius.circular(AppConstants.radiusXs);
    return BorderRadius.only(
      topLeft: round,
      topRight: round,
      bottomLeft: fromUser ? round : square,
      bottomRight: fromUser ? square : round,
    );
  }

  static const padding = EdgeInsets.symmetric(
    horizontal: AppConstants.spacing12,
    vertical: AppConstants.spacing10,
  );

  @override
  Widget build(BuildContext context) {
    return ChatBubbleFrame(
      fromUser: fromUser,
      child: Semantics(
        label: fromUser ? 'Du' : 'Belly Buddy',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fromUser ? AppTheme.primary : AppTheme.card,
            borderRadius: shapeFor(fromUser: fromUser),
          ),
          child: Padding(
            padding: padding,
            child: SelectableText(
              text,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeBodyLG,
                height: AppTheme.lineHeightBody,
                color: AppTheme.foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Places a chat element on the sender's side, at most
/// [AppConstants.chatBubbleMaxWidthFactor] of the width.
class ChatBubbleFrame extends StatelessWidget {
  const ChatBubbleFrame({
    super.key,
    required this.fromUser,
    required this.child,
  });

  final bool fromUser;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: fromUser ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth:
                constraints.maxWidth * AppConstants.chatBubbleMaxWidthFactor,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// The Belly Buddy's reply before its first words: a quiet line in a
/// Buddy bubble, announced to assistive tech.
class ChatThinkingBubble extends StatelessWidget {
  const ChatThinkingBubble({super.key});

  static const text = 'Belly Buddy denkt nach …';

  @override
  Widget build(BuildContext context) {
    return ChatBubbleFrame(
      fromUser: false,
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: ChatBubble.padding,
          decoration: BoxDecoration(
            color: AppTheme.card,
            borderRadius: ChatBubble.shapeFor(fromUser: false),
          ),
          child: const Text(
            text,
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              color: AppTheme.mutedForeground,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      ),
    );
  }
}
