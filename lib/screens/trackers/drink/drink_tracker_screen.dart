import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../providers/drink_tracker_provider.dart';
import '../../../providers/outbox_provider.dart' show WriteResult;
import '../../../router/route_names.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../utils/success_copy.dart';
import '../../../utils/drink_helpers.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/buddy/log_success_hero.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../entry_logger.dart';
import 'widgets/drink_size_selector.dart';
import 'widgets/drink_time_line.dart';
import 'widgets/drink_today_card.dart';
import 'widgets/last_drink_row.dart';
import 'widgets/quick_drink_grid.dart';

class DrinkTrackerScreen extends ConsumerStatefulWidget {
  const DrinkTrackerScreen({super.key, this.initialTrackedAt});

  final DateTime? initialTrackedAt;

  static const trackerKey = Key('drink_tracker_screen');
  static const summaryKey = Key('drink_summary');
  static const saveHintKey = Key('drink_tracker_save_hint');
  static const saveHint = DrinkSizeSelector.pickAmountHint;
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

  @override
  void initState() {
    super.initState();
    final notifier = ref.read(drinkTrackerProvider.notifier);
    // Reset stale state from previous visit, then reload.
    // Deferred to avoid state change during widget tree construction.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      notifier.reset(trackedAt: widget.initialTrackedAt);
      setState(() {
        _ready = true;
        _startedAt = ref.read(drinkTrackerProvider).trackedAt;
      });
      notifier.loadDrinks();
      notifier.loadDayTotal();
    });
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
      :notes,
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
          notes: s.notes,
        ),
      ),
    );
    // The amount field has focus (the keypad is up): it says why itself.
    final keypadOpen = ref.watch(amountFieldFocusProvider);
    final notifier = ref.read(drinkTrackerProvider.notifier);
    final moment = logMoment;

    // A drink or amount chosen, or another time, is something to lose (a
    // saved one is not).
    return DiscardGuard(
      dirty:
          _ready &&
          !showSuccess &&
          (drink != null ||
              amount != null ||
              notes != null ||
              trackedAt != _startedAt),
      child: TrackerScreenScaffold(
        trackerKey: DrinkTrackerScreen.trackerKey,
        title: 'Was hast du getrunken?',
        showSuccess: showSuccess,
        successMessage: SuccessCopy.headline(false),
        successSubMessage: savedOnPhoneNote ?? SuccessCopy.sub(EntryKind.drink),
        // The first flame of the day has more to show: no auto-close.
        successAutoClose: moment?.ignitesDay == null,
        successIllustration: moment == null
            ? null
            : LogSuccessHero(moment: moment),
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
            : Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: AppConstants.paddingLg,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const DrinkTimeLine(),
                          AppConstants.gap12,
                          const DrinkTodayCard(),
                          AppConstants.gap12,
                          if (hasLast && drink == null) ...[
                            LastDrinkRow(onSave: () => _log(notifier.saveLast)),
                            AppConstants.gap12,
                          ],
                          const QuickDrinkGrid(),
                          AppConstants.gap12,
                          const DrinkSizeSelector(),
                          // A note goes with the chosen drink; „Wie zuletzt"
                          // saves without one.
                          if (drink != null) ...[
                            AppConstants.gap12,
                            NoteRow(
                              initial: notes,
                              onChanged: notifier.setNotes,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // Fixed bottom save button while a drink is chosen, set apart
                  // from the content scrolling above it (also with the
                  // keyboard open). selectedAmount is set only for a valid
                  // amount (1 to 3000 ml).
                  if (drink != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppConstants.spacingLg,
                        AppConstants.spacingMd,
                        AppConstants.spacingLg,
                        AppConstants.spacingLg,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            DrinkHelpers.summaryLine(drink, amount),
                            key: DrinkTrackerScreen.summaryKey,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: AppTheme.fontSizeTitle,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.foreground,
                            ),
                          ),
                          AppConstants.gap8,
                          // Not over the keypad: the field says it there.
                          if (amount == null && !keypadOpen) ...[
                            const Text(
                              DrinkTrackerScreen.saveHint,
                              key: DrinkTrackerScreen.saveHintKey,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: AppTheme.fontSizeBody,
                                color: AppTheme.mutedForeground,
                              ),
                            ),
                            AppConstants.gap8,
                          ],
                          BbButton(
                            tapKey: DrinkTrackerScreen.saveKey,
                            label: 'Speichern',
                            semanticHint: amount == null
                                ? DrinkTrackerScreen.saveHint
                                : null,
                            isLoading: isSaving,
                            onPressed: amount == null
                                ? null
                                : () => _log(notifier.save),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  /// Logs a drink through [save] (the chosen drink, or „Wie zuletzt") at
  /// the chosen time.
  Future<void> _log(Future<WriteResult?> Function() save) => logEntry(
    kind: EntryKind.drink,
    trackedAt: ref.read(drinkTrackerProvider).trackedAt,
    save: save,
    // A save is a no-op without a drink and amount; only a stored entry
    // (shown as success) is a log the Buddy reacts to.
    stored: () => ref.read(drinkTrackerProvider).showSuccess,
    onRetry: () => _log(save),
  );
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
