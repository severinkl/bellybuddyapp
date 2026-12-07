import 'package:freezed_annotation/freezed_annotation.dart';

import '../../widgets/buddy/buddy_actions.dart';
import '../../widgets/buddy/buddy_pose.dart';
import 'chat_card.dart';
import 'chat_json.dart';

part 'chat_message.freezed.dart';
part 'chat_message.g.dart';

enum ChatRole { user, buddy, opener }

/// One message of the Buddy chat (contract `Message`).
@freezed
abstract class ChatMessage with _$ChatMessage {
  const ChatMessage._();

  const factory ChatMessage({
    required String id,
    required ChatRole role,
    required String text,

    /// How the Buddy looks for this message; null for the user's and for a
    /// mood this build does not know.
    @ChatMoodConverter() BuddyMood? mood,
    @ChatActionConverter() BuddyAction? action,

    /// The user sent a photo with it (the photo itself is not stored).
    @JsonKey(name: 'had_image') required bool hadImage,

    /// Its cards; one that cannot be read is left out.
    @_CardsConverter() required List<ChatCard> cards,

    /// A real instant.
    @JsonKey(name: 'created_at') required DateTime createdAt,
  }) = _ChatMessage;

  factory ChatMessage.fromJson(Map<String, dynamic> json) =>
      _$ChatMessageFromJson(json);

  /// [json] as a message; null when it is not one (an unknown role
  /// included).
  static ChatMessage? tryParse(Object? json) =>
      tryParseJson(json, ChatMessage.fromJson);
}

class _CardsConverter implements JsonConverter<List<ChatCard>, Object?> {
  const _CardsConverter();

  @override
  List<ChatCard> fromJson(Object? json) =>
      parseLenientList(json, ChatCard.tryParse);

  @override
  Object? toJson(List<ChatCard> object) => [
    for (final card in object) card.toJson(),
  ];
}
