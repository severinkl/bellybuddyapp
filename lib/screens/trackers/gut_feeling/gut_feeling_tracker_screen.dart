import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../../config/constants.dart';
import '../../../models/gut_feeling_entry.dart';
import '../../../providers/relief_provider.dart';
import '../../../router/route_names.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../services/relief/relief_content.dart';
import '../../../services/relief/relief_rules.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/reduced_motion.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_success_overlay.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/optional_row.dart';
import '../../../widgets/common/pinned_save_bar.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../entry_logger.dart';
import 'widgets/bauchgefuehl_tab.dart';
import 'widgets/stimmung_tab.dart';

class GutFeelingTrackerScreen extends ConsumerStatefulWidget {
  const GutFeelingTrackerScreen({super.key, this.initialDate});

  final DateTime? initialDate;

  /// The one-tap Alles-gut button.
  static const allGoodKey = ValueKey('gut_feeling_all_good');

  @override
  ConsumerState<GutFeelingTrackerScreen> createState() =>
      _GutFeelingTrackerScreenState();
}

class _GutFeelingTrackerScreenState
    extends ConsumerState<GutFeelingTrackerScreen>
    with TickerProviderStateMixin, EntryLogger {
  late DateTime _trackedAt = buildTrackedAt(widget.initialDate);
  late final DateTime _startedAt = _trackedAt;
  bool _isSaving = false;

  /// Set once the entry is saved; shows the success screen.
  bool _saved = false;

  /// Whether the success screen offers „Ruhe für den Bauch": decided at
  /// save time (a strong symptom just now, the feature on).
  bool _offerRelief = false;

  // Bauchgefuehl values
  static const _defaultLevel = 1;
  int _bloating = _defaultLevel;
  int _gas = _defaultLevel;
  int _cramps = _defaultLevel;
  int _fullness = _defaultLevel;

  // Stimmung values: preset to the best value; saved only once the user
  // has opened the Stimmung row and seen them ([_moodSeen]).
  int _stress = _defaultLevel;
  int _happiness = _defaultLevel;
  int _energy = _defaultLevel;
  int _focus = _defaultLevel;
  int _bodyFeel = _defaultLevel;
  bool _moodSeen = false;

  /// A mood value as saved: null while the user hasn't opened the row.
  int? _mood(int value) => _moodSeen ? value : null;

  /// The note: optional, null for none.
  String? _notes;

  /// Whether anything differs from the start: a Bauchgefühl or mood value,
  /// the note, or the time (to the minute).
  bool get _dirty =>
      !_saved &&
      !_closing &&
      (_valuesChanged || !isSameMinute(_trackedAt, _startedAt));

  /// A Bauchgefühl or mood value, or the note, differs from the start: what
  /// „Alles gut" would drop (it keeps the chosen time).
  bool get _valuesChanged =>
      _bloating != _defaultLevel ||
      _gas != _defaultLevel ||
      _cramps != _defaultLevel ||
      _fullness != _defaultLevel ||
      _stress != _defaultLevel ||
      _happiness != _defaultLevel ||
      _energy != _defaultLevel ||
      _focus != _defaultLevel ||
      _bodyFeel != _defaultLevel ||
      _notes != null;

  // Entry animation
  late final AnimationController _entryController;
  late final Animation<Offset> _slidersSlide;
  late final Animation<double> _slidersFade;

  /// The tapped „Alles gut" is saving: shows on that button only.
  bool _isSavingAllGood = false;

  /// „Alles gut" is saved and the screen is closing: nothing is left to
  /// discard, and no success page shows during the pop.
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _entryController = AnimationController(
      vsync: this,
      duration: AppConstants.animSlow,
    );
    _slidersSlide = Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _entryController,
            curve: const Interval(0.2, 0.8, curve: Curves.easeOut),
          ),
        );
    _slidersFade = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: const Interval(0.2, 0.7, curve: Curves.easeOut),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Started here, once: reduced motion is only readable from the context.
    // With it the screen is there at once (a zero-length forward).
    if (_entryController.isDismissed) {
      _entryController
        ..duration = ReducedMotion.duration(context, AppConstants.animSlow)
        ..forward();
    }
  }

  @override
  void dispose() {
    _entryController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    final entry = GutFeelingEntry(
      id: const Uuid().v4(),
      trackedAt: _trackedAt,
      bloating: _bloating,
      gas: _gas,
      cramps: _cramps,
      fullness: _fullness,
      stress: _mood(_stress),
      happiness: _mood(_happiness),
      energy: _mood(_energy),
      focus: _mood(_focus),
      bodyFeel: _mood(_bodyFeel),
      notes: _notes,
    );
    final logged = await logGutFeeling(entry, onRetry: _save);
    if (!mounted) return;
    if (!logged) return setState(() => _isSaving = false);
    final offerRelief =
        ref.read(reliefEnabledProvider) &&
        offersRelief(entry, now: DateTime.now());
    setState(() {
      _saved = true;
      _offerRelief = offerRelief;
    });
  }

  /// „Alles gut": saves at the chosen time with every symptom at 1 and no
  /// mood, then closes; the undo SnackBar shows on the screen below. With
  /// values or a note set (the chosen time is kept, no change) it first asks whether to drop them ([confirmDiscard]); a
  /// retry after that ([confirmed]) does not ask again, one after a clean
  /// first tap asks if something was changed since.
  Future<void> _saveAllGood({bool confirmed = false}) => logOneTapAndClose(
    confirmed: confirmed,
    busy: () => _isSaving || _isSavingAllGood,
    dirty: () => !_saved && !_closing && _valuesChanged,
    setSaving: (saving) => setState(() => _isSavingAllGood = saving),
    log: (discarding) => logAllGood(
      _trackedAt,
      onRetry: () => _saveAllGood(confirmed: discarding),
    ),
    onClosing: () => setState(() => _closing = true),
  );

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
        title: "Wie geht's deinem Bauch?",
        showSuccess: _saved && logMoment != null,
        logSuccess: logSuccess(EntryKind.gutFeeling),
        successActions: _offerRelief
            ? [
                BbPillAction(
                  onTap: () => context.pushReplacement(RoutePaths.relief),
                  child: const Text(
                    ReliefCopy.gutFeelingOffer,
                    textAlign: TextAlign.center,
                  ),
                ),
              ]
            : null,
        contentPadding: const EdgeInsets.all(AppConstants.spacingMd),
        contentTransition: (scrolling) => SlideTransition(
          position: _slidersSlide,
          child: FadeTransition(opacity: _slidersFade, child: scrolling),
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DateTimeChips(
              value: _trackedAt,
              onChanged: (dt) => setState(() => _trackedAt = dt),
              // The time is being saved.
              enabled: !_isSaving && !_isSavingAllGood,
            ),
            AppConstants.gap16,
            BbButton(
              key: GutFeelingTrackerScreen.allGoodKey,
              label: 'Alles gut',
              semanticLabel: 'Alles gut, Bauchgefühl eintragen',
              icon: Icons.check_circle_outline,
              isLoading: _isSavingAllGood,
              onPressed: _isSaving ? null : _saveAllGood,
            ),
            AppConstants.gap16,
            BauchgefuehlTab(
              bloating: _bloating,
              gas: _gas,
              cramps: _cramps,
              fullness: _fullness,
              onBloatingChanged: (v) => setState(() => _bloating = v),
              onGasChanged: (v) => setState(() => _gas = v),
              onCrampsChanged: (v) => setState(() => _cramps = v),
              onFullnessChanged: (v) => setState(() => _fullness = v),
            ),
            AppConstants.gap8,
            OptionalRow(
              label: 'Stimmung (optional)',
              onOpened: () => _moodSeen = true,
              child: StimmungTab(
                stress: _stress,
                happiness: _happiness,
                energy: _energy,
                focus: _focus,
                bodyFeel: _bodyFeel,
                onStressChanged: (v) => setState(() => _stress = v),
                onHappinessChanged: (v) => setState(() => _happiness = v),
                onEnergyChanged: (v) => setState(() => _energy = v),
                onFocusChanged: (v) => setState(() => _focus = v),
                onBodyFeelChanged: (v) => setState(() => _bodyFeel = v),
              ),
            ),
            NoteRow(initial: _notes, onChanged: _setNotes),
          ],
        ),
        saveBar: PinnedSaveBar(
          isLoading: _isSaving,
          onPressed: _isSavingAllGood ? null : _save,
        ),
      ),
    );
  }
}
