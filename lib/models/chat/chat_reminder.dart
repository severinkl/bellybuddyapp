import 'package:freezed_annotation/freezed_annotation.dart';

import 'chat_json.dart';

part 'chat_reminder.freezed.dart';
part 'chat_reminder.g.dart';

enum ChatReminderState { open, done, cancelled }

/// A reminder the user set through the Buddy chat (contract `Reminder`).
@freezed
abstract class ChatReminder with _$ChatReminder {
  const ChatReminder._();

  const factory ChatReminder({
    required String id,

    /// A real instant.
    @JsonKey(name: 'remind_at') required DateTime remindAt,
    required String text,
    required ChatReminderState state,
  }) = _ChatReminder;

  factory ChatReminder.fromJson(Map<String, dynamic> json) =>
      _$ChatReminderFromJson(json);

  /// [json] as a reminder; null when it is not one (an unknown state
  /// included).
  static ChatReminder? tryParse(Object? json) =>
      tryParseJson(json, ChatReminder.fromJson);
}
