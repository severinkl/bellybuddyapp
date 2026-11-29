import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../utils/logger.dart';
import 'meal_draft.dart';
import 'outbox_item.dart';

/// On-device queue of writes that could not reach the server yet.
///
/// One directory per user under [root]: `queue.json` (written atomically)
/// plus one photo file per entry id beside it. The JSON stores photo paths
/// relative to the user directory, so a moved app container stays valid.
/// The user's meal draft ([MealDraftStore]) lives in the same directory.
/// Logs only counts, never content.
class Outbox {
  static const _log = AppLogger('Outbox');
  static const _queueFile = 'queue.json';

  final Directory root;
  final String userId;

  Future<void> _tail = Future.value();

  /// Ids of the items the runner is sending right now ([beginSend]).
  final Set<String> _sending = {};

  Outbox(this.root, this.userId);

  Directory get _dir => Directory('${root.path}/$userId');
  File get _queue => File('${_dir.path}/$_queueFile');

  /// Runs [action] after all earlier calls on this instance finished.
  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<List<OutboxItem>> items() => _locked(_read);

  Future<void> add(OutboxItem item, {Uint8List? photo}) => _locked(() async {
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
          list[index] = OutboxItem(
            id: item.id,
            type: item.type,
            op: OutboxOp.delete,
            row: item.row,
            queuedAt: old.queuedAt,
            attempts: old.attempts,
          );
        }
      } else if (old.op == OutboxOp.delete) {
        // A write after a queued delete is not expected; the newest wins.
        list[index] = item.copyWith(photoPath: newPhotoPath ?? item.photoPath);
      } else {
        if (newPhotoPath != null) photoToDelete = old.photoPath;
        final upsert = old.op == OutboxOp.upsert || item.op == OutboxOp.upsert;
        list[index] = old.copyWith(
          type: item.type,
          op: upsert ? OutboxOp.upsert : OutboxOp.update,
          row: {...old.row, ...item.row},
          photoPath: newPhotoPath ?? old.photoPath,
          photoExt: newPhotoPath != null ? item.photoExt : null,
          tried: old.tried || item.tried,
        );
      }
    }
    await _write(list);
    // After the queue is saved: a crash leaves an orphan file, never an item
    // pointing at a missing photo.
    await _deletePhoto(photoToDelete);
  });

  Future<void> remove(String id) => _locked(() async {
    final list = await _read();
    final index = list.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final photo = list.removeAt(index).photoPath;
    await _write(list);
    await _deletePhoto(photo);
  });

  /// Marks [id] as on its way to the server until [endSend]: a delete
  /// coalesced meanwhile into its insert is kept instead of cancelling it.
  void beginSend(String id) => _sending.add(id);

  void endSend(String id) => _sending.remove(id);

  /// Marks the insert queued for [id] as tried ([OutboxItem.tried]): it
  /// was sent and failed on the network.
  Future<void> markTried(String id) => _locked(() async {
    final list = await _read();
    final index = list.indexWhere((e) => e.id == id);
    if (index < 0 || list[index].op != OutboxOp.upsert || list[index].tried) {
      return;
    }
    list[index] = list[index].copyWith(tried: true);
    await _write(list);
  });

  /// The item queued for [id] now, if any.
  Future<OutboxItem?> item(String id) => _locked(() async {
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
  }) => _locked(() async {
    final list = await _read();
    final index = list.indexWhere((e) => e.id == id);
    if (index < 0 || list[index].photoPath != uploadedPath) return null;
    final old = list[index];
    final updated = OutboxItem(
      id: old.id,
      type: old.type,
      op: old.op,
      row: {...old.row, 'image_url': url},
      queuedAt: old.queuedAt,
      attempts: old.attempts,
      tried: old.tried,
    );
    list[index] = updated;
    await _write(list);
    await _deletePhoto(old.photoPath);
    return updated;
  });

  /// Called once [sent] reached the server. Removes the item when it is
  /// still [sent]; one changed meanwhile stays to be sent, an insert then as
  /// an update (the row exists now, a second insert would be ignored).
  Future<void> markSent(OutboxItem sent) => _locked(() async {
    final list = await _read();
    final index = list.indexWhere((e) => e.id == sent.id);
    if (index < 0) return;
    final current = list[index];
    String? photoToDelete;
    if (_sameWrite(current, sent)) {
      list.removeAt(index);
      photoToDelete = current.photoPath;
    } else if (sent.op == OutboxOp.upsert && current.op == OutboxOp.upsert) {
      list[index] = current.copyWith(op: OutboxOp.update);
    } else {
      return;
    }
    await _write(list);
    await _deletePhoto(photoToDelete);
  });

  static bool _sameWrite(OutboxItem a, OutboxItem b) =>
      a.op == b.op &&
      a.photoPath == b.photoPath &&
      jsonEncode(a.row) == jsonEncode(b.row);

  Future<void> bumpAttempts(String id) => _locked(() async {
    final list = await _read();
    final index = list.indexWhere((e) => e.id == id);
    if (index < 0) return;
    list[index] = list[index].copyWith(attempts: list[index].attempts + 1);
    await _write(list);
  });

  /// Deletes other users' directories whose newest item is older than [age]
  /// (or that are empty/unreadable). Never touches this user's directory.
  /// Returns the number of items dropped.
  Future<int> dropOlderThan(Duration age) => _locked(() async {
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
      final touched = (await queue.exists() ? queue : entity)
          .statSync()
          .modified;
      // A meal draft beside the queue ([MealDraftStore]) counts by its
      // last save.
      final draft = File('${entity.path}/${MealDraftStore.fileName}');
      final stale =
          (items.isEmpty
              ? touched.toUtc().isBefore(cutoff)
              : items.every((e) => e.queuedAt.isBefore(cutoff))) &&
          (!await draft.exists() ||
              draft.statSync().modified.toUtc().isBefore(cutoff));
      if (!stale) continue;
      await entity.delete(recursive: true);
      dropped += items.length;
    }
    if (dropped > 0) _log.debug('dropped $dropped items of other users');
    return dropped;
  });

  /// Deletes this user's whole directory (queue and photos).
  Future<void> clear() => _locked(() async {
    if (await _dir.exists()) await _dir.delete(recursive: true);
  });

  String _photoFile(String id) =>
      '${_dir.path}/$id-${DateTime.now().microsecondsSinceEpoch}.photo';

  Future<void> _deletePhoto(String? path) async {
    if (path == null) return;
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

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
    if (list.isEmpty && !await _dir.exists()) return;
    await _dir.create(recursive: true);
    final prefix = '${_dir.path}/';
    final json = [
      for (final item in list)
        {
          ...item.toJson(),
          'photoPath': item.photoPath?.replaceFirst(prefix, ''),
        },
    ];
    final tmp = File('${_queue.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(_queue.path);
  }
}
