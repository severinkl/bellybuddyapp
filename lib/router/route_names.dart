class RouteNames {
  RouteNames._();

  static const String welcome = 'welcome';
  static const String auth = 'auth';
  static const String registration = 'registration';
  static const String dashboard = 'dashboard';
  static const String mealTracker = 'meal-tracker';
  static const String mealTrackerEdit = 'meal-tracker-edit';
  static const String mealTrackerRepeat = 'meal-tracker-repeat';
  static const String toiletTracker = 'toilet-tracker';
  static const String gutFeelingTracker = 'gut-feeling-tracker';
  static const String drinkTracker = 'drink-tracker';
  static const String noteTracker = 'note-tracker';
  static const String buddyChat = 'buddy-chat';
  static const String buddyMemory = 'buddy-memory';
  static const String buddyReminders = 'buddy-reminders';
  static const String diary = 'diary';
  static const String discover = 'discover';
  static const String knowledge = 'knowledge';
  static const String discoverRecipes = 'discover-recipes';
  static const String me = 'me';
  static const String feedback = 'feedback';
  static const String settings = 'settings';
  static const String settingsProfile = 'settings-profile';
  static const String settingsNotifications = 'settings-notifications';
  static const String settingsAccount = 'settings-account';
  static const String shares = 'shares';
  static const String shareCreate = 'share-create';
  static const String dietitianConnect = 'dietitian-connect';
  static const String dietitianShareEdit = 'dietitian-share-edit';
  static const String recommendations = 'recommendations';
  static const String patterns = 'patterns';
  static const String patternsUnlocked = 'patterns-unlocked';
  static const String toleranceTest = 'tolerance-test';
  static const String progress = 'progress';
  static const String relief = 'relief';
  static const String reliefExercise = 'relief-exercise';
  static const String ingredientSuggestions = 'ingredient-suggestions';
  static const String recipes = 'recipes';
  static const String recipeNew = 'recipe_new';
  static const String recipeDetail = 'recipe_detail';
  static const String recipeEdit = 'recipe_edit';
  static const String collection = 'collection';
  static const String collectionRecipe = 'collection-recipe';
  static const String collectionRecipeAdapt = 'collection-recipe-adapt';
  static const String plus = 'plus';
  static const String upgradeRequired = 'upgrade-required';
  static const String healthConsent = 'health-consent';
  static const String buddyOnboarding = 'buddy-onboarding';
  static const String loading = 'loading';
  static const String streakCelebration = 'streak-celebration';
  static const String streakLost = 'streak-lost';
}

class RoutePaths {
  RoutePaths._();

  static const String welcome = '/welcome';
  static const String auth = '/auth';
  static const String registration = '/registration';
  static const String dashboard = '/dashboard';
  static const String mealTracker = '/meal-tracker';
  static const String mealTrackerEdit = '/meal-tracker/:id';
  static String mealTrackerEditFor(String id) => '/meal-tracker/$id';

  /// A new meal filled with meal [id]'s title and ingredients, at now (the
  /// diary's „Nochmal eintragen"); `extra` may carry the `MealEntry`.
  static const String mealTrackerRepeat = '/meal-tracker/:id/repeat';
  static String mealTrackerRepeatFor(String id) => '/meal-tracker/$id/repeat';
  static const String toiletTracker = '/toilet-tracker';
  static const String gutFeelingTracker = '/gut-feeling-tracker';
  static const String drinkTracker = '/drink-tracker';

  /// A note; `extra` may carry the `DateTime` to write it at, the
  /// `NoteEntry` to edit or the chat's `TrackerProposal<NoteProposal>` to
  /// fill a new one with.
  static const String noteTracker = '/note-tracker';

  /// The chat with the Belly Buddy (Home while its switch is off); query
  /// [buddyChatReminderParam]. Pushed in the app with a
  /// [BuddyChatDictation] as `extra`, it starts dictation (never from a
  /// link).
  static const String buddyChat = '/buddy-chat';

  /// What the Buddy remembers about the user (same gate as [buddyChat]).
  static const String buddyMemory = '/buddy-chat/memory';

  /// The open reminders set through the Buddy (same gate as [buddyChat]).
  static const String buddyReminders = '/buddy-chat/reminders';

