import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bb_labeled_field.dart';

/// The text of a note entry: a multi-line field of at most
/// [AppConstants.noteEntryMaxLength] characters (a further one is refused),
/// with a counter from [AppConstants.noteEntryCounterFrom] on. [onChanged]
/// gets the text as typed (the caller trims it).
class NoteTextField extends StatefulWidget {
  const NoteTextField({
    super.key,
    this.initial,
    this.autofocus = false,
    required this.onChanged,
  });

  final String? initial;
  final bool autofocus;
  final ValueChanged<String> onChanged;

  static const fieldKey = Key('note_entry_field');
  static const label = 'Notiz';
  static const hint = 'Was möchtest du festhalten? Z. B. schlecht geschlafen';

  @override
  State<NoteTextField> createState() => _NoteTextFieldState();
}

class _NoteTextFieldState extends State<NoteTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BbLabeledField(
      label: NoteTextField.label,
      child: TextField(
        key: NoteTextField.fieldKey,
        controller: _controller,
        autofocus: widget.autofocus,
        minLines: AppConstants.noteEntryMinLines,
        maxLines: AppConstants.noteEntryMaxLines,
        maxLength: AppConstants.noteEntryMaxLength,
        maxLengthEnforcement: MaxLengthEnforcement.enforced,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        scrollPadding: AppConstants.fieldWithHintScrollPadding,
        buildCounter:
            (
              context, {
              required currentLength,
              required isFocused,
              required maxLength,
            }) => currentLength < AppConstants.noteEntryCounterFrom
            ? null
            : Text(
                '$currentLength / $maxLength',
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeCaption,
                  color: AppTheme.mutedForeground,
                ),
              ),
        decoration: InputDecoration(
          hintText: NoteTextField.hint,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppConstants.radiusSm),
          ),
        ),
        onChanged: widget.onChanged,
      ),
    );
  }
}
