import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../config/app_theme.dart';
import '../../../models/chat/chat_card.dart';
import '../../../config/constants.dart';
import '../../../models/toilet_entry.dart';
import '../../../providers/entries_provider.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../utils/date_format_utils.dart';
import '../../../widgets/common/pinned_save_bar.dart';
import '../../../widgets/common/bb_slider.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../entry_logger.dart';
import '../tracker_proposal.dart';

class ToiletTrackerScreen extends ConsumerStatefulWidget {
  const ToiletTrackerScreen({super.key, this.initialDate, this.proposal});

  final DateTime? initialDate;

  /// A Belly Buddy chat proposal to start from (its time, stool type and
  /// note); told the saved entry's id.
  final TrackerProposal<ToiletProposal>? proposal;

  @override
  ConsumerState<ToiletTrackerScreen> createState() =>
      _ToiletTrackerScreenState();
}

class _ToiletTrackerScreenState extends ConsumerState<ToiletTrackerScreen>
    with EntryLogger {
  static const _defaultStoolType = 3;

  /// What the form starts with: the proposal's (its stool type on the
  /// slider's scale), else the defaults.
  late final int _startStoolType = switch (widget.proposal?.proposal) {
    final p? => p.stoolType.clamp(1, _maxStoolType),
    null => _defaultStoolType,
  };
  late final String? _startNotes = widget.proposal?.proposal.notes;
  static const _maxStoolType = 5;

  late int _stoolType = _startStoolType;
  late DateTime _trackedAt =
      widget.proposal?.proposal.trackedAt ?? buildTrackedAt(widget.initialDate);
  late final DateTime _startedAt = _trackedAt;
  bool _isSaving = false;

  /// The note: optional, null for none.
  late String? _notes = _startNotes;

  bool get _dirty =>
      !_saved &&
      (_stoolType != _startStoolType ||
          !isSameMinute(_trackedAt, _startedAt) ||
          _notes != _startNotes);

  /// Set once the entry is saved; shows the success screen.
  bool _saved = false;

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    final entry = ToiletEntry(
      id: const Uuid().v4(),
      trackedAt: _trackedAt,
      stoolType: _stoolType,
      notes: _notes,
    );
    final logged = await logEntry(
      kind: EntryKind.toilet,
      trackedAt: entry.trackedAt,
      sentiment: sentimentForToilet(entry),
      save: () => ref.read(entriesProvider.notifier).addToiletEntry(entry),
      onRetry: _save,
    );
    if (!mounted) return;
    if (!logged) return setState(() => _isSaving = false);
    setState(() => _saved = true);
    widget.proposal?.onSaved(entry.id);
  }

  /// Keeps the typed note; rebuilds only when it starts or stops being
  /// empty (all that [_dirty] reads), not on every keystroke.
  void _setNotes(String? notes) {
    final emptinessFlips = (notes == null) != (_notes == null);
    _notes = notes;
    if (emptinessFlips) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return DiscardGuard(
      dirty: _dirty,
      child: TrackerScreenScaffold(
        title: 'Wie war\'s am Klo?',
        showSuccess: _saved && logMoment != null,
        logSuccess: logSuccess(EntryKind.toilet),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Date & Time chips
            DateTimeChips(
              value: _trackedAt,
              onChanged: (dt) => setState(() => _trackedAt = dt),
            ),
            AppConstants.gap32,

            // Konsistenz label
            const Text(
              'Konsistenz?',
              style: TextStyle(
                fontSize: AppTheme.fontSizeTitle,
                fontWeight: FontWeight.w700,
                color: AppTheme.foreground,
              ),
            ),
            AppConstants.gap24,
            BbSlider(
              value: _stoolType,
              min: 1,
              max: _maxStoolType,
              variant: SliderVariant.stool,
              onChanged: (v) => setState(() => _stoolType = v),
              leftLabel: 'sehr hart',
              centerLabel: 'normal',
              rightLabel: 'flüssig',
              semanticLabel: 'Konsistenz',
              semanticValue: (v) =>
                  '${AppConstants.stoolTypeDescriptions[v]}, $v von 5',
            ),

            AppConstants.gap16,
            NoteRow(initial: _notes, onChanged: _setNotes),
          ],
        ),
        saveBar: PinnedSaveBar(isLoading: _isSaving, onPressed: _save),
      ),
    );
  }
}
