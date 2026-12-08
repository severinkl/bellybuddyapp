import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart'
    show AlternativesGeneration, AlternativesGenerationNotifier;
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/adapted_recipe.dart';
import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/models/drink.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/drink_entry.dart';
import 'package:belly_buddy/models/first_tip.dart';
import 'package:belly_buddy/models/ingredient_suggestion_group.dart';
import 'package:belly_buddy/models/knowledge_article.dart';
import 'package:belly_buddy/models/insight_rules.dart';
import 'package:belly_buddy/models/insight_source.dart';
import 'package:belly_buddy/models/intolerance_rules.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/progress.dart';
import 'package:belly_buddy/models/recipe.dart';
import 'package:belly_buddy/models/recommendation.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/models/user_recipe.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/practice_provider.dart';
import 'package:belly_buddy/models/practice_info.dart';
import 'package:belly_buddy/providers/first_tip_provider.dart';
import 'package:belly_buddy/providers/rating_provider.dart';
import 'package:belly_buddy/repositories/auth_repository.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/services/drink_service.dart' show RecentDrinks;
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/knowledge_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/services/journey_days_service.dart';
import 'package:belly_buddy/services/notifications/reminder_planner.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';
import 'package:belly_buddy/repositories/recipe_repository.dart';
import 'package:belly_buddy/repositories/recommendation_repository.dart';
import 'package:belly_buddy/repositories/user_recipe_repository.dart';
import 'package:belly_buddy/services/app_version_service.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/ingredient_service.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fixtures.dart';

// -- FakeAuthRepository --
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.signedIn = true,
    this.onSignedIn,
    this.onSignedOut,
    this.shouldFailEmailSignIn = false,
    this.signInErrorMessage = 'Login failed',
    this.signInEmail,
  }) {
    if (signedIn) {
      _currentUser = _buildUser();
      _currentSession = _buildSession();
    }
  }

  bool signedIn;
  void Function(User user)? onSignedIn;
  VoidCallback? onSignedOut;
  bool shouldFailEmailSignIn;
  String signInErrorMessage;

  /// Email the built Supabase [User] reports. Omit / pass null to simulate
  /// Apple second-sign-in (no email). Pass a real address to simulate
  /// Google. Pass an `@privaterelay.appleid.com` address to simulate
  /// Apple's Hide My Email.
  final String? signInEmail;

  final _authStateController = StreamController<AuthState>.broadcast();

  User? _currentUser;
  Session? _currentSession;

  Map<String, dynamic> _buildUserJson() => {
    'id': testUserId,
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': DateTime.now().toIso8601String(),
    if (signInEmail != null) 'email': signInEmail,
  };

  User? _buildUser() {
    return User.fromJson(_buildUserJson());
  }

  Session? _buildSession() {
    return Session.fromJson({
      'access_token': 'fake-access-token',
      'refresh_token': 'fake-refresh-token',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000,
      'user': _buildUserJson(),
    });
  }

  @override
  Stream<AuthState> get onAuthStateChange => _authStateController.stream;

  @override
  Future<AuthResponse> signInWithEmail(String email, String password) async {
    if (shouldFailEmailSignIn) {
      throw AuthException(signInErrorMessage);
    }
    signedIn = true;
    _currentUser = _buildUser();
    _currentSession = _buildSession();

    onSignedIn?.call(_currentUser!);
    _authStateController.add(
      AuthState(AuthChangeEvent.signedIn, _currentSession),
    );

    return AuthResponse(session: _currentSession, user: _currentUser);
  }

  /// How long [signUpWithEmail] takes after announcing the sign-in, as the
  /// real client does: the app's sign-in listeners run before the caller
  /// goes on.
  Duration? signUpDelay;

  /// How often [signUpWithEmail] was called.
  int signUpCount = 0;

  @override
  Future<AuthResponse> signUpWithEmail(String email, String password) async {
    signUpCount++;
    signedIn = true;
    _currentUser = _buildUser();
    _currentSession = _buildSession();

    onSignedIn?.call(_currentUser!);
    _authStateController.add(
      AuthState(AuthChangeEvent.signedIn, _currentSession),
    );
    final delay = signUpDelay;
    if (delay != null) await Future<void>.delayed(delay);

    return AuthResponse(session: _currentSession, user: _currentUser);
  }

  /// How often [signInWithGoogle] or [signInWithApple] was called.
  int oauthSignInCount = 0;

  @override
  Future<AuthResponse> signInWithGoogle() async {
    oauthSignInCount++;
    signedIn = true;
    _currentUser = _buildUser();
    _currentSession = _buildSession();

    onSignedIn?.call(_currentUser!);
    _authStateController.add(
      AuthState(AuthChangeEvent.signedIn, _currentSession),
    );

    return AuthResponse(session: _currentSession, user: _currentUser);
  }

  @override
  Future<AuthResponse> signInWithApple() async {
    oauthSignInCount++;
    signedIn = true;
    _currentUser = _buildUser();
    _currentSession = _buildSession();

    onSignedIn?.call(_currentUser!);
    _authStateController.add(
      AuthState(AuthChangeEvent.signedIn, _currentSession),
    );

    return AuthResponse(session: _currentSession, user: _currentUser);
  }

  @override
  Future<void> signOut() async {
    signedIn = false;
    _currentUser = null;
    _currentSession = null;

    onSignedOut?.call();
    _authStateController.add(const AuthState(AuthChangeEvent.signedOut, null));
  }

  /// The server ended the session (its refresh failed): signed out without
  /// the app asking.
  void simulateServerSignOut() {
    signedIn = false;
    _currentUser = null;
    _currentSession = null;
    _authStateController.add(const AuthState(AuthChangeEvent.signedOut, null));
  }

  @override
  Future<void> resetPassword(String email) async {}

  @override
  Future<UserResponse> updatePassword(String newPassword) async =>
      UserResponse.fromJson(_buildUserJson());

  @override
  Future<void> deleteAccount() async {}

  @override
  String? detectAuthMethod() => 'email';

  @override
  User? get currentUser => _currentUser;

  @override
  bool get isAuthenticated => signedIn;

  void dispose() {
    _authStateController.close();
  }
}

