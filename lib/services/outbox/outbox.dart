import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../utils/logger.dart';
import '../../utils/serial_queue.dart';
import 'file_io.dart';
import 'meal_draft.dart';
import 'outbox_item.dart';

/// On-device queue of writes that could not reach the server yet.
///
/// One directory per user under [root]: `queue.json` (written atomically)
/// plus one photo file per entry id beside it. The JSON stores photo paths
/// relative to the user directory, so a moved app container stays valid.
/// The user's meal draft ([MealDraftStore]) lives in the same directory.
/// Logs only counts, never content.
///
/// The app takes its outboxes from [Outbox.forUser]: one instance per user
/// directory, so every write to a user's queue goes through one lock.
class Outbox {
  static const _log = AppLogger('Outbox');
  static const _queueFile = 'queue.json';

  /// The shared instances, by user directory ([forUser]).
  static final _instances = <String, Outbox>{};

  /// The one instance for [userId]'s directory under [root]: whoever writes
  /// that queue (the writer, the runner, an account deletion) shares its
  /// lock and what it knows is being sent. A [clear]ed one is replaced.
  factory Outbox.forUser(Directory root, String userId) =>
      _instances.putIfAbsent(_key(root, userId), () => Outbox(root, userId));

  static String _key(Directory root, String userId) => '${root.path}/$userId';

  final Directory root;
  final String userId;

  /// Set by [clear]: from then on the instance writes nothing, so a pass or
  /// a write still running cannot bring the deleted queue back.
  bool _cleared = false;

  /// Keeps this instance's reads and writes of the queue in order.
  final _lock = SerialQueue();

  /// Ids of the items the runner is sending right now ([beginSend]).
  final Set<String> _sending = {};

  /// Rises with every change this instance saves to the queue, so a caller
  /// can tell whether something changed meanwhile.
  int get revision => _revision;
  int _revision = 0;

  Outbox(this.root, this.userId);

  Directory get _dir => Directory('${root.path}/$userId');
  File get _queue => File('${_dir.path}/$_queueFile');

  Future<List<OutboxItem>> items() => _lock.run(_read);

  /// Queues [item], coalesced with the one queued for its id. Returns
  /// whether something is queued for the id afterwards: false when a delete
  /// cancelled an insert that never left the phone (nothing to send), or
  /// the outbox was [clear]ed.
  Future<bool> add(OutboxItem item, {Uint8List? photo}) => _lock.run(() async {
    if (_cleared) return false;
    final list = await _read();
    final index = list.indexWhere((e) => e.id == item.id);
    String? photoToDelete;

    // A new name for every photo: one replaced while the runner uploads
    // the old one is told apart from it ([setImageUrl]).
    final newPhotoPath = photo != null ? _photoFile(item.id) : null;
    if (photo != null) {
      await _dir.create(recursive: true);
      await File(newPhotoPath!).writeAsBytes(photo, flush: true);
    }

    if (index < 0) {
      list.add(item.copyWith(photoPath: newPhotoPath ?? item.photoPath));
    } else {
      final old = list[index];
      if (item.op == OutboxOp.delete) {
        photoToDelete = old.photoPath ?? newPhotoPath;
        // An insert on its way, or one tried before (its answer lost), may
        // be on the server: then its delete has to follow.
        if (old.op == OutboxOp.upsert &&
            !old.tried &&
            !_sending.contains(item.id)) {
          list.removeAt(index);
        } else {
          list[index] = old.copyWith(
            type: item.type,
            op: OutboxOp.delete,
            row: item.row,
            display: const {},
            tried: false,
            clearPhoto: true,
          );
        }
      } else if (old.op == OutboxOp.delete) {
        // A write after a queued delete is not expected; the newest wins.
        list[index] = item.copyWith(photoPath: newPhotoPath ?? item.photoPath);
      } else {
        // A new photo replaces the old; so does a new `image_url` (the photo
        // removed, or one uploaded already).
        final dropsPhoto =
            newPhotoPath == null &&
            item.row.containsKey('image_url') &&
            item.row['image_url'] != old.row['image_url'];
        if (newPhotoPath != null || dropsPhoto) photoToDelete = old.photoPath;
        final upsert = old.op == OutboxOp.upsert || item.op == OutboxOp.upsert;
        list[index] = old.copyWith(
          type: item.type,
          op: upsert ? OutboxOp.upsert : OutboxOp.update,
          row: {...old.row, ...item.row},
          // The rows merged apply over it, so the newest of each field wins.
          display: {...old.display, ...item.display},
          photoPath: newPhotoPath ?? old.photoPath,
          photoExt: newPhotoPath != null ? item.photoExt : null,
          tried: old.tried || item.tried,
          clearPhoto: dropsPhoto,
        );
      }
    }
    await _write(list);
    // After the queue is saved: a crash leaves an orphan file, never an item
    // pointing at a missing photo.
    await deleteIfExists(photoToDelete);
    return list.any((e) => e.id == item.id);
  });

