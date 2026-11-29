import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/toilet_entry.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/services/outbox/outbox_runner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/logs.dart';
import '../../helpers/outbox_fakes.dart';
import '../../helpers/riverpod_helpers.dart';

void main() {
  late Directory root;
  late Outbox outbox;
  late FakeEntryServer server;
  late FakePhotoUploads uploads;
  late String? currentUser;
  late Set<String> queued;
  late List<List<OutboxItem>> sentBatches;
  late EntryWriter writer;
  late OutboxRunner runner;

  setUp(() {
    captureLogs();
    root = Directory.systemTemp.createTempSync('outbox_runner_test');
    outbox = Outbox(root, 'u1');
    server = FakeEntryServer();
    uploads = FakePhotoUploads();
    currentUser = 'u1';
    queued = {};
    sentBatches = [];
    Future<void> refresh() async {
      queued = {for (final i in await outbox.items()) i.id};
    }

    runner = OutboxRunner(
      repo: server,
      upload: uploads.call,
      outbox: () async => outbox,
      currentUserId: () => currentUser,
      onChanged: refresh,
      onSent: sentBatches.add,
    );
    writer = EntryWriter(
      repo: server,
      upload: uploads.call,
      userId: 'u1',
      outbox: () async => outbox,
      isQueued: (id) async => queued.contains(id),
      onQueued: refresh,
      requestFlush: () => unawaited(runner.flush()),
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  // The writer reads the queued ids through the closure at call time.
  EntryWriter liveWriter() => EntryWriter(
    repo: server,
    upload: uploads.call,
    userId: 'u1',
    outbox: () async => outbox,
    isQueued: (id) async => queued.contains(id),
    onQueued: () async {
      queued = {for (final i in await outbox.items()) i.id};
    },
    requestFlush: () {},
  );

  List<String> photoFiles() {
    final dir = Directory('${root.path}/u1');
    if (!dir.existsSync()) return [];
    return [
      for (final f in dir.listSync())
        if (f.path.endsWith('.photo')) f.path,
    ];
  }

  Map<String, dynamic> toilet(String id, {int stool = 4}) => {
    'id': id,
    'tracked_at': '2026-11-29T23:30:00.000Z',
    'stool_type': stool,
  };

  test('insert, edit and delete offline: no row reaches the server, at most '
      'a delete of an unknown id', () async {
    final w = liveWriter();
    server.offline = true;
    await w.upsert(DiaryEntryType.toilet, toilet('t1'));
    await w.update(DiaryEntryType.toilet, 't1', {'stool_type': 6});
    await w.delete(DiaryEntryType.toilet, 't1');
    server.offline = false;
    server.calls.clear();

    await runner.flush();

    expect(server.calls, anyOf(isEmpty, ['delete toilet_entries t1']));
    expect(server.rowCount('toilet_entries'), 0);
    expect(await outbox.items(), isEmpty);
  });

  test('insert and edit offline: one upsert with the merged row, '
      'tracked_at as entered', () async {
    final w = liveWriter();
    server.offline = true;
    await w.upsert(DiaryEntryType.toilet, toilet('t1'));
    await w.update(DiaryEntryType.toilet, 't1', {'stool_type': 6});
    server.offline = false;
    server.calls.clear();

    await runner.flush();

    expect(server.calls, ['insert toilet_entries t1']);
    final row = server.row('toilet_entries', 't1')!;
    expect(row['stool_type'], 6);
    expect(row['tracked_at'], '2026-11-29T23:30:00.000Z');
    expect(row['user_id'], 'u1');
    expect(await outbox.items(), isEmpty);
    expect(queued, isEmpty);
    expect(sentBatches.single.map((i) => i.id), ['t1']);
  });

  test('the sent items are announced before the queue is read again', () async {
    final order = <String>[];
    final r = OutboxRunner(
      repo: server,
      upload: uploads.call,
      outbox: () async => outbox,
      currentUserId: () => 'u1',
      onChanged: () async => order.add('changed'),
      onSent: (_) => order.add('sent'),
    );
    await outbox.add(
      OutboxItem(
        id: 't1',
        type: DiaryEntryType.toilet,
        op: OutboxOp.upsert,
        row: toilet('t1'),
        queuedAt: DateTime.now().toUtc(),
      ),
    );

    await r.flush();

    // Whatever shows the queued entry keeps it in view in between.
    expect(order, ['sent', 'changed']);
  });

  test('sends in queue order', () async {
    server.offline = true;
    await writer.upsert(DiaryEntryType.toilet, toilet('a'));
    await writer.update(DiaryEntryType.drink, 'b', {'amount_ml': 1});
    await writer.delete(DiaryEntryType.meal, 'c');
    server.offline = false;
    server.calls.clear();

    await runner.flush();

    expect(server.calls, [
      'insert toilet_entries a',
      'update drink_entries b',
      'delete meal_entries c',
    ]);
  });

  test('the server stored the row but the answer timed out: '
      'replay keeps one row', () async {
    server.landThenTimeOut = true;

    expect(
      await writer.upsert(DiaryEntryType.toilet, toilet('t1')),
      WriteResult.queued,
    );
    expect(server.rowCount('toilet_entries'), 1);

    await runner.flush();

    expect(server.rowCount('toilet_entries'), 1);
    expect(await outbox.items(), isEmpty);
  });

  test('the insert arrived but timed out, then an offline edit: '
      'the replay carries the edit, one row', () async {
    final w = liveWriter();
    server.landThenTimeOut = true;
    await w.upsert(DiaryEntryType.toilet, toilet('t1'));
    server.offline = true;
    await w.update(DiaryEntryType.toilet, 't1', {'stool_type': 6});
    server.offline = false;

    await runner.flush();

    expect(server.rowCount('toilet_entries'), 1);
    final row = server.row('toilet_entries', 't1')!;
    expect(row['stool_type'], 6);
    expect(row['tracked_at'], '2026-11-29T23:30:00.000Z');
    expect(await outbox.items(), isEmpty);
  });

  group('a delete after an insert that may have arrived', () {
    test(
      'the first insert arrived, its answer lost: the delete is sent',
      () async {
        final w = liveWriter();
        server.landThenTimeOut = true;
        await w.upsert(DiaryEntryType.toilet, toilet('t1'));
        expect((await outbox.items()).single.tried, isTrue);

        await w.delete(DiaryEntryType.toilet, 't1');
        expect((await outbox.items()).single.op, OutboxOp.delete);
        await runner.flush();

        expect(server.rowCount('toilet_entries'), 0);
        expect(server.calls.last, 'delete toilet_entries t1');
        expect(await outbox.items(), isEmpty);
      },
    );

    test(
      'a replay arrived, its answer lost: the delete is sent next flush',
      () async {
        final w = liveWriter();
        server.offline = true;
        await w.upsert(DiaryEntryType.toilet, toilet('t1'));
        server.offline = false;
        // Every network failure of a sent insert counts as tried.
        expect((await outbox.items()).single.tried, isTrue);
        server.landThenTimeOut = true;

        await runner.flush();
        expect(server.rowCount('toilet_entries'), 1);
        expect((await outbox.items()).single.tried, isTrue);

        await w.delete(DiaryEntryType.toilet, 't1');
        await runner.flush();

        expect(server.rowCount('toilet_entries'), 0);
        expect(await outbox.items(), isEmpty);
      },
    );

    test('an insert that failed offline, then its delete: no row, at most '
        'a delete of an unknown id', () async {
      final w = liveWriter();
      server.offline = true;
      await w.upsert(DiaryEntryType.toilet, toilet('t1'));
      await w.delete(DiaryEntryType.toilet, 't1');
      server.offline = false;
      server.calls.clear();

      await runner.flush();

      expect(server.calls, anyOf(isEmpty, ['delete toilet_entries t1']));
      expect(server.rowCount('toilet_entries'), 0);
      expect(await outbox.items(), isEmpty);
    });

    test(
      'an insert queued behind a queued id was never sent: cancels',
      () async {
        // Queued without a try: the entry already waited in the outbox.
        await outbox.add(
          OutboxItem(
            id: 't1',
            type: DiaryEntryType.toilet,
            op: OutboxOp.update,
            row: const {'stool_type': 3},
            queuedAt: DateTime.now().toUtc(),
          ),
        );
        queued = {'t1'};
        final w = liveWriter();
        await w.upsert(DiaryEntryType.toilet, toilet('t1'));
        await w.delete(DiaryEntryType.toilet, 't1');

        // update+upsert merged into an untried upsert; the delete cancels it.
        expect(await outbox.items(), isEmpty);
      },
    );
  });

  test('a network failure stops the run; the item stays', () async {
    server.offline = true;
    await writer.upsert(DiaryEntryType.toilet, toilet('a'));
    await writer.upsert(DiaryEntryType.toilet, toilet('b'));
    server.calls.clear();

    await runner.flush();

    expect(server.calls, ['insert toilet_entries a']);
    expect((await outbox.items()).map((i) => (i.id, i.attempts)), [
      ('a', 0),
      ('b', 0),
    ]);
    expect(sentBatches, isEmpty);
  });

  test('another error counts an attempt and goes on with the next', () async {
    server.offline = true;
    await writer.upsert(DiaryEntryType.toilet, toilet('a'));
    await writer.upsert(DiaryEntryType.toilet, toilet('b'));
    server.offline = false;
    server.nextErrors.add(const PostgrestException(message: 'x', code: '400'));

    await runner.flush();

    final items = await outbox.items();
    expect(items.single.id, 'a');
    expect(items.single.attempts, 1);
    expect(server.row('toilet_entries', 'b'), isNotNull);
  });

  test('after 5 failed attempts the item stays and is logged once, '
      'without content', () async {
    final logs = captureLogs();
    server.offline = true;
    await writer.upsert(DiaryEntryType.toilet, toilet('secret-id'));
    server.offline = false;

    for (var i = 0; i < 6; i++) {
      server.nextErrors.add(
        const PostgrestException(message: 'bad value 4', code: '400'),
      );
      await runner.flush();
    }

    expect((await outbox.items()).single.attempts, 6);
    final warned = logs.where((l) => l.contains('5 attempts')).toList();
    expect(warned, hasLength(1));
    expect(warned.single, contains('toilet'));
    expect(warned.single, contains('upsert'));
    final runnerLogs = logs.where((l) => l.startsWith('OutboxRunner'));
    for (final l in runnerLogs) {
      expect(l, isNot(contains('secret-id')));
      expect(l, isNot(contains('bad value')));
      expect(l, isNot(contains('2026-11-29')));
    }
  });

  group('photos', () {
    final photo = Uint8List.fromList([7, 8, 9]);
    final newer = Uint8List.fromList([4, 5, 6]);

    Future<void> queueMealWithPhoto() async {
      uploads.offline = true;
      await writer.upsert(
        DiaryEntryType.meal,
        {'id': 'm1', 'title': 'Reis', 'tracked_at': '2026-11-29T12:00:00.000Z'},
        photo: photo,
        photoExt: 'png',
      );
      uploads.offline = false;
    }

    test('the upload fails on the network: the item keeps its photo, '
        'no row sent', () async {
      await queueMealWithPhoto();
      uploads.offline = true;

      await runner.flush();

      final item = (await outbox.items()).single;
      expect(await File(item.photoPath!).readAsBytes(), photo);
      expect(server.calls, isEmpty);
    });

    test('a stalled upload times out: the item stays, the run ends', () async {
      await queueMealWithPhoto();
      uploads.hold = Completer<void>();
      final stalling = OutboxRunner(
        repo: server,
        upload: uploads.call,
        outbox: () async => outbox,
        currentUserId: () => currentUser,
        onChanged: () async {},
        onSent: sentBatches.add,
        uploadTimeout: const Duration(milliseconds: 20),
      );

      await stalling.flush();

      final item = (await outbox.items()).single;
      expect(await File(item.photoPath!).readAsBytes(), photo);
      expect(server.calls, isEmpty);
      expect(sentBatches, isEmpty);
    });

    test('uploaded, then the row fails on the network: the next flush '
        'does not upload again and sends image_url', () async {
      await queueMealWithPhoto();
      server.offline = true;

      await runner.flush();

      expect(uploads.uploads, hasLength(1));
      expect(uploads.uploads.single.extension, 'png');
      final item = (await outbox.items()).single;
      expect(item.photoPath, isNull);
      expect(item.row['image_url'], 'u1/1.png');
      expect(photoFiles(), isEmpty);

      server.offline = false;
      await runner.flush();

      expect(uploads.uploads, hasLength(1));
      expect(server.row('meal_entries', 'm1')!['image_url'], 'u1/1.png');
      expect(await outbox.items(), isEmpty);
    });

    test('a photo replaced while the old one uploads survives and is sent '
        'next', () async {
      await queueMealWithPhoto();
      final w = liveWriter();
      queued = {'m1'};
      uploads.hold = Completer<void>();

      final run = runner.flush();
      await uploads.held.future;
      await w.update(
        DiaryEntryType.meal,
        'm1',
        {'title': 'Reis mit Ei'},
        photo: newer,
        photoExt: 'jpg',
      );
      final h = uploads.hold!;
      uploads.hold = null;
      h.complete();
      await run;

      final waiting = (await outbox.items()).single;
      expect(await File(waiting.photoPath!).readAsBytes(), newer);
      expect(server.calls, isEmpty);

      await runner.flush();

      expect(uploads.uploads.map((u) => u.bytes), [photo, newer]);
      final row = server.row('meal_entries', 'm1')!;
      expect(row['image_url'], 'u1/2.jpg');
      expect(row['title'], 'Reis mit Ei');
      expect(await outbox.items(), isEmpty);
      expect(photoFiles(), isEmpty);
    });

    test(
      'a delete while the photo uploads goes through on the next pass',
      () async {
        await queueMealWithPhoto();
        final w = liveWriter();
        queued = {'m1'};
        uploads.hold = Completer<void>();

        final run = runner.flush();
        await uploads.held.future;
        await w.delete(DiaryEntryType.meal, 'm1');
        final h = uploads.hold!;
        uploads.hold = null;
        h.complete();
        await run;
        await runner.flush();

        expect(server.calls, ['delete meal_entries m1']);
        expect(server.rowCount('meal_entries'), 0);
        expect(await outbox.items(), isEmpty);
        expect(photoFiles(), isEmpty);
      },
    );

    test('a delete before the photo is read: skipped, then sent', () async {
      await queueMealWithPhoto();
      final item = (await outbox.items()).single;
      // The photo vanishes as the delete coalesces in (a delete on an
      // insert on its way keeps a delete).
      outbox.beginSend('m1');
      await outbox.add(
        OutboxItem(
          id: 'm1',
          type: DiaryEntryType.meal,
          op: OutboxOp.delete,
          row: const {},
          queuedAt: DateTime.now().toUtc(),
        ),
      );
      outbox.endSend('m1');
      expect(File(item.photoPath!).existsSync(), isFalse);

      await runner.flush();

      expect(server.calls, ['delete meal_entries m1']);
      expect(await outbox.items(), isEmpty);
    });
  });

  group('per user', () {
    test('never sends another user\'s items', () async {
      final other = Outbox(root, 'u2');
      await other.add(
        OutboxItem(
          id: 'x',
          type: DiaryEntryType.toilet,
          op: OutboxOp.upsert,
          row: toilet('x'),
          queuedAt: DateTime.now().toUtc(),
        ),
      );
      server.offline = true;
      await writer.upsert(DiaryEntryType.toilet, toilet('t1'));
      server.offline = false;
      server.calls.clear();

      await runner.flush();

      expect(server.calls, ['insert toilet_entries t1']);
      expect((await other.items()).single.id, 'x');
    });

    test('sends nothing once another user is signed in', () async {
      server.offline = true;
      await writer.upsert(DiaryEntryType.toilet, toilet('t1'));
      server.offline = false;
      server.calls.clear();
      currentUser = 'u2';

      await runner.flush();

      expect(server.calls, isEmpty);
      expect(await outbox.items(), hasLength(1));
    });

    test('another user signs in while a photo uploads: the edit stays '
        'queued in the first user\'s outbox', () async {
      uploads.offline = true;
      await writer.update(DiaryEntryType.meal, 'm1', {
        'title': 'Reis',
      }, photo: Uint8List.fromList([1, 2, 3]));
      uploads.offline = false;
      uploads.hold = Completer<void>();

      final run = runner.flush();
      await uploads.held.future;
      currentUser = 'u2';
      uploads.hold!.complete();
      await run;

      expect(server.calls, isEmpty);
      expect(sentBatches, isEmpty);
      final item = (await outbox.items()).single;
      expect(item.op, OutboxOp.update);
      expect(item.row['title'], 'Reis');
      expect(item.row['image_url'], 'u1/1.jpg');
    });

    test('signed out: nothing to send', () async {
      final signedOut = OutboxRunner(
        repo: server,
        upload: uploads.call,
        outbox: () async => null,
        currentUserId: () => null,
        onChanged: () async {},
        onSent: sentBatches.add,
      );

      await signedOut.flush();

      expect(server.calls, isEmpty);
    });
  });

  group('single flight', () {
    test('overlapping flushes send each item once', () async {
      server.offline = true;
      await writer.upsert(DiaryEntryType.toilet, toilet('t1'));
      server.offline = false;
      server.calls.clear();

      await Future.wait([runner.flush(), runner.flush(), runner.flush()]);

      expect(server.calls, ['insert toilet_entries t1']);
    });

    test('a flush asked for during a run runs once more after it, '
        'with what came meanwhile', () async {
      server.offline = true;
      await writer.upsert(DiaryEntryType.toilet, toilet('a'));
      server.offline = false;
      server.calls.clear();
      server.hold = Completer<void>();

      final first = runner.flush();
      await server.held.future;
      server.offline = true;
      final h = server.hold!;
      server.hold = null;
      await writer.upsert(DiaryEntryType.toilet, toilet('b'));
      server.offline = false;
      final second = runner.flush();
      h.complete();
      await Future.wait([first, second]);

      expect(server.row('toilet_entries', 'a'), isNotNull);
      expect(server.row('toilet_entries', 'b'), isNotNull);
      expect(await outbox.items(), isEmpty);
    });

    test('an edit while its insert is on the way is sent after it', () async {
      final w = liveWriter();
      server.offline = true;
      await w.upsert(DiaryEntryType.toilet, toilet('t1'));
      server.offline = false;
      server.hold = Completer<void>();

      final run = runner.flush();
      await server.held.future;
      final h = server.hold!;
      server.hold = null;
      await w.update(DiaryEntryType.toilet, 't1', {'stool_type': 7});
      h.complete();
      await run;
      await runner.flush();

      expect(server.row('toilet_entries', 't1')!['stool_type'], 7);
      expect(await outbox.items(), isEmpty);
    });

    test('a delete while its insert is on the way removes the row', () async {
      final w = liveWriter();
      server.offline = true;
      await w.upsert(DiaryEntryType.toilet, toilet('t1'));
      server.offline = false;
      server.hold = Completer<void>();

      final run = runner.flush();
      await server.held.future;
      final h = server.hold!;
      server.hold = null;
      await w.delete(DiaryEntryType.toilet, 't1');
      h.complete();
      await run;
      await runner.flush();

      expect(server.rowCount('toilet_entries'), 0);
      expect(await outbox.items(), isEmpty);
    });
  });

  group('providers', () {
    test(
      'items queued in an earlier session count from the first write',
      () async {
        server.offline = true;
        await writer.upsert(DiaryEntryType.toilet, toilet('t1'));
        server.offline = false;
        server.calls.clear();

        final c = createContainer(
          overrides: [
            outboxRootProvider.overrideWith((ref) async => root),
            entryRepositoryProvider.overrideWithValue(server),
            SwitchableUserId('u1').override,
          ],
        );
        server.hold = Completer<void>();
        final result = await c
            .read(entriesProvider.notifier)
            .updateToiletById('t1', stoolType: 2);

        expect(result, WriteResult.queued);
        expect(server.calls, isEmpty);
        final item = (await outbox.items()).single;
        expect(item.op, OutboxOp.upsert);
        expect(item.row['stool_type'], 2);
        server.hold!.complete();
        server.hold = null;
        await c.read(outboxRunnerProvider).flush();
        expect(server.row('toilet_entries', 't1')!['stool_type'], 2);
      },
    );

    test('an offline save is pending until a flush sends it', () async {
      final users = SwitchableUserId('u1');
      final c = createContainer(
        overrides: [
          outboxRootProvider.overrideWith((ref) async => root),
          entryRepositoryProvider.overrideWithValue(server),
          users.override,
        ],
      );
      final entry = ToiletEntry(
        id: 't1',
        trackedAt: DateTime(2026, 11, 29, 23, 30),
        stoolType: 4,
      );
      server.offline = true;

      final result = await c
          .read(entriesProvider.notifier)
          .addToiletEntry(entry);

      expect(result, WriteResult.queued);
      expect(c.read(pendingEntryIdsProvider), {'t1'});
      expect(c.read(entriesRevisionProvider), 1);

      // An edit of the pending entry goes to the outbox, though online.
      server.offline = false;
      server.calls.clear();
      server.hold = Completer<void>();
      final edit = c
          .read(entriesProvider.notifier)
          .updateToiletById('t1', stoolType: 6);
      expect(await edit, WriteResult.queued);
      server.hold!.complete();
      server.hold = null;
      await c.read(outboxRunnerProvider).flush();

      expect(server.calls, ['insert toilet_entries t1']);
      expect(server.row('toilet_entries', 't1')!['stool_type'], 6);
      expect(
        server.row('toilet_entries', 't1')!['tracked_at'],
        '2026-11-29T23:30:00.000Z',
      );
      expect(c.read(pendingEntryIdsProvider), isEmpty);
      expect(c.read(entriesRevisionProvider), greaterThan(2));

      // Another user signed in sees nothing pending.
      users.set(c, 'u2');
      await c.read(pendingOutboxProvider.notifier).refresh();
      expect(c.read(pendingEntryIdsProvider), isEmpty);
    });

    test('the same user signed in again gets the same outbox', () async {
      final users = SwitchableUserId('u1');
      final c = createContainer(
        overrides: [
          outboxRootProvider.overrideWith((ref) async => root),
          entryRepositoryProvider.overrideWithValue(server),
          users.override,
        ],
      );
      final first = await c.read(outboxProvider.future);
      users.set(c, null);
      expect(await c.read(outboxProvider.future), isNull);
      users.set(c, 'u1');

      final again = await c.read(outboxProvider.future);
      expect(identical(again, first), isTrue);
      // The account deletion clears that one too ([Outbox.forUser]).
      expect(identical(Outbox.forUser(root, 'u1'), first), isTrue);
    });

    test('an outbox cleared during a pass stays gone', () async {
      final c = createContainer(
        overrides: [
          outboxRootProvider.overrideWith((ref) async => root),
          entryRepositoryProvider.overrideWithValue(server),
          SwitchableUserId('u1').override,
        ],
      );
      server.offline = true;
      final notifier = c.read(entriesProvider.notifier);
      await notifier.addToiletEntry(
        ToiletEntry(id: 't1', trackedAt: DateTime(2026, 11, 29), stoolType: 4),
      );
      await notifier.addToiletEntry(
        ToiletEntry(id: 't2', trackedAt: DateTime(2026, 11, 29), stoolType: 5),
      );
      server.offline = false;
      server.hold = Completer<void>();

      final run = c.read(outboxRunnerProvider).flush();
      await server.held.future;
      // The account is deleted while t1 is on its way (as _clearOutbox).
      await Outbox.forUser(root, 'u1').clear();
      final h = server.hold!;
      server.hold = null;
      server.offline = true; // t2 fails: its marks must not write either
      h.complete();
      await run;

      expect(Directory('${root.path}/u1').existsSync(), isFalse);
      expect(await Outbox.forUser(root, 'u1').items(), isEmpty);
    });
  });
}
