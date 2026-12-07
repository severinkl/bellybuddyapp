import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../config/constants.dart';
import '../../../models/chat/chat_card.dart';
import '../../../models/note_entry.dart';
import '../../../providers/entries_provider.dart';
import '../../../providers/outbox_provider.dart' show WriteResult;
import '../../../router/navigation_extensions.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/logger.dart';
import '../../../utils/save_helper.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/pinned_save_bar.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../../../widgets/common/undo_snack.dart';
import '../tracker_proposal.dart';
import 'note_text_field.dart';

const _log = AppLogger('NoteTracker');

/// Writes a note („Notiz"): its text and when. New, at [at] (null: now),
/// or [edit] an existing one. A new note from a Belly Buddy chat
/// [proposal] starts with its text and time, tells it the saved note's id
/// and, when „Rückgängig" takes the note back, that it is gone.
///
/// Unlike the care trackers it shows no success page and tells the Buddy
/// nothing (a note is no care log): it closes with „Notiz gespeichert"
/// and „Rückgängig", which deletes a new note again and puts an edited
/// one's text and time back.
class NoteTrackerScreen extends ConsumerStatefulWidget {
  const NoteTrackerScreen({super.key, this.at, this.edit, this.proposal});

  final DateTime? at;
  final NoteEntry? edit;
  final TrackerProposal<NoteProposal>? proposal;

  static const savedMessage = 'Notiz gespeichert';
  static const blankHint = 'Schreib zuerst etwas auf.';

  @override
  ConsumerState<NoteTrackerScreen> createState() => _NoteTrackerScreenState();
}

class _NoteTrackerScreenState extends ConsumerState<NoteTrackerScreen> {
  late final String _initialText =
      widget.edit?.text ?? widget.proposal?.proposal.text ?? '';
  late String _text = _initialText;
  late DateTime _trackedAt =
      widget.edit?.trackedAt ??
      widget.proposal?.proposal.trackedAt ??
      buildTrackedAt(widget.at);
  late final DateTime _startedAt = _trackedAt;
  bool _saving = false;

  bool get _blank => _text.trim().isEmpty;

  bool get _dirty =>
      !_saving &&
      (_text.trim() != _initialText.trim() ||
          !isSameMinute(_trackedAt, _startedAt));

  /// Rebuilds only when what the screen shows from the text changes (blank
  /// or not, changed or not), not on every keystroke.
  void _setText(String text) {
    final before = (_blank, _dirty);
    _text = text;
    if ((_blank, _dirty) != before) setState(() {});
  }

  Future<void> _save() async {
    if (_saving || _blank) return;
    final futureError = futureTimeError(_trackedAt, DateTime.now());
    if (futureError != null) return showErrorSnack(context, futureError);
    final previous = widget.edit;
    final note = NoteEntry(
      id: previous?.id ?? widget.proposal?.entryId ?? const Uuid().v4(),
      text: _text.trim(),
      trackedAt: _trackedAt,
    );
    final notifier = ref.read(entriesProvider.notifier);
    setState(() => _saving = true);
    WriteResult? result;
    final saved = await saveWithFeedback(context, () async {
      result = await (previous == null
          ? notifier.addNote(note)
          : notifier.updateNote(note));
    }, onRetry: _save);
    if (!mounted) return;
    if (!saved) return setState(() => _saving = false);
    final proposal = previous == null ? widget.proposal : null;
    proposal?.onSaved(note.id);
    _offerUndo(
      queued: result == WriteResult.queued,
      undo: previous == null
          ? () => notifier.deleteNote(note.id)
          : () => notifier.updateNote(previous),
      onUndone: proposal?.onUndone,
    );
    context.popOrGoDashboard();
  }

  /// „Notiz gespeichert" (or that it waits on the phone) with „Rückgängig",
  /// which runs [undo] and then [onUndone]; on the page's messenger, which
  /// outlasts the tracker.
  void _offerUndo({
    required bool queued,
    required Future<WriteResult> Function() undo,
    VoidCallback? onUndone,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    showUndoSnackOn(
      messenger,
      message: queued ? ErrorCopy.savedOnPhone : NoteTrackerScreen.savedMessage,
      accessibleNavigation: MediaQuery.accessibleNavigationOf(context),
      onUndo: () async {
        try {
          await undo();
          onUndone?.call();
        } catch (e, st) {
          _log.error('undo of the note failed', e, st);
          showErrorSnackOn(
            messenger,
            ErrorCopy.actionFailed('Das Rückgängigmachen'),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return DiscardGuard(
      dirty: _dirty,
      child: TrackerScreenScaffold(
        title: widget.edit == null ? 'Notiz' : 'Notiz bearbeiten',
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DateTimeChips(
              value: _trackedAt,
              enabled: !_saving,
              onChanged: (dt) => setState(() => _trackedAt = dt),
            ),
            AppConstants.gap24,
            NoteTextField(
              initial: _initialText,
              autofocus: widget.edit == null && _initialText.isEmpty,
              onChanged: _setText,
            ),
          ],
        ),
        saveBar: PinnedSaveBar(
          isLoading: _saving,
          hint: _blank ? NoteTrackerScreen.blankHint : null,
          onPressed: _blank ? null : _save,
        ),
      ),
    );
  }
}
