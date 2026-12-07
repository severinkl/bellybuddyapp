import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bb_tap_area.dart';
import '../../../widgets/common/circle_icon_button.dart';
import 'chat_mic_button.dart';
import 'chat_photo_picking.dart';
import 'chat_plus_card.dart';

/// The chat's input: a growing text field in a pill and the send button.
///
/// [onSend] gets the typed text, trimmed; the field empties then. Nothing
/// can be typed or sent while not [enabled] (offline), nothing sent while
/// not [canSend] (a reply is running; typing goes on). The text lives in
/// [controller] when given (the screen fills it), else in one of its own
/// starting with [initialText].
///
/// With [onMic] a mic button toggles dictation ([dictating]: it listens;
/// the screen puts the words into the field). It is as disabled as typing
/// is (but stays tappable while [dictating], to stop it), and works while
/// a reply runs. With [onPhoto] a photo button opens the choice of a photo;
/// the picked [photo] shows as a thumbnail above the input with a remove control
/// ([onRemovePhoto]), and a message may be that photo alone. The photo
/// button is as disabled as sending is.
///
/// With [tasterLeft] a quiet countdown sits directly under the pill. A
/// message is at most [AppConstants.chatMessageMaxLength] code points (what
/// core counts): more is cut, and from
/// [AppConstants.chatMessageCounterFrom] on a counter „n / 4000“ shows.
class ChatInputBar extends StatefulWidget {
  const ChatInputBar({
    super.key,
    required this.onSend,
    this.onMic,
    this.dictating = false,
    this.onPhoto,
    this.photo,
    this.onRemovePhoto,
    this.enabled = true,
    this.canSend = true,
    this.tasterLeft,
    this.initialText,
    this.controller,
  });

  static const hint = 'Erzähl mir was …';
  static const sendLabel = 'Senden';
  static const fieldKey = Key('chat_input_field');
  static const sendKey = Key('chat_send_button');
  static const photoKey = Key('chat_photo_button');
  static const photoPreviewKey = Key('chat_photo_preview');
  static const removePhotoKey = Key('chat_photo_remove');

  final ValueChanged<String> onSend;
  final VoidCallback? onMic;
  final bool dictating;
  final VoidCallback? onPhoto;

  /// The picked photo that goes with the next message.
  final Uint8List? photo;
  final VoidCallback? onRemovePhoto;
  final bool enabled;
  final bool canSend;

  /// Messages left of the free taster while they run low; null: no line.
  final int? tasterLeft;
  final String? initialText;
  final TextEditingController? controller;

  /// [text] cut to [AppConstants.chatMessageMaxLength] code points.
  static String capped(String text) {
    final runes = text.runes;
    return runes.length <= AppConstants.chatMessageMaxLength
        ? text
        : String.fromCharCodes(runes.take(AppConstants.chatMessageMaxLength));
  }

  static final _cap = TextInputFormatter.withFunction((oldValue, newValue) {
    final cut = capped(newValue.text);
    if (identical(cut, newValue.text)) return newValue;
    return TextEditingValue(
      text: cut,
      selection: TextSelection.collapsed(offset: cut.length),
    );
  });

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
    if (text.isEmpty && widget.photo == null) return;
    widget.onSend(text);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacing10,
        AppConstants.spacingSm,
        AppConstants.spacing10,
        AppConstants.spacing12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (photo != null)
            Padding(
              padding: const EdgeInsets.only(
                left: AppConstants.spacingMd,
                bottom: AppConstants.spacingSm,
              ),
              child: _PhotoPreview(
                bytes: photo,
                onRemove: widget.onRemovePhoto,
              ),
            ),
          _pill(),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              final length = _controller.text.runes.length;
              final counter = length >= AppConstants.chatMessageCounterFrom;
              if (widget.tasterLeft == null && !counter) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(
                  left: AppConstants.spacingMd,
                  right: AppConstants.spacingMd,
                  top: AppConstants.spacingXs,
                ),
                child: Row(
                  children: [
                    if (widget.tasterLeft case final left?)
                      ChatTasterLine(left: left),
                    const Spacer(),
                    if (counter)
                      Text(
                        '$length / ${AppConstants.chatMessageMaxLength}',
                        style: const TextStyle(
                          fontSize: AppTheme.fontSizeCaptionLG,
                          color: AppTheme.mutedForeground,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _pill() {
    final canAct = widget.enabled && widget.canSend;
    return Container(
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
          if (widget.onPhoto != null)
            CircleIconButton(
              tapKey: ChatInputBar.photoKey,
              icon: Icons.add_a_photo_outlined,
              semanticLabel: ChatPhotoCopy.add,
              backgroundColor: Colors.transparent,
              onPressed: canAct ? widget.onPhoto : null,
            ),
          Expanded(
            child: TextField(
              key: ChatInputBar.fieldKey,
              controller: _controller,
              enabled: widget.enabled,
              minLines: 1,
              maxLines: AppConstants.chatInputMaxLines,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [ChatInputBar._cap],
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
          if (widget.onMic != null)
            ChatMicButton(
              listening: widget.dictating,
              onPressed: widget.enabled || widget.dictating
                  ? widget.onMic
                  : null,
            ),
          ListenableBuilder(
            listenable: _controller,
            builder: (context, _) {
              final ready =
                  widget.enabled &&
                  widget.canSend &&
                  (widget.photo != null || _controller.text.trim().isNotEmpty);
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
    );
  }
}

/// The picked photo as a small square with its remove control on the
/// corner.
class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.bytes, required this.onRemove});

  final Uint8List bytes;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: ChatInputBar.photoPreviewKey,
      width: AppConstants.chatPhotoPreviewSize,
      height: AppConstants.chatPhotoPreviewSize,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            label: ChatPhotoCopy.attached,
            image: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppConstants.radiusSm),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: BbTapArea(
              tapKey: ChatInputBar.removePhotoKey,
              label: ChatPhotoCopy.remove,
              excludeChild: true,
              onTap: onRemove,
              child: Container(
                width: AppConstants.iconBadgeXs,
                height: AppConstants.iconBadgeXs,
                decoration: const BoxDecoration(
                  color: AppTheme.background,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.close,
                  size: AppConstants.iconSizeSm,
                  color: AppTheme.foreground,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
