import 'package:flutter/foundation.dart';

import 'chat_card.dart';
import 'chat_message.dart';

/// A photo of the chat, kept in memory only: its encoded [bytes] and
/// [mime] type (JPEG, PNG or WebP).
@immutable
class ChatPhoto {
  const ChatPhoto({required this.bytes, required this.mime});

  static const mimes = {'image/jpeg', 'image/png', 'image/webp'};

  /// The backend takes a photo as a data URL of at most this many
  /// characters (`data:image/…;base64,…`; about 3.9 MB of file).
  static const maxDataUrlLength = 5 * 1024 * 1024;

  final Uint8List bytes;
  final String mime;

  /// How long the data URL of [byteCount] bytes of type [mime] is, worked
  /// out without encoding.
  static int dataUrlLength(int byteCount, String mime) =>
      'data:$mime;base64,'.length + 4 * ((byteCount + 2) ~/ 3);

  /// Whether the backend takes a photo of [byteCount] bytes of type [mime].
  static bool fits(int byteCount, String mime) =>
      mimes.contains(mime) &&
      dataUrlLength(byteCount, mime) <= maxDataUrlLength;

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

/// The photo turns of a session, oldest first: what the chat keeps in
/// memory and how it changes.
extension ChatPhotoTurns on List<ChatPhotoTurn> {
  /// How many turns' photos are kept.
  static const kept = 3;

  ChatPhoto? photoOfMessage(String messageId) =>
      where((t) => t.userMessageId == messageId).firstOrNull?.photo;

  ChatPhoto? photoOfCard(String cardId) =>
      where((t) => t.cardIds.contains(cardId)).firstOrNull?.photo;

  /// With [turn] last, the oldest beyond [kept] gone.
  List<ChatPhotoTurn> withTurn(ChatPhotoTurn turn) {
    final all = [...this, turn];
    return all.length <= kept ? all : all.sublist(all.length - kept);
  }

  /// With the meal cards of [reply] that come from the photo
  /// ([MealProposal.hasPhoto]) given to the turn of [startedId].
  List<ChatPhotoTurn> withReply(String? startedId, ChatMessage reply) {
    final ids = {
      for (final c in reply.cards)
        if (ChatProposal.tryParse(c.kind, c.payload) case MealProposal(
          hasPhoto: true,
        ))
          c.id,
    };
    if (startedId == null || ids.isEmpty) return this;
    return [
      for (final t in this) t.userMessageId == startedId ? t.withCards(ids) : t,
    ];
  }

  /// Without the turns of the messages [ids] (a user message, or the reply
  /// its photo cards belong to).
  List<ChatPhotoTurn> withoutMessages(Iterable<ChatMessage> gone) {
    final ids = {for (final m in gone) m.id};
    final cards = {
      for (final m in gone)
        for (final c in m.cards) c.id,
    };
    return [
      for (final t in this)
        if (!ids.contains(t.userMessageId) && !t.cardIds.any(cards.contains)) t,
    ];
  }

  /// Only the turns whose user message is among [messages].
  List<ChatPhotoTurn> onlyIn(List<ChatMessage> messages) {
    final ids = {for (final m in messages) m.id};
    return [
      for (final t in this)
        if (ids.contains(t.userMessageId)) t,
    ];
  }
}
