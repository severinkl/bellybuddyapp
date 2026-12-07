import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../utils/reduced_motion.dart';
import '../../../widgets/common/circle_icon_button.dart';

/// The words of dictation.
abstract final class ChatDictationCopy {
  static const start = 'Diktat starten';
  static const stop = 'Diktat beenden';
  static const denied =
      'Ich darf dein Mikrofon gerade nicht benutzen. '
      'Du kannst das in den Einstellungen ändern.';
  static const unavailable =
      'Diktieren geht auf diesem Gerät leider nicht. Du kannst tippen.';
  static const settings = 'Einstellungen';
}

/// The mic button of the input: a quiet circle; while [listening] filled
/// with a ring that pulses (still filled, no pulse, with reduced motion).
/// Its semantics label says what a tap does.
class ChatMicButton extends StatefulWidget {
  const ChatMicButton({
    super.key,
    required this.listening,
    required this.onPressed,
  });

  /// Whether the pulse runs; tests that need it set it true again (the
  /// test root's config sets it false so the screens settle).
  @visibleForTesting
  static bool pulseEnabled = true;

  final bool listening;
  final VoidCallback? onPressed;

  @override
  State<ChatMicButton> createState() => _ChatMicButtonState();
}

class _ChatMicButtonState extends State<ChatMicButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: AppConstants.chatMicPulse,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ChatMicButton old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final pulse =
        widget.listening &&
        ChatMicButton.pulseEnabled &&
        !ReducedMotion.of(context);
    if (pulse && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!pulse && _clock.isAnimating) {
      _clock
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final listening = widget.listening;
    final button = CircleIconButton(
      tapKey: ChatMicButtonKeys.button,
      icon: listening ? Icons.mic : Icons.mic_none_outlined,
      semanticLabel: listening
          ? ChatDictationCopy.stop
          : ChatDictationCopy.start,
      backgroundColor: listening ? AppTheme.primary : Colors.transparent,
      iconColor: listening ? Colors.white : null,
      onPressed: widget.onPressed,
    );
    if (!listening) return button;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (_clock.isAnimating)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedBuilder(
                  animation: _clock,
                  builder: (_, _) {
                    final t = _clock.value;
                    return Opacity(
                      opacity: 1 - t,
                      child: Transform.scale(
                        scale: 1 + (AppConstants.chatMicPulseScale - 1) * t,
                        child: const DecoratedBox(
                          key: ChatMicButtonKeys.pulse,
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        button,
      ],
    );
  }
}

/// Keys of the mic button's parts, for tests.
abstract final class ChatMicButtonKeys {
  static const button = Key('chat_mic_button');
  static const pulse = Key('chat_mic_pulse');
}
