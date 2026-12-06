/// Shared readers for the Buddy chat's wire objects (see the contract
/// `docs/superpowers/specs/2026-12-06-buddy-chat-contract.md`).
library;

import 'package:freezed_annotation/freezed_annotation.dart';

import '../../widgets/buddy/buddy_actions.dart';
import '../../widgets/buddy/buddy_pose.dart';

/// [json] read by [fromJson]; null when it is not a JSON object or lacks a
/// field [fromJson] needs (missing, wrongly typed, an unknown enum value or
/// an unreadable time).
T? tryParseJson<T>(Object? json, T Function(Map<String, dynamic>) fromJson) {
  if (json is! Map) return null;
  try {
    return fromJson(Map<String, dynamic>.from(json));
  } on TypeError {
    return null;
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
}

/// [json] as a list of what [tryParse] reads; elements it cannot read are
/// left out. Throws a [FormatException] when [json] is not a list.
List<T> parseLenientList<T>(Object? json, T? Function(Object?) tryParse) {
  if (json is! List) throw const FormatException('not a list');
  return [
    for (final item in json)
      if (tryParse(item) case final T value) value,
  ];
}

/// The contract's mood names; the app's other moods (hungry, sleepy,
/// asleep) are not chat moods.
const _moods = {
  'happy': BuddyMood.happy,
  'nervous': BuddyMood.nervous,
  'sad': BuddyMood.sad,
  'inLove': BuddyMood.inLove,
  'zen': BuddyMood.zen,
  'energetic': BuddyMood.energetic,
  'empathetic': BuddyMood.empathetic,
};

/// The contract's action names.
const _actions = {
  'celebrate': BuddyAction.celebrate,
  'wave': BuddyAction.wave,
  'relief': BuddyAction.relief,
  'hug': BuddyAction.hug,
  'nodYes': BuddyAction.nodYes,
  'think': BuddyAction.think,
};

/// The chat mood named [json]; null for anything else.
BuddyMood? chatMoodFromWire(Object? json) => _moods[json];

/// The chat action named [json]; null for anything else.
BuddyAction? chatActionFromWire(Object? json) => _actions[json];

/// A message's `mood`: unknown names read as null.
class ChatMoodConverter implements JsonConverter<BuddyMood?, Object?> {
  const ChatMoodConverter();

  @override
  BuddyMood? fromJson(Object? json) => chatMoodFromWire(json);

  @override
  Object? toJson(BuddyMood? object) => object?.name;
}

/// A message's `action`: unknown names read as null.
class ChatActionConverter implements JsonConverter<BuddyAction?, Object?> {
  const ChatActionConverter();

  @override
  BuddyAction? fromJson(Object? json) => chatActionFromWire(json);

  @override
  Object? toJson(BuddyAction? object) => object?.name;
}
