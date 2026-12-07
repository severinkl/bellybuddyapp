import 'dart:async';

import 'package:belly_buddy/providers/splash_screen_provider.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'config/app_localizations.dart';
import 'config/app_theme.dart';
import 'config/constants.dart';
import 'providers/app_config_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/buddy_onboarding_gate_provider.dart';
import 'providers/chat_reminders_provider.dart';
import 'providers/diary_provider.dart';
import 'providers/discover_news_provider.dart';
import 'providers/entries_provider.dart';
import 'providers/home_widget_provider.dart';
import 'providers/ingredient_suggestion_provider.dart';
import 'providers/notification_provider.dart';
import 'providers/outbox_triggers_provider.dart';
import 'providers/profile_provider.dart';
import 'providers/recommendation_provider.dart';
import 'providers/upgrade_gate_provider.dart';
import 'providers/user_recipes_provider.dart';
import 'providers/tolerance_test_provider.dart';
import 'router/app_router.dart';
import 'screens/splash/splash_screen.dart';
import 'screens/streak/streak_celebration_gate.dart';
import 'providers/pending_route_provider.dart';
import 'repositories/notification_repository.dart';
import 'utils/logger.dart';

class BellyBuddyApp extends ConsumerStatefulWidget {
  const BellyBuddyApp({super.key});

  @override
  ConsumerState<BellyBuddyApp> createState() => _BellyBuddyAppState();
}

class _BellyBuddyAppState extends ConsumerState<BellyBuddyApp> {
  static const _log = AppLogger('BellyBuddy');
  bool _showSplash = true;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;

