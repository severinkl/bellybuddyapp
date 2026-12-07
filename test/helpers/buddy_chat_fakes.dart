import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/models/drink_entry.dart';
import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/note_entry.dart';
import 'package:belly_buddy/models/toilet_entry.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart' show WriteResult;
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A chat message for screen tests.
ChatMessage testChatMessage(
  String id, {
  ChatRole role = ChatRole.buddy,
  String text = 'Hallo',
  BuddyMood? mood,
  BuddyAction? action,
  List<ChatCard> cards = const [],
}) => ChatMessage(
  id: id,
  role: role,
  text: text,
  mood: mood,
  action: action,
  hadImage: false,
  cards: cards,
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

/// The entry cards of `test/fixtures/chat/entry_cards.json` (one per kind:
/// meal, drink, toilet, gut feeling, note; one group), all proposed.
List<ChatCard> fixtureEntryCards() => [
  for (final json
      in jsonDecode(
            File('test/fixtures/chat/entry_cards.json').readAsStringSync(),
          )
          as List)
    ChatCard.tryParse(json)!,
];

/// A route that answers `POST /cards/{id}` like core (the card with its new
/// state and entry), or with the next of [resolveErrors]; records every
/// call. Other calls are not expected.
class FakeBuddyChatService extends Fake implements BuddyChatService {
  final resolved = <({String id, ChatCardState state, String? entryId})>[];

  /// Thrown by the next calls of [resolveCard], first first (each once).
  final resolveErrors = <ChatException>[];

  /// While set, [resolveCard] answers only once the test completes it (a
  /// report in flight).
  Completer<void>? hold;

  @override
  Future<({ChatCard card, ChatReminder? reminder})> resolveCard(
    String id,
    ChatCardState state, {
    String? entryId,
  }) async {
    resolved.add((id: id, state: state, entryId: entryId));
    if (resolveErrors.isNotEmpty) throw resolveErrors.removeAt(0);
    if (hold case final hold?) await hold.future;
    final known = fixtureEntryCards().where((c) => c.id == id).firstOrNull;
    final card =
        (known ??
                ChatCard(
                  id: id,
                  messageId: 'm',
                  groupId: 'g',
                  kind: ChatCardKind.note,
                  state: ChatCardState.proposed,
                  payload: const {
                    'text': 'Notiz',
                    'tracked_at': '2026-12-06T09:00:00+00:00',
                  },
                ))
            .copyWith(state: state, entryId: entryId);
    return (card: card, reminder: null);
  }
}

/// No connection: what the service throws offline.
const chatOffline = ChatException(
  status: 0,
  code: ChatException.network,
  message: 'offline',
);

/// The entry writes the card actions make, recorded instead of sent: each
/// add answers [result] (or throws [addError]); deletes are recorded.
class RecordingEntriesNotifier extends EntriesNotifier {
  WriteResult result = WriteResult.sent;
  Object? addError;
  final meals = <MealEntry>[];
  final mealPhotos = <(Uint8List?, String?)>[];
  final drinks = <DrinkEntry>[];
  final toilets = <ToiletEntry>[];
  final gutFeelings = <GutFeelingEntry>[];
  final notes = <NoteEntry>[];
  final deleted = <(String, String)>[];

  /// The id of every add, also of one that failed, in order.
  final attempted = <String>[];

  int get adds =>
      meals.length +
      drinks.length +
      toilets.length +
      gutFeelings.length +
      notes.length;

  @override
  EntriesState build() => const EntriesState();

  Future<WriteResult> _add<T>(List<T> into, T entry, String id) async {
    attempted.add(id);
    await Future<void>.delayed(Duration.zero);
    if (addError case final e?) throw e;
    into.add(entry);
    return result;
  }

  Future<WriteResult> _delete(String kind, String id) async {
    deleted.add((kind, id));
    return WriteResult.sent;
  }

  @override
  Future<WriteResult> addMeal(
    MealEntry meal, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) {
    mealPhotos.add((photo, photoExt));
    return _add(meals, meal, meal.id);
  }

  @override
  Future<WriteResult> addDrinkEntry(DrinkEntry entry) =>
      _add(drinks, entry, entry.id);

  @override
  Future<WriteResult> addToiletEntry(ToiletEntry entry) =>
      _add(toilets, entry, entry.id);

  @override
  Future<WriteResult> addGutFeeling(GutFeelingEntry entry) =>
      _add(gutFeelings, entry, entry.id);

  @override
  Future<WriteResult> addNote(NoteEntry note) => _add(notes, note, note.id);

  @override
  Future<WriteResult> deleteMeal(String id) => _delete('meal', id);

  @override
  Future<WriteResult> deleteDrinkEntry(String id) => _delete('drink', id);

  @override
  Future<WriteResult> deleteToiletEntry(String id) => _delete('toilet', id);

  @override
  Future<WriteResult> deleteGutFeeling(String id) => _delete('gut_feeling', id);

  @override
  Future<WriteResult> deleteNote(String id) => _delete('note', id);
}