// -- FakeProfileRepository --
class FakeProfileRepository implements ProfileRepository {
  UserProfile? _profile;
  DateTime? _lastTutorialSeenAt;
  bool _tutorialUpdateCalled = false;

  void seedProfile(UserProfile profile) => _profile = profile;

  /// Like core's sign-up trigger: an empty row (no answers, no consent, not
  /// registered) exists for [userId] right after the account is created.
  /// Wire it to [FakeAuthRepository.onSignedIn] for a sign-up.
  void simulateTriggerRow([String userId = testUserId]) =>
      _profile ??= UserProfile(userId: userId);

  /// Email on the most recently created/updated profile, for tests.
  String? get lastWrittenEmail => _profile?.email;
  DateTime? get lastTutorialSeenAt => _lastTutorialSeenAt;
  bool get tutorialUpdateCalled => _tutorialUpdateCalled;

  @override
  Future<UserProfile?> getProfile(String userId) async => _profile;
  @override
  Future<void> createProfile(String userId, UserProfile profile) async =>
      _profile = profile.copyWith(userId: userId);

  /// Number of [updateProfile] calls.
  int updateWrites = 0;

  /// Like the real one: leaves the weekly tips (setWeeklyTips' column) and
  /// the opt-in marker (markNotificationOptIn's) alone.
  @override
  Future<void> updateProfile(String userId, UserProfile profile) async {
    updateWrites++;
    _profile = profile.copyWith(
      userId: userId,
      weeklyTipsEnabled:
          _profile?.weeklyTipsEnabled ?? profile.weeklyTipsEnabled,
      notificationOptInAt: _profile?.notificationOptInAt,
    );
  }

  /// Number of [markNotificationOptIn] calls.
  int optInWrites = 0;

  /// When set, [markNotificationOptIn] throws it instead of writing.
  Object? optInError;

  /// Like the server: set only while null; a marker once set is kept.
  @override
  Future<({DateTime at, bool first})> markNotificationOptIn(
    String userId, {
    DateTime? now,
  }) async {
    optInWrites++;
    final error = optInError;
    if (error != null) throw error;
    final at = (now ?? DateTime.now()).toUtc();
    final first = _profile?.notificationOptInAt == null;
    if (first) _profile = _profile?.copyWith(notificationOptInAt: at);
    return (at: at, first: first);
  }

  @override
  Future<void> updateTutorialSeenAt(String userId, DateTime? value) async {
    _tutorialUpdateCalled = true;
    _lastTutorialSeenAt = value;
    _profile = _profile?.copyWith(tutorialSeenAt: value);
  }

  /// When set, [setWeeklyTips] throws it instead of writing.
  Object? weeklyTipsError;

  /// The values [setWeeklyTips] was called with, in order.
  final List<bool> weeklyTipsWrites = [];

  @override
  Future<void> setWeeklyTips(String userId, bool enabled) async {
    weeklyTipsWrites.add(enabled);
    final error = weeklyTipsError;
    if (error != null) throw error;
    _profile = _profile?.copyWith(weeklyTipsEnabled: enabled);
  }

  /// Number of [acceptHealthConsent] calls, for tests.
  int acceptHealthConsentCount = 0;

  /// When set, [acceptHealthConsent] throws it instead of writing.
  Object? acceptHealthConsentError;

  /// The profile as last written, for asserting persisted consent fields.
  UserProfile? get storedProfile => _profile;

  /// Number of [markPatternsUnlocked] calls.
  int patternsUnlockedWrites = 0;

  /// When set, [markPatternsUnlocked] throws it instead of writing.
  Object? patternsUnlockedError;

  /// Like the server: a marker once set is kept.
  @override
  Future<DateTime> markPatternsUnlocked(String userId, {DateTime? now}) async {
    patternsUnlockedWrites++;
    final error = patternsUnlockedError;
    if (error != null) throw error;
    final at = _profile?.patternsUnlockedAt ?? (now ?? DateTime.now()).toUtc();
    _profile = _profile?.copyWith(patternsUnlockedAt: at);
    return at;
  }

  @override
  Future<DateTime> acceptHealthConsent(String userId, {DateTime? now}) async {
    acceptHealthConsentCount++;
    final error = acceptHealthConsentError;
    if (error != null) throw error;
    final acceptedAt = (now ?? DateTime.now()).toUtc();
    _profile = _profile?.copyWith(
      healthConsentAt: acceptedAt,
      privacyPolicyVersion: AppConstants.privacyPolicyVersion,
    );
    return acceptedAt;
  }
}

// -- FakeEntryRepository --
class FakeEntryRepository implements EntryRepository {
  FakeEntryRepository({
    this.throwOnUpdate = false,
    this.throwOnDelete = false,
    this.countInsertsAsActivity = false,
  });

  /// When true, [updateEntry] throws on invocation. Used in tests that verify
  /// the screen stays open and surfaces the error rather than popping.
  final bool throwOnUpdate;

  /// When true, [deleteByType] throws on invocation (a delete that fails).
  final bool throwOnDelete;

  /// When true, [insertEntry] adds the row's local `tracked_at` day to the
  /// activity days, so the Buddy's refresh after a log sees it.
  final bool countInsertsAsActivity;

  final List<Map<String, dynamic>> _inserted = [];

  /// How many of the next [insertEntry] calls fail.
  int insertFailures = 0;

  /// Meal payloads that were inserted via [insertEntry], reconstructed as
  /// [MealEntry]s for easy assertions in tests.
  final List<MealEntry> addedMeals = [];

  /// Meal payloads that were passed to [updateEntry], reconstructed as
  /// [MealEntry]s (the id is taken from the `updateEntry` argument and merged
  /// into the data map before parsing).
  final List<MealEntry> updatedMeals = [];

  List<Map<String, dynamic>> get inserted => _inserted;

  /// The (type, id) of every [deleteByType] call, in order.
  final List<(String, String)> deleted = [];

