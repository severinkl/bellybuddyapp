import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../config/constants.dart';
import '../models/meal_entry.dart';
import '../models/meal_prefill.dart';
import '../models/product.dart';
import '../providers/outbox_provider.dart' show WriteResult;
import '../repositories/entry_repository.dart';
import '../repositories/meal_media_repository.dart';
import '../services/meals/recent_meals.dart';
import '../services/outbox/entry_writer.dart' show isNetworkFailure;
import '../utils/logger.dart';
import '../utils/meal_helpers.dart';
import 'auth_provider.dart';
import 'entries_provider.dart';
import 'ingredient_suggestion_provider.dart';
import 'ingredient_autocomplete_provider.dart';

/// What the last photo analysis came to: nothing yet (or something was added
/// since), it failed, it failed for want of a network ([isNetworkFailure]),
/// or it found no ingredients.
enum AnalysisOutcome { none, failed, offline, empty }

/// The Buddy's line about the meal from a photo analysis' `buddyLine`: the
/// trimmed text when it has 1 to [AppConstants.mealBuddyLineMaxLength]
/// characters (code points, as core counts them: an emoji is one), else
/// null (absent on an older server, empty, too long or
/// not a string), and the success page falls back to its pool.
String? mealBuddyLine(Object? raw) {
  if (raw is! String) return null;
  final line = raw.trim();
  return line.isEmpty || line.runes.length > AppConstants.mealBuddyLineMaxLength
      ? null
      : line;
}

class MealTrackerState {
  final MealEntry? seed; // null = create; non-null = edit
  final String? imageUrl; // existing remote URL (edit mode seed)
  final String title;
  final List<String> ingredients;
  final Uint8List? imageBytes;
  final String? imageFileName;
  final bool isAnalyzing;
  final bool isSaving;
  final bool showSuccess;
  final String? notes;
  final DateTime trackedAt;

  /// The resolved image URL of the meal that was just saved (create-mode only).
  /// Set once [save] completes; null until then. Used by the success overlay to
  /// offer "Als Rezept speichern" with the correct image.
  final String? savedImageUrl;

  /// The id of the meal that was just saved (create-mode only), so the
  /// success screen can show its flagged ingredients; null until then.
  final String? savedMealId;

  /// One-shot message after a photo analysis added ingredients to typed ones.
  /// The screen shows it once and calls [MealTrackerNotifier.consumeAnalysisNotice].
  final String? analysisNotice;

  /// Why the photo did not fill the ingredients; reset by a new photo or an
  /// added ingredient.
  final AnalysisOutcome analysisOutcome;

  /// What the Buddy says about the meal on its success page, from the
  /// current photo's analysis ([mealBuddyLine]); null without one. A
  /// removed, replaced or re-analysed photo drops it; title and ingredient
  /// edits keep it.
  final String? buddyLine;

  /// The barcode of the product last applied ([applyProduct]); null without
  /// one. [applyLabel] needs it to know which product a label photo is of.
  final String? productBarcode;

  /// Where that product's ingredients came from.
  final ProductIngredientSource? productSource;

  /// The ingredients that product added to the meal (not the ones the user
  /// had already); a label photo replaces exactly these.
  final List<String> productIngredientNames;

  /// The product's ingredients are a guess (typical ones of similar
  /// products, or none): the screen asks to check them, or to photograph
  /// the label.
  final bool ingredientsEstimated;

  MealTrackerState({
    this.seed,
    this.imageUrl,
    this.title = kDefaultMealTitle,
    this.ingredients = const [],
    this.imageBytes,
    this.imageFileName,
    this.isAnalyzing = false,
    this.isSaving = false,
    this.showSuccess = false,
    this.notes,
    DateTime? trackedAt,
    this.savedImageUrl,
    this.savedMealId,
    this.analysisNotice,
    this.analysisOutcome = AnalysisOutcome.none,
    this.buddyLine,
    this.productBarcode,
    this.productSource,
    this.productIngredientNames = const [],
    this.ingredientsEstimated = false,
  }) : trackedAt = trackedAt ?? DateTime.now();

