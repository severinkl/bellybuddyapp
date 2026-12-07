import 'dart:typed_data';

import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A chat message for screen tests.
ChatMessage testChatMessage(
  String id, {
  ChatRole role = ChatRole.buddy,
  String text = 'Hallo',
  BuddyMood? mood,
  BuddyAction? action,
}) => ChatMessage(
  id: id,
  role: role,
  text: text,
  mood: mood,
  action: action,
  hadImage: false,
  cards: const [],
  createdAt: DateTime.utc(2026, 12, 6, 9),
);

/// The chat as a fixed [BuddyChatState] the test sets ([emit]); records
/// what the screen asks of it, calls no service.
class FakeBuddyChatNotifier extends BuddyChatNotifier {
  FakeBuddyChatNotifier(this.initial);

  final BuddyChatState initial;
  final opened = <String?>[];
  final sent = <String>[];
  final undone = <String>[];
  int refreshes = 0;
  int olderLoads = 0;

  @override
  Future<BuddyChatState> build() async => initial;

  /// Replaces the state on show.
  void emit(BuddyChatState state) => this.state = AsyncData(state);

  BuddyChatState get current => state.requireValue;

  @override
  Future<void> open({String? reminderId}) async => opened.add(reminderId);

  @override
  Future<void> send(String text, {Uint8List? image, String? imageMime}) async =>
      sent.add(text);

  @override
  Future<void> refresh() async => refreshes++;

  @override
  Future<void> loadOlder() async => olderLoads++;

  @override
  Future<void> undoMemory(String id) async => undone.add(id);
}
