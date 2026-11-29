import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/logger.dart';
import 'app_foreground_provider.dart';
import 'core_providers.dart';
import 'outbox_provider.dart';

/// How often the outbox is sent while the app is in the foreground.
const outboxFlushInterval = Duration(minutes: 5);

/// Other users' outboxes idle this long are dropped (at the first sign-in
/// of an app run).
const outboxKeepOtherUsersFor = Duration(days: 30);

/// Where the connectivity changes come from: connectivity_plus. Tests set
/// it (see `test/flutter_test_config.dart`) to none, so no test reaches the
/// platform channel; a test of the triggers overrides
/// [connectivityChangesProvider].
@visibleForTesting
Stream<List<ConnectivityResult>> Function() connectivityChanges = () =>
    Connectivity().onConnectivityChanged;

/// The device's connectivity changes.
final connectivityChangesProvider = Provider<Stream<List<ConnectivityResult>>>(
  (ref) => connectivityChanges(),
);

/// Whether the app is in the foreground now (visible: resumed, or inactive
/// for a blip; before the first lifecycle event too); tests override it.
final appInForegroundProvider = Provider<bool Function()>(
  (ref) =>
      () => switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      },
);

/// Sends the signed-in user's outbox at the right moments: at app start
/// and at every sign-in (of that user: the outbox is per user, so only the
/// user signing in has theirs sent), when the connectivity comes back (none
/// → something), on every return to the foreground and every
/// [outboxFlushInterval] while in the foreground. At the first sign-in of
/// an app run (at start, or later) other users' outboxes idle for
/// [outboxKeepOtherUsersFor] are dropped. The app watches it once.
final outboxTriggersProvider = Provider<void>((ref) {
  const log = AppLogger('OutboxTriggers');

  void flush() => unawaited(
    ref
        .read(outboxRunnerProvider)
        .flush()
        .catchError((Object e) => log.warn('flush failed (${e.runtimeType})')),
  );

  var droppedStale = false;
  Future<void> dropStale() async {
    try {
      final outbox = await ref.read(outboxProvider.future);
      // Logs the count itself.
      await outbox?.dropOlderThan(outboxKeepOtherUsersFor);
    } catch (e) {
      log.warn('dropping stale outboxes failed (${e.runtimeType})');
    }
  }

  ref.listen<String?>(currentUserIdProvider, (previous, next) {
    if (next == null || next == previous) return;
    // Once this change reached the outbox providers: read now, they could
    // still give the previous user's outbox.
    scheduleMicrotask(() {
      if (!ref.mounted) return;
      flush();
      if (!droppedStale) {
        droppedStale = true;
        unawaited(dropStale());
      }
    });
  }, fireImmediately: true);

  var offline = false;
  final connectivity = ref.read(connectivityChangesProvider).listen(
    (results) {
      final nowOffline = results.every((r) => r == ConnectivityResult.none);
      if (offline && !nowOffline) flush();
      offline = nowOffline;
    },
    onError: (Object e) => log.warn('connectivity unknown (${e.runtimeType})'),
  );
  ref.onDispose(connectivity.cancel);

  Timer? timer;
  void startTimer() {
    timer?.cancel();
    timer = Timer.periodic(outboxFlushInterval, (_) {
      if (ref.read(appInForegroundProvider)()) flush();
    });
  }

  startTimer();
  ref.onDispose(() => timer?.cancel());

  // Back in the foreground: sent now, the next in an interval.
  ref.listen(appForegroundProvider, (_, _) {
    flush();
    startTimer();
  });
});