  /// Under the lock, replaces the item queued for [id] with what [change]
  /// makes of it: null removes it, the same item leaves the queue as it is.
  /// A photo the item no longer has is deleted once the queue is saved.
  /// Without an item for [id] nothing happens.
  Future<void> _mutate(
    String id,
    OutboxItem? Function(OutboxItem current) change,
  ) => _lock.run(() async {
    final list = await _read();
    final index = list.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final old = list[index];
    final updated = change(old);
    if (identical(updated, old)) return;
    if (updated == null) {
      list.removeAt(index);
    } else {
      list[index] = updated;
    }
    await _write(list);
    if (updated?.photoPath != old.photoPath) {
      await deleteIfExists(old.photoPath);
    }
  });

  Future<void> remove(String id) => _mutate(id, (_) => null);

  /// Marks [id] as on its way to the server until [endSend]: a delete
  /// coalesced meanwhile into its insert is kept instead of cancelling it.
  void beginSend(String id) => _sending.add(id);

  void endSend(String id) => _sending.remove(id);

  /// Marks the insert queued for [id] as tried ([OutboxItem.tried]): it
  /// was sent and failed on the network.
  Future<void> markTried(String id) => _mutate(
    id,
    (current) => current.op != OutboxOp.upsert || current.tried
        ? current
        : current.copyWith(tried: true),
  );

  /// The item queued for [id] now, if any.
  Future<OutboxItem?> item(String id) => _lock.run(() async {
    for (final e in await _read()) {
      if (e.id == id) return e;
    }
    return null;
  });

  /// Puts the [url] of the photo uploaded from [uploadedPath] into the
  /// item's row as `image_url` and drops the photo file, so a later failure
  /// does not upload it again. Returns the updated item, or null when the
  /// item is gone or no longer has that photo (a newer one came, or it was
  /// deleted): then it is left alone for the next pass.
  Future<OutboxItem?> setImageUrl(
    String id,
    String url, {
    required String uploadedPath,
  }) async {
    OutboxItem? updated;
    await _mutate(id, (old) {
      if (old.photoPath != uploadedPath) return old;
      return updated = old.copyWith(
        row: {...old.row, 'image_url': url},
        clearPhoto: true,
      );
    });
    return updated;
  }

  /// Called once [sent] reached the server. Removes the item when it is
  /// still [sent] (its photo too); one changed meanwhile stays to be sent.
  /// An insert stays an insert (replayed, it overwrites the row), marked
  /// [OutboxItem.tried]: the row is on the server now, so a later delete
  /// has to be sent.
  Future<void> markSent(OutboxItem sent) => _mutate(sent.id, (current) {
    if (_sameWrite(current, sent)) return null;
    if (sent.op == OutboxOp.upsert &&
        current.op == OutboxOp.upsert &&
        !current.tried) {
      return current.copyWith(tried: true);
    }
    return current;
  });

