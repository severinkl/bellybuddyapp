import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/circle_icon_button.dart';

/// The chat's input: a growing text field in a pill and the send button.
///
/// [onSend] gets the typed text, trimmed; the field empties then. Nothing
/// can be typed or sent while not [enabled] (offline), nothing sent while
/// not [canSend] (a reply is running; typing goes on). The text lives in
/// [controller] when given (the screen fills it), else in one of its own
/// starting with [initialText].
///
/// [onMic] and [onPhoto] are the slots of dictation and the photo: their
/// buttons come with those features.
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({
    super.key,
    required this.onSend,
    this.onMic,
    this.onPhoto,
    this.enabled = true,
    this.canSend = true,
    this.initialText,
    this.controller,
  });

  static const hint = 'Erzähl mir was …';
  static const sendLabel = 'Senden';
  static const fieldKey = Key('chat_input_field');
  static const sendKey = Key('chat_send_button');

  final ValueChanged<String> onSend;
  final VoidCallback? onMic;
  final VoidCallback? onPhoto;
  final bool enabled;
  final bool canSend;
  final String? initialText;
  final TextEditingController? controller;

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  TextEditingController? _own;

  TextEditingController get _controller =>
      widget.controller ??
      (_own ??= TextEditingController(text: widget.initialText));

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onSend(text);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacing10,
        AppConstants.spacingSm,
        AppConstants.spacing10,
        AppConstants.spacing12,
      ),
      child: Container(
        padding: const EdgeInsets.only(
          left: AppConstants.spacingMd,
          right: AppConstants.spacingXs,
        ),
        decoration: BoxDecoration(
          color: AppTheme.background,
          borderRadius: BorderRadius.circular(AppConstants.radiusXl),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: ChatInputBar.fieldKey,
                controller: _controller,
                enabled: widget.enabled,
                minLines: 1,
                maxLines: AppConstants.chatInputMaxLines,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeBodyLG,
                  color: AppTheme.foreground,
                ),
                decoration: const InputDecoration(
                  hintText: ChatInputBar.hint,
                  hintStyle: TextStyle(color: AppTheme.mutedForeground),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    vertical: AppConstants.spacing14,
                  ),
                ),
              ),
            ),
            ListenableBuilder(
              listenable: _controller,
              builder: (context, _) {
                final ready =
                    widget.enabled &&
                    widget.canSend &&
                    _controller.text.trim().isNotEmpty;
                return CircleIconButton(
                  tapKey: ChatInputBar.sendKey,
                  icon: Icons.arrow_upward,
                  semanticLabel: ChatInputBar.sendLabel,
                  backgroundColor: ready ? AppTheme.primary : AppTheme.muted,
                  onPressed: ready ? _send : null,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
