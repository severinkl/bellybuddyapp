import 'dart:math' as math;
import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/chat/chat_card.dart';
import '../../../models/meal_entry.dart';
import '../../../models/meal_prefill.dart';
import '../../../models/user_recipe.dart';
import '../../../providers/entries_provider.dart';
import '../../../providers/ingredient_autocomplete_provider.dart';
import '../../../providers/ingredient_suggestion_provider.dart';
import '../../../providers/meal_draft_provider.dart';
import '../../../providers/meal_tracker_provider.dart';
import '../../../providers/user_recipes_provider.dart';
import '../../../router/navigation_extensions.dart';
import '../../../router/route_names.dart';
import '../../../services/buddy/buddy_mood_logic.dart';
import '../../../services/meals/recent_meals.dart';
import '../../../services/product_service.dart';
import '../../../services/user_recipe_service.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/logger.dart';
import '../../../utils/meal_helpers.dart';
import '../../../utils/save_helper.dart';
import '../../../widgets/common/bb_success_overlay.dart' show BbPillAction;
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/pinned_save_bar.dart';
import '../../../widgets/common/date_time_chips.dart';
import '../../../widgets/common/discard_guard.dart';
import '../../../widgets/common/editable_app_bar_title.dart';
import '../../../widgets/common/flagged_ingredients_line.dart';
import '../../../widgets/common/note_field.dart';
import '../../../widgets/common/tracker_screen_scaffold.dart';
import '../../../widgets/common/ingredient_search.dart';
import '../entry_logger.dart';
import '../tracker_proposal.dart';
import 'widgets/meal_image_section.dart';
import 'widgets/meal_title_sheet.dart';
import 'widgets/product_finder_sheet.dart';
import 'widgets/product_ingredients_hint.dart';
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
    this.proposal,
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

  /// When non-null, a new meal filled with a Belly Buddy chat proposal
  /// (its title, ingredients and time, and its photo while the chat holds
  /// it), saved under its entry id; told the saved meal's id.
  final TrackerProposal<MealProposal>? proposal;

  /// How long reading a label photo may take before it counts as failed
  /// (the photo is larger than a meal photo's: longer than its analysis).
  static const labelTimeout = Duration(seconds: 45);
  static const labelTimeoutMessage =
      'Das Lesen der Zutatenliste hat zu lange gedauert. '
      'Versuch es bitte nochmal.';

  /// The label photo showed no ingredient list (core's `no_list` text).
  static const noListMessage =
      'Auf dem Foto finde ich keine Zutatenliste. '
      'Versuch es mit einem schärferen Foto der Rückseite.';

  static const appBarTitle = 'Was hast du gegessen?';
  static const mealTrackerTitleKey = Key('meal_tracker_title');
  static const barcodeKey = Key('meal_tracker_barcode_option');
  static const mealEditSaveKey = Key('meal_tracker_save_button');
  static const saveHintKey = Key('meal_tracker_save_hint');
  static const analysisNoteKey = Key('meal_tracker_analysis_note');
  static const analysisRetryKey = Key('meal_tracker_analysis_retry');
  static const offlineDraftKey = Key('meal_tracker_offline_draft');

  /// Nothing to save yet: no photo, no ingredient.
  static const saveHint =
      'Mach ein Foto oder füg eine Zutat hinzu, dann kannst du speichern.';

  /// A photo whose analysis brought no ingredients (it failed, found
  /// nothing, or the phone is offline): such a meal would never get any,
  /// so it needs one typed in.
  static const savePhotoHint =
      'Vom Foto kamen keine Zutaten. Füg mindestens eine hinzu, dann kannst '
      'du speichern.';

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

  /// A product's label photo is being read.
  bool _readingLabel = false;

  /// Set once the meal is seeded, repeated or restored (after the first
  /// frame): the note row waits for it, so a note left from another visit
  /// never opens it.
  bool _seeded = false;

  /// The ingredient search is open (with the keyboard): the save bar drops
  /// its hint line, so the field stays in view on a small phone.
  bool _searchingIngredients = false;

  /// „Speichern" was tapped while the photo is analysed: the meal is saved
  /// once the analysis has filled its ingredients ([_onSavePressed]).
  bool _saveAfterAnalysis = false;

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
      setState(() => _seeded = true);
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
      final proposal = widget.proposal?.proposal;
      final proposed = proposal == null
          ? null
          : MealPrefill(
              title: proposal.title,
              ingredients: [for (final i in proposal.ingredients) i.name],
            );
      if (proposal != null) notifier.setTrackedAt(proposal.trackedAt);
      final recipe = widget.initialRecipe ?? proposed;
      if (recipe != null) notifier.prefillFromRecipe(recipe);
      // The photo the Buddy read it from: saved with it, not analysed again.
      if (widget.proposal?.photo case final photo?) {
        notifier.setImage(photo.bytes, 'chat-photo.${photo.ext}');
      }
      if (widget.draft != null) notifier.restoreDraft(widget.draft!);
      final repeat = _repeatMeal;
      MealPrefill? repeated;
      if (repeat != null) {
        final meal = RecentMeal.of(repeat);
        notifier.prefillFromRecent(meal);
        repeated = meal.toPrefill();
      }
      _prefill = recipe ?? repeated;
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
    // Never a meal without ingredients (a tap racing a failed analysis).
    if (state.ingredients.isEmpty) return;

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
      final current = ref.read(mealTrackerProvider);
      final logged = await logEntry(
        kind: EntryKind.meal,
        trackedAt: current.trackedAt,
        buddyLine: current.buddyLine,
        save: () async {
          final result = await notifier.save(newId: widget.proposal?.entryId);
          // Sent or waiting in the outbox: the draft it came from is done.
          await _discardOwnDraft();
          return result;
        },
        onRetry: _save,
      );
      // Closed meanwhile: a chat card's entry settles through its lookup.
      if (!logged || !mounted) return;
      final savedId = ref.read(mealTrackerProvider).savedMealId;
      if (savedId != null) widget.proposal?.onSaved(savedId);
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
    final ok = await saveEditWithFeedback(
      context,
      messenger,
      notifier.save,
      onRetry: _save,
    );
    if (ok && mounted) context.popOrGoDashboard();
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
      (state.hasPhoto || state.ingredients.isNotEmpty);

  /// Leaving would lose what was entered. A meal started from a recipe (or
  /// a diary meal to log again) and left unchanged has nothing to lose; nor
  /// has one closing after „Nochmal".
  bool _isDirty(MealTrackerState state) {
    final prefill = _prefill;
    return !_closing &&
        state.hasUnsavedChanges &&
        !(prefill != null && state.matchesRecipe(prefill));
  }

  /// Something is being saved (the meal, a save waiting for the analysis,
  /// or „Nochmal"): the whole form rests (time, ways in, title,
  /// ingredients, note and „Speichern"), so nothing changes under a save.
  bool _formLocked(MealTrackerState state) =>
      state.isSaving ||
      _saveAfterAnalysis ||
      _repeating != null ||
      _readingLabel;

  /// A meal with ingredients can be saved; so can one whose newly picked
  /// photo is still analysed: it is saved once the analysis is done, if it
  /// then has ingredients ([_onSavePressed]). There is no analysis after
  /// saving, so a meal is never saved without an ingredient.
  bool _canSave(MealTrackerState state) {
    if (_formLocked(state)) return false;
    // Only a newly picked photo is analysed.
    if (state.isAnalyzing) return true;
    return state.ingredients.isNotEmpty;
  }

  /// „Speichern": saves now, or, while the photo is analysed, waits for the
  /// analysis (the form rests, the button shows it is busy) and then saves
  /// whatever ingredients the meal has: the photo's, or typed ones when the
  /// analysis failed or the photo was removed (offline the save waits in
  /// the outbox as any). Still without ingredients, it stays and says why.
  Future<void> _onSavePressed() async {
    // A title still being typed commits first; the form then rests.
    await flushFocusBeforeSave();
    if (!mounted || !_canSave(ref.read(mealTrackerProvider))) return;
    final notifier = ref.read(mealTrackerProvider.notifier);
    if (notifier.analysisSettled != null) {
      setState(() => _saveAfterAnalysis = true);
      // A photo replaced meanwhile is analysed anew: wait for that one.
      for (
        Future<void>? running;
        (running = notifier.analysisSettled) != null;
      ) {
        await running;
        if (!mounted) return;
      }
      setState(() => _saveAfterAnalysis = false);
    }
    await _save();
  }

  /// The save hint under a disabled „Speichern", or null. The photo hint
  /// only after a newly picked photo's analysis brought no ingredients.
  String? _saveHint(MealTrackerState state) {
    if (_canSave(state) || _formLocked(state)) return null;
    final photoBroughtNothing =
        state.imageBytes != null &&
        state.analysisOutcome != AnalysisOutcome.none;
    return photoBroughtNothing
        ? MealTrackerScreen.savePhotoHint
        : MealTrackerScreen.saveHint;
  }

  /// „Zuletzt gegessen" is the shortcut for an empty new meal: once another
  /// way is taken (a photo, a product, a recipe, an ingredient) it goes.
  bool _showsRecentMeals(MealTrackerState state) =>
      widget.mealId == null && !state.hasPhoto && state.ingredients.isEmpty;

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
    // Kept while the screen is open: „Zuletzt gegessen" hiding and showing
    // again does not fetch the meals anew.
    if (widget.mealId == null) ref.listen(recentMealsProvider, (_, _) {});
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
    final dirty = _isDirty(state);

    final offersDraft = _offersDraft(state);

    return DiscardGuard(
      dirty: dirty,
      onKeepDraft: offersDraft ? _keepDraft : null,
      onDiscard: _discardOwnDraft,
      child: TrackerScreenScaffold(
        titleWidget: _MealTitle(locked: _formLocked(state)),
        toolbarHeight: _toolbarHeight(context, state.title),
        showSuccess: state.showSuccess,
        logSuccess: logSuccess(
          EntryKind.meal,
          foodImageBytes: state.imageBytes,
        ),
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
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppConstants.spacingLg,
          vertical: AppConstants.spacingMd,
        ),
        content: _buildContent(state, offersDraft: offersDraft),
        saveBar: _buildSaveBar(state),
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

  Widget _buildContent(MealTrackerState state, {required bool offersDraft}) {
    final notifier = ref.read(mealTrackerProvider.notifier);
    final locked = _formLocked(state);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DateTimePill(
          value: state.trackedAt,
          onChanged: notifier.setTrackedAt,
          // The time is being saved („Nochmal" uses it too).
          enabled: !locked,
        ),
        AppConstants.gap16,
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
              enabled: !locked,
              barcodeKey: MealTrackerScreen.barcodeKey,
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
              onRetry: locked ? null : notifier.retryAnalysis,
            ),
        ],
        if (state.product?.estimated == true) ...[
          AppConstants.gap12,
          ProductIngredientsHint(
            source: state.product!.source,
            busy: _readingLabel,
            enabled: !locked,
            onPhoto: _readLabel,
          ),
        ],
        AppConstants.gap16,
        // Always in the tree, and keyed: its hiding never makes Flutter hand
        // its element to the ingredient search below (which would close the
        // search and drop its focus).
        _buildRecentMeals(state, visible: _showsRecentMeals(state)),
        Consumer(
          key: const ValueKey('meal_tracker_ingredients'),
          builder: (context, ref, _) {
            final ingredients = ref.watch(mealTrackerProvider).ingredients;
            final autocomplete = ref.watch(ingredientAutocompleteProvider);
            final autocompleteNotifier = ref.read(
              ingredientAutocompleteProvider.notifier,
            );
            final trackerNotifier = ref.read(mealTrackerProvider.notifier);
            return IgnorePointer(
              ignoring: locked,
              child: IngredientSearch(
                ingredients: ingredients,
                suggestions: autocomplete.suggestions,
                onSearch: autocompleteNotifier.searchIngredients,
                searchError: autocomplete.searchError != null,
                onAdd: trackerNotifier.addIngredient,
                onRemove: trackerNotifier.removeIngredient,
                onDeleteIngredient: autocompleteNotifier.deleteUserIngredient,
                onActiveChanged: (active) {
                  if (mounted) setState(() => _searchingIngredients = active);
                },
              ),
            );
          },
        ),
        if (_seeded) ...[
          AppConstants.gap8,
          IgnorePointer(
            ignoring: locked,
            child: NoteRow(initial: state.notes, onChanged: notifier.setNotes),
          ),
        ],
      ],
    );
  }

  /// „Speichern", pinned below the form.
  Widget _buildSaveBar(MealTrackerState state) {
    return PinnedSaveBar(
      hint: _saveHint(state),
      hintKey: MealTrackerScreen.saveHintKey,
      hintVisible: !_searchingIngredients,
      buttonKey: MealTrackerScreen.mealEditSaveKey,
      isLoading: state.isSaving || _saveAfterAnalysis,
      onPressed: _canSave(state) ? _onSavePressed : null,
    );
  }

  /// „Zuletzt gegessen", hidden while it loads, when empty or when it
  /// could not be loaded (it is a shortcut, the form works without it), and
  /// unless [visible]. Its own Consumer: the meals arriving rebuild only
  /// this section.
  Widget _buildRecentMeals(MealTrackerState state, {required bool visible}) {
    return Consumer(
      key: const ValueKey('meal_tracker_recent_meals'),
      builder: (context, ref, _) => RecentMealsSection(
        meals: visible
            ? ref.watch(recentMealsProvider).value ?? const []
            : const [],
        saving: _repeating,
        enabled: !state.isSaving && !_closing,
        onFill: (meal) =>
            _replaceForm((notifier) => notifier.prefillFromRecent(meal)),
        onRepeat: (meal) => _repeat(meal),
      ),
    );
  }

  /// „Nochmal": logs [meal] again at the chosen time (the time chips'
  /// value, by default now; title and ingredients, no photo),
  /// like any new meal ([logEntry]: future-time check, Buddy event,
  /// outbox), then closes without the success screen; the screen below
  /// shows „${title} eingetragen." with „Rückgängig", which deletes it.
  /// With a meal being entered it first asks whether to drop it
  /// ([confirmDiscard]; dropped, the screen's own draft goes too, as with
  /// „Verwerfen"); a retry ([confirmed]) does not ask again.
  Future<void> _repeat(RecentMeal meal, {bool confirmed = false}) async {
    // A title still being typed commits on blur: it counts as a change.
    await flushFocusBeforeSave();
    if (!mounted) return;
    return logOneTapAndClose(
      confirmed: confirmed,
      busy: () =>
          _repeating != null ||
          _closing ||
          ref.read(mealTrackerProvider).isSaving,
      dirty: () => _isDirty(ref.read(mealTrackerProvider)),
      setSaving: (saving) => setState(() => _repeating = saving ? meal : null),
      log: (discarding) => _logRepeat(meal, discarding: discarding),
      onClosing: () => setState(() => _closing = true),
    );
  }

  /// Puts a recent meal or a recipe in the form ([fill]). Over a meal being
  /// entered (a title still being typed counts) it first asks whether to
  /// drop it ([confirmDiscard]): the fill replaces what was typed and drops
  /// a photo.
  Future<void> _replaceForm(
    void Function(MealTrackerNotifier notifier) fill,
  ) async {
    await flushFocusBeforeSave();
    if (!mounted) return;
    if (_isDirty(ref.read(mealTrackerProvider)) &&
        (!await confirmDiscard(context) || !mounted)) {
      return;
    }
    fill(ref.read(mealTrackerProvider.notifier));
  }

  /// Logs [meal] again ([_repeat]); logged, drops the screen's own draft
  /// when [discarding] and offers „Rückgängig".
  Future<bool> _logRepeat(RecentMeal meal, {required bool discarding}) async {
    final notifier = ref.read(mealTrackerProvider.notifier);
    final entries = ref.read(entriesProvider.notifier);
    final at = ref.read(mealTrackerProvider).trackedAt;
    String? id;
    final logged = await logEntry(
      kind: EntryKind.meal,
      trackedAt: at,
      // No analysis (and so no buddyLine): a line of the reaction's pool.
      save: () async {
        final saved = await notifier.saveRecent(meal, at);
        id = saved.id;
        return saved.result;
      },
      onRetry: () => _repeat(meal, confirmed: discarding),
    );
    final savedId = id;
    if (!mounted || !logged || savedId == null) return false;
    if (discarding) await _discardOwnDraft();
    if (!mounted) return false;
    offerUndo(
      message: '${meal.title} eingetragen.',
      delete: () => entries.deleteMeal(savedId),
      what: '„Nochmal"',
    );
    return true;
  }

  Future<void> _keepDraftAndLeave() async {
    if (await _keepDraft() && mounted) context.popOrGoDashboard();
  }

  Future<void> _openProductFinder() async {
    final product = await showProductFinderSheet(context);
    if (product == null || !mounted) return;
    ref.read(mealTrackerProvider.notifier).applyProduct(product);
  }

  /// Has core read the ingredient list on the label photo of the scanned
  /// product; it replaces the estimated ingredients. A failure shows core's
  /// German text.
  Future<void> _readLabel(Uint8List bytes, String name) async {
    final barcode = ref.read(mealTrackerProvider).product?.barcode;
    if (barcode == null || _readingLabel) return;
    setState(() => _readingLabel = true);
    try {
      final ingredients = await ref
          .read(productServiceProvider)
          .readLabel(barcode, MealHelpers.buildImageBase64(bytes, name))
          // A hanging request must not lock the form for ever.
          .timeout(MealTrackerScreen.labelTimeout);
      if (!mounted) return;
      // Another product (or a recipe) was put in meanwhile.
      if (ref.read(mealTrackerProvider).product?.barcode != barcode) return;
      if (ingredients.every((i) => i.name.trim().isEmpty)) {
        showErrorSnack(context, MealTrackerScreen.noListMessage);
        return;
      }
      ref.read(mealTrackerProvider.notifier).applyLabel(ingredients);
    } on TimeoutException {
      if (!mounted) return;
      showErrorSnack(context, MealTrackerScreen.labelTimeoutMessage);
    } on ProductException catch (e) {
      if (!mounted) return;
      showErrorSnack(context, e.message ?? ErrorCopy.generic);
    } finally {
      if (mounted) setState(() => _readingLabel = false);
    }
  }

  Future<void> _openRecipeSelector() async {
    final recipe = await showRecipeSelectorSheet(context);
    if (recipe == null || !mounted) return;
    await _replaceForm(
      (notifier) =>
          notifier.prefillFromRecipe(MealPrefill.ofUserRecipe(recipe)),
    );
  }
}

