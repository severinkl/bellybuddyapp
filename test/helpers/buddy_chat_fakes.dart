import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/chat/buddy_memory.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_photo.dart';
import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/models/diary_entry.dart';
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

  /// The photo of every send, in step with [sent] (null: none).
  final sentPhotos = <({Uint8List bytes, String? mime})?>[];
  final undone = <String>[];

  /// The ids of the messages deleted, and how often the conversation was.
  final deletedMessages = <String>[];
  int conversationDeletes = 0;

  /// Thrown by the next delete (message or conversation), once.
  ChatException? deleteError;
  int refreshes = 0;
  int olderLoads = 0;

  @override
  Future<BuddyChatState> build() async => initial;

  /// Replaces the state on show.
  void emit(BuddyChatState state) => this.state = AsyncData(state);

  BuddyChatState get current => state.requireValue;

  @override
  Future<void> open({String? reminderId}) async => opened.add(reminderId);

  /// The next sends are refused (as the real notifier refuses one while a
  /// gate is closed); one while [BuddyChatState.sending] always is.
  bool refuseSends = false;

  @override
  Future<void>? send(String text, {ChatPhoto? photo}) {
    if (refuseSends || current.sending) return null;
    sent.add(text);
    sentPhotos.add(
      photo == null ? null : (bytes: photo.bytes, mime: photo.mime),
    );
    return Future.value();
  }

  @override
  Future<void> refresh() async => refreshes++;

  int staleChecks = 0;

  @override
  Future<void> refreshIfStale() async => staleChecks++;

  @override
  Future<void> loadOlder() async => olderLoads++;

  @override
  Future<void> undoMemory(String id) async => undone.add(id);

  @override
  Future<void> deleteMessage(String id) async {
    if (deleteError case final e?) {
      deleteError = null;
      throw e;
    }
    deletedMessages.add(id);
    emit(
      current.copyWith(
        messages: [
          for (final m in current.messages)
            if (m.id != id) m,
        ],
      ),
    );
  }

  @override
  Future<void> deleteConversation() async {
    if (deleteError case final e?) {
      deleteError = null;
      throw e;
    }
    conversationDeletes++;
    emit(
      current.copyWith(
        messages: const [],
        chips: const [],
        remembered: const [],
      ),
    );
  }
}

/// A fact for memory tests.
BuddyMemory testMemory(String id, String fact) =>
    BuddyMemory(id: id, fact: fact, createdAt: DateTime.utc(2026, 12, 6, 9));

/// The memory and report routes of the chat service, in memory: what the
/// server holds ([memoryList]), every call recorded, the next failure
/// ([error]) thrown once.
class FakeBuddyMemoryService extends FakeBuddyChatService {
  FakeBuddyMemoryService([List<BuddyMemory> memories = const []])
    : memoryList = [...memories];

  final List<BuddyMemory> memoryList;
  int loads = 0;
  final deletedMemories = <String>[];
  int deletedAll = 0;
  final reports = <({String id, String? comment})>[];

  /// Thrown by the next call of any of the memory or report routes, once.
  ChatException? error;

  /// While set, the next memory delete or report waits for it.
  Completer<void>? gate;

  /// Per fact: the single delete waits for the completer, and fails when
  /// [failingDeletes] holds the id (nothing is deleted then).
  final deleteGates = <String, Completer<void>>{};
  final failingDeletes = <String>{};

  /// „Alles löschen“ waits for it; fails when [failDeleteAll] is set.
  Completer<void>? deleteAllGate;
  bool failDeleteAll = false;

  Future<void> _enter() async {
    if (gate case final gate?) await gate.future;
    if (error case final e?) {
      error = null;
      throw e;
    }
  }

  @override
  Future<List<BuddyMemory>> memories() async {
    loads++;
    await _enter();
    return [...memoryList];
  }

