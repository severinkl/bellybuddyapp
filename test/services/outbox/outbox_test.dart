import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:flutter_test/flutter_test.dart';

OutboxItem item(
  String id,
  OutboxOp op, {
  Map<String, dynamic> row = const {},
  DateTime? queuedAt,
  DiaryEntryType type = DiaryEntryType.toilet,
}) => OutboxItem(
  id: id,
  type: type,
  op: op,
  row: row,
  queuedAt: queuedAt ?? DateTime.now().toUtc(),
);

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('outbox_test'));
  tearDown(() => root.deleteSync(recursive: true));

  Directory userDir(String u) => Directory('${root.path}/$u');

  test('persists across instances and keeps queue order', () async {
    final a = Outbox(root, 'u1');
    await a.add(item('a', OutboxOp.upsert, row: {'x': 1}));
    await a.add(item('b', OutboxOp.upsert));
    await a.add(item('c', OutboxOp.delete));

    final b = Outbox(root, 'u1');
    final items = await b.items();
    expect(items.map((i) => i.id), ['a', 'b', 'c']);
    expect(items.first.row, {'x': 1});
    expect(items.first.type, DiaryEntryType.toilet);
    expect(items.first.op, OutboxOp.upsert);
  });

  test('a note item survives serialisation', () async {
    final row = {
      'id': 'n',
      'text': 'Viel Stress heute',
      'tracked_at': '2026-03-25T23:30:00.000Z',
    };
    await Outbox(
      root,
      'u1',
    ).add(item('n', OutboxOp.upsert, row: row, type: DiaryEntryType.note));

    final restored = (await Outbox(root, 'u1').items()).single;
    expect(restored.type, DiaryEntryType.note);
    expect(restored.op, OutboxOp.upsert);
    expect(restored.row, row);
  });

  test('empty outbox has no items', () async {
    expect(await Outbox(root, 'u1').items(), isEmpty);
  });

  test('concurrent adds lose nothing', () async {
    final o = Outbox(root, 'u1');
    await Future.wait([
      for (var i = 0; i < 20; i++) o.add(item('e$i', OutboxOp.upsert)),
    ]);
    expect((await o.items()).length, 20);
  });

  test('remove and bumpAttempts', () async {
    final o = Outbox(root, 'u1');
    await o.add(item('a', OutboxOp.upsert));
    await o.add(item('b', OutboxOp.upsert));
    await o.bumpAttempts('a');
    await o.bumpAttempts('a');
    await o.remove('b');
    final items = await Outbox(root, 'u1').items();
    expect(items.length, 1);
    expect(items.single.attempts, 2);
  });

  group('coalescing', () {
    test(
      'upsert + update -> one upsert with merged row, same position',
      () async {
        final o = Outbox(root, 'u1');
        await o.add(item('a', OutboxOp.upsert, row: {'x': 1, 'y': 1}));
        await o.add(item('b', OutboxOp.upsert));
        await o.add(item('a', OutboxOp.update, row: {'y': 2, 'z': 3}));
        final items = await o.items();
        expect(items.map((i) => i.id), ['a', 'b']);
        expect(items.first.op, OutboxOp.upsert);
        expect(items.first.row, {'x': 1, 'y': 2, 'z': 3});
      },
    );

    test('upsert + delete -> both removed incl. photo', () async {
      final o = Outbox(root, 'u1');
      await o.add(
        item('a', OutboxOp.upsert, type: DiaryEntryType.meal),
        photo: Uint8List.fromList([1, 2, 3]),
      );
      await o.add(item('a', OutboxOp.delete));
      expect(await o.items(), isEmpty);
      expect(_photoFiles(userDir('u1')), isEmpty);
    });

    test('update + delete -> one delete', () async {
      final o = Outbox(root, 'u1');
      await o.add(item('a', OutboxOp.update, row: {'x': 1}));
      await o.add(item('a', OutboxOp.delete));
      final items = await o.items();
      expect(items.single.op, OutboxOp.delete);
    });

    test('update + delete keeps position and queuedAt', () async {
      final o = Outbox(root, 'u1');
      final at = DateTime.utc(2026, 1, 1);
      await o.add(item('a', OutboxOp.update, queuedAt: at));
      await o.add(item('b', OutboxOp.upsert));
      await o.add(item('a', OutboxOp.delete));
      final items = await o.items();
      expect(items.map((i) => i.id), ['a', 'b']);
      expect(items.first.op, OutboxOp.delete);
      expect(items.first.queuedAt, at);
    });

    test('delete with nothing queued is queued as a delete', () async {
      final o = Outbox(root, 'u1');
      await o.add(item('a', OutboxOp.delete));
      expect((await o.items()).single.op, OutboxOp.delete);
    });

    test('update + update -> one update, later fields win', () async {
      final o = Outbox(root, 'u1');
      await o.add(item('a', OutboxOp.update, row: {'x': 1, 'y': 1}));
      await o.add(item('a', OutboxOp.update, row: {'y': 2}));
      final items = await o.items();
      expect(items.single.op, OutboxOp.update);
      expect(items.single.row, {'x': 1, 'y': 2});
    });

    test('later photo replaces the old photo file', () async {
      final o = Outbox(root, 'u1');
      await o.add(
        item('a', OutboxOp.upsert, type: DiaryEntryType.meal),
        photo: Uint8List.fromList([1]),
      );
      await o.add(
        item('a', OutboxOp.update, type: DiaryEntryType.meal),
        photo: Uint8List.fromList([2, 2]),
      );
      final items = await o.items();
      expect(items.single.op, OutboxOp.upsert);
      expect(File(items.single.photoPath!).readAsBytesSync(), [2, 2]);
      expect(_photoFiles(userDir('u1')).length, 1);
    });

    test('update without photo keeps the old photo', () async {
      final o = Outbox(root, 'u1');
      await o.add(
        item('a', OutboxOp.upsert, type: DiaryEntryType.meal),
        photo: Uint8List.fromList([1]),
      );
      await o.add(item('a', OutboxOp.update, row: {'x': 1}));
      final items = await o.items();
      expect(File(items.single.photoPath!).readAsBytesSync(), [1]);
    });

    test('an update that removes the photo drops the queued one', () async {
      final o = Outbox(root, 'u1');
      await o.add(
        item(
          'a',
          OutboxOp.update,
          type: DiaryEntryType.meal,
          row: {'image_url': 'u1/old.jpg'},
        ),
        photo: Uint8List.fromList([1]),
      );
      await o.add(
        item(
          'a',
          OutboxOp.update,
          type: DiaryEntryType.meal,
          row: {'image_url': null},
        ),
      );
      final left = (await o.items()).single;
      expect(left.photoPath, isNull);
      expect(left.photoExt, isNull);
      expect(left.row['image_url'], isNull);
      expect(_photoFiles(userDir('u1')), isEmpty);
    });

    test('an edit that leaves image_url as it was keeps the photo', () async {
      // A queued meal's photo is not shown yet (no URL): an edit of the
      // meal sends image_url null again, the photo stays.
      final o = Outbox(root, 'u1');
      await o.add(
        item(
          'a',
          OutboxOp.upsert,
          type: DiaryEntryType.meal,
          row: {'image_url': null, 'title': 'A'},
        ),
        photo: Uint8List.fromList([1]),
      );
      await o.add(
        item(
          'a',
          OutboxOp.update,
          type: DiaryEntryType.meal,
          row: {'image_url': null, 'title': 'B'},
        ),
      );
      final left = (await o.items()).single;
      expect(File(left.photoPath!).readAsBytesSync(), [1]);
    });

    test(
      'display data merges and survives a reload; a delete drops it',
      () async {
        final o = Outbox(root, 'u1');
        await o.add(
          item(
            'a',
            OutboxOp.update,
            row: {'x': 2},
          ).copyWith(display: {'x': 1, 'y': 1}),
        );
        await o.add(item('a', OutboxOp.update, row: {'y': 2}));
        final kept = (await Outbox(root, 'u1').items()).single;
        expect(kept.row, {'x': 2, 'y': 2});
        expect(kept.display, {'x': 1, 'y': 1});

        await o.add(
          item('a', OutboxOp.update).copyWith(display: {'y': 3, 'z': 3}),
        );
        expect((await o.items()).single.display, {'x': 1, 'y': 3, 'z': 3});

        await o.add(item('a', OutboxOp.delete));
        expect((await o.items()).single.display, isEmpty);
      },
    );

    test('add says whether something is left to send', () async {
      final o = Outbox(root, 'u1');
      expect(await o.add(item('a', OutboxOp.upsert)), isTrue);
      // An insert that never left the phone: cancelled, nothing to send.
      expect(await o.add(item('a', OutboxOp.delete)), isFalse);
      expect(await o.items(), isEmpty);
      expect(await o.add(item('b', OutboxOp.delete)), isTrue);
    });
  });

  group('forUser', () {
    test('one instance per user directory', () {
      expect(
        identical(Outbox.forUser(root, 'u1'), Outbox.forUser(root, 'u1')),
        isTrue,
      );
      expect(
        identical(Outbox.forUser(root, 'u1'), Outbox.forUser(root, 'u2')),
        isFalse,
      );
    });

    test(
      'a cleared outbox writes nothing more; forUser gives a new one',
      () async {
        final o = Outbox.forUser(root, 'u1');
        await o.add(item('a', OutboxOp.upsert, row: {'x': 1}));
        final sent = (await o.items()).single;
        await o.clear();

        await o.markSent(sent);
        await o.bumpAttempts('a');
        expect(await o.add(item('b', OutboxOp.upsert)), isFalse);
        expect(userDir('u1').existsSync(), isFalse);

        final fresh = Outbox.forUser(root, 'u1');
        expect(identical(fresh, o), isFalse);
        expect(await fresh.add(item('c', OutboxOp.upsert)), isTrue);
        expect((await fresh.items()).single.id, 'c');
      },
    );
  });

  test('photo is written on add and removed with remove()', () async {
    final o = Outbox(root, 'u1');
    await o.add(
      item('a', OutboxOp.upsert, type: DiaryEntryType.meal),
      photo: Uint8List.fromList([9, 8]),
    );
    final path = (await o.items()).single.photoPath!;
    expect(File(path).readAsBytesSync(), [9, 8]);
    expect(path, startsWith(userDir('u1').path));
    await o.remove('a');
    expect(File(path).existsSync(), isFalse);
  });

  test('users are isolated in their own directories', () async {
    final a = Outbox(root, 'u1');
    final b = Outbox(root, 'u2');
    await a.add(item('a', OutboxOp.upsert));
    await b.add(item('b', OutboxOp.upsert));
    expect((await a.items()).map((i) => i.id), ['a']);
    expect((await b.items()).map((i) => i.id), ['b']);
    expect(userDir('u1').existsSync(), isTrue);
    expect(userDir('u2').existsSync(), isTrue);
  });

  group('dropOlderThan', () {
    final old = DateTime.now().toUtc().subtract(const Duration(days: 40));
    const age = Duration(days: 30);

    test('drops old other-user data incl. photos, never own', () async {
      final own = Outbox(root, 'me');
      final other = Outbox(root, 'other');
      await own.add(item('m', OutboxOp.upsert, queuedAt: old));
      await other.add(
        item('o', OutboxOp.upsert, type: DiaryEntryType.meal, queuedAt: old),
        photo: Uint8List.fromList([1]),
      );
      await other.add(item('o2', OutboxOp.upsert, queuedAt: old));

      expect(await own.dropOlderThan(age), 2);
      expect(userDir('other').existsSync(), isFalse);
      expect((await own.items()).length, 1);
    });

    test('keeps other users with a recent item', () async {
      final own = Outbox(root, 'me');
      final other = Outbox(root, 'other');
      await other.add(item('o', OutboxOp.upsert, queuedAt: old));
      await other.add(item('o2', OutboxOp.upsert));
      expect(await own.dropOlderThan(age), 0);
      expect((await other.items()).length, 2);
    });

    test('drops empty and unreadable other dirs only when idle', () async {
      userDir('empty').createSync(recursive: true);
      userDir('broken').createSync(recursive: true);
      File('${root.path}/broken/queue.json').writeAsStringSync('{nope');
      // Fresh: kept.
      expect(await Outbox(root, 'me').dropOlderThan(age), 0);
      expect(userDir('empty').existsSync(), isTrue);
      expect(userDir('broken').existsSync(), isTrue);
      // Idle for longer than age: dropped.
      expect(await Outbox(root, 'me').dropOlderThan(Duration.zero), 0);
      expect(userDir('empty').existsSync(), isFalse);
      expect(userDir('broken').existsSync(), isFalse);
    });

    test('works without a root dir', () async {
      root.deleteSync(recursive: true);
      expect(await Outbox(root, 'me').dropOlderThan(age), 0);
      root.createSync();
    });
  });

  test('unreadable own queue is kept as .corrupt file', () async {
    userDir('u1').createSync(recursive: true);
    File('${root.path}/u1/queue.json').writeAsStringSync('{nope');
    final o = Outbox(root, 'u1');
    expect(await o.items(), isEmpty);
    await o.add(item('a', OutboxOp.upsert));
    final names = userDir('u1').listSync().map((e) => e.path).toList();
    expect(names.where((n) => n.contains('queue.json.corrupt-')).length, 1);
    expect((await o.items()).single.id, 'a');
  });

  test('clear() deletes only this user directory', () async {
    final a = Outbox(root, 'u1');
    final b = Outbox(root, 'u2');
    await a.add(
      item('a', OutboxOp.upsert, type: DiaryEntryType.meal),
      photo: Uint8List.fromList([1]),
    );
    await b.add(item('b', OutboxOp.upsert));
    await a.clear();
    expect(userDir('u1').existsSync(), isFalse);
    expect(await a.items(), isEmpty);
    expect((await b.items()).length, 1);
  });

  test('a tried insert survives a reload; its delete is kept', () async {
    final a = Outbox(root, 'u1');
    await a.add(item('t', OutboxOp.upsert, row: {'x': 1}));
    await a.markTried('t');

    final b = Outbox(root, 'u1');
    expect((await b.items()).single.tried, isTrue);
    await b.add(item('t', OutboxOp.update, row: {'x': 2}));
    expect((await b.items()).single.tried, isTrue);
    await b.add(item('t', OutboxOp.delete));

    final left = (await b.items()).single;
    expect(left.op, OutboxOp.delete);
  });

  test('markTried leaves an update alone', () async {
    final a = Outbox(root, 'u1');
    await a.add(item('u', OutboxOp.update));
    await a.markTried('u');
    expect((await a.items()).single.tried, isFalse);
  });

  group('markSent', () {
    test('removes the item when it is still the write sent', () async {
      final o = Outbox(root, 'u1');
      await o.add(item('t', OutboxOp.upsert, row: {'x': 1}));
      await o.markSent((await o.items()).single);
      expect(await o.items(), isEmpty);
    });

    test('an insert edited meanwhile stays an insert, marked tried, so its '
        'delete is sent', () async {
      final o = Outbox(root, 'u1');
      await o.add(item('t', OutboxOp.upsert, row: {'x': 1}));
      final sent = (await o.items()).single;
      await o.add(item('t', OutboxOp.update, row: {'x': 2}));

      await o.markSent(sent);

      final left = (await o.items()).single;
      expect(left.op, OutboxOp.upsert);
      expect(left.tried, isTrue);
      expect(left.row, {'x': 2});
      await o.add(item('t', OutboxOp.delete));
      expect((await o.items()).single.op, OutboxOp.delete);
    });
  });
}

List<File> _photoFiles(Directory d) => d.existsSync()
    ? d
          .listSync()
          .whereType<File>()
          .where((f) => !f.path.endsWith('.json'))
          .toList()
    : [];
