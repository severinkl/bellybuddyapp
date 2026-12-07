import 'package:flutter/foundation.dart';

/// A photo of the chat, kept in memory only: its encoded [bytes] and
/// [mime] type (JPEG, PNG or WebP).
@immutable
class ChatPhoto {
  const ChatPhoto({required this.bytes, required this.mime});

  static const mimes = {'image/jpeg', 'image/png', 'image/webp'};

  final Uint8List bytes;
  final String mime;

  /// The file extension of [mime], as the meal's photo upload names it.
  String get ext => switch (mime) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    _ => 'jpg',
  };
}

/// A turn of the session that carried a photo: the id of the user's
/// message and, once the reply came, the ids of its meal cards that
/// [MealProposal.hasPhoto] (they save with the photo).
@immutable
class ChatPhotoTurn {
  const ChatPhotoTurn({
    required this.userMessageId,
    required this.photo,
    this.cardIds = const {},
  });

  final String userMessageId;
  final ChatPhoto photo;
  final Set<String> cardIds;

  ChatPhotoTurn withCards(Set<String> ids) =>
      ChatPhotoTurn(userMessageId: userMessageId, photo: photo, cardIds: ids);
}
