import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/meal_entry.dart';
import '../../../models/meal_prefill.dart';
import '../../../models/user_recipe.dart';
import '../../../providers/entries_provider.dart';
import '../../../providers/ingredient_autocomplete_provider.dart';
import '../../../providers/ingredient_suggestion_provider.dart';
import '../../../providers/meal_draft_provider.dart';
import '../../../providers/meal_tracker_provider.dart';
import '../../../providers/diary_provider.dart';
import '../../../providers/user_recipes_provider.dart';
import '../../../router/navigation_extensions.dart';
import '../../../router/route_names.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../services/meals/recent_meals.dart';
import '../../../services/user_recipe_service.dart';
import '../../../utils/success_copy.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/logger.dart';
import '../../../utils/meal_helpers.dart';
import '../../../services/outbox/entry_writer.dart' show WriteResult;
import '../../../utils/save_helper.dart';
import '../../../widgets/buddy/log_success_hero.dart';
import '../../../widgets/common/bb_success_overlay.dart' show BbPillAction;
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/editable_app_bar_title.dart';
import '../../../widgets/common/flagged_ingredients_line.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../../../widgets/common/ingredient_search.dart';
import '../../../widgets/common/undo_snack.dart';
import '../entry_logger.dart';
import 'widgets/meal_image_section.dart';
import 'widgets/meal_title_sheet.dart';
import 'widgets/product_finder_sheet.dart';
import 'widgets/recent_meals_section.dart';
import 'widgets/recipe_selector_sheet.dart';
import '../../../utils/settled_value.dart';

const _log = AppLogger('MealTrackerScreen');

class MealTrackerScreen extends ConsumerStatefulWidget {
  const MealTrackerScreen({
    super.key,
    this.mealId,
    this.initial,
    this.initialDate,
    this.initialRecipe,
    this.draft,
    this.repeatOf,
    this.repeatMealId,
  });

  /// When non-null, the screen renders in edit mode for the meal with this ID.
  final String? mealId;

  /// Directly-provided meal for edit mode. Preferred over looking up via
  /// [mealId]: the detail-sheet navigation passes the already-loaded
  /// `MealEntry` as GoRouter `extra`, avoiding a provider lookup that would
  /// miss because the diary uses `diaryEntriesProvider`, not `entriesProvider`.
  final MealEntry? initial;

  /// When non-null and in create mode, pre-fills the tracked-at date to this
  /// day at the current wall-clock time. Passed by the bottom-nav `+` button
  /// when the user triggers the tracker from the diary tab. Ignored in edit
  /// mode (the meal's stored trackedAt wins).
  final DateTime? initialDate;

  /// When non-null and in create mode, pre-fills the tracker with this
  /// recipe's title, ingredients, and imageUrl. Passed by RecipeDetailScreen
  /// via GoRouter extra. Ignored in edit mode.
  final MealPrefill? initialRecipe;

  /// When non-null and in create mode, restores this kept draft (Home's
  /// draft row). It is not analysed again on its own; saving or discarding
  /// the meal removes the draft.
  final MealTrackerState? draft;

  /// When non-null, a new meal filled with this diary meal's title and
  /// ingredients (no photo), at now: the diary sheet's „Nochmal eintragen".
  final MealEntry? repeatOf;

  /// The meal to log again when [repeatOf] is absent (a deep link): looked
  /// up in [entriesProvider]; a new empty meal when it is not there.
  final String? repeatMealId;

  static const appBarTitle = 'Was hast du gegessen?';
  static const drinkTrackerButtonKey = Key('drink_tracker_button');
  static const mealTrackerTitleKey = Key('meal_tracker_title');
  static const productButtonKey = Key('meal_tracker_product_button');
  static const mealEditSaveKey = Key('meal_tracker_save_button');
  static const saveHintKey = Key('meal_tracker_save_hint');
  static const analysisNoteKey = Key('meal_tracker_analysis_note');
  static const analysisRetryKey = Key('meal_tracker_analysis_retry');
  static const offlineDraftKey = Key('meal_tracker_offline_draft');
  static const saveHint =
      'Füg mindestens eine Zutat hinzu, dann kannst du speichern.';

  @override
  ConsumerState<MealTrackerScreen> createState() => _MealTrackerScreenState();
}

