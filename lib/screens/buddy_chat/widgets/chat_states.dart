import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../utils/reduced_motion.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/mascot_image.dart';
import 'chat_bubble.dart';

/// The chat closed for now: the Belly Buddy over [text], and [action]
/// below it when the user can open it.
class ChatClosed extends StatelessWidget {
  const ChatClosed({super.key, required this.text, this.action});

  /// The chat is switched off on the server.
  static const unavailable = 'Der Chat ist gerade nicht verfügbar.';

  /// The consent to the current privacy policy is missing.
  static const needsConsent =
      'Damit du mit dem Belly Buddy schreiben kannst, braucht er erst deine '
      'Zustimmung zur aktualisierten Datenschutzerklärung.';
  static const consentButton = 'Zur Zustimmung';

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return Center(
      child: SingleChildScrollView(
        padding: AppConstants.paddingLg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MascotImage(
              assetPath: AppConstants.mascotHappy,
              width: AppConstants.chatGateBuddyHeight,
              height: AppConstants.chatGateBuddyHeight,
            ),
            AppConstants.gap16,
            Semantics(
              liveRegion: true,
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  height: AppTheme.lineHeightBody,
                  color: AppTheme.mutedForeground,
                ),
              ),
            ),
            if (action != null) ...[AppConstants.gap24, action],
          ],
        ),
      ),
    );
  }

  /// [ChatClosed] for the missing consent, its button [onConsent].
  static Widget consent({required VoidCallback onConsent}) => ChatClosed(
    text: needsConsent,
    action: BbButton(label: consentButton, onPressed: onConsent),
  );
}

/// The chat while it loads: bubble outlines shimmering (still under
/// reduced motion), announced as loading.
class ChatSkeleton extends StatelessWidget {
  const ChatSkeleton({super.key});

  static const label = 'Der Chat lädt';

  @override
  Widget build(BuildContext context) {
    Widget bubble(bool fromUser, double widthFactor) => ChatBubbleFrame(
      fromUser: fromUser,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: AppConstants.chatSkeletonBubbleHeight,
          decoration: BoxDecoration(
            color: AppTheme.muted,
            borderRadius: ChatBubble.shapeFor(fromUser: fromUser),
          ),
        ),
      ),
    );
    final bubbles = ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: AppConstants.paddingMd,
      children: [
        bubble(false, 0.9),
        AppConstants.gap8,
        bubble(false, 0.7),
        AppConstants.gap16,
        bubble(true, 0.6),
        AppConstants.gap8,
        bubble(false, 0.8),
      ],
    );
    return ChatLoadingShimmer(label: label, child: bubbles);
  }
}

/// A chat page's placeholder while it loads: [child] (outlines in
/// [AppTheme.muted]) shimmering, plain under reduced motion, announced to
/// assistive tech as [label].
class ChatLoadingShimmer extends StatelessWidget {
  const ChatLoadingShimmer({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      liveRegion: true,
      child: ExcludeSemantics(
        child: ReducedMotion.of(context)
            ? child
            : Shimmer.fromColors(
                baseColor: AppTheme.muted,
                highlightColor: AppTheme.card,
                child: child,
              ),
      ),
    );
  }
}