  @override
  Future<void> deleteMemory(String id) async {
    if (deleteGates[id] case final gate?) await gate.future;
    if (failingDeletes.contains(id)) throw chatOffline;
    await _enter();
    deletedMemories.add(id);
    memoryList.removeWhere((m) => m.id == id);
  }

  @override
  Future<void> deleteAllMemories() async {
    if (deleteAllGate case final gate?) await gate.future;
    if (failDeleteAll) throw chatOffline;
    await _enter();
    deletedAll++;
    memoryList.clear();
  }

  @override
  Future<void> reportMessage(String id, {String? comment}) async {
    await _enter();
    reports.add((id: id, comment: comment));
  }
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

  /// Cards it knows besides the fixture's entry cards: answered with their
  /// kind and payload.
  final cards = <ChatCard>[];

  @override
  Future<({ChatCard card, ChatReminder? reminder})> resolveCard(
    String id,
    ChatCardState state, {
    String? entryId,
  }) async {
    resolved.add((id: id, state: state, entryId: entryId));
    if (resolveErrors.isNotEmpty) throw resolveErrors.removeAt(0);
    if (hold case final hold?) await hold.future;
    final known = [
      ...fixtureEntryCards(),
      ...cards,
    ].where((c) => c.id == id).firstOrNull;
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
    final proposal = ChatProposal.tryParse(card.kind, card.payload);
    final reminder =
        state == ChatCardState.saved && proposal is ReminderProposal
        ? testReminder('r-$id', proposal.text, proposal.remindAt)
        : null;
    if (reminder != null) reminderList.add(reminder);
    return (card: card, reminder: reminder);
  }

  /// The open reminders the server holds ([reminders]); a saved reminder
  /// card adds its own (`r-<card id>`).
  final reminderList = <ChatReminder>[];
  int reminderLoads = 0;
  final cancelledReminders = <String>[];

  /// Thrown by the next [reminders] or [cancelReminder], once.
  ChatException? reminderError;

  /// While set, [reminders] answers only once the test completes it.
  Completer<void>? reminderGate;

  @override
  Future<List<ChatReminder>> reminders() async {
    reminderLoads++;
    if (reminderGate case final gate?) await gate.future;
    if (reminderError case final e?) {
      reminderError = null;
      throw e;
    }
    return [...reminderList];
  }

  @override
  Future<void> cancelReminder(String id) async {
    if (reminderError case final e?) {
      reminderError = null;
      throw e;
    }
    cancelledReminders.add(id);
    reminderList.removeWhere((r) => r.id == id);
  }
}

/// An open reminder for tests.
ChatReminder testReminder(String id, String text, DateTime remindAt) =>
    ChatReminder(
      id: id,
      remindAt: remindAt,
      text: text,
      state: ChatReminderState.open,
    );

/// No connection: what the service throws offline.
const chatOffline = ChatException(
  status: 0,
  code: ChatException.network,
  message: 'offline',
);

/// The entry writes the card actions make, recorded instead of sent: each
/// add answers [result] (or throws [addError]); updates (or throw
/// [updateError]) and deletes are recorded. [loaded]: the entries on show.
class RecordingEntriesNotifier extends EntriesNotifier {
  RecordingEntriesNotifier({this.loaded = const EntriesState()});

  final EntriesState loaded;

  /// Ids deleted from the Verlauf whose „Rückgängig" is still open.
  final deletesPending = <String>{};

  /// Entries hidden for a delete with „Rückgängig" ([hideForDelete]), by
  /// id, with their `onQueued`.
  final hidden = <String, ({DiaryEntryType type, void Function()? onQueued})>{};

  /// Ids brought back by [restore].
  final restored = <String>[];

  @override
  bool isDeletePending(String id) =>
      deletesPending.contains(id) || hidden.containsKey(id);

  @override
  void hideForDelete(
    DiaryEntryType type,
    String id, {
    void Function()? onQueued,
  }) => hidden[id] = (type: type, onQueued: onQueued);