class _MealTrackerScreenState extends ConsumerState<MealTrackerScreen>
    with EntryLogger {
  bool _mealNotFound = false;
  bool _savedAsRecipe = false;
  bool _savingAsRecipe = false;

  /// The „Zuletzt gegessen" meal whose „Nochmal" is saving.
  RecentMeal? _repeating;

  /// „Nochmal" is saved and the screen is closing: nothing is left to
  /// discard.
  bool _closing = false;

  /// Renews the note row once the meal is seeded, repeated or restored: its
  /// note arrives after the first frame.
  int _noteGen = 0;

  @override
  void initState() {
    super.initState();
    assert(
      widget.initial == null ||
          widget.mealId == null ||
          widget.initial!.id == widget.mealId,
      'initial.id must match mealId when both are provided',
    );
    // Deferred to a post-frame callback: Riverpod explicitly rejects provider
    // state changes during widget life-cycles (initState / build / dispose /
    // didChangeDependencies). The cost is a 1-frame flash of the default
    // ("Neue Mahlzeit" + empty ingredients) before the seeded data paints.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _init();
      setState(() => _noteGen++);
    });
  }

  void _init() {
    ref.read(userRecipesProvider.notifier).fetch();
    final notifier = ref.read(mealTrackerProvider.notifier);
    if (widget.mealId == null) {
      notifier.reset();
      if (widget.initialDate != null) {
        notifier.setTrackedAt(buildTrackedAt(widget.initialDate));
      }
      if (widget.initialRecipe != null) {
        notifier.prefillFromRecipe(widget.initialRecipe!);
      }
      if (widget.draft != null) notifier.restoreDraft(widget.draft!);
      final repeat = _repeatMeal;
      if (repeat != null) {
        notifier.prefillFromRecent(RecentMeal.of(repeat));
        _prefill = MealPrefill(
          title: repeat.title,
          ingredients: repeat.ingredients,
        );
      }
      return;
    }
    // Prefer the meal handed to us via GoRouter `extra`; fall back to the
    // entriesProvider lookup for deep-link cold-starts where extra is absent.
    final meal = widget.initial ?? _lookupMeal(widget.mealId!);
    if (meal == null) {
      notifier.reset();
      setState(() => _mealNotFound = true);
      return;
    }
    notifier.seed(meal);
  }

  /// The diary meal to log again, if this is „Nochmal eintragen".
  MealEntry? get _repeatMeal =>
      widget.repeatOf ??
      (widget.repeatMealId == null ? null : _lookupMeal(widget.repeatMealId!));

  /// What the meal started with when it came from a recipe or a diary meal
  /// to log again; left unchanged it has nothing to lose.
  MealPrefill? _prefill;

  /// Looks up a meal by id in the currently loaded [entriesProvider] state.
  /// Returns `null` if no matching meal is present.
  MealEntry? _lookupMeal(String id) {
    final entries = ref.read(entriesProvider);
    return entries.meals.where((m) => m.id == id).firstOrNull;
  }

  Future<void> _save() async {
    await flushFocusBeforeSave();
    if (!mounted) return;
    final notifier = ref.read(mealTrackerProvider.notifier);
    final state = ref.read(mealTrackerProvider);

    // Edit mode with no changes → silent pop. Avoids a pointless network
    // round-trip and keeps the UX honest.
    if (widget.mealId != null && !state.isDirty) {
      if (mounted) context.popOrGoDashboard();
      return;
    }

    // If the user never named the meal, interrupt save with a prompt so the
    // entry is identifiable in the diary. Dismissing the sheet cancels save
    // entirely; "Ohne Namen speichern" proceeds with the default title.
    if (state.title.trim() == kDefaultMealTitle) {
      final outcome = await showMealTitleSheet(
        context,
        suggestion: suggestedMealTitle(state.ingredients),
      );
      if (!mounted) return;
      switch (outcome) {
        case null:
          return; // dismissed — abort save
        case MealTitleEntered(title: final t):
          notifier.setTitle(t);
        case MealTitleSkipped():
          // fall through with the default title already in state
          break;
      }
    }

    // A new log (not an edit): the Buddy reacts on the success screen and
    // the dashboard picks the event up. A failure leaves the user on the
    // form.
    if (widget.mealId == null) {
      await logEntry(
        kind: EntryKind.meal,
        trackedAt: ref.read(mealTrackerProvider).trackedAt,
        save: () async {
          final result = await notifier.save();
          // Sent or waiting in the outbox: the draft it came from is done.
          await _discardOwnDraft();
          return result;
        },
        onRetry: _save,
      );
      return;
    }
    // Edit mode: pop only on success — saveWithFeedback already surfaced the
    // error SnackBar on failure, and keeping the screen lets the user retry.
    final futureError = futureTimeError(
      ref.read(mealTrackerProvider).trackedAt,
      DateTime.now(),
    );
    if (futureError != null) return showErrorSnack(context, futureError);
    // The screen below shows the note: this one is closing.
    final messenger = ScaffoldMessenger.of(context);
    WriteResult? result;
    final ok = await saveWithFeedback(context, () async {
      result = await notifier.save();
    }, onRetry: _save);
    if (!ok) return;
    showEditSaved(messenger, result!);
    if (mounted) context.popOrGoDashboard();
  }

  /// Keeps the new meal as the draft (replacing the one before); a failure
  /// says so and stays. True when it was kept.
  Future<bool> _keepDraft() async {
    final kept = await ref
        .read(mealDraftProvider.notifier)
        .keep(ref.read(mealTrackerProvider));
    if (!kept && mounted) {
      showErrorSnack(context, ErrorCopy.actionFailed('Speichern'));
    }
    return kept;
  }

  /// Removes the draft this meal was restored from, if it was.
  Future<void> _discardOwnDraft() async {
    if (widget.draft != null) {
      await ref.read(mealDraftProvider.notifier).discard();
    }
  }

  /// A new meal with a photo or ingredients may be kept as a draft, where
  /// the device has a place for it.
  bool _offersDraft(MealTrackerState state) =>
      widget.mealId == null &&
      ref.watch(mealDraftStoreProvider).currentValue != null &&
      (state.imageBytes != null ||
          state.imageUrl != null ||
          state.ingredients.isNotEmpty);

  bool _canSave(MealTrackerState state) {
    if (state.isAnalyzing || state.isSaving) return false;
    if (state.ingredients.isEmpty) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(mealTrackerProvider.select((s) => s.analysisNotice), (
      _,
      notice,
    ) {
      if (notice == null) return;
      ref.read(mealTrackerProvider.notifier).consumeAnalysisNotice();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(notice)));
    });
    if (_mealNotFound) {
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => context.popOrGoDashboard(),
          ),
          title: const Text('Mahlzeit'),
        ),
        body: const Center(
          child: Text(
            'Mahlzeit nicht gefunden',
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              color: AppTheme.mutedForeground,
            ),
          ),
        ),
      );
    }

    final state = ref.watch(mealTrackerProvider);
    final moment = logMoment;
    // A meal started from a recipe (or a diary meal to log again) and left
    // unchanged has nothing to lose; nor has one closing after „Nochmal".
    final prefill = widget.initialRecipe ?? _prefill;
    final dirty =
        !_closing &&
        state.hasUnsavedChanges &&
        !(prefill != null && state.matchesRecipe(prefill));

    final offersDraft = _offersDraft(state);

    return DiscardGuard(
      dirty: dirty,
      onKeepDraft: offersDraft ? _keepDraft : null,
      onDiscard: _discardOwnDraft,
      child: TrackerScreenScaffold(
        title: MealTrackerScreen.appBarTitle,
        showSuccess: state.showSuccess,
        successMessage: SuccessCopy.headline(false),
        successSubMessage: savedOnPhoneNote ?? SuccessCopy.sub(EntryKind.meal),
        successIllustration: moment == null
            ? null
            : LogSuccessHero(moment: moment, foodImageBytes: state.imageBytes),
        successActions: [
          ?_flaggedIngredients(state.savedMealId),
          BbPillAction(
            shrinkWrap: true,
            onTap: () => _logDrinkAfterMeal(state.trackedAt),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.water_drop,
                  size: AppConstants.iconSizeSm,
                  color: AppTheme.foreground,
                ),
                SizedBox(width: AppConstants.spacingSm),
                Text('Trinken eintragen'),
              ],
            ),
          ),
        ],
        // A meal that waits on the phone is no recipe to save yet.
        successBottomCallout: state.showSuccess && !queued
            ? _buildSaveAsRecipeBottom(state)
            : null,
        onSuccessDismissed: _dismissSuccess,
        body: _buildBody(state, offersDraft: offersDraft),
      ),
    );
  }

  /// The quiet line naming the just-saved meal's flagged ingredients, once
  /// they arrive; nothing before (no spinner, no placeholder).
  Widget? _flaggedIngredients(String? mealId) {
    if (mealId == null) return null;
    final groups = ref.watch(mealSuggestionGroupsProvider(mealId));
    if (groups.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingSm),
      child: FlaggedIngredientsLine(
        names: [for (final g in groups) g.ingredientName],
        onOpen: () => context.push(RoutePaths.ingredientSuggestions),
        centered: true,
      ),
    );
  }

  /// Leaves the success screen: to Home after a meal from a recipe,
  /// otherwise back where the meal was started.
  void _dismissSuccess() {
    if (widget.initialRecipe != null) {
      context.go(RoutePaths.dashboard);
    } else {
      context.popOrGoDashboard();
    }
  }

  /// „Trinken eintragen" on the success screen. Once the drink is saved
  /// (the drink tracker closes with true), the meal's success screen is
  /// done too, so the user lands where they came from.
  Future<void> _logDrinkAfterMeal(DateTime trackedAt) async {
    final saved = await context.push<bool>(
      RoutePaths.drinkTracker,
      extra: trackedAt,
    );
    if (saved == true && mounted) _dismissSuccess();
  }

  /// Watches userRecipesProvider so the UI rebuilds if the recipe list
  /// arrives after first paint, then delegates to [hasMatchingUserRecipe].
  bool _hasMatchingRecipe(String title) =>
      hasMatchingUserRecipe(title, ref.watch(userRecipesProvider).value);

  Widget _buildSaveAsRecipeBottom(MealTrackerState state) {
    final saved = _savedAsRecipe || _hasMatchingRecipe(state.title);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!saved) ...[
            const Text(
              'Speichere diese Mahlzeit als Rezept, um sie später schneller wieder einzutragen.',
              style: TextStyle(
                fontSize: AppTheme.fontSizeCaption,
                color: AppTheme.mutedForeground,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
            ),
            AppConstants.gap8,
          ],
          BbButton(
            label: saved ? 'Als Rezept gespeichert' : 'Als Rezept speichern',
            icon: saved ? Icons.check : Icons.bookmark_add_outlined,
            isLoading: _savingAsRecipe,
            onSuccessScreen: true,
            onPressed: saved ? null : () => _saveAsRecipe(state),
          ),
        ],
      ),
    );
  }

  Future<void> _saveAsRecipe(MealTrackerState state) async {
    if (_savedAsRecipe || _savingAsRecipe) return;
    setState(() => _savingAsRecipe = true);
    try {
      await ref
          .read(userRecipesProvider.notifier)
          .create(
            title: state.title,
            ingredients: state.ingredients,
            imageUrl: state.savedImageUrl,
          );
      if (!mounted) return;
      setState(() {
        _savedAsRecipe = true;
        _savingAsRecipe = false;
      });
    } on DuplicateRecipeTitleException {
      if (!mounted) return;
      // Pre-detection in _hasMatchingRecipe usually disables the button
      // before the user gets here — this branch handles the race where
      // a duplicate is created from another device or session.
      setState(() {
        _savedAsRecipe = true;
        _savingAsRecipe = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Du hast bereits ein Rezept mit diesem Titel.'),
        ),
      );
    } catch (e, st) {
      _log.error('save as recipe failed', e, st);
      if (!mounted) return;
      setState(() => _savingAsRecipe = false);
      showErrorSnack(context, ErrorCopy.actionFailed('Speichern'));
    }
  }

  Widget _buildBody(MealTrackerState state, {required bool offersDraft}) {
    final notifier = ref.read(mealTrackerProvider.notifier);

    final content = SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacingLg,
        vertical: AppConstants.spacingMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DateTimeChips(
            value: state.trackedAt,
            onChanged: notifier.setTrackedAt,
          ),
          AppConstants.gap16,
          if (widget.mealId == null) _buildRecentMeals(state),
          Consumer(
            builder: (_, ref, _) {
              // Scoped Consumer so userRecipesProvider's load → data
              // transition only rebuilds the image section, not the whole
              // screen. Previously the AppBar button had the same isolation
              // via its own Consumer.
              final hasRecipes =
                  ref.watch(userRecipesProvider).value?.isNotEmpty ?? false;
              return MealImageSection(
                imageBytes: state.imageBytes,
                initialImageUrl: state.imageUrl,
                isAnalyzing: state.isAnalyzing,
                enabled: !state.isSaving && _repeating == null,
                barcodeKey: MealTrackerScreen.productButtonKey,
                onScanBarcode: _openProductFinder,
                onImagePicked: (bytes, name) async {
                  notifier.setImage(bytes, name);
                  await notifier.analyzeImage(bytes, name);
                },
                onClearImage: notifier.clearImage,
                onPickRecipe: hasRecipes ? _openRecipeSelector : null,
              );
            },
          ),
          if (state.analysisOutcome != AnalysisOutcome.none) ...[
            AppConstants.gap8,
            // Offline, a new meal without ingredients cannot be saved (nor
            // queued): it is kept as a draft instead.
            if (state.analysisOutcome == AnalysisOutcome.offline &&
                offersDraft &&
                state.ingredients.isEmpty)
              _OfflineDraftNote(onKeepDraft: _keepDraftAndLeave)
            else
              _AnalysisOutcomeNote(
                outcome: state.analysisOutcome,
                onRetry: notifier.retryAnalysis,
              ),
          ],
          AppConstants.gap16,
          EditableAppBarTitle(
            key: MealTrackerScreen.mealTrackerTitleKey,
            initialTitle: state.title == kDefaultMealTitle ? '' : state.title,
            placeholder: kDefaultMealTitle,
            onChanged: (v) =>
                notifier.setTitle(v.isEmpty ? kDefaultMealTitle : v),
          ),
          AppConstants.gap16,
          Consumer(
            builder: (context, ref, _) {
              final ingredients = ref.watch(mealTrackerProvider).ingredients;
              final autocomplete = ref.watch(ingredientAutocompleteProvider);
              final autocompleteNotifier = ref.read(
                ingredientAutocompleteProvider.notifier,
              );
              final trackerNotifier = ref.read(mealTrackerProvider.notifier);
              return IngredientSearch(
                ingredients: ingredients,
                suggestions: autocomplete.suggestions,
                onSearch: autocompleteNotifier.searchIngredients,
                searchError: autocomplete.searchError != null,
                onAdd: trackerNotifier.addIngredient,
                onRemove: trackerNotifier.removeIngredient,
                onDeleteIngredient: autocompleteNotifier.deleteUserIngredient,
              );
            },
          ),
          AppConstants.gap8,
          // Keyed by [_noteGen]: a seeded, repeated or restored meal brings
          // its note after the first frame.
          NoteRow(
            key: ValueKey(_noteGen),
            initial: state.notes,
            onChanged: notifier.setNotes,
          ),
          AppConstants.gap8,
          // "Trinken eintragen" button
          OutlinedButton.icon(
            key: MealTrackerScreen.drinkTrackerButtonKey,
            onPressed: () =>
                context.push(RoutePaths.drinkTracker, extra: state.trackedAt),
            icon: const Icon(Icons.water_drop_outlined),
            label: const Text('Trinken eintragen'),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.infoText,
              side: const BorderSide(color: AppTheme.info),
            ),
          ),
        ],
      ),
    );
    final saveHintShown =
        !_canSave(state) && !state.isAnalyzing && !state.isSaving;
    final pinned = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saveHintShown) ...[
          const Text(
            MealTrackerScreen.saveHint,
            key: MealTrackerScreen.saveHintKey,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              color: AppTheme.mutedForeground,
            ),
          ),
          AppConstants.gap8,
        ],
        BbButton(
          key: MealTrackerScreen.mealEditSaveKey,
          label: 'Speichern',
          semanticHint: saveHintShown ? MealTrackerScreen.saveHint : null,
          isLoading: state.isSaving,
          onPressed: _canSave(state) && _repeating == null ? _save : null,
        ),
      ],
    );
    // The save button is pinned: the content ends above it.
    return Column(
      children: [
        Expanded(child: content),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppConstants.spacingLg,
              AppConstants.spacingSm,
              AppConstants.spacingLg,
              AppConstants.spacingMd,
            ),
            child: pinned,
          ),
        ),
      ],
    );
  }

  /// „Zuletzt gegessen", hidden while it loads, when empty or when it
  /// could not be loaded (it is a shortcut, the form works without it).
  Widget _buildRecentMeals(MealTrackerState state) {
    final meals = ref.watch(recentMealsProvider).value ?? const [];
    if (meals.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppConstants.spacingMd),
      child: RecentMealsSection(
        meals: meals,
        saving: _repeating,
        enabled: !state.isSaving && !state.isAnalyzing && !_closing,
        onFill: ref.read(mealTrackerProvider.notifier).prefillFromRecent,
        onRepeat: _repeat,
      ),
    );
  }

  /// „Nochmal": logs [meal] again at the chosen time (the time chips'
  /// value, by default now; title and ingredients, no photo),
  /// like any new meal ([logEntry]: future-time check, Buddy event,
  /// outbox), then closes without the success screen; the screen below
  /// shows „${title} eingetragen." with „Rückgängig", which deletes it.
  Future<void> _repeat(RecentMeal meal) async {
    if (!mounted || _repeating != null || _closing) return;
    if (ref.read(mealTrackerProvider).isSaving) return;
    setState(() => _repeating = meal);
    final notifier = ref.read(mealTrackerProvider.notifier);
    final entries = ref.read(entriesProvider.notifier);
    final container = ProviderScope.containerOf(context);
    final at = ref.read(mealTrackerProvider).trackedAt;
    String? id;
    final logged = await logEntry(
      kind: EntryKind.meal,
      trackedAt: at,
      save: () async {
        final saved = await notifier.saveRecent(meal, at);
        id = saved.id;
        return saved.result;
      },
      onRetry: () => _repeat(meal),
    );
    if (!mounted) return;
    final savedId = id;
    if (!logged || savedId == null) return setState(() => _repeating = null);
    // Kept now: the tracker is gone when „Rückgängig" fails, the messenger
    // (the app's) is not.
    final messenger = ScaffoldMessenger.of(context);
    final day = startOfDay(at);
    showUndoSnack(
      context,
      message: savedOnPhoneNote ?? '${meal.title} eingetragen.',
      onUndo: () async {
        try {
          await entries.deleteMeal(savedId);
          container.invalidate(diaryEntriesProvider(day));
        } catch (e, st) {
          _log.error('undo of „Nochmal" failed', e, st);
          showErrorSnackOn(
            messenger,
            ErrorCopy.actionFailed('Das Rückgängigmachen'),
          );
        }
      },
    );
    setState(() => _closing = true);
    context.popOrGoDashboard();
  }

  Future<void> _keepDraftAndLeave() async {
    if (await _keepDraft() && mounted) context.popOrGoDashboard();
  }

  Future<void> _openProductFinder() async {
    final product = await showProductFinderSheet(context);
    if (product == null || !mounted) return;
    ref.read(mealTrackerProvider.notifier).applyProduct(product);
  }

  Future<void> _openRecipeSelector() async {
    final recipe = await showRecipeSelectorSheet(context);
    if (recipe == null || !mounted) return;
    ref
        .read(mealTrackerProvider.notifier)
        .prefillFromRecipe(MealPrefill.ofUserRecipe(recipe));
  }
}