  /// The (table, id, data) of every [updateEntry] call, in order.
  final List<(String, String, Map<String, dynamic>)> updates = [];
  EntryQueryResult _result = testEntryQueryResult();

  void seedResult(EntryQueryResult result) => _result = result;

  Set<DateTime> _activityDays = {};

  /// Number of [fetchActivityDays] calls.
  int activityDaysFetchCount = 0;

  /// The range of every [fetchActivityDays] call, in order.
  final List<({DateTime since, DateTime? until})> activityDaysFetches = [];

  void seedActivityDays(Set<DateTime> days) => _activityDays = days;

  @override
  Future<Set<DateTime>> fetchActivityDays({
    required String userId,
    required DateTime since,
    DateTime? until,
  }) async {
    activityDaysFetchCount++;
    activityDaysFetches.add((since: since, until: until));
    final from = DateTime(since.year, since.month, since.day);
    final to = until == null
        ? null
        : DateTime(until.year, until.month, until.day);
    return _activityDays.where((d) {
      final day = DateTime(d.year, d.month, d.day);
      return !day.isBefore(from) && (to == null || day.isBefore(to));
    }).toSet();
  }

  /// What [fetchInsightSource] returns.
  InsightSource insightSource = const InsightSource(
    meals: [],
    gutFeelings: [],
    activityTimes: [],
  );

  /// When set, [fetchInsightSource] throws it.
  Object? insightSourceError;

  /// How often [fetchInsightSource] was called.
  int insightSourceCalls = 0;

  /// The `userId` and `now` of each [fetchInsightSource] call, in order.
  final insightSourceRequests = <({String userId, DateTime now})>[];

  /// While true, each [fetchInsightSource] call waits for its own completer,
  /// added to [heldInsightSources], so overlapping fetches can finish in any
  /// order.
  bool holdInsightSource = false;
  final heldInsightSources = <Completer<InsightSource>>[];

  @override
  Future<InsightSource> fetchInsightSource({
    required String userId,
    required DateTime now,
  }) async {
    insightSourceCalls++;
    insightSourceRequests.add((userId: userId, now: now));
    if (holdInsightSource) {
      final held = Completer<InsightSource>();
      heldInsightSources.add(held);
      return held.future;
    }
    final error = insightSourceError;
    if (error != null) throw error;
    return insightSource;
  }

  /// What [fetchProgressSource] returns.
  ProgressSource progressSource = const ProgressSource(
    gutFeelings: [],
    toilets: [],
    otherTimes: [],
  );

  /// When set, [fetchProgressSource] throws it.
  Object? progressSourceError;

  /// The `userId` and `now` of each [fetchProgressSource] call, in order.
  final progressSourceRequests = <({String userId, DateTime now})>[];

  /// While true, each [fetchProgressSource] call waits for its own
  /// completer, added to [heldProgressSources].
  bool holdProgressSource = false;
  final heldProgressSources = <Completer<ProgressSource>>[];

  @override
  Future<ProgressSource> fetchProgressSource({
    required String userId,
    required DateTime now,
  }) async {
    progressSourceRequests.add((userId: userId, now: now));
    if (holdProgressSource) {
      final held = Completer<ProgressSource>();
      heldProgressSources.add(held);
      return held.future;
    }
    final error = progressSourceError;
    if (error != null) throw error;
    return progressSource;
  }

  @override
  Future<List<MealEntry>> fetchRecentMeals({
    required String userId,
    int? limit,
    DateTime? since,
    String columns = '*',
  }) async => _result.meals;

  /// What [fetchLatestBefore] answers.
  LatestEntries latestBefore = const LatestEntries();

  /// The `before` of every [fetchLatestBefore] call, in order.
  final List<DateTime> latestBeforeRequests = [];

  /// Like the real one: the Klo entry only when asked for.
  @override
  Future<LatestEntries> fetchLatestBefore({
    required String userId,
    required DateTime before,
    bool withToilet = false,
  }) async {
    latestBeforeRequests.add(before);
    final l = latestBefore;
    return withToilet
        ? l
        : LatestEntries(meal: l.meal, drink: l.drink, gutFeeling: l.gutFeeling);
  }

  /// When set, [fetchForDate] throws it (a day that fails to load).
  Object? fetchForDateError;

  /// When set, [fetchEntry] throws it (offline).
  Object? fetchEntryError;

  /// The ids [fetchEntry] was asked for, in order.
  final List<String> fetchedEntries = [];

  /// While set, [fetchEntry] answers only once the test completes it (the
  /// answer as the result was when it was asked).
  Completer<void>? fetchHold;

  /// The entry [id] of [type] among the seeded result ([seedResult]).
  @override
  Future<EntryQueryResult> fetchEntry({
    required String userId,
    required DiaryEntryType type,
    required String id,
  }) async {
    fetchedEntries.add(id);
    final error = fetchEntryError;
    if (error != null) throw error;
    final r = _result;
    if (fetchHold case final hold?) await hold.future;
    bool hit(String entryId) => entryId == id;
    return EntryQueryResult(
      meals: [
        if (type == DiaryEntryType.meal) ...r.meals.where((e) => hit(e.id)),
      ],
      toiletEntries: [
        if (type == DiaryEntryType.toilet)
          ...r.toiletEntries.where((e) => hit(e.id)),
      ],
      gutFeelings: [
        if (type == DiaryEntryType.gutFeeling)
          ...r.gutFeelings.where((e) => hit(e.id)),
      ],
      drinks: [
        if (type == DiaryEntryType.drink) ...r.drinks.where((e) => hit(e.id)),
      ],
      notes: [
        if (type == DiaryEntryType.note) ...r.notes.where((e) => hit(e.id)),
      ],
    );
  }

  @override
  Future<EntryQueryResult> fetchForDate({
    required String userId,
    required DateTime date,
    bool ordered = false,
  }) async {
    final error = fetchForDateError;
    if (error != null) throw error;
    return _result;
  }

