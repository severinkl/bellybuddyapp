import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/chat/chat_card.dart';
import '../../../providers/drink_tracker_provider.dart';
import '../../../providers/outbox_provider.dart' show WriteResult;
import '../../../router/route_names.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/drink_helpers.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/pinned_save_bar.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../entry_logger.dart';
import '../tracker_proposal.dart';
import 'widgets/drink_size_selector.dart';
import 'widgets/drink_today_card.dart';
import 'widgets/last_drink_row.dart';
import 'widgets/quick_drink_grid.dart';

class DrinkTrackerScreen extends ConsumerStatefulWidget {
  const DrinkTrackerScreen({super.key, this.initialTrackedAt, this.proposal});

  final DateTime? initialTrackedAt;

  /// A Belly Buddy chat proposal to start from (its time, and its drink
  /// and amount once the drinks are loaded, if the drink is among them);
  /// told the saved entry's id.
  final TrackerProposal<DrinkProposal>? proposal;

  static const trackerKey = Key('drink_tracker_screen');
  static const summaryKey = Key('drink_summary');
  static const saveHintKey = Key('drink_tracker_save_hint');
  static const saveKey = Key('drink_save');
  static const loadErrorKey = Key('drink_load_error');
  static const loadRetryKey = Key('drink_load_retry');

  @override
  ConsumerState<DrinkTrackerScreen> createState() => _DrinkTrackerScreenState();
}

