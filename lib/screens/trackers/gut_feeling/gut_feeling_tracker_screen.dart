import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/gut_feeling_entry.dart';
import '../../../providers/diary_provider.dart';
import '../../../providers/entries_provider.dart';
import '../../../providers/relief_provider.dart';
import '../../../router/navigation_extensions.dart';
import '../../../router/route_names.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../services/relief/relief_content.dart';
import '../../../services/relief/relief_rules.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/gut_feeling_rating.dart';
import '../../../utils/reduced_motion.dart';
import '../../../widgets/buddy/log_success_hero.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/bb_success_overlay.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/optional_row.dart';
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

  // Stimmung values: optional, null until the user sets them
  int? _stress;
  int? _happiness;
  int? _energy;
  int? _focus;
  int? _bodyFeel;

  /// The note: optional, null for none.
  String? _notes;

  /// Whether anything differs from the start: a Bauchgefühl or mood value,
  /// or the time.
  bool get _dirty =>
      !_saved &&
      !_closing &&
      (_bloating != _defaultLevel ||
          _gas != _defaultLevel ||
          _cramps != _defaultLevel ||
          _fullness != _defaultLevel ||
          _stress != null ||
          _happiness != null ||
          _energy != null ||
          _focus != null ||
          _bodyFeel != null ||
          _notes != null ||
          _trackedAt != _startedAt);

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
      stress: _stress,
      happiness: _happiness,
      energy: _energy,
      focus: _focus,
      bodyFeel: _bodyFeel,
      notes: _notes,
    );
    final logged = await logEntry(
      kind: EntryKind.gutFeeling,
      trackedAt: entry.trackedAt,
      sentiment: sentimentForGutFeeling(entry),
      gutFeeling: calculateGutFeelingRating(entry).level,
      save: () => ref.read(entriesProvider.notifier).addGutFeeling(entry),
      onRetry: _save,
    );
    if (!mounted) return;
    if (!logged) return setState(() => _isSaving = false);
    ref.invalidate(diaryEntriesProvider(startOfDay(_trackedAt)));
    final offerRelief =
        ref.read(reliefEnabledProvider) &&
        offersRelief(entry, now: DateTime.now());
    setState(() {
      _saved = true;
      _offerRelief = offerRelief;
    });
  }

  /// „Alles gut": saves at the chosen time with every symptom at 1 and no
  /// mood, then closes; the undo SnackBar shows on the screen below.
  Future<void> _saveAllGood() async {
    if (_isSaving || _isSavingAllGood) return;
    setState(() => _isSavingAllGood = true);
    final logged = await logAllGood(_trackedAt);
    if (!mounted) return;
    if (!logged) return setState(() => _isSavingAllGood = false);
    setState(() => _closing = true);
    context.popOrGoDashboard();
  }

  @override
  Widget build(BuildContext context) {
    final moment = _saved ? logMoment : null;
    if (moment != null) {
      // After a hard day no celebration: calm, without the „!".
      final hardDay = moment.sentiment == LogSentiment.bad;
      return BbSuccessOverlay(
        message: hardDay ? 'Eintrag gespeichert.' : 'Eintrag gespeichert!',
        calm: hardDay,
        // The first flame of the day has more to show: no auto-close.
        autoClose: moment.ignitesDay == null,
        subMessage:
            savedOnPhoneNote ?? 'Ist jetzt in deinem Tagebuch eingetragen.',
        illustration: LogSuccessHero(moment: moment),
        actions: _offerRelief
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
        onDismissed: context.popOrGoDashboard,
      );
    }

    return DiscardGuard(
      dirty: _dirty,
      child: Scaffold(
        backgroundColor: AppTheme.screenBackground,
        appBar: AppBar(
          backgroundColor: AppTheme.screenBackground,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            // Through maybePop so the DiscardGuard can intercept.
            onPressed: () async {
              final didPop = await Navigator.maybePop(context);
              if (!didPop && context.mounted) context.popOrGoDashboard();
            },
          ),
          title: const Text('Wie geht es dir?'),
        ),
        body: Column(
          children: [
            Expanded(
              child: SlideTransition(
                position: _slidersSlide,
                child: FadeTransition(
                  opacity: _slidersFade,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppConstants.spacingMd),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          "Wie geht's deinem Bauch?",
                          style: TextStyle(
                            fontSize: AppTheme.fontSizeTitleLG,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        AppConstants.gap16,
                        DateTimeChips(
                          value: _trackedAt,
                          onChanged: (dt) => setState(() => _trackedAt = dt),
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
                          onBloatingChanged: (v) =>
                              setState(() => _bloating = v),
                          onGasChanged: (v) => setState(() => _gas = v),
                          onCrampsChanged: (v) => setState(() => _cramps = v),
                          onFullnessChanged: (v) =>
                              setState(() => _fullness = v),
                        ),
                        AppConstants.gap8,
                        OptionalRow(
                          label: 'Stimmung (optional)',
                          child: StimmungTab(
                            stress: _stress,
                            happiness: _happiness,
                            energy: _energy,
                            focus: _focus,
                            bodyFeel: _bodyFeel,
                            onStressChanged: (v) => setState(() => _stress = v),
                            onHappinessChanged: (v) =>
                                setState(() => _happiness = v),
                            onEnergyChanged: (v) => setState(() => _energy = v),
                            onFocusChanged: (v) => setState(() => _focus = v),
                            onBodyFeelChanged: (v) =>
                                setState(() => _bodyFeel = v),
                          ),
                        ),
                        NoteRow(
                          initial: _notes,
                          onChanged: (v) => setState(() => _notes = v),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Pinned bottom button: the content ends above it, so nothing
            // sits under it at rest
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppConstants.spacingMd,
                  AppConstants.spacingSm,
                  AppConstants.spacingMd,
                  AppConstants.spacingMd,
                ),
                child: BbButton(
                  label: 'Speichern',
                  isLoading: _isSaving,
                  onPressed: _isSavingAllGood ? null : _save,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