  /// While set, every insert waits for it.
  Completer<void>? insertHold;

  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    await insertHold?.future;
    if (insertFailures > 0) {
      insertFailures--;
      throw Exception('fake insert failure');
    }
    _inserted.add(data);
    if (table == 'meal_entries') {
      addedMeals.add(MealEntry.fromJson(data));
    }
    if (countInsertsAsActivity) {
      final at = wallClockFromWire(data['tracked_at'] as String);
      _activityDays = {..._activityDays, startOfDay(at)};
    }
  }

  @override
  Future<void> updateEntry(
    String table,
    String id,
    Map<String, dynamic> data,
  ) async {
    if (throwOnUpdate) throw Exception('fake update failure');
    updates.add((table, id, data));
    if (table == 'meal_entries') {
      updatedMeals.add(MealEntry.fromJson({...data, 'id': id}));
    }
  }

  @override
  Future<void> deleteByType(String type, String id) async {
    deleted.add((type, id));
    if (throwOnDelete) throw Exception('fake delete failure');
  }
}

// -- FakeDrinkRepository --
class FakeDrinkRepository implements DrinkRepository {
  List<Drink> _drinks = [testDrink()];

  void seedDrinks(List<Drink> drinks) => _drinks = drinks;

  /// The ids [fetchRecentDrinks] returns; null: every seeded drink.
  List<String>? recentDrinkIds;

  @override
  Future<List<Drink>> fetchAll() async => _drinks;
  @override
  Future<Map<String, int>> fetchDayAmounts(String userId, DateTime day) async {
    dayTotalFetches.add(day);
    return {'fake-drink-day': 500};
  }

  /// What [fetchLastEntry] returns; null: the user has no entries.
  DrinkEntry? lastEntry = testDrinkEntry();

  /// How often [fetchLastEntry] was called.
  int lastEntryFetches = 0;
  @override
  Future<DrinkEntry?> fetchLastEntry(String userId) async {
    lastEntryFetches++;
    return lastEntry;
  }

  /// What [fetchLastAmountFor] returns per drink id; missing: never entered.
  final Map<String, int> lastAmounts = {};
  @override
  Future<int?> fetchLastAmountFor(String userId, String drinkId) async =>
      lastAmounts[drinkId];

  /// The day of every [fetchDayAmounts] call, in order.
  final List<DateTime> dayTotalFetches = [];
  @override
  Future<RecentDrinks> fetchRecentDrinks(String userId) async => (
    ids: recentDrinkIds ?? _drinks.map((d) => d.id).toList(),
    // None known: the amount is looked up ([fetchLastAmountFor]).
    lastAmounts: const <String, int?>{},
  );

  /// Thrown by the next [insertDrink] calls while set.
  Object? insertError;

  /// Set: the next [insertDrink] finds this drink added meanwhile (by a
  /// save at the same moment) and fails as the server's one-per-name rule
  /// does.
  Drink? addedMeanwhile;

  @override
  Future<Drink> insertDrink(String name, {required String userId}) async {
    if (insertError case final error?) throw error;
    if (addedMeanwhile case final other?) {
      addedMeanwhile = null;
      _drinks = [..._drinks, other];
      throw StateError('one own drink per name');
    }
    final drink = testDrink(id: 'new-drink', name: name, addedByUserId: userId);
    _drinks = [..._drinks, drink];
    return drink;
  }

  /// Drinks removed from the list; they stay in the DB.
  List<Drink> archivedDrinks = [];

  /// The ids [archiveDrink] was called with, in order.
  final List<String> archiveCalls = [];

  /// The ids [restoreDrink] was called with, in order.
  final List<String> restoreCalls = [];

  /// How many of the next [archiveDrink] / [restoreDrink] calls fail.
  int archiveFailures = 0;
  int restoreFailures = 0;

  @override
  Future<void> archiveDrink(String drinkId) async {
    archiveCalls.add(drinkId);
    if (archiveFailures > 0) {
      archiveFailures--;
      throw Exception('fake archive failure');
    }
    archivedDrinks = [
      ...archivedDrinks,
      ..._drinks.where((d) => d.id == drinkId),
    ];
    _drinks = _drinks.where((d) => d.id != drinkId).toList();
  }

  @override
  Future<void> restoreDrink(String drinkId) async {
    restoreCalls.add(drinkId);
    if (restoreFailures > 0) {
      restoreFailures--;
      throw Exception('fake restore failure');
    }
    _drinks = [..._drinks, ...archivedDrinks.where((d) => d.id == drinkId)];
    archivedDrinks = archivedDrinks.where((d) => d.id != drinkId).toList();
  }

  @override
  Future<List<Drink>> fetchArchivedOwn(String userId) async => archivedDrinks;
}

// -- FakeIngredientRepository --
class FakeIngredientRepository implements IngredientRepository {
  /// [groups] are the suggestion groups it answers with; by default one new.
  FakeIngredientRepository({List<IngredientSuggestionGroup>? groups})
    : groups = groups ?? [testSuggestionGroup()];

  final List<IngredientSuggestionGroup> groups;

  @override
  Future<List<IngredientSearchResult>> search(
    String query, {
    required String? userId,
    int limit = 10,
  }) async => [testIngredientSearchResult(name: query)];
  @override
  Future<void> insertIfNew(String name, {required String? userId}) async {}
  @override
  Future<void> deleteUserIngredient(String id) async {}
  @override
  Future<List<IngredientSuggestionGroup>> fetchSuggestionGroups(
    String userId,
  ) async => groups;
  @override
  Future<void> markAllSeen(List<String> ids) async {}
  @override
  Future<void> dismissSuggestions(List<String> ids) async {}
  @override
  Future<int> fetchNewCount(String userId) async => 0;
}

// -- FakeRecipeRepository --
class FakeRecipeRepository implements RecipeRepository {
  List<Recipe> collection = [testRecipe()];
  IntoleranceRules? rules = testIntoleranceRules();
  List<FavoriteRecipe> favorites = [];

  /// Thrown by [fetchCollection] when set.
  Object? collectionError;

  /// Thrown by [addFavorite] and [removeFavorite] when set.
  Object? favoriteError;

  /// Thrown by [fetchFavorites] when set.
  Object? favoritesError;