  /// True only in edit mode when any seeded field has been modified.
  /// In create mode ([seed] is null) this always returns false — dirty
  /// tracking is only meaningful when we have a baseline to compare against.
  bool get isDirty {
    final s = seed;
    if (s == null) return false;
    return title != s.title ||
        !_listEq(ingredients, s.ingredients) ||
        notes != s.notes ||
        trackedAt != s.trackedAt ||
        imageBytes != null || // picked a new image
        imageUrl != s.imageUrl; // cleared or swapped the image
  }

  /// Leaving now would lose something: in edit mode the changes
  /// ([isDirty]); for a new meal, a draft (title, ingredients or photo) not
  /// saved yet.
  bool get hasUnsavedChanges {
    if (showSuccess) return false;
    if (seed != null) return isDirty;
    return title != kDefaultMealTitle ||
        ingredients.isNotEmpty ||
        hasPhoto ||
        notes != null;
  }

  /// The meal has a photo: a newly picked one ([imageBytes]) or a saved
  /// one ([imageUrl]). Only a newly picked photo is analysed.
  bool get hasPhoto => imageBytes != null || imageUrl != null;

  /// The last photo analysis is done and left the meal with ingredients
  /// (it neither failed nor came back empty).
  bool get analysisFilledIngredients =>
      !isAnalyzing &&
      analysisOutcome == AnalysisOutcome.none &&
      ingredients.isNotEmpty;

  /// This is [recipe] as it was put in, unchanged (title, ingredients and
  /// photo, and no note: a prefill brings none).
  bool matchesRecipe(MealPrefill recipe) =>
      title == recipe.title &&
      _listEq(ingredients, recipe.ingredients) &&
      imageBytes == null &&
      imageUrl == recipe.imageUrl &&
      notes == null;

  // Ingredient order is not user-meaningful (chips render in insertion order but
  // mean the same meal regardless), so dirty-tracking uses set equality.
  static bool _listEq(List<String> a, List<String> b) =>
      a.length == b.length && a.toSet().containsAll(b);

  static const _unset = Object();

  MealTrackerState copyWith({
    MealEntry? seed,
    String? imageUrl,
    String? title,
    List<String>? ingredients,
    Uint8List? imageBytes,
    String? imageFileName,
    bool? isAnalyzing,
    bool? isSaving,
    bool? showSuccess,
    Object? notes = _unset,
    DateTime? trackedAt,
    bool clearImageUrl =
        false, // explicit clear (since ?? can't distinguish null)
    bool clearImageBytes = false,
    String? savedImageUrl,
    bool clearSavedImageUrl = false,
    String? savedMealId,
    bool clearSavedMealId = false,
    String? analysisNotice,
    bool clearAnalysisNotice = false,
    AnalysisOutcome? analysisOutcome,
    String? buddyLine,
    bool clearBuddyLine = false,
    String? productBarcode,
    ProductIngredientSource? productSource,
    List<String>? productIngredientNames,
    bool? ingredientsEstimated,
    bool clearProduct = false,
  }) {
    return MealTrackerState(
      seed: seed ?? this.seed,
      imageUrl: clearImageUrl ? null : (imageUrl ?? this.imageUrl),
      title: title ?? this.title,
      ingredients: ingredients ?? this.ingredients,
      imageBytes: clearImageBytes ? null : (imageBytes ?? this.imageBytes),
      imageFileName: clearImageBytes
          ? null
          : (imageFileName ?? this.imageFileName),
      isAnalyzing: isAnalyzing ?? this.isAnalyzing,
      isSaving: isSaving ?? this.isSaving,
      showSuccess: showSuccess ?? this.showSuccess,
      notes: identical(notes, _unset) ? this.notes : notes as String?,
      trackedAt: trackedAt ?? this.trackedAt,
      savedImageUrl: clearSavedImageUrl
          ? null
          : (savedImageUrl ?? this.savedImageUrl),
      savedMealId: clearSavedMealId ? null : (savedMealId ?? this.savedMealId),
      analysisNotice: clearAnalysisNotice
          ? null
          : (analysisNotice ?? this.analysisNotice),
      analysisOutcome: analysisOutcome ?? this.analysisOutcome,
      buddyLine: clearBuddyLine ? null : (buddyLine ?? this.buddyLine),
      productBarcode: clearProduct
          ? null
          : (productBarcode ?? this.productBarcode),
      productSource: clearProduct
          ? null
          : (productSource ?? this.productSource),
      productIngredientNames: clearProduct
          ? const []
          : (productIngredientNames ?? this.productIngredientNames),
      ingredientsEstimated: clearProduct
          ? false
          : (ingredientsEstimated ?? this.ingredientsEstimated),
    );
  }
}

