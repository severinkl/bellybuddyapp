import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/logger.dart';
import 'app_foreground_provider.dart';
import 'core_providers.dart';
import '../services/outbox/outbox.dart';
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

/// The device's connectivity now: connectivity_plus's check. Tests set it
/// (see `test/flutter_test_config.dart`) to wifi, so no test reaches the
/// platform channel; a test of the offline flag overrides
/// [currentConnectivityProvider].
@visibleForTesting
Future<List<ConnectivityResult>> Function() currentConnectivity = () =>
    Connectivity().checkConnectivity();

/// Asks for the device's connectivity now.
final currentConnectivityProvider =
    Provider<Future<List<ConnectivityResult>> Function()>(
      (ref) => currentConnectivity,
    );

/// Whether the device has no connection: the last connectivity change, or
/// before any, the connectivity when first asked; online while unknown.
final deviceOfflineProvider = Provider<bool>((ref) {
  final results = ref.watch(_connectivityProvider).value;
  return results != null &&
      results.isNotEmpty &&
      results.every((r) => r == ConnectivityResult.none);
});

/// The connectivity for [deviceOfflineProvider]: seeded with
/// [currentConnectivityProvider], then the changes. The changes stream is
/// shared (broadcast): the platform sends the current state only to its
/// first listener (the outbox triggers, at app start), so a later listener
/// would hear nothing until the next change. The seed feeds only this
/// flag, never the triggers; a change that arrives first wins over it.
final _connectivityProvider = StreamProvider<List<ConnectivityResult>>((ref) {
  final controller = StreamController<List<ConnectivityResult>>();
  var changed = false;
  final changes = ref.watch(connectivityChangesProvider).listen((results) {
    changed = true;
    controller.add(results);
  }, onError: controller.addError);
  ref.read(currentConnectivityProvider)().then(
    (results) {
      if (!changed && !controller.isClosed) controller.add(results);
    },
    onError: (Object e) =>
        _log.warn('connectivity check failed (${e.runtimeType})'),
  );
  ref.onDispose(() {
    changes.cancel();
    controller.close();
  });
  return controller.stream;
});

const _log = AppLogger('Connectivity');

/// Whether the app is in the foreground now (visible: resumed, or inactive
/// for a blip; before the first lifecycle event too); tests override it.
final isAppVisibleProvider = Provider<bool Function()>(
  (ref) =>
      () => switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      },
);

/// Sends the signed-in user's outbox at the right moments: at app start
/// and at every sign-in (of that user: the outbox is per user, so only the
/// user signing in has theirs sent), on every connectivity change to
/// something other than none, on every return to the foreground and every
/// [outboxFlushInterval] while in the foreground. At the first sign-in of
/// an app run (at start, or later) other users' outboxes idle for
/// [outboxKeepOtherUsersFor] are dropped. The app watches it once.
final outboxTriggersProvider = Provider<void>((ref) {
  const log = AppLogger('OutboxTriggers');

  void flush() => flushOutboxInBackground(ref);

  var droppedStale = false;
  Future<void> dropStale(Outbox outbox) async {
    try {
      // Logs the count itself.
      await outbox.dropOlderThan(outboxKeepOtherUsersFor);
    } catch (e) {
      log.warn('dropping stale outboxes failed (${e.runtimeType})');
    }
  }

  // Each sign-in brings a new outbox, once it resolves for the user signed
  // in now (while it resolves it may still hold the previous user's).
  ref.listen<AsyncValue<Outbox?>>(outboxProvider, (previous, next) {
    final outbox = next.value;
    if (outbox == null ||
        identical(outbox, previous?.value) ||
        outbox.userId != ref.read(currentUserIdProvider)) {
      return;
    }
    flush();
    if (!droppedStale) {
      droppedStale = true;
      unawaited(dropStale(outbox));
    }
  }, fireImmediately: true);

  // Any connection may be the one that works (a flush is single flight).
  final connectivity = ref.read(connectivityChangesProvider).listen(
    (results) {
      if (results.any((r) => r != ConnectivityResult.none)) flush();
    },
    onError: (Object e) => log.warn('connectivity unknown (${e.runtimeType})'),
  );
  ref.onDispose(connectivity.cancel);

  Timer? timer;
  void startTimer() {
    timer?.cancel();
    timer = Timer.periodic(outboxFlushInterval, (_) {
      if (ref.read(isAppVisibleProvider)()) flush();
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