  /// Thrown by [fetchIntoleranceRules] when set.
  Object? rulesError;

  /// Recipe ids passed to [addFavorite] / [removeFavorite], failed calls too.
  final added = <String>[];
  final removed = <String>[];

  /// How often the rules, the favourites and the collection were fetched.
  int rulesFetches = 0;
  int favoritesFetches = 0;
  int collectionFetches = 0;

  @override
  Future<List<Recipe>> fetchCollection() async {
    collectionFetches++;
    if (collectionError case final error?) throw error;
    return collection;
  }

  @override
  Future<List<FavoriteRecipe>> fetchFavorites(String userId) async {
    favoritesFetches++;
    if (favoritesError case final error?) throw error;
    return favorites;
  }

  @override
  Future<void> addFavorite(String userId, String recipeId) async {
    added.add(recipeId);
    if (favoriteError case final error?) throw error;
    favorites = [FavoriteRecipe(recipeId, DateTime.now()), ...favorites];
  }

  @override
  Future<void> removeFavorite(String userId, String recipeId) async {
    removed.add(recipeId);
    if (favoriteError case final error?) throw error;
    favorites = [
      for (final f in favorites)
        if (f.recipeId != recipeId) f,
    ];
  }

  @override
  Future<IntoleranceRules?> fetchIntoleranceRules() async {
    rulesFetches++;
    if (rulesError case final error?) throw error;
    return rules;
  }

  /// Answers [adapt]; by default [testAdaptedRecipe] for the recipe.
  Future<AdaptedRecipe> Function(String recipeId)? onAdapt;

  /// How often [adapt] was called.
  int adaptCalls = 0;

  @override
  Future<AdaptedRecipe> adapt(String recipeId) async {
    adaptCalls++;
    return await onAdapt?.call(recipeId) ??
        testAdaptedRecipe(recipeId: recipeId);
  }
}

/// An `adapt-recipe` answer: Honig swapped for Ahornsirup, the second step
/// changed for it.
AdaptedRecipe testAdaptedRecipe({
  String recipeId = 'recipe-1',
  String title = 'Porridge mit Ahornsirup',
  List<AdaptedIngredient> ingredients = const [
    AdaptedIngredient(amount: '50 g', name: 'Haferflocken'),
    AdaptedIngredient(amount: '200 ml', name: 'Haferdrink'),
    AdaptedIngredient(amount: '1 EL', name: 'Ahornsirup', replaces: 'Honig'),
  ],
  List<String> removed = const [],
  List<AdaptedStep> steps = const [
    AdaptedStep('Haferflocken im Haferdrink aufkochen.'),
    AdaptedStep('Mit Ahornsirup süßen.', changed: true),
  ],
  String note = 'Ich hab Honig gegen Ahornsirup getauscht.',
}) => AdaptedRecipe(
  recipeId: recipeId,
  title: title,
  ingredients: ingredients,
  removed: removed,
  steps: steps,
  note: note,
);

// -- FakeUserRecipeRepository --
class FakeUserRecipeRepository implements UserRecipeRepository {
  FakeUserRecipeRepository({List<UserRecipe>? seed}) : _recipes = [...?seed];

  final List<UserRecipe> _recipes;

  void seedRecipes(List<UserRecipe> recipes) {
    _recipes
      ..clear()
      ..addAll(recipes);
  }

  @override
  Future<List<UserRecipe>> fetchForUser(String userId) async =>
      List.unmodifiable(_recipes);

  @override
  Future<List<UserRecipe>> searchForUser(String userId, String query) async {
    final q = query.toLowerCase();
    return _recipes
        .where((r) => r.title.toLowerCase().contains(q))
        .toList(growable: false);
  }

  @override
  Future<UserRecipe> create({
    required String userId,
    required String title,
    required List<String> ingredients,
    String? imageUrl,
    List<String> instructions = const [],
    List<String?>? ingredientAmounts,
    String? adaptedFromRecipeId,
  }) async {
    final created = testUserRecipe(
      id: 'rec-${_recipes.length + 1}',
      userId: userId,
      title: title,
      ingredients: ingredients,
      imageUrl: imageUrl,
      instructions: instructions,
      ingredientAmounts: ingredientAmounts,
      adaptedFromRecipeId: adaptedFromRecipeId,
    );
    _recipes.add(created);
    return created;
  }

  @override
  Future<UserRecipe> update({
    required String id,
    required String title,
    required List<String> ingredients,
    String? imageUrl,
    required List<String> instructions,
    required List<String?>? ingredientAmounts,
  }) async {
    final i = _recipes.indexWhere((r) => r.id == id);
    if (i < 0) throw StateError('UserRecipe $id not found');
    final old = _recipes[i];
    final next = testUserRecipe(
      id: id,
      userId: old.userId,
      title: title,
      ingredients: ingredients,
      imageUrl: imageUrl,
      instructions: instructions,
      ingredientAmounts: ingredientAmounts,
      adaptedFromRecipeId: old.adaptedFromRecipeId,
    );
    _recipes[i] = next;
    return next;
  }

  @override
  Future<void> delete(String id) async {
    _recipes.removeWhere((r) => r.id == id);
  }
}

// -- FakeRecommendationRepository --
class FakeRecommendationRepository implements RecommendationRepository {
  /// [sets], newest first; by default one set, seen on 1.11.2026, so
  /// nothing is new.
  FakeRecommendationRepository({List<Recommendation>? sets})
    : sets = sets ?? [testRecommendation(seenAt: DateTime.utc(2026, 11))];

  List<Recommendation> sets;
  int fetchCount = 0;

  @override
  Future<List<Recommendation>> fetchByUserId(String userId) async {
    fetchCount++;
    return sets;
  }

  /// Thrown by [markSeen] when set.
  Object? markError;

  /// The ids of every [markSeen], in order.
  final List<List<String>> marked = [];

  @override
  Future<void> markSeen(String userId, List<String> ids) async {
    marked.add(ids);
    if (markError case final error?) throw error;
    final now = DateTime.now().toUtc();
    sets = [
      for (final s in sets)
        s.seenAt == null && ids.contains(s.id) ? s.copyWith(seenAt: now) : s,
    ];
  }

