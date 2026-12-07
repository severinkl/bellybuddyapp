import 'package:freezed_annotation/freezed_annotation.dart';

import '../utils/wall_clock.dart';

part 'note_entry.freezed.dart';
part 'note_entry.g.dart';

/// A free-text note in the diary: what fits no tracker. Not a care log
/// (no meter, no streak).
@freezed
abstract class NoteEntry with _$NoteEntry {
  const factory NoteEntry({
    required String id,
    @JsonKey(name: 'user_id') String? userId,
    required String text,

    /// When the user logged it: local wall-clock time, not an instant (see
    /// `utils/wall_clock.dart`).
    @JsonKey(name: 'tracked_at')
    @WallClockConverter()
    required DateTime trackedAt,

    /// When the row was created: a real instant (server `now()`).
    @JsonKey(name: 'created_at') DateTime? createdAt,
  }) = _NoteEntry;

  factory NoteEntry.fromJson(Map<String, dynamic> json) =>
      _$NoteEntryFromJson(json);
}
