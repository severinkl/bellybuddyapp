import 'dart:async';

import 'package:belly_buddy/providers/outbox_triggers_provider.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/logs.dart';
import '../helpers/riverpod_helpers.dart';

const _none = [ConnectivityResult.none];
const _wifi = [ConnectivityResult.wifi];

void main() {
  late StreamController<List<ConnectivityResult>> changes;
  late Completer<List<ConnectivityResult>> check;
  late ProviderContainer container;

  setUp(() {
    changes = StreamController<List<ConnectivityResult>>.broadcast();
    check = Completer<List<ConnectivityResult>>();
    container = createContainer(
      overrides: [
        connectivityChangesProvider.overrideWithValue(changes.stream),
        currentConnectivityProvider.overrideWithValue(() => check.future),
      ],
    );
    container.listen(deviceOfflineProvider, (_, _) {});
  });

  tearDown(() => changes.close());

  bool offline() => container.read(deviceOfflineProvider);

  test('online while nothing is known', () async {
    await pumpEventQueue();
    expect(offline(), isFalse);
  });

  test('offline from the check, the changes silent', () async {
    check.complete(_none);
    await pumpEventQueue();
    expect(offline(), isTrue);
  });

  test('online from the check', () async {
    check.complete(_wifi);
    await pumpEventQueue();
    expect(offline(), isFalse);
  });

  test('a change after the check wins', () async {
    check.complete(_none);
    await pumpEventQueue();
    changes.add(_wifi);
    await pumpEventQueue();
    expect(offline(), isFalse);
  });

  test('a check answering after a change is dropped', () async {
    changes.add(_none);
    await pumpEventQueue();
    check.complete(_wifi);
    await pumpEventQueue();
    expect(offline(), isTrue);
  });

  test('a failed check leaves it online until a change', () async {
    final logs = captureLogs();
    check.completeError(StateError('no channel'));
    await pumpEventQueue();
    expect(offline(), isFalse);
    expect(logs.single, contains('connectivity check failed (StateError)'));
    changes.add(_none);
    await pumpEventQueue();
    expect(offline(), isTrue);
  });
}