/// Says why the photo did not fill the ingredients; a failed analysis offers
/// to run it again.
class _AnalysisOutcomeNote extends StatelessWidget {
  const _AnalysisOutcomeNote({required this.outcome, required this.onRetry});

  final AnalysisOutcome outcome;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    // Offline where no draft can be kept: a failure like any other.
    final failed =
        outcome == AnalysisOutcome.failed || outcome == AnalysisOutcome.offline;
    return Column(
      key: MealTrackerScreen.analysisNoteKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          failed
              ? 'Die Analyse hat gerade nicht geklappt.'
              : 'Auf dem Foto hab ich nichts erkannt. '
                    'Trag die Zutaten bitte selbst ein.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.mutedForeground,
          ),
        ),
        if (failed)
          TextButton(
            key: MealTrackerScreen.analysisRetryKey,
            onPressed: onRetry,
            child: const Text(ErrorCopy.retry),
          ),
      ],
    );
  }
}

/// Offline, a new meal with a photo and no ingredients: it waits as a draft
/// ([ErrorCopy.offlineMealDraft]).
class _OfflineDraftNote extends StatelessWidget {
  const _OfflineDraftNote({required this.onKeepDraft});

  final VoidCallback onKeepDraft;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: MealTrackerScreen.analysisNoteKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          ErrorCopy.offlineMealDraft,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.mutedForeground,
          ),
        ),
        TextButton(
          key: MealTrackerScreen.offlineDraftKey,
          onPressed: onKeepDraft,
          child: const Text(keepDraftLabel),
        ),
      ],
    );
  }
}

/// True iff [recipes] contains a recipe whose title matches [title] after
/// trimming + lowercasing. Returns false for empty/whitespace titles or
/// when [recipes] is still loading (null). Pure helper for unit testing —
/// the screen's `_hasMatchingRecipe` watches the provider then delegates here.
bool hasMatchingUserRecipe(String title, List<UserRecipe>? recipes) {
  final normalized = title.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  if (recipes == null) return false;
  return recipes.any((r) => r.title.trim().toLowerCase() == normalized);
}