class MealTrackerNotifier extends Notifier<MealTrackerState> {
  static const _log = AppLogger('MealTracker');

  /// How long a photo analysis may take before it counts as failed for
  /// want of a network ([AnalysisOutcome.offline]).
  static const analysisTimeout = Duration(seconds: 30);

  /// Counts photo changes and analyses; an analysis whose number is no longer
  /// current (photo removed, replaced or analysed again) is dropped.
  int _analysisGeneration = 0;

  /// Completes when the current analysis settles or is dropped.
  Completer<void>? _running;

  /// Starts a new generation: the analysis running so far is dropped (and
  /// counts as settled).
  void _newGeneration() {
    _analysisGeneration++;
    _running?.complete();
    _running = null;
    if (state.buddyLine != null) {
      state = state.copyWith(clearBuddyLine: true);
    }
  }

  /// The running photo analysis: completes (never with an error) once its
  /// result is in the state, or once it is dropped (photo removed or
  /// replaced). Null while none runs.
  Future<void>? get analysisSettled => _running?.future;

  /// The title the photo analysis set, while the title has not been typed
  /// over; a removed or replaced photo takes it back (spec §7 A2).
  String? _photoTitle;

  /// The title with the photo's own title taken back to the default.
  String? _titleWithoutPhoto() {
    final photoTitle = _photoTitle;
    _photoTitle = null;
    return photoTitle != null && state.title == photoTitle
        ? kDefaultMealTitle
        : null;
  }

  @override
  MealTrackerState build() => MealTrackerState(trackedAt: DateTime.now());

  /// Reset to fresh state — call when opening the tracker screen
  void reset() {
    _newGeneration();
    _photoTitle = null;
    state = MealTrackerState(trackedAt: DateTime.now());
  }

  /// Seed the state from an existing meal for edit mode.
  void seed(MealEntry meal) {
    _newGeneration();
    _photoTitle = null;
    state = MealTrackerState(
      seed: meal,
      title: meal.title,
      ingredients: List<String>.from(meal.ingredients),
      imageUrl: meal.imageUrl,
      notes: meal.notes,
      trackedAt: meal.trackedAt,
    );
  }

  /// Restores a new meal kept as a draft (`MealDraftStore`). It is not
  /// analysed again on its own: a photo without ingredients offers the
  /// analysis again ([AnalysisOutcome.failed], its retry).
  void restoreDraft(MealTrackerState draft) {
    _newGeneration();
    _photoTitle = null;
    state = MealTrackerState(
      title: draft.title,
      ingredients: List.of(draft.ingredients),
      notes: draft.notes,
      trackedAt: draft.trackedAt,
      imageUrl: draft.imageUrl,
      imageBytes: draft.imageBytes,
      imageFileName: draft.imageFileName,
      analysisOutcome:
          draft.imageBytes != null &&
              draft.imageFileName != null &&
              draft.ingredients.isEmpty
          ? AnalysisOutcome.failed
          : AnalysisOutcome.none,
    );
  }

  /// Pre-fills the tracker from a recipe (create-mode only).
  /// Clears any locally-picked image bytes/name so they don't leak into a
  /// subsequent save; sets the recipe's remote image URL instead. An
  /// analysis still running is dropped.
  void prefillFromRecipe(MealPrefill recipe) => _prefill(recipe);

  /// Fills the tracker with [meal] to edit before saving: its title and
  /// ingredients, no photo; an analysis still running is dropped.
  void prefillFromRecent(RecentMeal meal) => _prefill(meal.toPrefill());

