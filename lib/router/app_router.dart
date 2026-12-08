import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';
import '../models/chat/chat_card.dart';
import '../models/meal_entry.dart';
import '../models/meal_prefill.dart';
import '../models/note_entry.dart';
import '../config/constants.dart';
import '../providers/meal_tracker_provider.dart' show MealTrackerState;
import '../providers/auth_provider.dart';
import '../providers/buddy_chat_enabled_provider.dart';
import '../providers/buddy_onboarding_gate_provider.dart';
import '../providers/health_consent_provider.dart';
import '../providers/home_cover_provider.dart';
import '../providers/plus_provider.dart';
import '../providers/profile_provider.dart';
import '../providers/registration_gate_provider.dart';
import '../providers/relief_provider.dart';
import '../providers/upgrade_gate_provider.dart';
import '../utils/logger.dart';
import '../screens/screens.dart';
import '../screens/trackers/tracker_proposal.dart';
import '../services/buddy/streak_celebration.dart';
import '../services/relief/relief_content.dart';
import '../widgets/common/bb_bottom_nav.dart';
import 'route_names.dart';
import 'widget_link.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    ref.listen(isAuthenticatedProvider, (_, _) => notifyListeners());
    // Also keeps it listening from the start, for every sign-out.
    ref.listen(signedOutByServerProvider, (_, _) => notifyListeners());
    ref.listen(hardGateActiveProvider, (_, _) => notifyListeners());
    ref.listen(registrationRequiredProvider, (_, _) => notifyListeners());
    ref.listen(registrationInProgressProvider, (_, _) => notifyListeners());
    ref.listen(healthConsentRequiredProvider, (_, _) => notifyListeners());
    ref.listen(buddyOnboardingRequiredProvider, (_, _) => notifyListeners());
    ref.listen(buddyOnboardingGatePendingProvider, (_, _) => notifyListeners());
    for (final gate in _configGates) {
      ref.listen(gate.enabled, (_, _) => notifyListeners());
    }
  }
}

const _log = AppLogger('Router');

// The paths the redirect gates by a switch from `app_config`: while it
// has not loaded, each reads off.

/// The paywall ([paywallEnabledProvider]).
bool isPlusPath(String path) => path == RoutePaths.plus;

/// Ruhe für den Bauch ([reliefEnabledProvider]).
bool isReliefPath(String path) =>
    path == RoutePaths.relief || path.startsWith('${RoutePaths.relief}/');

/// The Buddy chat and its pages ([buddyChatEnabledProvider]).
bool isBuddyChatPath(String path) =>
    path == RoutePaths.buddyChat ||
    path == RoutePaths.buddyMemory ||
    path == RoutePaths.buddyReminders;

/// Where the app is at rest while it starts, for [location]: its own
/// start-up locations (none resolved yet, the initial `/welcome`, the
/// Buddy gate's `/loading`) all count as the place it is heading for
/// (Home, or what `/loading` holds: [restingLocation]). Tells the app's
/// own moves from the user's.
Uri restingAtLaunch(Uri location) {
  if (location.path.isEmpty || location.path == RoutePaths.welcome) {
    return Uri.parse(RoutePaths.dashboard);
  }
  return restingLocation(location);
}

/// A part of the app the redirect gates by a switch from `app_config`:
/// its paths ([matches]), the switch ([enabled]) and where a path goes
/// while it is off ([fallback]).
typedef _ConfigGate = ({
  bool Function(String path) matches,
  ProviderListenable<bool> enabled,
  String fallback,
});

final _configGates = <_ConfigGate>[
  // The paywall exists only while the Plus switch is on.
  (
    matches: isPlusPath,
    enabled: paywallEnabledProvider,
    fallback: RoutePaths.dashboard,
  ),
  // Ruhe für den Bauch is invisible while its gate is off; never behind
  // the paywall.
  (
    matches: isReliefPath,
    enabled: reliefEnabledProvider,
    fallback: RoutePaths.discover,
  ),
  // The Buddy chat exists only while its switch is on.
  (
    matches: isBuddyChatPath,
    enabled: buddyChatEnabledProvider,
    fallback: RoutePaths.dashboard,
  ),
];

