import 'dart:convert';

import '../../widgets/buddy/buddy_actions.dart';
import '../../widgets/buddy/buddy_pose.dart';
import 'buddy_memory.dart';
import 'chat_card.dart';
import 'chat_json.dart';
import 'chat_message.dart';
import 'chat_quota.dart';

/// One event of a turn's stream (contract `POST /`). A turn ends with
/// [ChatDone] or [ChatFailed].
sealed class ChatEvent {
  const ChatEvent();

  /// The event named [event] with the JSON [data]; null when this build
  /// cannot show it: an unknown name, data that is not as the contract
  /// says, an unknown mood, a card or memory that cannot be read.
  static ChatEvent? decode(String event, String data) {
    final Object? json;
    try {
      json = jsonDecode(data);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    return switch (event) {
      'start' => switch (ChatMessage.tryParse(json['user_message'])) {
        final message? => ChatStarted(message),
        null => null,
      },
      'delta' => switch (json['text']) {
        final String text => ChatDelta(text),
        _ => null,
      },
      'mood' => switch (chatMoodFromWire(json['mood'])) {
        final mood? => ChatMood(mood, chatActionFromWire(json['action'])),
        null => null,
      },
      'card' => switch (ChatCard.tryParse(json['card'])) {
        final card? => ChatCardShown(card),
        null => null,
      },
      'memory' => switch (BuddyMemory.tryParse(json['memory'])) {
        final memory? => ChatMemoryAdded(memory),
        null => null,
      },
      'memory_removed' => switch (json['id']) {
        final String id => ChatMemoryRemoved(id),
        _ => null,
      },
      'done' => switch ((
        ChatMessage.tryParse(json['message']),
        ChatQuota.tryParse(json['quota']),
      )) {
        (final message?, final quota?) => ChatDone(message, quota),
        _ => null,
      },
      'error' => ChatFailed(
        switch (json['code']) {
          final String code => code,
          _ => 'unknown',
        },
        switch (json['error']) {
          final String text when text.isNotEmpty => text,
          _ => chatFailedFallbackText,
        },
      ),
      _ => null,
    };
  }
}

/// What a failed turn says when core sent no text of its own.
const chatFailedFallbackText =
    'Das hat gerade nicht geklappt. Versuch es bitte noch einmal.';

/// The turn began; [userMessage] is stored only when the turn ends well.
final class ChatStarted extends ChatEvent {
  const ChatStarted(this.userMessage);

  final ChatMessage userMessage;
}

/// The next piece of the Buddy's reply.
final class ChatDelta extends ChatEvent {
  const ChatDelta(this.text);

  final String text;
}

/// How the Buddy looks for this reply.
final class ChatMood extends ChatEvent {
  const ChatMood(this.mood, this.action);

  final BuddyMood mood;
  final BuddyAction? action;
}

/// A proposal to show under the reply.
final class ChatCardShown extends ChatEvent {
  const ChatCardShown(this.card);

  final ChatCard card;
}

/// The Buddy remembered a fact („Gemerkt: …“).
final class ChatMemoryAdded extends ChatEvent {
  const ChatMemoryAdded(this.memory);

  final BuddyMemory memory;
}

/// The Buddy forgot the fact [id].
final class ChatMemoryRemoved extends ChatEvent {
  const ChatMemoryRemoved(this.id);

  final String id;
}

/// The turn ended well: the stored Buddy [message] with all its cards.
final class ChatDone extends ChatEvent {
  const ChatDone(this.message, this.quota);

  final ChatMessage message;
  final ChatQuota quota;
}

/// The turn failed (`ai_unavailable`, `ai_busy`); nothing was stored and no
/// quota used. [message] is core's German text.
final class ChatFailed extends ChatEvent {
  const ChatFailed(this.code, this.message);

  final String code;
  final String message;
}