  @override
  Future<void> updateFeedback({
    required String id,
    required RecommendationState state,
    String? dislikeComment,
  }) async {}

  /// The set a first-tip request saves: put first into [sets], then
  /// answered as its id and number of tips. Null: an answer without id or
  /// tips.
  Recommendation? firstTipSet;

  /// Thrown by [requestFirstTip] when set (after [firstTipGate]).
  Object? firstTipError;

  /// When set, [requestFirstTip] waits for it (an AI call on its way).
  Completer<void>? firstTipGate;

  /// Every [requestFirstTip], in order.
  final List<({List<String> intolerances, String? diet})> firstTipRequests = [];

  /// Asked as each [requestFirstTip] arrives: whether the user is opted in
  /// to the weekly tips on the server then (e.g. the stored profile of a
  /// [FakeProfileRepository]).
  bool Function()? optedIn;

  /// What [optedIn] answered at each [requestFirstTip], in order; null
  /// while it is unset.
  final List<bool?> firstTipRequestOptIns = [];

  @override
  Future<FirstTipResult> requestFirstTip({
    required List<String> intolerances,
    required String? diet,
  }) async {
    firstTipRequestOptIns.add(optedIn?.call());
    firstTipRequests.add((intolerances: intolerances, diet: diet));
    await firstTipGate?.future;
    if (firstTipError case final error?) throw error;
    final set = firstTipSet;
    if (set == null) return const FirstTipResult(tips: 0);
    sets = [set, ...sets];
    return FirstTipResult(id: set.id, tips: set.recommendations.length);
  }
}

/// A [FirstTipNotifier] that asks nothing: [accept] counts the calls in
/// [accepts] and answers [acceptResult].
class FakeFirstTipNotifier extends FirstTipNotifier {
  int accepts = 0;
  FirstTipAcceptance acceptResult = FirstTipAcceptance.started;

  @override
  Future<FirstTipAcceptance> accept() async {
    accepts++;
    return acceptResult;
  }
}

// -- FakeMealMediaRepository --
class FakeMealMediaRepository implements MealMediaRepository {
  FakeMealMediaRepository({this.uploadResult = 'test-user/image.jpg'});

  /// URL returned from [uploadMealImage] — override in tests that need to
  /// assert specific image URLs end-to-end.
  final String uploadResult;

  @override
  Future<String> uploadMealImage({
    required String userId,
    required Uint8List fileBytes,
    required String extension,
  }) async => uploadResult;
  @override
  Future<Map<String, dynamic>> analyzeMealImage(
    Uint8List bytes,
    String filename,
  ) async => {
    'title': 'Erkanntes Gericht',
    'ingredients': ['Reis', 'Gemüse'],
  };
  @override
  Future<int> refreshSuggestions() async => 0;
  @override
  Future<String?> resolveSignedUrl(String? urlOrPath) async => urlOrPath;
}

// -- testUserRecipe factory --

UserRecipe testUserRecipe({
  String id = 'rec-1',
  String userId = 'user-1',
  String title = 'Curry mit Reis',
  List<String> ingredients = const ['Reis', 'Curry'],
  String? imageUrl,
  List<String> instructions = const [],
  List<String?>? ingredientAmounts,
  String? adaptedFromRecipeId,
  DateTime? createdAt,
}) => UserRecipe(
  id: id,
  userId: userId,
  title: title,
  ingredients: ingredients,
  imageUrl: imageUrl,
  instructions: instructions,
  ingredientAmounts: ingredientAmounts,
  adaptedFromRecipeId: adaptedFromRecipeId,
  createdAt: createdAt ?? DateTime.utc(2026, 4, 24),
  updatedAt: createdAt ?? DateTime.utc(2026, 4, 24),
);

// -- FakeNotificationScheduler --
/// Records the plans scheduled ([scheduleAll]; empty: cancelled).
class FakeNotificationScheduler implements NotificationScheduler {
  final plans = <List<PlannedNotification>>[];
  int cancelAlls = 0;

  /// [scheduleAll] calls, also those that failed.
  int calls = 0;

  /// While set, [scheduleAll] waits for it first.
  Future<void>? gate;

  /// When set, the next [scheduleAll] throws it (and records nothing).
  Object? nextError;

  @override
  Future<void> scheduleAll(List<PlannedNotification> plan) async {
    calls++;
    await gate;
    final error = nextError;
    nextError = null;
    if (error != null) throw error;
    plans.add(plan);
  }

  /// The chat reminders scheduled ([scheduleChatReminders]), in order.
  final chatReminderSyncs = <List<ChatReminder>>[];

  @override
  Future<void> scheduleChatReminders(List<ChatReminder> reminders) async =>
      chatReminderSyncs.add([...reminders]);

  @override
  Future<void> cancelAll() async => cancelAlls++;
}

// -- FakeNotificationRepository --
class FakeNotificationRepository implements NotificationRepository {
  int syncCount = 0;

  /// What [permissionStatus] reports.
  NotificationPermission permission = NotificationPermission.granted;

  @override
  Future<NotificationPermission> permissionStatus() async => permission;

  /// The plans [syncNotifications] got, in order.
  final plans = <List<PlannedNotification>>[];

  @override
  Future<void> syncNotifications(
    List<PlannedNotification> plan, {
    required bool granted,
  }) async {
    syncCount++;
    plans.add(plan);
  }

  /// The chat reminders [syncChatReminders] got, in order.
  final chatReminderSyncs = <List<ChatReminder>>[];

  @override
  Future<void> syncChatReminders(List<ChatReminder> reminders) async =>
      chatReminderSyncs.add([...reminders]);

  /// How often [cancelAll] was called.
  int cancelAlls = 0;

  @override
  Future<void> cancelAll() async => cancelAlls++;
  @override
  Stream<RemoteMessage> get onForegroundMessage => const Stream.empty();
  @override
  Stream<RemoteMessage> get onMessageOpenedApp => const Stream.empty();
  @override
  Future<RemoteMessage?> getInitialMessage() async => null;
  @override
  String? extractRoute(RemoteMessage message) => null;
  @override
  Future<bool> requestPermission() async => true;