  /// Puts [prefill]'s title, ingredients and image in the form; a recipe
  /// with no image clears a previously loaded remote URL. A picked photo is
  /// dropped, and with it its running analysis and its Buddy line
  /// ([_newGeneration]).
  void _prefill(MealPrefill prefill) {
    _newGeneration();
    _photoTitle = null;
    state = state.copyWith(
      title: prefill.title,
      ingredients: List.of(prefill.ingredients),
      clearImageUrl: prefill.imageUrl == null,
      imageUrl: prefill.imageUrl,
      clearImageBytes: true,
      isAnalyzing: false,
      analysisOutcome: AnalysisOutcome.none,
      clearProduct: true,
    );
  }

  /// „Nochmal": logs [meal] again at [at] as a new entry (title and
  /// ingredients, no photo), without touching the form or showing the
  /// success screen. Returns the new entry's id (for „Rückgängig") and
  /// whether it was sent or waits on the phone.
  Future<({String id, WriteResult result})> saveRecent(
    RecentMeal meal,
    DateTime at,
  ) async {
    final entry = MealEntry(
      id: const Uuid().v4(),
      trackedAt: at,
      title: meal.title,
      ingredients: List.of(meal.ingredients),
    );
    final result = await ref.read(entriesProvider.notifier).addMeal(entry);
    if (!ref.mounted) return (id: entry.id, result: result);
    if (result == WriteResult.sent) refreshIngredientSuggestionsAfterMeal(ref);
    return (id: entry.id, result: result);
  }

  void setTitle(String title) => state = state.copyWith(title: title);
  void setNotes(String? notes) => state = state.copyWith(notes: notes);
  void setTrackedAt(DateTime dt) => state = state.copyWith(trackedAt: dt);

  @visibleForTesting
  void markShowSuccess({String? savedMealId}) =>
      state = state.copyWith(showSuccess: true, savedMealId: savedMealId);

  void setImage(Uint8List bytes, String fileName) {
    _newGeneration();
    // Clear the remote URL so UI reading state.imageUrl doesn't render the
    // stale seed image under the new local preview. save() re-derives the
    // URL from the upload.
    state = state.copyWith(
      title: _titleWithoutPhoto(),
      imageBytes: bytes,
      imageFileName: fileName,
      clearImageUrl: true,
      analysisOutcome: AnalysisOutcome.none,
    );
  }

  void clearImage() {
    _newGeneration();
    state = state.copyWith(
      title: _titleWithoutPhoto(),
      isAnalyzing: false,
      clearImageBytes: true,
      clearImageUrl: true,
      analysisOutcome: AnalysisOutcome.none,
    );
  }

  /// Has the server read the photo and merges what it found into the meal.
  /// A failure or an empty result is not thrown but kept in
  /// [MealTrackerState.analysisOutcome]; the photo stays for a retry.
  Future<void> analyzeImage(Uint8List bytes, String filename) async {
    _newGeneration();
    final generation = _analysisGeneration;
    final running = _running = Completer<void>();
    state = state.copyWith(
      isAnalyzing: true,
      analysisOutcome: AnalysisOutcome.none,
    );
    try {
      final result = await ref
          .read(mealMediaRepositoryProvider)
          .analyzeMealImage(bytes, filename)
          // A hanging request must not keep the form (and a waiting save)
          // busy for ever: it ends as offline (a TimeoutException).
          .timeout(analysisTimeout);
      if (!ref.mounted || generation != _analysisGeneration) return;

      final rawIngredients = result['ingredients'] as List?;
      final merged = MealHelpers.mergeAnalysis(
        currentTitle: state.title,
        current: state.ingredients,
        aiTitle: result['title'] as String?,
        aiIngredients: rawIngredients?.map((e) => e.toString()).toList(),
      );
      if (merged.title != state.title) _photoTitle = merged.title;
      final buddyLine = mealBuddyLine(result['buddyLine']);
      final n = merged.added;
      final notice = state.ingredients.isNotEmpty && n > 0
          ? (n == 1
                ? 'Ich hab 1 Zutat vom Foto ergänzt.'
                : 'Ich hab $n Zutaten vom Foto ergänzt.')
          : null;
      state = state.copyWith(
        title: merged.title,
        ingredients: merged.ingredients,
        isAnalyzing: false,
        analysisNotice: notice,
        clearAnalysisNotice: notice == null,
        analysisOutcome: merged.ingredients.isEmpty
            ? AnalysisOutcome.empty
            : AnalysisOutcome.none,
        buddyLine: buddyLine,
        clearBuddyLine: buddyLine == null,
      );
    } catch (e, st) {
      _log.error('photo analysis failed', e, st);
      if (!ref.mounted || generation != _analysisGeneration) return;
      state = state.copyWith(
        isAnalyzing: false,
        analysisOutcome: isNetworkFailure(e)
            ? AnalysisOutcome.offline
            : AnalysisOutcome.failed,
      );
    } finally {
      // Still the current one: its result is in the state now.
      if (identical(_running, running)) {
        running.complete();
        _running = null;
      }
    }
  }

