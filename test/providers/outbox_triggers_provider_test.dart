import 'dart:async';
import 'dart:io';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/providers/outbox_triggers_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/services/outbox/outbox_runner.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_lifecycle.dart';
import '../helpers/logs.dart';
import '../helpers/outbox_fakes.dart';
import '../helpers/riverpod_helpers.dart';

/// Counts flushes; sends nothing.
class _CountingRunner implements OutboxRunner {
  int flushes = 0;

  @override
  Future<void> flush() async => flushes++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OutboxItem _toilet(String id, {DateTime? queuedAt}) => OutboxItem(
  id: id,
  type: DiaryEntryType.toilet,
  op: OutboxOp.upsert,
  row: {
    'id': id,
    'tracked_at': wallClockToWire(DateTime(2026, 11, 29, 8)),
    'stool_type': 4,
  },
  queuedAt: queuedAt ?? DateTime.now().toUtc(),
);

/// Waits (real time) until [done], at most two seconds.
Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(done(), isTrue);
}

void main() {
  // appForegroundProvider's AppLifecycleListener needs the binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  late StreamController<List<ConnectivityResult>> connectivity;
  late bool visible;

  setUp(() {
    connectivity = StreamController<List<ConnectivityResult>>.broadcast();
    visible = true;
  });

  tearDown(() => connectivity.close());

  List<Override> triggerOverrides() => [
    connectivityChangesProvider.overrideWithValue(connectivity.stream),
    isAppVisibleProvider.overrideWithValue(() => visible),
  ];

  group('with a counting runner', () {
    late _CountingRunner runner;
    late SwitchableUserId users;

    ProviderContainer makeContainer({String? user = 'u1'}) {
      runner = _CountingRunner();
      users = SwitchableUserId(user);
      final c = createContainer(
        overrides: [
          ...triggerOverrides(),
          users.override,
          outboxRunnerProvider.overrideWithValue(runner),
          // A flush follows the signed-in user's outbox; the counting
          // runner never touches it.
          outboxRootProvider.overrideWith(
            (ref) async => Directory('${Directory.systemTemp.path}/no-outbox'),
          ),
        ],
      );
      c.listen(outboxTriggersProvider, (_, _) {});
      return c;
    }

    test('app start with a user signed in flushes once', () async {
      makeContainer();
      await pumpEventQueue();
      expect(runner.flushes, 1);
    });

    test('app start signed out flushes nothing', () async {
      makeContainer(user: null);
      await pumpEventQueue();
      expect(runner.flushes, 0);
    });

    test('the same user signing in again flushes', () async {
      final c = makeContainer();
      await pumpEventQueue();
      users.set(c, null);
      await pumpEventQueue();
      expect(runner.flushes, 1);

      users.set(c, 'u1');
      await pumpEventQueue();

      expect(runner.flushes, 2);
    });

    test('every connectivity change but none flushes', () async {
      makeContainer();
      await pumpEventQueue();
      expect(runner.flushes, 1);

      connectivity.add([ConnectivityResult.wifi]);
      await pumpEventQueue();
      expect(runner.flushes, 2);

      connectivity.add([ConnectivityResult.none]);
      await pumpEventQueue();
      expect(runner.flushes, 2);

      connectivity.add([ConnectivityResult.mobile]);
      await pumpEventQueue();
      expect(runner.flushes, 3);

      connectivity.add([ConnectivityResult.mobile, ConnectivityResult.wifi]);
      await pumpEventQueue();
      expect(runner.flushes, 4);
    });

    test('the offline flag\'s connectivity check flushes nothing', () async {
      final c = makeContainer();
      c.listen(deviceOfflineProvider, (_, _) {});
      await pumpEventQueue();

      expect(c.read(deviceOfflineProvider), isFalse);
      expect(runner.flushes, 1);
    });

    test('a return to the foreground flushes', () async {
      makeContainer();
      await pumpEventQueue();

      returnFromBackground();

      expect(runner.flushes, 2);
    });

    testWidgets('every 5 minutes in the foreground it flushes', (tester) async {
      makeContainer();
      await tester.pump();
      expect(runner.flushes, 1);

      await tester.pump(const Duration(minutes: 4, seconds: 59));
      expect(runner.flushes, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(runner.flushes, 2);

      // In the background the timer flushes nothing.
      visible = false;
      await tester.pump(const Duration(minutes: 5));
      expect(runner.flushes, 2);

      visible = true;
      await tester.pump(const Duration(minutes: 5));
      expect(runner.flushes, 3);
    });
  });

  group('with outboxes on the device', () {
    late Directory root;
    late FakeEntryServer server;
    late SwitchableUserId users;

    setUp(() {
      captureLogs();
      root = Directory.systemTemp.createTempSync('outbox_triggers_test');
      server = FakeEntryServer();
    });

    tearDown(() => root.deleteSync(recursive: true));

    ProviderContainer makeContainer(String? user) {
      users = SwitchableUserId(user);
      final c = createContainer(
        overrides: [
          ...triggerOverrides(),
          outboxRootProvider.overrideWith((ref) async => root),
          entryRepositoryProvider.overrideWithValue(server),
          users.override,
        ],
      );
      c.listen(pendingOutboxProvider, (_, _) {});
      c.listen(outboxTriggersProvider, (_, _) {});
      return c;
    }

    test(
      'User A has 2 pending items, signs out, user B signs in on the same '
      "phone. B sees none of A's items; they send when A signs in again.",
      () async {
        final outboxA = Outbox(root, 'A');
        await outboxA.add(_toilet('a1'));
        await outboxA.add(_toilet('a2'));
        server.offline = true;

        final c = makeContainer('A');
        await c.read(pendingOutboxProvider.notifier).ready;
        expect(c.read(pendingEntryIdsProvider), {'a1', 'a2'});
        // The start's flush found no network.
        await c.read(outboxRunnerProvider).flush();
        expect(server.rowCount('toilet_entries'), 0);

        users.set(c, null);
        server.offline = false;
        server.calls.clear();
        users.set(c, 'B');
        await c.read(pendingOutboxProvider.notifier).ready;

        expect(c.read(pendingOutboxProvider), isEmpty);
        expect(c.read(pendingEntryIdsProvider), isEmpty);
        // B's flush (sign-in, then this one) sent nothing of A's.
        await c.read(outboxRunnerProvider).flush();
        expect(server.calls, isEmpty);
        expect(await outboxA.items(), hasLength(2));

        users.set(c, null);
        users.set(c, 'A');

        await _until(() => server.rowCount('toilet_entries') == 2);
        expect(server.row('toilet_entries', 'a1')!['user_id'], 'A');
        expect(server.row('toilet_entries', 'a2')!['user_id'], 'A');
        await _until(() => c.read(pendingEntryIdsProvider).isEmpty);
        expect(await outboxA.items(), isEmpty);
      },
    );

    test("at start another user's items older than 30 days are dropped, "
        'newer ones kept', () async {
      await Outbox(root, 'old').add(
        _toilet(
          'o1',
          queuedAt: DateTime.now().toUtc().subtract(const Duration(days: 31)),
        ),
      );
      await Outbox(root, 'recent').add(_toilet('r1'));

      makeContainer('A');

      await _until(() => !Directory('${root.path}/old').existsSync());
      expect(await Outbox(root, 'recent').items(), hasLength(1));
    });

    test(
      'signed out at start, nothing is dropped until someone signs in',
      () async {
        await Outbox(root, 'old').add(
          _toilet(
            'o1',
            queuedAt: DateTime.now().toUtc().subtract(const Duration(days: 31)),
          ),
        );

        final c = makeContainer(null);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(Directory('${root.path}/old').existsSync(), isTrue);

        users.set(c, 'old');
        await c.read(outboxRunnerProvider).flush();
        // Its own outbox is never dropped: it is sent.
        await _until(() => server.rowCount('toilet_entries') == 1);
      },
    );
  });

  test('a flush asked for once its ref is gone does nothing, never throws', () {
    final runner = _CountingRunner();
    final refOf = Provider<Ref>((ref) => ref);
    final c = ProviderContainer(
      overrides: [outboxRunnerProvider.overrideWithValue(runner)],
    );
    final ref = c.read(refOf);
    c.dispose();

    expect(() => flushOutboxInBackground(ref), returnsNormally);
    expect(runner.flushes, 0);
  });
}
