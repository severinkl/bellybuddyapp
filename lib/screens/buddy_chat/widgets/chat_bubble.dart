import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/circle_icon_button.dart';
import 'chat_photo_picking.dart';

/// The width a chat photo is decoded at: the bubble's photo width in
/// device pixels. The input's square preview decodes at it too, so a
/// landscape photo covers the square without being scaled up, and both
/// share one decoded image.
int chatPhotoCacheWidth(BuildContext context) =>
    (AppConstants.chatPhotoBubbleWidth * MediaQuery.devicePixelRatioOf(context))
        .round();

/// One message of the chat: the user's on the right in the primary colour,
/// the Belly Buddy's on the left on the card colour, its corner towards
/// the sender squared. With [onLongPress] (a stored message) a long press
/// opens the message's actions sheet, and the text is not selectable: the
/// sheet offers „Kopieren“ instead, so the two never fight over the press.
/// Without it (the reply that still streams) the text is selectable. A
/// Belly Buddy message with actions also has a quiet „more“ button at its
/// lower edge that opens them ([moreKey]): the long press is not the only
/// way to „Antwort melden“.
///
/// A user message that came with a photo shows it above the text while
/// the [photo] is in memory; else, with [hadPhoto], a small „Foto“ tag
/// (the server does not keep chat photos).
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    required this.text,
    required this.fromUser,
    this.photo,
    this.hadPhoto = false,
    this.onLongPress,
    this.moreKey,
  });

  /// What assistive tech reads for the long press.
  static const longPressHint = 'Aktionen für diese Nachricht';

  static const photoKey = Key('chat_bubble_photo');
  static const photoTagKey = Key('chat_bubble_photo_tag');

  final String text;
  final bool fromUser;
  final Uint8List? photo;
  final bool hadPhoto;

  /// Opens the actions of this message; null: it has none.
  final VoidCallback? onLongPress;

  /// The key of the „more“ button.
  final Key? moreKey;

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
    const style = TextStyle(
      fontSize: AppTheme.fontSizeBodyLG,
      height: AppTheme.lineHeightBody,
      color: AppTheme.foreground,
    );
    final onLongPress = this.onLongPress;
    final bubble = Semantics(
      // Its own node, apart from the „more“ button beside it.
      container: true,
      label: fromUser ? 'Du' : 'Belly Buddy',
      onLongPress: onLongPress,
      onLongPressHint: onLongPress == null ? null : longPressHint,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fromUser ? AppTheme.primary : AppTheme.card,
            borderRadius: shapeFor(fromUser: fromUser),
          ),
          child: Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo case final photo?)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: text.isEmpty ? 0 : AppConstants.spacingSm,
                    ),
                    child: Semantics(
                      label: ChatPhotoCopy.attached,
                      image: true,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppConstants.radiusSm,
                        ),
                        child: Image.memory(
                          photo,
                          key: photoKey,
                          width: AppConstants.chatPhotoBubbleWidth,
                          cacheWidth: chatPhotoCacheWidth(context),
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  )
                else if (hadPhoto)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: text.isEmpty ? 0 : AppConstants.spacingXs,
                    ),
                    child: const Text(
                      ChatPhotoCopy.tag,
                      key: photoTagKey,
                      style: TextStyle(
                        fontSize: AppTheme.fontSizeCaption,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.mutedForeground,
                      ),
                    ),
                  ),
                if (text.isNotEmpty || (photo == null && !hadPhoto))
                  onLongPress == null
                      ? SelectableText(text, style: style)
                      : Text(text, style: style),
              ],
            ),
          ),
        ),
      ),
    );
    return ChatBubbleFrame(
      fromUser: fromUser,
      child: fromUser || onLongPress == null
          ? bubble
          : Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(child: bubble),
                Semantics(
                  container: true,
                  child: CircleIconButton(
                    tapKey: moreKey,
                    icon: Icons.more_horiz,
                    semanticLabel: longPressHint,
                    size: AppConstants.minTapTarget,
                    iconSize: AppConstants.iconSizeSm,
                    backgroundColor: Colors.transparent,
                    iconColor: AppTheme.mutedForeground,
                    onPressed: onLongPress,
                  ),
                ),
              ],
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