class _DrinkTrackerScreenState extends ConsumerState<DrinkTrackerScreen>
    with EntryLogger {
  /// False until the post-frame reset: the provider outlives the screen, so
  /// the first frame would build the previous visit's state (an open,
  /// autofocused search among it).
  bool _ready = false;

  /// The time the screen started with; another one is a change to lose.
  DateTime? _startedAt;

  /// Whether [trackedAt] is the start's time, to the minute.
  bool _sameMinuteAsStart(DateTime trackedAt) {
    final started = _startedAt;
    return started != null && isSameMinute(trackedAt, started);
  }

  /// The drink and amount the form started with (a proposal's); another
  /// choice is a change to lose.
  String? _startDrinkId;
  int? _startAmount;

  /// The „Andere Menge" field's focus ([DrinkSizeSelector.focusNode]).
  final _amountFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    final notifier = ref.read(drinkTrackerProvider.notifier);
    // Reset stale state from previous visit, then reload.
    // Deferred to avoid state change during widget tree construction.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final proposal = widget.proposal?.proposal;
      notifier.reset(trackedAt: proposal?.trackedAt ?? widget.initialTrackedAt);
      setState(() {
        _ready = true;
        _startedAt = ref.read(drinkTrackerProvider).trackedAt;
      });
      notifier.loadDrinks().then((_) {
        if (!mounted || proposal == null) return;
        notifier.choose(
          proposal.drinkId,
          proposal.amountMl,
          newDrinkName: proposal.isNew ? proposal.drinkName : null,
        );
        final chosen = ref.read(drinkTrackerProvider);
        setState(() {
          _startDrinkId = chosen.selectedDrink?.id;
          _startAmount = chosen.selectedAmount;
        });
      });
      notifier.loadDayTotal();
    });
  }

  @override
  void dispose() {
    _amountFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Only what this build shows: typing elsewhere does not rebuild it.
    final (
      :drink,
      :amount,
      :hasLast,
      :isLoading,
      :loadFailed,
      :isSaving,
      :showSuccess,
      :trackedAt,
      :hasNotes,
    ) = ref.watch(
      drinkTrackerProvider.select(
        (s) => (
          drink: s.selectedDrink,
          amount: s.selectedAmount,
          hasLast: s.lastDrink != null,
          isLoading: s.isLoading,
          loadFailed: s.loadFailed,
          isSaving: s.isSaving,
          showSuccess: s.showSuccess,
          trackedAt: s.trackedAt,
          // Whether there is a note, not its text: typing does not rebuild.
          hasNotes: s.notes != null,
        ),
      ),
    );
    final notifier = ref.read(drinkTrackerProvider.notifier);

    // A drink or amount chosen, or another time, is something to lose (a
    // saved one is not).
    return DiscardGuard(
      dirty:
          _ready &&
          !showSuccess &&
          (drink?.id != _startDrinkId ||
              amount != _startAmount ||
              hasNotes ||
              !_sameMinuteAsStart(trackedAt)),
      child: TrackerScreenScaffold(
        trackerKey: DrinkTrackerScreen.trackerKey,
        title: 'Was hast du getrunken?',
        showSuccess: showSuccess,
        logSuccess: logSuccess(EntryKind.drink),
        // Closes with true: the opener knows a drink was saved (the meal
        // success screen then closes as well).
        onSuccessDismissed: () => context.canPop()
            ? context.pop(true)
            : context.go(RoutePaths.dashboard),
        body: !_ready || isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.primary),
              )
            : loadFailed
            ? _LoadError(onRetry: notifier.retryLoad)
            : null,
        content: !_ready || isLoading || loadFailed
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DateTimePill(
                    value: trackedAt,
                    onChanged: notifier.setTrackedAt,
                  ),
                  AppConstants.gap16,
                  const DrinkTodayCard(),
                  AppConstants.gap12,
                  if (hasLast && drink == null) ...[
                    LastDrinkRow(
                      onSave: () => _log(() => notifier.saveLast(id: _entryId)),
                    ),
                    AppConstants.gap12,
                  ],
                  const QuickDrinkGrid(),
                  AppConstants.gap12,
                  DrinkSizeSelector(focusNode: _amountFocus),
                  // A note goes with the chosen drink; „Wie zuletzt"
                  // saves without one.
                  if (drink != null) ...[
                    AppConstants.gap12,
                    NoteRow(
                      initial: ref.read(drinkTrackerProvider).notes,
                      onChanged: notifier.setNotes,
                    ),
                  ],
                ],
              ),
        // Fixed bottom save button while a drink is chosen, set apart
        // from the content scrolling above it (also with the
        // keyboard open). selectedAmount is set only for a valid
        // amount (1 to 3000 ml). The amount field has focus (the keypad is
        // up): it says why itself, the hint line is not shown over it.
        saveBar: drink == null
            ? null
            : ListenableBuilder(
                listenable: _amountFocus,
                builder: (context, _) => PinnedSaveBar(
                  header: Text(
                    DrinkHelpers.summaryLine(drink, amount),
                    key: DrinkTrackerScreen.summaryKey,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeTitle,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.foreground,
                    ),
                  ),
                  hint: amount == null
                      ? DrinkSizeSelector.pickAmountHint
                      : null,
                  hintKey: DrinkTrackerScreen.saveHintKey,
                  hintVisible: !_amountFocus.hasFocus,
                  tapKey: DrinkTrackerScreen.saveKey,
                  isLoading: isSaving,
                  onPressed: amount == null
                      ? null
                      : () => _log(() => notifier.save(id: _entryId)),
                ),
              ),
      ),
    );
  }

  /// The id a chat proposal's drink is saved under (none: a new one).
  String? get _entryId => widget.proposal?.entryId;

  /// Logs a drink through [save] (the chosen drink, or „Wie zuletzt") at
  /// the chosen time.
  Future<void> _log(Future<WriteResult?> Function() save) async {
    final logged = await logEntry(
      kind: EntryKind.drink,
      trackedAt: ref.read(drinkTrackerProvider).trackedAt,
      save: save,
      // A save is a no-op without a drink and amount; only a stored entry
      // (shown as success) is a log the Buddy reacts to.
      stored: () => ref.read(drinkTrackerProvider).showSuccess,
      onRetry: () => _log(save),
    );
    // Closed meanwhile: a chat card's entry settles through its lookup.
    if (!logged || !mounted) return;
    final savedId = ref.read(drinkTrackerProvider.notifier).savedEntryId;
    if (savedId != null) widget.proposal?.onSaved(savedId);
  }
}

/// Shown when the drinks could not be loaded.
class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      key: DrinkTrackerScreen.loadErrorKey,
      child: Padding(
        padding: AppConstants.paddingLg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ErrorCopy.loadFailed('Deine Getränke', plural: true),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeBody,
                color: AppTheme.mutedForeground,
              ),
            ),
            AppConstants.gap8,
            TextButton(
              key: DrinkTrackerScreen.loadRetryKey,
              onPressed: onRetry,
              child: const Text(ErrorCopy.retry),
            ),
          ],
        ),
      ),
    );
  }
}
