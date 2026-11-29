import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/outbox_fakes.dart';

void main() {
  late Directory root;
  late Outbox outbox;
  late FakeEntryServer server;
  late FakePhotoUploads uploads;
  late int queuedSignals;
  late int flushRequests;
  late EntryWriter writer;

  setUp(() {
    root = Directory.systemTemp.createTempSync('entry_writer_test');
    outbox = Outbox(root, 'u1');
    server = FakeEntryServer();
    uploads = FakePhotoUploads();
    queuedSignals = 0;
    flushRequests = 0;
    writer = EntryWriter(
      repo: server,
      upload: uploads.call,
      userId: 'u1',
      outbox: () async => outbox,
      isQueued: (id) async => false,
      onQueued: () async => queuedSignals++,
      requestFlush: () => flushRequests++,
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  Map<String, dynamic> toilet(String id) => {
    'id': id,
    'tracked_at': '2026-11-29T23:30:00.000Z',
    'stool_type': 4,
  };

  group('isNetworkFailure', () {
    test('counts the four network failures', () {
      expect(isNetworkFailure(const SocketException('x')), isTrue);
      expect(isNetworkFailure(ClientException('x')), isTrue);
      expect(isNetworkFailure(TimeoutException('x')), isTrue);
      expect(isNetworkFailure(AuthRetryableFetchException()), isTrue);
    });

    test('a server answer is no network failure', () {
      expect(
        isNetworkFailure(const PostgrestException(message: 'x', code: '400')),
        isFalse,
      );
      expect(isNetworkFailure(const StorageException('x')), isFalse);
      expect(isNetworkFailure(const AuthApiException('x')), isFalse);
      expect(isNetworkFailure(Exception('x')), isFalse);
      expect(isNetworkFailure(StateError('x')), isFalse);
    });
  });

  test('online: sends the row with its client id', () async {
    final result = await writer.upsert(DiaryEntryType.toilet, toilet('t1'));

    expect(result, WriteResult.sent);
    expect(server.row('toilet_entries', 't1'), {
      ...toilet('t1'),
      'user_id': 'u1',
    });
    expect(await outbox.items(), isEmpty);
    expect(queuedSignals, 0);
  });

  test('offline: queues the write and reports queued', () async {
    server.offline = true;

    final result = await writer.upsert(DiaryEntryType.toilet, toilet('t1'));

    expect(result, WriteResult.queued);
    final items = await outbox.items();
    expect(items.single.id, 't1');
    expect(items.single.op, OutboxOp.upsert);
    expect(items.single.type, DiaryEntryType.toilet);
    expect(items.single.row, toilet('t1'));
    expect(queuedSignals, 1);
    expect(flushRequests, 0);
  });

  test('any network failure of a sent insert marks it tried', () async {
    server.nextErrors.add(ClientException('Connection reset by peer'));
    await writer.upsert(DiaryEntryType.toilet, toilet('a'));
    server.offline = true;
    await writer.upsert(DiaryEntryType.toilet, toilet('b'));

    final items = await outbox.items();
    expect(items.map((i) => (i.id, i.tried)), [('a', true), ('b', true)]);
  });

  test('an upload that fails leaves the insert untried', () async {
    uploads.offline = true;
    uploads.offlineError = TimeoutException('upload');

    await writer.upsert(
      DiaryEntryType.meal,
      {'id': 'm1', 'title': 'Reis'},
      photo: Uint8List.fromList([1]),
      photoExt: 'jpg',
    );

    expect((await outbox.items()).single.tried, isFalse);
  });

  test('offline update and delete queue too', () async {
    server.offline = true;

    expect(
      await writer.update(DiaryEntryType.drink, 'd1', {'amount_ml': 200}),
      WriteResult.queued,
    );
    expect(await writer.delete(DiaryEntryType.meal, 'm1'), WriteResult.queued);

    final items = await outbox.items();
    expect(items.map((i) => (i.id, i.op)), [
      ('d1', OutboxOp.update),
      ('m1', OutboxOp.delete),
    ]);
    expect(items.first.row, {'amount_ml': 200});
  });

  test('a server error (4xx) is rethrown, not queued', () async {
    const error = PostgrestException(message: 'bad', code: '400');
    server.nextErrors.add(error);

    await expectLater(
      writer.upsert(DiaryEntryType.toilet, toilet('t1')),
      throwsA(same(error)),
    );
    expect(await outbox.items(), isEmpty);
    expect(queuedSignals, 0);
  });

  test(
    'a write for a queued id goes to the outbox and asks for a flush',
    () async {
      server.offline = true;
      await writer.upsert(DiaryEntryType.toilet, toilet('t1'));
      server.offline = false;

      final online = EntryWriter(
        repo: server,
        upload: uploads.call,
        userId: 'u1',
        outbox: () async => outbox,
        isQueued: (id) async => id == 't1',
        onQueued: () async => queuedSignals++,
        requestFlush: () => flushRequests++,
      );
      final result = await online.update(DiaryEntryType.toilet, 't1', {
        'stool_type': 6,
      });

      expect(result, WriteResult.queued);
      expect(server.calls, ['insert toilet_entries t1']); // the offline try
      final item = (await outbox.items()).single;
      expect(item.op, OutboxOp.upsert);
      expect(item.row['stool_type'], 6);
      expect(flushRequests, 1);
    },
  );

  test('a delete that cancels an insert never sent reports sent', () async {
    server.offline = true;
    // Queued untried: the upload of its photo failed, the row never left.
    uploads.offline = true;
    await writer.upsert(DiaryEntryType.meal, {
      'id': 'm1',
      'tracked_at': '2026-11-29T12:00:00.000Z',
    }, photo: Uint8List.fromList([1]));
    expect((await outbox.items()).single.tried, isFalse);
    final online = EntryWriter(
      repo: server,
      upload: uploads.call,
      userId: 'u1',
      outbox: () async => outbox,
      isQueued: (id) async => id == 'm1',
      onQueued: () async => queuedSignals++,
      requestFlush: () => flushRequests++,
    );

    final result = await online.delete(DiaryEntryType.meal, 'm1');

    expect(result, WriteResult.sent);
    expect(await outbox.items(), isEmpty);
    expect(flushRequests, 0);
  });

  test('display data is queued with the write, never sent', () async {
    server.offline = true;
    await writer.upsert(
      DiaryEntryType.toilet,
      toilet('t1'),
      display: {'note': 'only shown'},
    );
    expect((await outbox.items()).single.display, {'note': 'only shown'});
    expect((await outbox.items()).single.row.containsKey('note'), isFalse);

    server.offline = false;
    await writer.update(
      DiaryEntryType.toilet,
      't2',
      {'stool_type': 3},
      display: {'note': 'only shown'},
    );
    expect(server.calls.last, 'update toilet_entries t2');
  });

  group('with a photo', () {
    final photo = Uint8List.fromList([1, 2, 3]);

    test('online: uploads first, then sends the row with image_url', () async {
      final result = await writer.upsert(
        DiaryEntryType.meal,
        {'id': 'm1', 'title': 'Reis'},
        photo: photo,
        photoExt: 'png',
      );

      expect(result, WriteResult.sent);
      expect(uploads.uploads.single.extension, 'png');
      expect(server.row('meal_entries', 'm1')!['image_url'], 'u1/1.png');
    });

    test(
      'the upload fails on the network: queues the write with the photo',
      () async {
        uploads.offline = true;

        final result = await writer.upsert(
          DiaryEntryType.meal,
          {'id': 'm1', 'title': 'Reis'},
          photo: photo,
          photoExt: 'png',
        );

        expect(result, WriteResult.queued);
        expect(server.calls, isEmpty);
        final item = (await outbox.items()).single;
        expect(item.photoExt, 'png');
        expect(await File(item.photoPath!).readAsBytes(), photo);
        expect(item.row.containsKey('image_url'), isFalse);
      },
    );

    test('onUploaded gets the stored path once the upload is done', () async {
      String? url;
      await writer.upsert(
        DiaryEntryType.meal,
        {'id': 'm1', 'title': 'Reis'},
        photo: photo,
        photoExt: 'png',
        onUploaded: (u) => url = u,
      );

      expect(url, 'u1/1.png');
    });

    test('a stalled upload times out and queues the write with the photo '
        '(no onUploaded)', () async {
      uploads.hold = Completer<void>();
      final stalling = EntryWriter(
        repo: server,
        upload: uploads.call,
        userId: 'u1',
        outbox: () async => outbox,
        isQueued: (id) async => false,
        onQueued: () async {},
        requestFlush: () {},
        uploadTimeout: const Duration(milliseconds: 20),
      );
      String? url;

      final result = await stalling.upsert(
        DiaryEntryType.meal,
        {'id': 'm1', 'title': 'Reis'},
        photo: photo,
        photoExt: 'png',
        onUploaded: (u) => url = u,
      );

      expect(result, WriteResult.queued);
      expect(url, isNull);
      expect(server.calls, isEmpty);
      final item = (await outbox.items()).single;
      expect(await File(item.photoPath!).readAsBytes(), photo);
    });

    test('the upload timeout is 60 seconds', () {
      expect(photoUploadTimeout, const Duration(seconds: 60));
    });

    test(
      'uploaded but the row fails on the network: queues the URL, no photo',
      () async {
        server.offline = true;

        final result = await writer.update(
          DiaryEntryType.meal,
          'm1',
          {'title': 'Reis'},
          photo: photo,
          photoExt: 'jpg',
        );

        expect(result, WriteResult.queued);
        final item = (await outbox.items()).single;
        expect(item.photoPath, isNull);
        expect(item.row['image_url'], 'u1/1.jpg');
      },
    );
  });

  test('another user\'s outbox: the network failure is rethrown, nothing '
      'queued', () async {
    final other = Outbox(root, 'u2');
    final switched = EntryWriter(
      repo: server,
      upload: uploads.call,
      userId: 'u1',
      outbox: () async => other,
      isQueued: (_) async => false,
      onQueued: () async => queuedSignals++,
      requestFlush: () {},
    );
    server.offline = true;

    await expectLater(
      switched.upsert(DiaryEntryType.toilet, toilet('t1')),
      throwsA(isA<SocketException>()),
    );
    expect(await other.items(), isEmpty);
    expect(await outbox.items(), isEmpty);
    expect(queuedSignals, 0);
  });

  test('without a user a write fails and queues nothing', () async {
    final signedOut = EntryWriter(
      repo: server,
      upload: uploads.call,
      userId: null,
      outbox: () async => null,
      isQueued: (_) async => false,
      onQueued: () async {},
      requestFlush: () {},
    );

    await expectLater(
      signedOut.upsert(DiaryEntryType.toilet, toilet('t1')),
      throwsStateError,
    );
    expect(server.calls, isEmpty);
  });
}
