import 'dart:convert';
import 'dart:io';

import '../../providers/meal_tracker_provider.dart';
import '../../utils/logger.dart';
import '../../utils/serial_queue.dart';
import '../../utils/wall_clock.dart';
import 'file_io.dart';

/// The one new meal a user kept as an „Entwurf", on the device.
///
/// Lives in the user's outbox directory ([Outbox]): `draft.json` (written
/// atomically) and its photo beside it, so clearing the outbox or dropping
/// another user's idle directory takes the draft along. Keeps only what the
/// tracker restores (title, ingredients, notes, time, photo), never an
/// analysis: a restored draft is not analysed again on its own. Logs only
/// the kind of a failure, never content.
class MealDraftStore {
  static const _log = AppLogger('MealDraftStore');

  /// The draft's file in the user directory; [Outbox] knows it by name.
  static const fileName = 'draft.json';

  final Directory root;
  final String userId;

  final _lock = SerialQueue();

  MealDraftStore(this.root, this.userId);

  Directory get _dir => Directory('${root.path}/$userId');
  File get _file => File('${_dir.path}/$fileName');

  /// [s] as [load] gives it back once saved: only what a draft keeps.
  static MealTrackerState restorable(MealTrackerState s) => MealTrackerState(
    title: s.title,
    ingredients: s.ingredients,
    notes: s.notes,
    trackedAt: wallClockFromWire(wallClockToWire(s.trackedAt)),
    imageUrl: s.imageUrl,
    imageBytes: s.imageBytes,
    imageFileName: s.imageBytes == null ? null : s.imageFileName,
  );

  /// Keeps [s] as the draft, replacing the one before.
  Future<void> save(MealTrackerState s) => _lock.run(() async {
    await _dir.create(recursive: true);
    final old = await _readJson();
    final bytes = s.imageBytes;
    String? photo;
    if (bytes != null) {
      // A new name every time: the old draft stays whole until the new
      // one is written.
      photo = 'draft-${DateTime.now().microsecondsSinceEpoch}.photo';
      await File('${_dir.path}/$photo').writeAsBytes(bytes, flush: true);
    }
    final json = {
      'title': s.title,
      'ingredients': s.ingredients,
      'notes': s.notes,
      'trackedAt': wallClockToWire(s.trackedAt),
      'imageUrl': s.imageUrl,
      'photo': photo,
      'photoName': photo == null ? null : s.imageFileName,
    };
    await writeJsonAtomic(_file, json);
    await _deletePhoto(old?['photo'] as String?);
  });

  /// The kept draft, or null when there is none (or it is unreadable).
  Future<MealTrackerState?> load() => _lock.run(() async {
    try {
      final json = await _readJson();
      if (json == null) return null;
      final photo = json['photo'] as String?;
      return MealTrackerState(
        title: json['title'] as String,
        ingredients: List<String>.from(json['ingredients'] as List),
        notes: json['notes'] as String?,
        trackedAt: wallClockFromWire(json['trackedAt'] as String),
        imageUrl: json['imageUrl'] as String?,
        imageBytes: photo == null
            ? null
            : await File('${_dir.path}/$photo').readAsBytes(),
        imageFileName: json['photoName'] as String?,
      );
    } catch (e) {
      _log.warn('draft unreadable (${e.runtimeType})');
      return null;
    }
  });

  /// Removes the draft and its photo.
  Future<void> clear() => _lock.run(() async {
    final old = await _readJson();
    if (await _file.exists()) await _file.delete();
    await _deletePhoto(old?['photo'] as String?);
  });

  /// The draft's JSON; null when there is none or it cannot be read (an
  /// unreadable draft counts as none: it is replaced or removed).
  Future<Map<String, dynamic>?> _readJson() async {
    try {
      if (!await _file.exists()) return null;
      return Map<String, dynamic>.from(
        jsonDecode(await _file.readAsString()) as Map,
      );
    } catch (e) {
      _log.warn('draft unreadable (${e.runtimeType})');
      return null;
    }
  }

  Future<void> _deletePhoto(String? name) =>
      deleteIfExists(name == null ? null : '${_dir.path}/$name');
}