/// The toolbar's height for the meal [title]: tall enough for two lines at
/// the text scale the AppBar clamps it to when the shown title wraps in the
/// width the AppBar leaves it; else the default toolbar height.
double _toolbarHeight(BuildContext context, String title) {
  final scaler = MediaQuery.textScalerOf(
    context,
  ).clamp(maxScaleFactor: AppConstants.appBarTitleMaxTextScale);
  final style =
      (Theme.of(context).appBarTheme.titleTextStyle ?? const TextStyle()).merge(
        const TextStyle(
          fontSize: AppTheme.fontSizeTitle,
          fontWeight: FontWeight.w600,
        ),
      );
  // As [_MealTitle] shows it: the question (no pencil) while unnamed.
  final named = title != kDefaultMealTitle && title.trim().isNotEmpty;
  final shown = named ? title.trim() : MealTrackerScreen.appBarTitle;
  // The AppBar's title slot: the width without the back button's slot and
  // the title spacing on both sides; the pencil beside a named title.
  final width =
      MediaQuery.sizeOf(context).width -
      MediaQuery.paddingOf(context).horizontal -
      kToolbarHeight -
      2 * NavigationToolbar.kMiddleSpacing -
      (named ? AppConstants.spacingXs + AppConstants.iconSizeXs : 0);
  final painter = TextPainter(
    text: TextSpan(text: shown, style: style),
    textScaler: scaler,
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout(maxWidth: math.max(width, 0));
  final wraps = painter.didExceedMaxLines;
  painter.dispose();
  if (!wraps) return kToolbarHeight;

  final lines = TextPainter(
    text: TextSpan(text: 'Ag\nAg', style: style),
    textScaler: scaler,
    textDirection: TextDirection.ltr,
  )..layout();
  final twoLines = lines.height;
  lines.dispose();
  return math.max(
    kToolbarHeight,
    twoLines + 2 * AppConstants.appBarTitlePaddingV,
  );
}

/// The meal's name as the page title, editable there; unnamed it is the
/// question, without the pencil (tapping it still names the meal). Rests
/// while the form is [locked]. Rebuilds with the title, not with every
/// change of the meal.
class _MealTitle extends ConsumerWidget {
  const _MealTitle({required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = ref.watch(mealTrackerProvider.select((s) => s.title));
    final notifier = ref.read(mealTrackerProvider.notifier);
    return IgnorePointer(
      ignoring: locked,
      child: EditableAppBarTitle(
        key: MealTrackerScreen.mealTrackerTitleKey,
        initialTitle: title == kDefaultMealTitle ? '' : title,
        placeholder: MealTrackerScreen.appBarTitle,
        placeholderIsTitle: true,
        maxLines: 2,
        onChanged: (v) => notifier.setTitle(v.isEmpty ? kDefaultMealTitle : v),
      ),
    );
  }
}

/// Says why the photo did not fill the ingredients; a failed analysis offers
/// to run it again.
class _AnalysisOutcomeNote extends StatelessWidget {
  const _AnalysisOutcomeNote({required this.outcome, required this.onRetry});

  final AnalysisOutcome outcome;
  final VoidCallback? onRetry;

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