  /// Runs the analysis again with the photo that is kept in the state.
  Future<void> retryAnalysis() async {
    final bytes = state.imageBytes;
    final name = state.imageFileName;
    if (bytes == null || name == null) return;
    await analyzeImage(bytes, name);
  }

  /// Call after showing [MealTrackerState.analysisNotice] so it shows once.
  void consumeAnalysisNotice() =>
      state = state.copyWith(clearAnalysisNotice: true);

  void addIngredient(String name) {
    final trimmed = name.trim();
    final key = trimmed.toLowerCase();
    if (trimmed.isEmpty ||
        state.ingredients.any((i) => i.trim().toLowerCase() == key)) {
      return;
    }
    state = state.copyWith(
      ingredients: [...state.ingredients, trimmed],
      analysisOutcome: AnalysisOutcome.none,
    );
    ref.read(ingredientAutocompleteProvider.notifier).addIngredient(trimmed);
  }

  /// Applies a looked-up product: its name becomes the title while the title
  /// is still the default, and its ingredients not yet present
  /// (case-insensitive) are appended in order. Names core did not match to
  /// the catalogue also go to the user's own ingredient list, as typing does.
  /// Photo, date and notes are left alone.
  void applyProduct(ProductPrefill product) {
    final seen = state.ingredients.map((i) => i.toLowerCase()).toSet();
    final added = <String>[];
    final unmatched = <String>[];
    for (final ingredient in product.ingredients) {
      final name = ingredient.name.trim();
      if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
      added.add(name);
      if (ingredient.ingredientId == null) unmatched.add(name);
    }
    state = state.copyWith(
      title: state.title.trim() == kDefaultMealTitle ? product.title : null,
      ingredients: [...state.ingredients, ...added],
      analysisOutcome: added.isEmpty ? null : AnalysisOutcome.none,
      productBarcode: product.barcode,
      productSource: product.source,
      productIngredientNames: _productNames(product, added),
      ingredientsEstimated: product.source.isEstimated,
    );
    final autocomplete = ref.read(ingredientAutocompleteProvider.notifier);
    unmatched.forEach(autocomplete.addIngredient);
  }

  /// What of the meal's ingredients came from [product]: the [added] ones
  /// and, of the product's own names, those that were already product names
  /// (a rescan finds them present and adds nothing). The user's own
  /// ingredients never count.
  List<String> _productNames(ProductPrefill product, List<String> added) {
    final before = state.productIngredientNames
        .map((n) => n.toLowerCase())
        .toSet();
    final fromProduct = product.ingredients
        .map((i) => i.name.trim().toLowerCase())
        .toSet();
    final sameProduct = product.barcode == state.productBarcode;
    final addedKeys = added.map((n) => n.toLowerCase()).toSet();
    return {
      for (final name in [...state.ingredients, ...added])
        if (addedKeys.contains(name.toLowerCase()) ||
            (before.contains(name.toLowerCase()) &&
                (sameProduct || fromProduct.contains(name.toLowerCase()))))
          name,
    }.toList();
  }