  @override
  Future<WriteResult?> commitDelete(String id) async {
    final pending = hidden.remove(id);
    if (pending == null) return null;
    return _delete(switch (pending.type) {
      DiaryEntryType.gutFeeling => 'gut_feeling',
      final type => type.name,
    }, id);
  }

  @override
  bool restore(String id) {
    if (hidden.remove(id) == null) return false;
    restored.add(id);
    return true;
  }

  /// Makes the pending deletes final as the app is left: queued (recorded
  /// as deleted), their `onQueued` told.
  @override
  void queuePendingDeletes() {
    for (final id in [...hidden.keys]) {
      final pending = hidden[id]!;
      unawaited(commitDelete(id));
      pending.onQueued?.call();
    }
  }

  WriteResult result = WriteResult.sent;
  Object? addError;
  Object? updateError;

  /// Every update as the Verlauf's edit would write it, in order:
  /// `(kind, the entry after the edit or the fields passed)`.
  final updated = <(String, Object)>[];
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
  EntriesState build() => loaded;

  Future<WriteResult> _add<T>(List<T> into, T entry, String id) async {
    attempted.add(id);
    await Future<void>.delayed(Duration.zero);
    if (addError case final e?) throw e;
    into.add(entry);
    return result;
  }

  Future<WriteResult> _update(String kind, Object entry) async {
    await Future<void>.delayed(Duration.zero);
    if (updateError case final e?) throw e;
    updated.add((kind, entry));
    return result;
  }

  @override
  Future<WriteResult> updateMeal(
    MealEntry meal, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
  }) => _update('meal', meal);

  @override
  Future<WriteResult> updateNote(NoteEntry note) => _update('note', note);

  @override
  Future<WriteResult> updateToiletById(
    String id, {
    required int stoolType,
    String? notes,
    DateTime? trackedAt,
    ToiletEntry? current,
  }) => _update('toilet', {
    'id': id,
    'stool_type': stoolType,
    'notes': notes,
    'tracked_at': trackedAt,
    'current': current,
  });

  @override
  Future<WriteResult> updateGutFeelingById(
    String id, {
    required int bloating,
    required int gas,
    required int cramps,
    required int fullness,
    int? stress,
    int? happiness,
    int? energy,
    int? focus,
    int? bodyFeel,
    String? notes,
    DateTime? trackedAt,
    GutFeelingEntry? current,
  }) => _update('gut_feeling', {
    'id': id,
    'bloating': bloating,
    'gas': gas,
    'cramps': cramps,
    'fullness': fullness,
    'stress': stress,
    'happiness': happiness,
    'energy': energy,
    'focus': focus,
    'body_feel': bodyFeel,
    'notes': notes,
    'tracked_at': trackedAt,
    'current': current,
  });

  @override
  Future<WriteResult> updateDrinkById(
    String id, {
    required int amountMl,
    String? drinkId,
    String? drinkName,
    String? notes,
    DateTime? trackedAt,
    DrinkEntry? current,
  }) => _update('drink', {
    'id': id,
    'amount_ml': amountMl,
    'drink_id': drinkId,
    'drink_name': drinkName,
    'notes': notes,
    'tracked_at': trackedAt,
    'current': current,
  });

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

  @override
  Future<WriteResult> deleteByType(String type, String id) =>
      _delete(type == 'gutFeeling' ? 'gut_feeling' : type, id);
}

/// A card of [kind] with [payload] for card tests, proposed.
ChatCard testChatCard(
  String id,
  ChatCardKind kind,
  Map<String, dynamic> payload, {
  String groupId = 'g0000000-0000-4000-8000-000000000090',
  ChatCardState state = ChatCardState.proposed,
}) => ChatCard(
  id: id,
  messageId: 'm0000000-0000-4000-8000-000000000090',
  groupId: groupId,
  kind: kind,
  state: state,
  payload: payload,
);