  /// How often [requestAllPermissions] was called.
  int requests = 0;

  /// The answer to the OS dialog, which [requestAllPermissions] shows
  /// while [permission] is never asked; [permission] follows it, as on iOS.
  /// Denied, it asks nothing and reports false.
  bool grantOnRequest = true;

  @override
  Future<bool> requestAllPermissions() async {
    requests++;
    if (permission == NotificationPermission.notDetermined) {
      permission = grantOnRequest
          ? NotificationPermission.granted
          : NotificationPermission.denied;
    }
    return permission == NotificationPermission.granted;
  }

  /// How often [openNotificationSettings] opened the system settings.
  int settingsOpened = 0;

  /// Whether [openNotificationSettings] manages to open them.
  bool settingsOpen = true;

  @override
  Future<bool> openNotificationSettings() async {
    if (settingsOpen) settingsOpened++;
    return settingsOpen;
  }

  /// How often [registerToken] / [clearToken] were called.
  int tokenRegistrations = 0, tokenClears = 0;

  @override
  Future<bool> registerToken() async {
    tokenRegistrations++;
    return tokenRegistrationOk;
  }

  /// Whether [registerToken] succeeds.
  bool tokenRegistrationOk = true;

  @override
  Future<void> clearToken() async => tokenClears++;
}

class FakeBuddyRepository implements BuddyRepository {
  final Map<String, BuddyState> store = {};
  int fetchCount = 0;
  int saveCount = 0;
  bool throwOnFetch = false;
  bool throwOnSave = false;

  /// When set, [save] throws it (a refusal like the database's checks).
  Object? saveError;

  /// While set and not completed, every [fetch] (or [save]) waits for it
  /// (a slow or hanging backend).
  Completer<void>? fetchHold;
  Completer<void>? saveHold;

  /// The `retry` argument of every [fetch], in order.
  final List<bool> fetchRetries = [];

  @override
  Future<BuddyState?> fetch(String userId, {bool retry = true}) async {
    fetchCount++;
    fetchRetries.add(retry);
    if (fetchHold case final hold?) await hold.future;
    if (throwOnFetch) throw Exception('fetch failed');
    return store[userId];
  }

  @override
  Future<void> save(String userId, BuddyState state) async {
    saveCount++;
    if (saveHold case final hold?) await hold.future;
    if (throwOnSave) throw Exception('save failed');
    if (saveError case final error?) throw error;
    store[userId] = state.copyWith(userId: userId);
  }
}

// -- FakeBuddyNotifier --

/// A loaded Buddy status: a [BuddyState] row named [name] with the streak
/// figures.
BuddyStatus buddyStatus({
  String userId = testUserId,
  String name = 'Bubu',
  int? goal,
  int savers = 0,
  DateTime? onboardingCompletedAt,
  bool hasRow = true,
  int streak = 0,
  bool todayCounted = false,
  Set<DateTime> weekDays = const {},
  List<BuddyAnnouncement> announcements = const [],
  Map<BuddyAnnouncement, String> announcementKeys = const {},
  int? brokenRun,
}) => BuddyStatus(
  state: BuddyState(
    userId: userId,
    name: name,
    streakGoal: goal,
    savers: savers,
    onboardingCompletedAt: onboardingCompletedAt,
  ),
  hasRow: hasRow,
  streak: streak,
  todayCounted: todayCounted,
  weekDays: weekDays,
  announcements: announcements,
  announcementKeys: announcementKeys,
  brokenRun: brokenRun,
);

/// [BuddyNotifier] serving [initial] (none: no Buddy) without a backend.
/// Records names and goals: [setName] publishes the new name like the real
/// one, or throws while [failRename]; [setStreakGoal] throws while
/// [failGoal]. [push] publishes a status like a finished refresh.
class FakeBuddyNotifier extends BuddyNotifier {
  FakeBuddyNotifier([FutureOr<BuddyStatus?> Function()? initial])
    : _initial = initial;

  final FutureOr<BuddyStatus?> Function()? _initial;

  bool failRename = false;

  /// When set, [setName] throws it (instead of [failRename]'s error).
  Object? renameError;
  bool failGoal = false;
  final List<String> names = [];
  final List<int?> goals = [];

  /// When set, [setName] / [setStreakGoal] wait for it (a slow save).
  Future<void>? nameSave, goalSave;

  @override
  Future<BuddyStatus?> build() async => _initial?.call();

  @override
  Future<void> setName(String name) async {
    names.add(name);
    await nameSave;
    if (renameError case final error?) throw error;
    if (failRename) throw Exception('offline');
    final s = state.value!;
    push(
      BuddyStatus(
        state: s.state.copyWith(name: name),
        hasRow: true,
        streak: s.streak,
        todayCounted: s.todayCounted,
        weekDays: s.weekDays,
      ),
    );
  }

  @override
  Future<void> setStreakGoal(int? goal) async {
    goals.add(goal);
    await goalSave;
    if (failGoal) throw Exception('offline');
  }

  void push(BuddyStatus? status) => state = AsyncData(status);
}

/// An [InsightSource] with [activeDays] distinct active days and
/// [gutFeelings] gut-feeling entries, one per day at 09:00 on the days
/// before [now]'s, so all of them are in the insights' window as of [now].
/// Pass the clock the insights compute with ([buddyClockProvider]): pin it
/// to a fixed [now], never pair a fixed [now] with the real clock.
InsightSource insightSourceFor({
  required int activeDays,
  required int gutFeelings,
  required DateTime now,
}) {
  assert(
    activeDays < InsightRules.windowDays &&
        gutFeelings < InsightRules.windowDays,
  );
  DateTime dayBefore(int i) =>
      DateTime(now.year, now.month, now.day - 1 - i, 9);
  return InsightSource(
    meals: const [],
    gutFeelings: [
      for (var i = 0; i < gutFeelings; i++)
        testGutFeelingEntry(trackedAt: dayBefore(i)),
    ],
    activityTimes: [for (var i = 0; i < activeDays; i++) dayBefore(i)],
  );
}