  /// Puts the ingredients read from the product's label in place of the
  /// ones the product itself brought (which were a guess); ingredients the
  /// user added stay. The meal's ingredients are then no longer estimated.
  void applyLabel(List<ProductIngredient> label) {
    if (label.every((i) => i.name.trim().isEmpty)) return;
    final replaced = state.productIngredientNames
        .map((n) => n.toLowerCase())
        .toSet();
    final kept = [
      for (final i in state.ingredients)
        if (!replaced.contains(i.toLowerCase())) i,
    ];
    final seen = kept.map((i) => i.toLowerCase()).toSet();
    final added = <String>[];
    final unmatched = <String>[];
    for (final ingredient in label) {
      final name = ingredient.name.trim();
      if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
      added.add(name);
      if (ingredient.ingredientId == null) unmatched.add(name);
    }
    state = state.copyWith(
      ingredients: [...kept, ...added],
      analysisOutcome: AnalysisOutcome.none,
      productSource: ProductIngredientSource.photo,
      productIngredientNames: added,
      ingredientsEstimated: false,
    );
    final autocomplete = ref.read(ingredientAutocompleteProvider.notifier);
    unmatched.forEach(autocomplete.addIngredient);
  }

  void removeIngredient(String name) {
    state = state.copyWith(
      ingredients: state.ingredients.where((i) => i != name).toList(),
      productIngredientNames: state.productIngredientNames
          .where((i) => i != name)
          .toList(),
    );
  }

  /// Stores the meal. A new photo goes to the writer with the meal (it is
  /// uploaded first, or kept with the meal in the outbox while offline).
  /// Returns whether the meal was sent or waits on the phone.
  Future<WriteResult> save() async {
    state = state.copyWith(isSaving: true);
    try {
      final existingSeed = state.seed;

      String? resolvedImageUrl = state.imageUrl;
      final photo = state.imageBytes;
      final fileName = state.imageFileName;
      final hasPhoto = photo != null && fileName != null;

      final meal = MealEntry(
        id: existingSeed?.id ?? const Uuid().v4(),
        trackedAt: state.trackedAt,
        title: state.title,
        ingredients: state.ingredients,
        imageUrl: resolvedImageUrl,
        notes: state.notes,
      );
      void onUploaded(String url) => resolvedImageUrl = url;
      final photoExt = hasPhoto ? fileName.split('.').last : null;
      final entries = ref.read(entriesProvider.notifier);
      final result = existingSeed == null
          ? await entries.addMeal(
              meal,
              photo: hasPhoto ? photo : null,
              photoExt: photoExt,
              onUploaded: onUploaded,
            )
          : await entries.updateMeal(
              meal,
              photo: hasPhoto ? photo : null,
              photoExt: photoExt,
              onUploaded: onUploaded,
            );
      // A photo that waits in the outbox has no URL yet.
      if (result == WriteResult.queued && hasPhoto) resolvedImageUrl = null;

      if (result == WriteResult.sent) {
        refreshIngredientSuggestionsAfterMeal(ref);
      }

      // showSuccess is the create-mode "nice job" screen. Edit mode pops
      // instead — the screen listens to isSaving transitions and pops.
      // savedImageUrl is stored so the success overlay can offer
      // "Als Rezept speichern" with the correct image.
      state = state.copyWith(
        isSaving: false,
        showSuccess: existingSeed == null,
        savedImageUrl: existingSeed == null ? resolvedImageUrl : null,
        clearSavedImageUrl: existingSeed != null,
        savedMealId: existingSeed == null ? meal.id : null,
        clearSavedMealId: existingSeed != null,
      );
      return result;
    } catch (e) {
      state = state.copyWith(isSaving: false);
      rethrow;
    }
  }
}

/// How many of the user's latest meals of the [recentMealsWindow]
/// „Zuletzt gegessen" reads.
const _recentMealsFetchLimit = 100;

/// „Zuletzt gegessen": up to three distinct meals of the last 14 days, the
/// ones usual at this time of day first ([rankRecentMeals]). Empty when
/// signed out; a failed fetch is an error the tracker simply hides.
final recentMealsProvider = FutureProvider.autoDispose<List<RecentMeal>>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const [];
  final meals = await ref
      .read(entryRepositoryProvider)
      .fetchRecentMeals(
        userId: userId,
        limit: _recentMealsFetchLimit,
        // Only what the ranking reads, and only its window (from before the
        // fetch: it holds every meal ranked after it).
        since: DateTime.now().subtract(recentMealsWindow),
        columns: 'id, tracked_at, title, ingredients',
      );
  return rankRecentMeals(meals, DateTime.now());
});

final mealTrackerProvider =
    NotifierProvider<MealTrackerNotifier, MealTrackerState>(
      MealTrackerNotifier.new,
    );
