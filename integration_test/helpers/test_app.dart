import 'package:belly_buddy/app.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/config/splash_screen_config.dart';
import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/models/insight_source.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/splash_screen_provider.dart';
import 'package:belly_buddy/providers/upgrade_gate_provider.dart';
import 'package:belly_buddy/providers/user_recipes_provider.dart';
import 'package:belly_buddy/repositories/knowledge_repository.dart';
import 'package:belly_buddy/repositories/repositories.dart';
import 'package:belly_buddy/screens/buddy/streak_goal_picker.dart';
import 'package:belly_buddy/screens/streak/streak_celebration_screen.dart';
import 'package:belly_buddy/utils/success_copy.dart';
import 'package:belly_buddy/widgets/common/bb_success_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../test/helpers/ambient_animations.dart';
import '../../test/helpers/fakes.dart';
import '../../test/helpers/fixtures.dart';

final testCurrentUserProvider = StateProvider<User?>((ref) => null);

User? _buildTestUser() {
  return User.fromJson({
    'id': testUserId,
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': DateTime.now().toIso8601String(),
  });
}

/// [seedBuddy] (default: [seedProfile]) stores a Buddy whose onboarding is
/// done for the test user, so existing users pass the Buddy onboarding gate
/// and land on the dashboard; a new user (no profile) has no Buddy yet.
/// [weeklyTipsEnabled] goes into the seeded profile. The blog articles are
/// [testKnowledgeArticles] (no network). The recipe collection is
/// [recipeRepo] (default: one recipe that fits everyone).
ProviderScope buildTestApp({
  bool authenticated = true,
  bool seedProfile = true,
  bool? seedBuddy,
  bool dynamicAuth = false,
  bool failEmailSignIn = false,
  String signInErrorMessage = 'Login failed',
  String? signInEmail,
  FakeProfileRepository? profileRepo,
  FakeEntryRepository? entryRepo,
  FakeDrinkRepository? drinkRepo,
  FakeRecipeRepository? recipeRepo,
  FakeUserRecipeRepository? userRecipeRepo,
  FakeBuddyRepository? buddyRepo,
  FakeRecommendationRepository? recommendationRepo,
  FakeIngredientRepository? ingredientRepo,
  bool weeklyTipsEnabled = false,
}) {
  // Animated Buddies (dashboard hero, welcome screen) tick every frame, the
  // care ring's glow pulses and the streak flame flickers forever, so
  // `pumpAndSettle` would never settle: hold them still.
  disableAmbientAnimationsForTests();

  final fakeProfileRepo = profileRepo ?? FakeProfileRepository();
  if (seedProfile) {
    fakeProfileRepo.seedProfile(
      testUserProfile(weeklyTipsEnabled: weeklyTipsEnabled),
    );
  }

  final fakeBuddyRepo = buddyRepo ?? FakeBuddyRepository();
  if (seedBuddy ?? seedProfile) {
    fakeBuddyRepo.store[testUserId] = BuddyState(
      userId: testUserId,
      onboardingCompletedAt: DateTime(2026, 1, 1),
    );
  }

  final initialUser = authenticated ? _buildTestUser() : null;

  late final FakeAuthRepository fakeAuthRepository;

  if (dynamicAuth) {
    fakeAuthRepository = FakeAuthRepository(
      signedIn: authenticated,
      shouldFailEmailSignIn: failEmailSignIn,
      signInErrorMessage: signInErrorMessage,
      signInEmail: signInEmail,
      onSignedIn: (_) {},
      onSignedOut: () {},
    );
  } else {
    fakeAuthRepository = FakeAuthRepository(
      signedIn: authenticated,
      shouldFailEmailSignIn: failEmailSignIn,
      signInErrorMessage: signInErrorMessage,
      signInEmail: signInEmail,
    );
  }

  return ProviderScope(
    overrides: [
      testCurrentUserProvider.overrideWith((ref) {
        final controller = StateController<User?>(initialUser);

        if (dynamicAuth) {
          fakeAuthRepository.onSignedIn = (user) {
            controller.state = user;
          };
          fakeAuthRepository.onSignedOut = () {
            controller.state = null;
          };
        }

        return controller.state;
      }),

      currentUserProvider.overrideWith((ref) {
        if (dynamicAuth) {
          return ref.watch(testCurrentUserProvider);
        }
        return initialUser;
      }),

      authRepositoryProvider.overrideWithValue(fakeAuthRepository),

      profileRepositoryProvider.overrideWithValue(fakeProfileRepo),
      entryRepositoryProvider.overrideWithValue(
        entryRepo ?? FakeEntryRepository(),
      ),
      drinkRepositoryProvider.overrideWithValue(
        drinkRepo ?? FakeDrinkRepository(),
      ),
      ingredientRepositoryProvider.overrideWithValue(
        ingredientRepo ?? FakeIngredientRepository(),
      ),
      recipeRepositoryProvider.overrideWithValue(
        recipeRepo ?? FakeRecipeRepository(),
      ),
      userRecipeRepositoryProvider.overrideWithValue(
        userRecipeRepo ?? FakeUserRecipeRepository(),
      ),
      recommendationRepositoryProvider.overrideWithValue(
        recommendationRepo ?? FakeRecommendationRepository(),
      ),
      knowledgeRepositoryProvider.overrideWithValue(FakeKnowledgeRepository()),
      mealMediaRepositoryProvider.overrideWithValue(FakeMealMediaRepository()),
      notificationRepositoryProvider.overrideWithValue(
        FakeNotificationRepository(),
      ),
      buddyRepositoryProvider.overrideWithValue(fakeBuddyRepo),
      splashConfigProvider.overrideWithValue(SplashConfig.test),
      // No app_config backend: no upgrade gate.
      upgradeDecisionProvider.overrideWith(
        (_) => Future.value(UpgradeDecision.ok),
      ),
    ],
    child: const BellyBuddyApp(),
  );
}

