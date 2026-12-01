import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/constants.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/home_cover_provider.dart';
import '../../providers/streak_celebration_provider.dart';
import '../../router/app_router.dart';
import '../../router/route_names.dart';

/// Paths the streak celebration never shows over: the trackers (their
/// success pages included) and their sub-pages.
const _trackerPaths = [
  RoutePaths.mealTracker,
  RoutePaths.drinkTracker,
  RoutePaths.toiletTracker,
  RoutePaths.gutFeelingTracker,
];

/// The gates and full-screen moments it never shows over.
const _gatePaths = {
  RoutePaths.loading,
  RoutePaths.welcome,
  RoutePaths.auth,
  RoutePaths.registration,
  RoutePaths.healthConsent,
  RoutePaths.buddyOnboarding,
  RoutePaths.upgradeRequired,
  RoutePaths.streakCelebration,
  RoutePaths.streakLost,
  RoutePaths.patternsUnlocked,
  RoutePaths.plus,
};

bool _isOrUnder(String path, String base) =>
    path == base || path.startsWith('$base/');

/// Whether the streak-lost page is still to come ([status]: the Buddy's):
/// its announcement is pending with the broken run, so Home's cue opens it
/// ([BuddyAnnouncement.streakBroken]). Without the run Home drops the cue,
/// and nothing waits for it.
bool streakLostPending(BuddyStatus? status) =>
    status != null &&
    status.brokenRun != null &&
    status.announcements.contains(BuddyAnnouncement.streakBroken);

/// Whether a pending streak celebration may show over the top route at
/// [path]: never over a tracker (or its success page), a gate (loading,
/// welcome, sign-in, registration, consent, onboarding, upgrade), another
/// full-screen moment („Muster frei!", the streak's own) or Plus, nor while
/// something goes on over the pages ([busy]: a sheet, dialog or menu, a
/// flow from Home, the in-app browser; [HomeCoverNotifier.busy]).
bool streakCelebrationMayShow({required String path, required bool busy}) {
  if (busy) return false;
  if (_trackerPaths.any((base) => _isOrUnder(path, base))) return false;
  return !_gatePaths.any((base) => _isOrUnder(path, base));
}

/// Shows the pending streak celebration ([streakCelebrationProvider]) once
/// the app has settled: whenever it, the router's top route or what covers
/// Home changes, it waits [AppConstants.streakCelebrationSettle] (a closing
/// tracker or sheet finishes popping) and checks again. Allowed there
/// ([streakCelebrationMayShow]), it takes the celebration and pushes it
/// over the page, and its day counts once the page is up; not yet, it
/// checks again after [AppConstants.streakCelebrationRepoll] while one is
/// pending. After a break it waits, wherever the user is, until the
/// streak-lost page was shown ([streakLostPending]): Home opens that one
/// first, and „Tag 1!" follows once „Neuer Anlauf" has closed it (never
/// shown by midnight, the celebration expires with its day). Idle while
/// not [active] (the splash is up) and while the app is in the background
/// (again on resume).
///
/// Placed around the router's page (`MaterialApp.builder`).
class StreakCelebrationGate extends ConsumerStatefulWidget {
  const StreakCelebrationGate({
    super.key,
    required this.child,
    this.active = true,
  });

  final Widget child;

  /// False while the splash covers the app.
  final bool active;

  @override
  ConsumerState<StreakCelebrationGate> createState() =>
      _StreakCelebrationGateState();
}

class _StreakCelebrationGateState extends ConsumerState<StreakCelebrationGate>
    with WidgetsBindingObserver {
  GoRouter? _router;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _follow(ref.read(routerProvider));
    _changed();
  }

  void _follow(GoRouter router) {
    if (identical(router, _router)) return;
    _router?.routerDelegate.removeListener(_changed);
    _router = router..routerDelegate.addListener(_changed);
  }

  @override
  void didUpdateWidget(StreakCelebrationGate old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _changed();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _changed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settle?.cancel();
    _router?.routerDelegate.removeListener(_changed);
    super.dispose();
  }

  /// Whether the app is in the foreground (unknown counts as yes).
  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// Something changed: checks again once the app has settled (or after
  /// [after]).
  void _changed({Duration after = AppConstants.streakCelebrationSettle}) {
    _settle?.cancel();
    _settle = null;
    if (!widget.active || ref.read(streakCelebrationProvider) == null) return;
    _settle = Timer(after, _check);
  }

  /// The top route's path.
  String? get _top {
    final config = _router?.routerDelegate.currentConfiguration;
    if (config == null) return null;
    return config.lastOrNull?.matchedLocation ?? config.uri.path;
  }

  void _check() {
    _settle = null;
    final router = _router;
    if (!mounted || !widget.active || router == null) return;
    // In the background its entrance would play unseen: on resume.
    if (!_foreground) return;
    final celebrations = ref.read(streakCelebrationProvider.notifier);
    if (ref.read(streakCelebrationProvider) == null) return;
    // After a break the lost page comes first (Home opens it); the
    // Buddy's status changing brings this back.
    if (streakLostPending(ref.read(buddyProvider).value)) return;
    final busy = ref.read(homeCoveredProvider.notifier).busy;
    if (!streakCelebrationMayShow(path: _top ?? '', busy: busy)) {
      // A sheet closing over another tab tells nobody: look again.
      _changed(after: AppConstants.streakCelebrationRepoll);
      return;
    }
    final celebration = celebrations.take();
    if (celebration == null) return;
    unawaited(
      router.push<void>(RoutePaths.streakCelebration, extra: celebration),
    );
    // Its day counts once its page is up; a redirect that swallowed it
    // (a sign-out, the upgrade gate) leaves it pending.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_top == RoutePaths.streakCelebration) {
        celebrations.confirmShown(celebration);
      } else {
        celebrations.untake(celebration);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _follow(ref.watch(routerProvider));
    ref.listen(streakCelebrationProvider, (_, _) => _changed());
    ref.listen(homeCoveredProvider, (_, _) => _changed());
    ref.listen(
      buddyProvider.select((s) => streakLostPending(s.value)),
      (_, _) => _changed(),
    );
    return widget.child;
  }
}