class FakeKnowledgeRepository implements KnowledgeRepository {
  FakeKnowledgeRepository({List<KnowledgeArticle>? articles, this.cache})
    : articles = articles ?? testKnowledgeArticles();

  /// What [fetchArticles] answers (as they were when the call began).
  List<KnowledgeArticle> articles;

  /// Thrown by [fetchArticles] when set (as it was when the call began).
  Object? fetchError;
  int fetchCount = 0;

  /// While set and not completed, [fetchArticles] waits for it (a slow
  /// feed); a call keeps the hold it began with.
  Completer<void>? fetchHold;

  /// The in-memory cache.
  KnowledgeFeed? cache;

  /// Every feed passed to [writeCache].
  final List<KnowledgeFeed> written = [];

  @override
  Future<List<KnowledgeArticle>> fetchArticles() async {
    fetchCount++;
    final (error, result) = (fetchError, articles);
    if (fetchHold case final hold?) await hold.future;
    if (error != null) throw error;
    return result;
  }

  @override
  Future<KnowledgeFeed?> readCache() async => cache;

  @override
  Future<void> writeCache(KnowledgeFeed feed) async {
    written.add(feed);
    cache = feed;
  }
}

/// A [UrlOpener] that records each launch ([urls], [modes]) and answers
/// [result].
class RecordingUrlOpener {
  final urls = <Uri>[];
  final modes = <LaunchMode>[];
  bool result = true;

  Future<bool> call(Uri url, {LaunchMode mode = LaunchMode.platformDefault}) {
    urls.add(url);
    modes.add(mode);
    return Future.value(result);
  }
}

/// The store's rating dialog and page, counting [requests] and [listings].
class FakeRatingLauncher implements RatingLauncher {
  FakeRatingLauncher({this.listingThrows = false});

  /// What [isAvailable] answers.
  bool available = true;

  /// [isAvailable] throws (a broken store service).
  bool availableThrows = false;

  /// While set and not completed, [isAvailable] waits for it (and answers
  /// what it completes with).
  Completer<bool>? availableHold;

  /// [request] throws.
  bool requestThrows = false;

  /// [openStoreListing] throws.
  final bool listingThrows;

  int requests = 0;
  int listings = 0;

  /// While set and not completed, [openStoreListing] waits for it.
  Completer<void>? listingHold;

  @override
  Future<bool> isAvailable() async {
    if (availableThrows) throw Exception('no store');
    return await availableHold?.future ?? available;
  }

  @override
  Future<void> request() async {
    requests++;
    if (requestThrows) throw Exception('no store');
  }

  @override
  Future<void> openStoreListing() async {
    listings++;
    await listingHold?.future;
    if (listingThrows) throw Exception('no listing');
  }
}

/// An [AppVersionService] of app version [version] whose [openStore]
/// answers [openStoreResult] (or throws: [openStoreThrows]), counting
/// [opened].
class FakeAppVersionService extends AppVersionService {
  FakeAppVersionService({
    this.version = '1.3.0',
    this.openStoreThrows = false,
    this.openStoreResult = true,
  });

  final String version;
  final bool openStoreThrows;
  final bool openStoreResult;
  int opened = 0;

  /// While set and not completed, [currentVersion] waits for it (a slow
  /// platform call).
  Completer<String>? versionHold;

  /// [currentVersion] throws.
  bool versionThrows = false;

  @override
  Future<String> currentVersion() async {
    if (versionThrows) throw Exception('no version');
    return await versionHold?.future ?? version;
  }

  @override
  Future<bool> openStore() async {
    opened++;
    if (openStoreThrows) throw Exception('no store');
    return openStoreResult;
  }
}

/// Core's `journey_days` RPC, faked: answers [days] (null: unknown, as
/// before migration 0035 is deployed). Counts [calls].
class FakeJourneyDaysService implements JourneyDaysService {
  FakeJourneyDaysService([this.days]);

  int? days;
  int calls = 0;

  @override
  Future<int?> fetch() async {
    calls++;
    return days;
  }
}

/// Core's `pattern-stats` route, faked: answers [stats] (by default not
/// ready, 0 rated days), or throws [error] when set. Counts [calls].
class FakePatternStatsService implements PatternStatsService {
  FakePatternStatsService({PatternStats? stats, this.error})
    : stats =
          stats ??
          const PatternStats(
            windowDays: 90,
            ratedDays: 0,
            hardDays: 0,
            ready: false,
          );

  PatternStats stats;
  Object? error;
  int calls = 0;

  /// What `tolerance-tests` answers; by default [stats]' test and tested,
  /// null with [noConsent] (403).
  ToleranceTests? tests;
  bool noConsent = false;
  Object? testsError;
  int testsCalls = 0;

  @override
  Future<PatternStats> fetch() async {
    calls++;
    final e = error;
    if (e != null) throw e;
    return stats;
  }

  @override
  Future<ToleranceTests?> fetchTests() async {
    testsCalls++;
    final e = testsError;
    if (e != null) throw e;
    if (noConsent) return null;
    return tests ?? ToleranceTests(test: stats.test, tested: stats.tested);
  }
}

/// Where the Alternativen generation stands, fixed at [initial]; [run]
/// only counts (and sets [afterRun] when given).
class FixedAlternativesGeneration extends AlternativesGenerationNotifier {
  FixedAlternativesGeneration(this.initial, {this.afterRun});

  final AlternativesGeneration initial;
  final AlternativesGeneration? afterRun;
  int runs = 0;

  @override
  AlternativesGeneration build() => initial;

  @override
  Future<void> run() async {
    runs++;
    if (afterRun case final next?) state = next;
  }
}

/// [PracticeNotifier] answering [practice] without a call.
class FakePracticeNotifier extends PracticeNotifier {
  FakePracticeNotifier(this.practice);

  final PracticeInfo? practice;

  @override
  Future<PracticeInfo?> build() async => practice;
}
