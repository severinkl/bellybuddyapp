import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../../config/constants.dart';
import '../../../models/gut_feeling_entry.dart';
import '../../../providers/relief_provider.dart';
import '../../../config/app_theme.dart';
import '../../../router/route_names.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../services/relief/relief_content.dart';
import '../../../services/relief/relief_rules.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/reduced_motion.dart';
import '../../../widgets/common/bb_success_overlay.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/pinned_save_bar.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../entry_logger.dart';
import 'widgets/bauchgefuehl_tab.dart';
import 'widgets/stimmung_tab.dart';

class GutFeelingTrackerScreen extends ConsumerStatefulWidget {
  const GutFeelingTrackerScreen({super.key, this.initialDate});

  final DateTime? initialDate;

  /// The title, also what the screen is found by.
  static const title = "Wie geht's dir?";

  /// The one hint at the top: every slider starts at the best value.
  static const hint =
      'Alles steht auf „gut“ – verschieb nur, was heute anders ist.';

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

  // Stimmung values: preset to the best value, always saved.
  int _stress = _defaultLevel;
  int _happiness = _defaultLevel;
  int _energy = _defaultLevel;
  int _focus = _defaultLevel;
  int _bodyFeel = _defaultLevel;

  /// The note: optional, null for none.
  String? _notes;

  /// Whether anything differs from the start: a Bauchgefühl or mood value,
  /// the note, or the time (to the minute).
  bool get _dirty =>
      !_saved &&
      (_bloating != _defaultLevel ||
          _gas != _defaultLevel ||
          _cramps != _defaultLevel ||
          _fullness != _defaultLevel ||
          _stress != _defaultLevel ||
          _happiness != _defaultLevel ||
          _energy != _defaultLevel ||
          _focus != _defaultLevel ||
          _bodyFeel != _defaultLevel ||
          _notes != null ||
          !isSameMinute(_trackedAt, _startedAt));

  // Entry animation
  late final AnimationController _entryController;
  late final Animation<Offset> _slidersSlide;
  late final Animation<double> _slidersFade;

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
      stress: _stress,
      happiness: _happiness,
      energy: _energy,
      focus: _focus,
      bodyFeel: _bodyFeel,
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
        title: GutFeelingTrackerScreen.title,
        appBarActions: [
          // The time in the title bar. Its text grows only so far, so the
          // title beside it keeps some room (it ellipsizes before the pill
          // is squeezed).
          Padding(
            padding: const EdgeInsets.only(right: AppConstants.spacingSm),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: AppConstants.appBarPillMaxTextScale,
              child: DateTimePill(
                value: _trackedAt,
                onChanged: (dt) => setState(() => _trackedAt = dt),
                // The time is being saved.
                enabled: !_isSaving,
              ),
            ),
          ),
        ],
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
            const Text(
              GutFeelingTrackerScreen.hint,
              style: TextStyle(
                fontSize: AppTheme.fontSizeCaptionLG,
                color: AppTheme.mutedForeground,
              ),
            ),
            AppConstants.gap16,
            const _SectionHeading('Bauchgefühl'),
            AppConstants.gap8,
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
            AppConstants.gap16,
            const _SectionHeading('Stimmung'),
            AppConstants.gap8,
            StimmungTab(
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
            AppConstants.gap16,
            OpenNoteField(initial: _notes, onChanged: _setNotes),
          ],
        ),
        saveBar: PinnedSaveBar(isLoading: _isSaving, onPressed: _save),
      ),
    );
  }
}

/// A section's plain heading („Bauchgefühl", „Stimmung"): a header to
/// assistive tech, nothing to tap.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: AppTheme.fontSizeSubtitle,
          fontWeight: FontWeight.w600,
          color: AppTheme.foreground,
        ),
      ),
    );
  }
}
