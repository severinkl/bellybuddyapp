import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/toilet_entry.dart';
import '../../../providers/diary_provider.dart';
import '../../../providers/entries_provider.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/success_copy.dart';
import '../../../widgets/buddy/log_success_hero.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_slider.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../entry_logger.dart';

class ToiletTrackerScreen extends ConsumerStatefulWidget {
  const ToiletTrackerScreen({super.key, this.initialDate});

  final DateTime? initialDate;

  @override
  ConsumerState<ToiletTrackerScreen> createState() =>
      _ToiletTrackerScreenState();
}

class _ToiletTrackerScreenState extends ConsumerState<ToiletTrackerScreen>
    with EntryLogger {
  static const _defaultStoolType = 3;
  int _stoolType = _defaultStoolType;
  late DateTime _trackedAt = buildTrackedAt(widget.initialDate);
  late final DateTime _startedAt = _trackedAt;
  bool _isSaving = false;

  /// The note: optional, null for none.
  String? _notes;

  bool get _dirty =>
      !_saved &&
      (_stoolType != _defaultStoolType ||
          _trackedAt != _startedAt ||
          _notes != null);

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
    ref.invalidate(diaryEntriesProvider(startOfDay(_trackedAt)));
    setState(() => _saved = true);
  }

  @override
  Widget build(BuildContext context) {
    final moment = _saved ? logMoment : null;
    // After a hard moment no celebration: calm, without the „!".
    final calm = moment?.sentiment == LogSentiment.bad;
    return DiscardGuard(
      dirty: _dirty,
      child: TrackerScreenScaffold(
        title: 'Wie war\'s am Klo?',
        showSuccess: moment != null,
        successMessage: SuccessCopy.headline(calm),
        successCalm: calm,
        // The first flame of the day has more to show: no auto-close.
        successAutoClose: moment?.ignitesDay == null,
        successSubMessage:
            savedOnPhoneNote ?? SuccessCopy.sub(EntryKind.toilet),
        successIllustration: moment == null
            ? null
            : LogSuccessHero(moment: moment),
        // The content scrolls; Speichern stays pinned below it.
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: AppConstants.paddingLg,
                child: Column(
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
                      max: 5,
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
                    NoteRow(
                      initial: _notes,
                      onChanged: (v) => setState(() => _notes = v),
                    ),
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppConstants.spacingLg,
                  AppConstants.spacingSm,
                  AppConstants.spacingLg,
                  AppConstants.spacingLg,
                ),
                child: BbButton(
                  label: 'Speichern',
                  isLoading: _isSaving,
                  onPressed: _save,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
