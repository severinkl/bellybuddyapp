import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import 'bb_labeled_field.dart';
import 'optional_row.dart';

/// The note on an entry: a multi-line field, at most
/// [AppConstants.entryNoteMaxLength] characters (a further one is refused),
/// with a counter from [AppConstants.entryNoteCounterFrom] on.
///
/// [onChanged] gets the trimmed text, or null when it is empty or only
/// whitespace.
class NoteField extends StatefulWidget {
  const NoteField({super.key, this.initial, required this.onChanged});

  final String? initial;
  final ValueChanged<String?> onChanged;

  static const fieldKey = Key('note_field');
  static const hint =
      'Was dir sonst auffällt, z. B. Stress oder ein Restaurantbesuch';
  static const label = 'Notiz (optional)';

  @override
  State<NoteField> createState() => _NoteFieldState();
}

class _NoteFieldState extends State<NoteField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void didUpdateWidget(NoteField old) {
    super.didUpdateWidget(old);
    // A note that arrives later (an entry seeded after the first frame):
    // taken over unless it is what the field already says, trimmed.
    if ((widget.initial ?? '') != _controller.text.trim()) {
      _controller.text = widget.initial ?? '';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BbLabeledField(
      label: NoteField.label,
      child: TextField(
        key: NoteField.fieldKey,
        controller: _controller,
        minLines: 2,
        maxLines: 5,
        maxLength: AppConstants.entryNoteMaxLength,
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
            }) => currentLength < AppConstants.entryNoteCounterFrom
            ? null
            : Text(
                '$currentLength / $maxLength',
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeCaption,
                  color: AppTheme.mutedForeground,
                ),
              ),
        decoration: InputDecoration(
          hintText: NoteField.hint,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppConstants.radiusSm),
          ),
        ),
        onChanged: (v) {
          final t = v.trim();
          widget.onChanged(t.isEmpty ? null : t);
        },
      ),
    );
  }
}

/// „Notiz (optional)": the [NoteField] in a collapsed [OptionalRow] (the
/// spec's „+ Notiz"), open when the entry already has a note.
class NoteRow extends StatelessWidget {
  const NoteRow({super.key, this.initial, required this.onChanged});

  final String? initial;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return OptionalRow(
      label: NoteField.label,
      initiallyOpen: initial != null && initial!.trim().isNotEmpty,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppConstants.spacingSm),
        child: NoteField(initial: initial, onChanged: onChanged),
      ),
    );
  }
}

/// „Notiz (optional)" over an always-open [NoteField], for a form that has
/// nothing collapsible. The field itself carries the label for assistive
/// tech, so the visible one is not read a second time.
class OpenNoteField extends StatelessWidget {
  const OpenNoteField({super.key, this.initial, required this.onChanged});

  final String? initial;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ExcludeSemantics(
          child: Text(
            NoteField.label,
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: FontWeight.w600,
              color: AppTheme.foreground,
            ),
          ),
        ),
        AppConstants.gap8,
        NoteField(initial: initial, onChanged: onChanged),
      ],
    );
  }
}

/// A saved note as the diary shows it: „Notiz" and the text; nothing for
/// none.
class NoteText extends StatelessWidget {
  const NoteText(this.notes, {super.key});

  final String? notes;

  @override
  Widget build(BuildContext context) {
    final n = notes?.trim();
    if (n == null || n.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Notiz',
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: FontWeight.w600,
            ),
          ),
          AppConstants.gap4,
          Text(
            n,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBody,
              color: AppTheme.mutedForeground,
            ),
          ),
        ],
      ),
    );
  }
}
