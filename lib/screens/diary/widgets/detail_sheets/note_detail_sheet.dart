import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../providers/diary_provider.dart';
import '../../../../providers/entries_provider.dart';
import '../../../../utils/save_helper.dart';
import '../../../../widgets/common/bb_sheet_messenger.dart';
import '../../../trackers/note/note_text_field.dart';
import 'detail_sheet_scaffold.dart';

/// A note in the Verlauf: its text; „Bearbeiten" changes text and time,
/// „Eintrag löschen" deletes it with „Rückgängig" ([deleteWithUndo]).
class NoteDetailSheet extends StatefulWidget {
  const NoteDetailSheet({
    super.key,
    required this.entry,
    required this.data,
    required this.parentRef,
    required this.scrollController,
  });

  final DiaryEntry entry;
  final NoteDiaryData data;
  final WidgetRef parentRef;
  final ScrollController scrollController;

  @override
  State<NoteDetailSheet> createState() => _NoteDetailSheetState();
}

class _NoteDetailSheetState extends State<NoteDetailSheet> {
  bool _isEditing = false;
  bool _saving = false;
  late String _text;
  late DateTime _trackedAt;

  @override
  void initState() {
    super.initState();
    _resetEditState();
  }

  void _resetEditState() {
    _text = widget.data.note.text;
    _trackedAt = widget.data.note.trackedAt;
  }

  bool get _blank => _text.trim().isEmpty;

  Future<void> _save() async {
    if (_saving || _blank) return;
    setState(() => _saving = true);
    final note = widget.data.note;
    final movedTo = _trackedAt == note.trackedAt ? null : _trackedAt;
    final messenger = BbSheetMessenger.pageOf(context);
    final ok = await saveEditWithFeedback(context, messenger, () async {
      final result = await widget.parentRef
          .read(entriesProvider.notifier)
          .updateNote(note.copyWith(text: _text.trim(), trackedAt: _trackedAt));
      refreshDiaryDays(widget.parentRef, movedTo: movedTo);
      return result;
    });
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  /// Rebuilds only when the text turns blank or back (all the save button
  /// reads), not on every keystroke.
  void _setText(String text) {
    final wasBlank = _blank;
    _text = text;
    if (_blank != wasBlank) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return DetailSheetScaffold(
      title: widget.entry.title,
      trackedAt: _trackedAt,
      scrollController: widget.scrollController,
      canEdit: true,
      isEditing: _isEditing,
      saving: _saving,
      onEditPressed: () => setState(() => _isEditing = true),
      onCancelPressed: () => setState(() {
        _resetEditState();
        _isEditing = false;
      }),
      onSavePressed: _blank ? null : _save,
      onTrackedAtChanged: (dt) => setState(() => _trackedAt = dt),
      entry: widget.entry,
      content: _isEditing
          ? NoteTextField(initial: _text, onChanged: _setText)
          : Text(
              widget.data.note.text,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeBodyLG,
                color: AppTheme.foreground,
              ),
            ),
    );
  }
}