  static bool _sameWrite(OutboxItem a, OutboxItem b) =>
      a.op == b.op &&
      a.photoPath == b.photoPath &&
      jsonEncode(a.row) == jsonEncode(b.row);

  Future<void> bumpAttempts(String id) => _mutate(
    id,
    (current) => current.copyWith(attempts: current.attempts + 1),
  );

  /// Deletes other users' directories whose newest item is older than [age]
  /// (or that are empty/unreadable). Never touches this user's directory,
  /// so it does not wait for (or hold up) this outbox's own reads and
  /// writes. Returns the number of items dropped.
  Future<int> dropOlderThan(Duration age) async {
    if (!await root.exists()) return 0;
    final cutoff = DateTime.now().toUtc().subtract(age);
    var dropped = 0;
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      if (entity.uri.pathSegments.where((s) => s.isNotEmpty).last == userId) {
        continue;
      }
      final queue = File('${entity.path}/$_queueFile');
      List<OutboxItem> items;
      try {
        items = await _readFile(queue);
      } catch (_) {
        items = const [];
      }
      // Empty/unreadable dirs only go once they have been idle for [age].
      final touched =
          (await (await queue.exists() ? queue : entity).stat()).modified;
      // A meal draft beside the queue ([MealDraftStore]) counts by its
      // last save.
      final draft = File('${entity.path}/${MealDraftStore.fileName}');
      final stale =
          (items.isEmpty
              ? touched.toUtc().isBefore(cutoff)
              : items.every((e) => e.queuedAt.isBefore(cutoff))) &&
          (!await draft.exists() ||
              (await draft.stat()).modified.toUtc().isBefore(cutoff));
      if (!stale) continue;
      await entity.delete(recursive: true);
      dropped += items.length;
    }
    if (dropped > 0) _log.debug('dropped $dropped items of other users');
    return dropped;
  }

  /// Deletes this user's whole directory (queue and photos). The instance
  /// writes nothing after it (a pass still running finds no item, its marks
  /// change nothing) and [forUser] gives a new one.
  Future<void> clear() => _lock.run(() async {
    _cleared = true;
    final key = _key(root, userId);
    if (identical(_instances[key], this)) _instances.remove(key);
    if (await _dir.exists()) await _dir.delete(recursive: true);
    _revision++;
  });

  String _photoFile(String id) =>
      '${_dir.path}/$id-${DateTime.now().microsecondsSinceEpoch}.photo';

  Future<List<OutboxItem>> _read() async {
    try {
      return await _readFile(_queue);
    } catch (_) {
      // Unreadable queue: keep the file for recovery, start over.
      final name =
          '$_queueFile.corrupt-${DateTime.now().millisecondsSinceEpoch}';
      try {
        await _queue.rename('${_dir.path}/$name');
      } catch (_) {}
      _log.warn('queue unreadable, kept as $name');
      return [];
    }
  }

  /// Reads a queue file; photo paths are resolved to absolute paths.
  Future<List<OutboxItem>> _readFile(File file) async {
    if (!await file.exists()) return [];
    final list = jsonDecode(await file.readAsString()) as List;
    final dir = file.parent.path;
    return [
      for (final e in list)
        () {
          final item = OutboxItem.fromJson(Map<String, dynamic>.from(e as Map));
          final rel = item.photoPath;
          return rel == null ? item : item.copyWith(photoPath: '$dir/$rel');
        }(),
    ];
  }

  Future<void> _write(List<OutboxItem> list) async {
    if (_cleared || (list.isEmpty && !await _dir.exists())) return;
    await _dir.create(recursive: true);
    final prefix = '${_dir.path}/';
    final json = [
      for (final item in list)
        {
          ...item.toJson(),
          'photoPath': item.photoPath?.replaceFirst(prefix, ''),
        },
    ];
    await writeJsonAtomic(_queue, json);
    _revision++;
  }
}