/// Closes the success page after a new entry by tapping its headline
/// ([SuccessCopy.headline], „Eingetragen!" or the calm „Eingetragen."): a tap
/// in the middle would land on the Buddy, who is interactive and gets poked
/// instead. The page may have closed itself already
/// ([AppConstants.successAutoCloseDuration]); then there is nothing to tap.
/// Unless not to [celebrate], it then passes today's streak celebration
/// when it follows ([passStreakCelebration]).
Future<void> dismissSuccess(
  WidgetTester tester, {
  bool celebrate = true,
}) async {
  final headline = find.descendant(
    of: find.byType(BbSuccessOverlay),
    matching: find.byWidgetPredicate(
      (w) =>
          w is Text &&
          (w.data == SuccessCopy.headline(false) ||
              w.data == SuccessCopy.headline(true)),
    ),
  );
  if (headline.evaluate().isNotEmpty) {
    await tester.tap(headline.first, warnIfMissed: false);
  }
  await tester.pumpAndSettle();
  expect(find.byType(BbSuccessOverlay), findsNothing);
  if (celebrate) await passStreakCelebration(tester);
}

/// Today's first entry: the streak celebration follows its success page
/// once the tracker has closed (`StreakCelebrationGate`). Waits for it a
/// moment; when it shows, skips its entrance with a tap and closes it with
/// „Weiter so!"; the goal question that may follow (no goal yet, never
/// asked) is put off with „Später". Nothing shows (a later entry): nothing
/// to do.
Future<void> passStreakCelebration(WidgetTester tester) async {
  await tester.pump(
    AppConstants.streakCelebrationSettle + AppConstants.animMedium,
  );
  await tester.pumpAndSettle();
  if (find.byType(StreakCelebrationScreen).evaluate().isEmpty) return;
  await tester.tapAt(tester.getCenter(find.byType(StreakCelebrationScreen)));
  await tester.pump(AppConstants.streakCelebrationButtonFade);
  await continueStreakCelebration(tester);
}

/// Taps the streak celebration's „Weiter so!" and puts off the goal
/// question that may follow (no goal yet, never asked) with „Später"; the
/// celebration is gone after.
Future<void> continueStreakCelebration(WidgetTester tester) async {
  await tester.tap(find.byKey(StreakCelebrationScreen.continueKey));
  await tester.pumpAndSettle();
  final later = find.byKey(StreakGoalChooser.laterKey);
  if (later.evaluate().isNotEmpty) {
    await tester.ensureVisible(later);
    await tester.tap(later);
    await tester.pumpAndSettle();
  }
  expect(find.byType(StreakGoalPicker), findsNothing);
  expect(find.byType(StreakCelebrationScreen), findsNothing);
}

Future<void> setNotificationModalShown() async {
  SharedPreferences.setMockInitialValues({
    AppConstants.keyNotificationModalShown: true,
  });
}

/// Noon, [daysAgo] local days back.
DateTime _noon(int daysAgo) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - daysAgo, 12);
}

GutFeelingEntry _gut(int daysAgo, {required int value}) => GutFeelingEntry(
  id: 'gut-$daysAgo',
  trackedAt: _noon(daysAgo),
  bloating: value,
  gas: value,
  cramps: value,
  fullness: value,
);

/// An insight source past the unlock: five hard days (Zwiebel in the meal
/// before 4 of them) and six good days without it.
InsightSource unlockedInsightSource() {
  const hardDaysAgo = [2, 4, 6, 8, 10];
  const goodDaysAgo = [3, 5, 7, 9, 11, 13];
  final gutFeelings = [
    for (final d in hardDaysAgo) _gut(d, value: 5),
    for (final d in goodDaysAgo) _gut(d, value: 1),
  ];
  return InsightSource(
    meals: [
      for (final d in hardDaysAgo.take(4))
        InsightMeal(
          trackedAt: _noon(d).subtract(const Duration(hours: 3)),
          ingredients: const ['Zwiebel'],
        ),
      for (final d in goodDaysAgo)
        InsightMeal(
          trackedAt: _noon(d).subtract(const Duration(hours: 3)),
          ingredients: const ['Reis'],
        ),
    ],
    gutFeelings: gutFeelings,
    activityTimes: [for (final g in gutFeelings) g.trackedAt],
  );
}
