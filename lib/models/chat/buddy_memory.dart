import 'package:freezed_annotation/freezed_annotation.dart';

import 'chat_json.dart';

part 'buddy_memory.freezed.dart';
part 'buddy_memory.g.dart';

/// A fact the Buddy remembered about the user (contract `Memory`).
@freezed
abstract class BuddyMemory with _$BuddyMemory {
  const BuddyMemory._();

  const factory BuddyMemory({
    required String id,
    required String fact,

    /// A real instant.
    @JsonKey(name: 'created_at') required DateTime createdAt,
  }) = _BuddyMemory;

  factory BuddyMemory.fromJson(Map<String, dynamic> json) =>
      _$BuddyMemoryFromJson(json);

  /// [json] as a memory; null when it is not one.
  static BuddyMemory? tryParse(Object? json) =>
      tryParseJson(json, BuddyMemory.fromJson);
}