  /// [buddyChat] from the reminder [reminderId].
  static String buddyChatWith({String? reminderId}) {
    final query = {buddyChatReminderParam: ?reminderId};
    return Uri(
      path: buddyChat,
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }

  static const String diary = '/diary';
  static const String discover = '/discover';
  static const String knowledge = '/discover/knowledge';
  static const String discoverRecipes = '/discover/recipes';
  static const String me = '/me';
  static const String feedback = '/me/feedback';
  static const String settings = '/settings';
  static const String settingsProfile = '/settings/profile';
  static const String settingsNotifications = '/settings/notifications';
  static const String settingsAccount = '/settings/account';
  static const String shares = '/shares';
  static const String shareCreate = '/shares/new';
  static const String dietitianConnect = '/shares/connect';
  static const String dietitianShareEdit = '/shares/:id/edit';
  static String dietitianShareEditFor(String id) => '/shares/$id/edit';
  static const String recommendations = '/recommendations';
  static const String patterns = '/patterns';
  static const String patternsUnlocked = '/patterns-unlocked';

  /// The Verträglichkeits-Test; `extra` may carry a `TestSubject` (its
  /// intro, started as `picked`), a `ToleranceTestProposed` (a proposal's
  /// intro, started as `proposed`) or `ToleranceTestPick` (the proposal or
  /// the group picker).
  static const String toleranceTest = '/patterns/test';
  static const String progress = '/progress';
  static const String relief = '/relief';
  static const String reliefExercise = '/relief/:id';
  static String reliefExerciseFor(String id) => '/relief/$id';
  static const String ingredientSuggestions = '/ingredient-suggestions';

  /// Alternativen with the search filled in with [name] (an ingredient).
  static String ingredientSuggestionsFor(String name) => Uri(
    path: ingredientSuggestions,
    queryParameters: {ingredientSuggestionsQueryParam: name},
  ).toString();
  static const String recipes = '/recipes';
  static const String recipeNew = '/recipe/new';
  static const String recipeDetail = '/recipe/:id';
  static const String recipeEdit = '/recipe/:id/edit';
  static String recipeDetailFor(String id) => '/recipe/$id';
  static String recipeEditFor(String id) => '/recipe/$id/edit';

  /// The collection over the bottom bar, for links from pages outside the
  /// shell (a root-level page can't push a shell branch's route).
  static const String collection = '/collection';

  /// [collection] without the recipes that have the subject ([kind] `group`
  /// or `ingredient`, its [key] and display [name]): „Rezepte ohne Zwiebel".
  static String collectionWithout({
    required String kind,
    required String key,
    required String name,
  }) => Uri(
    path: collection,
    queryParameters: {
      collectionWithoutParam: name,
      collectionWithoutKindParam: kind,
      collectionWithoutKeyParam: key,
    },
  ).toString();

  /// A recipe of the collection; `/recipe/:id` is an own recipe.
  static const String collectionRecipe = '/collection/:id';
  static const String collectionRecipeAdapt = '/collection/:id/adapt';
  static String collectionRecipeFor(String id) => '/collection/$id';
  static String collectionRecipeAdaptFor(String id) => '/collection/$id/adapt';

  /// The Belly Buddy Plus paywall (Home while the switch is off).
  static const String plus = '/plus';
  static const String upgradeRequired = '/upgrade-required';
  static const String healthConsent = '/health-consent';
  static const String buddyOnboarding = '/buddy-onboarding';
  static const String loading = '/loading';

  /// Today's streak celebration; `extra` carries the `StreakCelebration`
  /// (without one, Home).
  static const String streakCelebration = '/streak-celebration';

  /// The streak-lost moment; `extra` carries the `StreakLoss` (without
  /// one, Home).
  static const String streakLost = '/streak-lost';
}

/// The query parameters of [RoutePaths.collectionWithout]: the subject's
/// display name, kind and key.
const collectionWithoutParam = 'ohne';
const collectionWithoutKindParam = 'ohne_art';
const collectionWithoutKeyParam = 'ohne_key';

/// The query parameters of [RoutePaths.buddyChat]: the reminder the user
/// came from, the text to fill the input with, and `=1` to start dictation.
const buddyChatReminderParam = 'reminder';

/// The `extra` of [RoutePaths.buddyChat] that starts dictation as the chat
/// opens (the Home pill's microphone). In-app only: a URL cannot carry it.
class BuddyChatDictation {
  const BuddyChatDictation();
}

/// The query parameter of [RoutePaths.ingredientSuggestions] that fills in
/// its search.
const ingredientSuggestionsQueryParam = 'suche';

/// The query parameter of [RoutePaths.registration] (`=1`) that resumes the
/// wizard for a signed-in account: no sign-up steps.
const registrationResumeParam = 'resume';