/// Whether the redirect sends [location] away while `app_config` is
/// missing ([_configGates]).
bool isGatedByAppConfig(String location) {
  final path = Uri.tryParse(location)?.path ?? location;
  return _configGates.any((gate) => gate.matches(path));
}

final navigatorKeyProvider = Provider<GlobalKey<NavigatorState>>((ref) {
  return GlobalKey<NavigatorState>();
});

/// The navigator of Home's tab, whose sheets cover Home too
/// ([HomeCoverObserver]).
final homeNavigatorKeyProvider = Provider<GlobalKey<NavigatorState>>(
  (ref) => GlobalKey<NavigatorState>(debugLabel: 'home'),
);

final routerProvider = Provider<GoRouter>((ref) {
  final navigatorKey = ref.read(navigatorKeyProvider);
  final homeNavigatorKey = ref.read(homeNavigatorKeyProvider);
  return GoRouter(
    navigatorKey: navigatorKey,
    // Sheets, dialogs and menus over Home cover it, so the Buddy waits.
    observers: [
      HomeCoverObserver(
        () => ref.read(homeCoveredProvider.notifier),
        navigators: [navigatorKey, homeNavigatorKey],
      ),
    ],
    initialLocation: RoutePaths.welcome,
    refreshListenable: _RouterRefreshNotifier(ref),
    errorBuilder: (context, state) => const NotFoundScreen(),
    redirect: (context, state) {
      final isAuthenticated = ref.read(isAuthenticatedProvider);
      final path = state.matchedLocation;

      final isAuthRoute = path == RoutePaths.welcome || path == RoutePaths.auth;

      _log.debug('redirect: path=$path auth=$isAuthenticated');

      // The hard upgrade gate wins over everything else: while it is active
      // every location (notification taps, pending routes, deep links)
      // resolves to the upgrade-required screen, so the user cannot leave it
      // until they update. Without the gate the screen is not reachable.
      if (ref.read(hardGateActiveProvider)) {
        return path == RoutePaths.upgradeRequired
            ? null
            : RoutePaths.upgradeRequired;
      }
      if (path == RoutePaths.upgradeRequired) {
        return isAuthenticated ? RoutePaths.dashboard : RoutePaths.welcome;
      }

      if (!isAuthenticated) {
        // Signed out by the server: straight to the sign-in, which says so
        // (its back button dismisses the message).
        if (ref.read(signedOutByServerProvider) &&
            path != RoutePaths.auth &&
            path != RoutePaths.registration) {
          return RoutePaths.auth;
        }
        // Allow unauthenticated users on welcome, auth, registration
        if (isAuthRoute || path == RoutePaths.registration) return null;
        return RoutePaths.welcome;
      }

      // Registration gate: a signed-in user whose loaded profile never
      // finished the wizard (`registered_at` unset: a new account from the
      // sign-in screen, or the app was killed in the wizard) resumes it.
      // The wizard itself is theirs alone: no later gate sends them away
      // from it (its own steps ask for the consent).
      final inProgress = ref.read(registrationInProgressProvider);
      final profile = ref.read(profileProvider).value;
      final profileLoaded = profileLoadedFor(ref);
      final registrationTarget = registrationRedirect(
        authenticated: isAuthenticated,
        profile: profile,
        profileLoaded: profileLoaded,
        inProgress: inProgress,
        path: path,
      );
      if (registrationTarget != null) return registrationTarget;
      final isRegistration = path == RoutePaths.registration;
      if (isRegistration && profileLoaded && needsRegistration(profile)) {
        return null;
      }

      // Health-data consent gate (GDPR Art. 9): a signed-in user whose loaded
      // profile has no consent for the current privacy policy version can
      // only see the consent screen. It ranks below the upgrade gate and the
      // signed-out branch above, so sign-in / reset flows stay reachable for
      // signed-out users; signing out from the consent screen lifts it.
      // The running wizard is left alone: right after sign-up the account's
      // empty row (no consent yet) may load before the wizard's write.
      if (ref.read(healthConsentRequiredProvider) &&
          !(isRegistration && inProgress)) {
        return path == RoutePaths.healthConsent
            ? null
            : RoutePaths.healthConsent;
      }
      if (path == RoutePaths.healthConsent) return RoutePaths.dashboard;

      // Buddy onboarding gate: a signed-in user with a complete, consented
      // profile whose Buddy onboarding isn't done (users from before the
      // Buddy, or the app was killed mid-onboarding) is sent from the shell
      // roots to /buddy-onboarding; pushes from inside the flow stay. Until
      // the gate knows (profile and Buddy loading after sign-in or app
      // start), the shell roots wait on /loading, so no dashboard frame
      // shows before the onboarding. No redirect away once it is done: the
      // onboarding completes on its last step and leaves for the dashboard
      // itself.
      // A home-screen widget link (bellybuddy://widget/…): Home, with the
      // „Eintragen" sheet for the „+". Past the auth and consent gates; the
      // Buddy gate below then holds the target like any other.
      final widgetTarget = widgetLinkRedirect(state.uri);
      if (widgetTarget != null) return widgetTarget;

      final buddyRedirect = buddyOnboardingRedirect(
        isRequired: ref.read(buddyOnboardingRequiredProvider),
        isPending: ref.read(buddyOnboardingGatePendingProvider),
        location: state.uri,
      );
      if (buddyRedirect != null) return buddyRedirect;

      // A part of the app whose `app_config` switch is off.
      for (final gate in _configGates) {
        if (gate.matches(path) && !ref.read(gate.enabled)) {
          return gate.fallback;
        }
      }

      // Authenticated on auth route → dashboard
      // NOTE: /registration is NOT in isAuthRoute — the wizard leaves by
      // itself once the registration is saved.
      if (isAuthRoute) return RoutePaths.dashboard;

      return null;
    },
    routes: [
      GoRoute(
        path: RoutePaths.welcome,
        name: RouteNames.welcome,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: RoutePaths.auth,
        name: RouteNames.auth,
        builder: (context, state) => const AuthScreen(),
      ),
      GoRoute(
        path: RoutePaths.registration,
        name: RouteNames.registration,
        builder: (context, state) => RegistrationWizardScreen(
          resume: state.uri.queryParameters[registrationResumeParam] == '1',
        ),
      ),

      // The four tabs (Home · Tagebuch · Entdecken · Ich) under the bottom
      // bar; the plus in its middle opens the „Eintragen" sheet. No swipe
      // between tabs: the Tagebuch swipes between days.
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return BbTabScaffold(
            navigationShell: navigationShell,
            location: state.uri,
          );
        },
        branches: [
          StatefulShellBranch(
            navigatorKey: homeNavigatorKey,
            routes: [
              GoRoute(
                path: RoutePaths.dashboard,
                name: RouteNames.dashboard,
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.diary,
                name: RouteNames.diary,
                builder: (context, state) => const DiaryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.discover,
                name: RouteNames.discover,
                builder: (context, state) => const DiscoverScreen(),
                routes: [
                  GoRoute(
                    path: 'knowledge',
                    name: RouteNames.knowledge,
                    builder: (context, state) => const KnowledgeScreen(),
                  ),
                  GoRoute(
                    path: 'recipes',
                    name: RouteNames.discoverRecipes,
                    builder: (context, state) => const CollectionScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.me,
                name: RouteNames.me,
                builder: (context, state) => const MeScreen(),
                routes: [
                  // „Feedback geben", over the bottom bar.
                  GoRoute(
                    path: 'feedback',
                    name: RouteNames.feedback,
                    parentNavigatorKey: navigatorKey,
                    builder: (context, state) => const FeedbackScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),

      // Tracker routes (pushed on top of shell)
      GoRoute(
        path: RoutePaths.mealTracker,
        name: RouteNames.mealTracker,
        builder: (context, state) {
          final extra = state.extra;
          if (extra is MealPrefill) {
            return MealTrackerScreen(initialRecipe: extra);
          }
          if (extra is DateTime) {
            return MealTrackerScreen(initialDate: extra);
          }
          // Home's draft row: the kept draft.
          if (extra is MealTrackerState) {
            return MealTrackerScreen(draft: extra);
          }
          // „Ändern" on a Buddy chat card.
          if (extra is TrackerProposal<MealProposal>) {
            return MealTrackerScreen(proposal: extra);
          }
          return const MealTrackerScreen();
        },
      ),
      GoRoute(
        path: RoutePaths.mealTrackerEdit,
        name: RouteNames.mealTrackerEdit,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          // The detail sheet passes the full MealEntry via `extra` so we can
          // seed the form without a provider lookup. Deep links (cold start)
          // arrive without `extra`; in that case the screen falls back to
          // looking the meal up by id, which may yield the "not found" state
          // since the diary's entries aren't cached in entriesProvider.
          final extra = state.extra;
          return MealTrackerScreen(
            mealId: id,
            initial: extra is MealEntry ? extra : null,
          );
        },
      ),
      GoRoute(
        path: RoutePaths.mealTrackerRepeat,
        name: RouteNames.mealTrackerRepeat,
        builder: (context, state) {
          // The diary sheet passes the MealEntry via `extra`; a deep link
          // looks it up by id (a new empty meal when it is not loaded).
          final extra = state.extra;
          return MealTrackerScreen(
            repeatOf: extra is MealEntry ? extra : null,
            repeatMealId: state.pathParameters['id']!,
          );
        },
      ),
      GoRoute(
        path: RoutePaths.toiletTracker,
        name: RouteNames.toiletTracker,
        builder: (context, state) {
          final extra = state.extra;
          return ToiletTrackerScreen(
            initialDate: extra is DateTime ? extra : null,
            proposal: extra is TrackerProposal<ToiletProposal> ? extra : null,
          );
        },
      ),
      GoRoute(
        path: RoutePaths.gutFeelingTracker,
        name: RouteNames.gutFeelingTracker,
        builder: (context, state) {
          final extra = state.extra;
          return GutFeelingTrackerScreen(
            initialDate: extra is DateTime ? extra : null,
            proposal: extra is TrackerProposal<GutFeelingProposal>
                ? extra
                : null,
          );
        },
      ),
      GoRoute(
        path: RoutePaths.drinkTracker,
        name: RouteNames.drinkTracker,
        builder: (context, state) {
          final extra = state.extra;
          return DrinkTrackerScreen(
            initialTrackedAt: extra is DateTime ? extra : null,
            proposal: extra is TrackerProposal<DrinkProposal> ? extra : null,
          );
        },
      ),
      GoRoute(
        path: RoutePaths.noteTracker,
        name: RouteNames.noteTracker,
        builder: (context, state) {
          final extra = state.extra;
          return NoteTrackerScreen(
            at: extra is DateTime ? extra : null,
            edit: extra is NoteEntry ? extra : null,
            proposal: extra is TrackerProposal<NoteProposal> ? extra : null,
          );
        },
      ),
      GoRoute(
        path: RoutePaths.buddyChat,
        name: RouteNames.buddyChat,
        builder: (context, state) {
          final query = state.uri.queryParameters;
          return BuddyChatScreen(
            reminderId: query[buddyChatReminderParam],
            startDictation: state.extra is BuddyChatDictation,
          );
        },
      ),

      GoRoute(
        path: RoutePaths.buddyMemory,
        name: RouteNames.buddyMemory,
        builder: (context, state) => const BuddyMemoryScreen(),
      ),
      GoRoute(
        path: RoutePaths.buddyReminders,
        name: RouteNames.buddyReminders,
        builder: (context, state) => const ChatRemindersScreen(),
      ),

      // Settings routes
      GoRoute(
        path: RoutePaths.settings,
        name: RouteNames.settings,
        builder: (context, state) => const SettingsScreen(),
        routes: [
          GoRoute(
            path: 'profile',
            name: RouteNames.settingsProfile,
            builder: (context, state) => const SettingsProfileScreen(),
          ),
          GoRoute(
            path: 'notifications',
            name: RouteNames.settingsNotifications,
            builder: (context, state) => const SettingsNotificationsScreen(),
          ),
          GoRoute(
            path: 'account',
            name: RouteNames.settingsAccount,
            builder: (context, state) => const SettingsAccountScreen(),
          ),
        ],
      ),

      // Share routes
      GoRoute(
        path: RoutePaths.shares,
        name: RouteNames.shares,
        builder: (context, state) => const SharesScreen(),
        routes: [
          GoRoute(
            path: 'new',
            name: RouteNames.shareCreate,
            builder: (context, state) => const ShareCreateScreen(),
          ),
          GoRoute(
            path: 'connect',
            name: RouteNames.dietitianConnect,
            builder: (context, state) => const DietitianConnectScreen(),
          ),
          GoRoute(
            path: ':id/edit',
            name: RouteNames.dietitianShareEdit,
            builder: (context, state) =>
                DietitianShareEditScreen(id: state.pathParameters['id']!),
          ),
        ],
      ),

      // Feature routes
      GoRoute(
        path: RoutePaths.recommendations,
        name: RouteNames.recommendations,
        builder: (context, state) => const RecommendationsScreen(),
      ),
      // The Muster page behind Home's insight card.
      GoRoute(
        path: RoutePaths.patterns,
        name: RouteNames.patterns,
        builder: (context, state) => const PatternsScreen(),
      ),
      // The Verträglichkeits-Test (Plus, gated on the page itself).
      GoRoute(
        path: RoutePaths.toleranceTest,
        name: RouteNames.toleranceTest,
        builder: (context, state) => ToleranceTestScreen(extra: state.extra),
      ),
      // Day 7's celebration; the Buddy pushes it when the patterns unlock.
      GoRoute(
        path: RoutePaths.patternsUnlocked,
        name: RouteNames.patternsUnlocked,
        builder: (context, state) => const PatternsUnlockedScreen(),
      ),
      // „Dein Verlauf", from Ich and the Muster page; free (no Plus gate).
      GoRoute(
        path: RoutePaths.progress,
        name: RouteNames.progress,
        builder: (context, state) => const ProgressScreen(),
      ),
      // Ruhe für den Bauch; the global redirect gates it.
      GoRoute(
        path: RoutePaths.relief,
        name: RouteNames.relief,
        builder: (context, state) => const ReliefListScreen(),
      ),
      GoRoute(
        path: RoutePaths.reliefExercise,
        name: RouteNames.reliefExercise,
        redirect: (context, state) {
          final id = state.pathParameters['id']!;
          final known = exerciseIn(ref.read(reliefContentProvider), id);
          return known == null ? RoutePaths.relief : null;
        },
        builder: (context, state) =>
            ReliefPlayerScreen(exerciseId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: RoutePaths.ingredientSuggestions,
        name: RouteNames.ingredientSuggestions,
        builder: (context, state) => IngredientSuggestionsScreen(
          initialQuery:
              state.uri.queryParameters[ingredientSuggestionsQueryParam],
        ),
      ),
      GoRoute(
        path: RoutePaths.recipes,
        name: RouteNames.recipes,
        builder: (context, state) => const RecipesScreen(),
      ),
      GoRoute(
        path: RoutePaths.recipeNew,
        name: RouteNames.recipeNew,
        builder: (context, state) {
          final extra = state.extra;
          return RecipeEditorScreen(
            initialMeal: extra is MealEntry ? extra : null,
          );
        },
      ),
      GoRoute(
        path: RoutePaths.recipeDetail,
        name: RouteNames.recipeDetail,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return RecipeDetailScreen(recipeId: id);
        },
      ),
      GoRoute(
        path: RoutePaths.recipeEdit,
        name: RouteNames.recipeEdit,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return RecipeEditorScreen(recipeId: id);
        },
      ),
      // The collection over the shell, for links from root-level pages
      // („Rezepte ohne Zwiebel" from a test's result).
      GoRoute(
        path: RoutePaths.collection,
        name: RouteNames.collection,
        builder: (context, state) => CollectionScreen(
          without: CollectionScreen.withoutFrom(state.uri.queryParameters),
        ),
      ),
      // A recipe of the collection, pushed over the shell (no bar).
      GoRoute(
        path: RoutePaths.collectionRecipe,
        name: RouteNames.collectionRecipe,
        builder: (context, state) =>
            CollectionRecipeScreen(recipeId: state.pathParameters['id']!),
      ),
      // „Für mich anpassen": sends only when pushed with `extra: true` (the
      // detail's button); opened any other way, it asks first.
      GoRoute(
        path: RoutePaths.collectionRecipeAdapt,
        name: RouteNames.collectionRecipeAdapt,
        builder: (context, state) => AdaptRecipeScreen(
          recipeId: state.pathParameters['id']!,
          requested: state.extra == true,
        ),
      ),
      GoRoute(
        path: RoutePaths.plus,
        name: RouteNames.plus,
        builder: (_, _) => const PlusScreen(),
      ),
      GoRoute(
        path: RoutePaths.upgradeRequired,
        name: RouteNames.upgradeRequired,
        builder: (_, _) => const UpgradeRequiredScreen(),
      ),
      GoRoute(
        path: RoutePaths.healthConsent,
        name: RouteNames.healthConsent,
        builder: (_, _) => const HealthConsentScreen(),
      ),
      GoRoute(
        path: RoutePaths.loading,
        name: RouteNames.loading,
        builder: (_, _) => const LoadingScreen(),
      ),
      // Today's streak celebration, pushed by the app's gate
      // (`StreakCelebrationGate`) with its `StreakCelebration`; without one
      // (a cold start, a deep link) Home.
      GoRoute(
        path: RoutePaths.streakCelebration,
        name: RouteNames.streakCelebration,
        redirect: (context, state) =>
            state.extra is StreakCelebration ? null : RoutePaths.dashboard,
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          transitionDuration: AppConstants.animMedium,
          reverseTransitionDuration: AppConstants.animMedium,
          transitionsBuilder: (context, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
          child: StreakCelebrationScreen(
            celebration: state.extra! as StreakCelebration,
          ),
        ),
      ),
      // The streak-lost moment, pushed by Home's Buddy with its
      // `StreakLoss`; without one (a cold start, a deep link) Home.
      GoRoute(
        path: RoutePaths.streakLost,
        name: RouteNames.streakLost,
        redirect: (context, state) =>
            state.extra is StreakLoss ? null : RoutePaths.dashboard,
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          transitionDuration: AppConstants.animMedium,
          reverseTransitionDuration: AppConstants.animMedium,
          transitionsBuilder: (context, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
          child: StreakLostScreen(loss: state.extra! as StreakLoss),
        ),
      ),
      GoRoute(
        path: RoutePaths.buddyOnboarding,
        name: RouteNames.buddyOnboarding,
        builder: (context, state) {
          final extra = state.extra;
          return BuddyOnboardingScreen(
            entry: extra is BuddyOnboardingEntry
                ? extra
                : BuddyOnboardingEntry.gate,
          );
        },
      ),
    ],
  );
});