  @override
  void initState() {
    super.initState();
    final userId = ref.read(currentUserIdProvider);
    if (userId != null) {
      _log.debug('authenticated on start, user=$userId');
      Future.microtask(() => ref.read(profileProvider.notifier).fetchProfile());
    } else {
      _log.debug('no authenticated user on start');
    }

    // Navigate to route from local notification that launched the app.
    final pendingRoute = ref.read(pendingRouteProvider);
    if (pendingRoute != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        ref.read(pendingRouteProvider.notifier).consume();
        await _openPendingRoute(pendingRoute);
      });
    }

    final notificationRepo = ref.read(notificationRepositoryProvider);

    // Handle push notification taps from background state
    _openedAppSub = notificationRepo.onMessageOpenedApp.listen((msg) {
      if (!mounted) return;
      final route = notificationRepo.extractRoute(msg);
      if (route != null) {
        ref.read(routerProvider).go(route);
      }
      // A kept-alive Entdecken does not load by itself.
      unawaited(ref.read(discoverNewsProvider.notifier).pushArrived(route));
    });

    // Listen for foreground push messages → show snackbar
    _foregroundSub = notificationRepo.onForegroundMessage.listen((msg) {
      if (!mounted) return;
      final title = msg.notification?.title;
      final body = msg.notification?.body;
      final route = notificationRepo.extractRoute(msg);

      if (title != null || body != null) {
        final context = ref.read(navigatorKeyProvider).currentContext;
        if (context != null) {
          // ignore: use_build_context_synchronously
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(body ?? title ?? ''),
              duration: const Duration(seconds: 6),
              showCloseIcon: true,
              action: route != null
                  ? SnackBarAction(
                      label: 'Anzeigen',
                      onPressed: () => ref.read(routerProvider).go(route),
                    )
                  : null,
            ),
          );
        }
      }

      // New tips, Alternativen or a dietitian's tip may have arrived.
      unawaited(ref.read(discoverNewsProvider.notifier).pushArrived(route));
    });

    // Handle initial message (app opened from terminated state via notification)
    notificationRepo.getInitialMessage().then((msg) {
      if (msg != null) {
        final route = notificationRepo.extractRoute(msg);
        if (route != null) {
          // Delay to ensure router is ready
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) ref.read(routerProvider).go(route);
          });
        }
      }
    });
  }

  /// Opens [route], the tap route of the notification that launched the
  /// app. A route the router gates by `app_config` ([isGatedByAppConfig]:
  /// a chat reminder's `/buddy-chat`, which would go Home while the chat
  /// reads off) first waits for it ([_appConfigSettled]); when the user
  /// moved meanwhile (the location at rest changed, [restingLocation]),
  /// it is dropped rather than pulling them away.
  Future<void> _openPendingRoute(String route) async {
    final router = ref.read(routerProvider);
    if (isGatedByAppConfig(route)) {
      Uri here() =>
          restingLocation(router.routerDelegate.currentConfiguration.uri);
      final before = here();
      await _appConfigSettled();
      if (!mounted) return;
      if (here() != before) {
        _log.debug('pending route dropped: the user moved meanwhile');
        return;
      }
    }
    router.go(route);
  }

  /// Completes once `app_config` has loaded or failed, at the latest after
  /// [AppConstants.pendingRouteConfigMaxWait].
  Future<void> _appConfigSettled() async {
    try {
      await ref
          .read(appConfigProvider.future)
          .timeout(AppConstants.pendingRouteConfigMaxWait);
    } catch (e) {
      _log.warn('pending route: app_config not there (${e.runtimeType})');
    }
  }

  @override
  void dispose() {
    _foregroundSub?.cancel();
    _openedAppSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    // Activate notification sync provider
    ref.watch(notificationSyncProvider);
    // Records the opt-in of an existing user whose device allows them.
    ref.watch(notificationOptInMarkerProvider);
    // Keeps the home-screen widget in step with the Buddy.
    ref.watch(homeWidgetUpdaterProvider);
    // Registers this device's push token: signed in and allowed.
    ref.watch(pushTokenRegistrationProvider);
    // Completes a tolerance test that is over (`phase: done`) on first sight.
    ref.watch(toleranceTestCompleterProvider);
    // Keeps the tips and the Alternativen loaded (sign-in, foreground).
    ref.watch(discoverNewsProvider);
    // Sends the outbox (start, sign-in, back online, foreground, timer).
    ref.watch(outboxTriggersProvider);
    // Schedules the Buddy's chat reminders (start, sign-in, chat opens).
    ref.watch(chatReminderSyncProvider);

    // Owns the upgrade decision for the whole app lifetime (not the splash),
    // so a slow app_config fetch that resolves after the splash is gone still
    // activates the hard gate or queues the soft nudge.
    listenForUpgradeDecision(ref);

    ref.listen<bool>(isAuthenticatedProvider, (prev, next) {
      _log.debug('auth changed $prev → $next');
      if (next) {
        ref.read(profileProvider.notifier).fetchProfile();
        final userId = ref.read(currentUserIdProvider);
        Sentry.configureScope((scope) => scope.setUser(SentryUser(id: userId)));
      } else {
        ref.read(profileProvider.notifier).reset();
        // The push token went before the sign-out (AuthNotifier.signOut).
        ref.read(notificationRepositoryProvider).cancelAll();
        // Drop cached user-scoped data so the next sign-in doesn't see
        // the previous account's recipes / entries / recommendations.
        ref.invalidate(userRecipesProvider);
        ref.invalidate(entriesProvider);
        // Its own watch of the user misses a sign-out and back in by the
        // same user while nothing listens (a paused provider whose
        // dependency ends up the same is not rebuilt).
        ref.invalidate(hiddenEntryIdsProvider);
        ref.invalidate(diaryEntriesProvider);
        ref.invalidate(recommendationProvider);
        ref.invalidate(ingredientSuggestionProvider);
        Sentry.configureScope((scope) => scope.setUser(null));
      }
    });

    final splashConfig = ref.watch(splashConfigProvider);

    return MaterialApp.router(
      title: 'Belly Buddy',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      routerConfig: router,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: const [Locale('de', 'DE')],
      locale: const Locale('de', 'DE'),
      builder: (context, child) {
        return Stack(
          children: [
            // Nothing animates (and the dashboard Buddy says nothing) under
            // the splash.
            TickerMode(
              enabled: !_showSplash,
              // Today's streak celebration, once the trackers have closed.
              child: StreakCelebrationGate(active: !_showSplash, child: child!),
            ),
            if (_showSplash)
              SplashScreen(
                onComplete: () {
                  if (mounted) setState(() => _showSplash = false);
                },
                minDelay: splashConfig.minDelay,
                animationDuration: splashConfig.animationDuration,
                fadeOutDuration: splashConfig.fadeOutDuration,
                preloadImages: splashConfig.preloadImages,
              ),
          ],
        );
      },
    );
  }
}
