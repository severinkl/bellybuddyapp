import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/chat/chat_card.dart';
import '../models/drink.dart';
import '../models/drink_entry.dart';
import '../models/gut_feeling_entry.dart';
import '../models/meal_entry.dart';
import '../models/note_entry.dart';
import '../models/toilet_entry.dart';
import '../repositories/drink_repository.dart';
import '../services/buddy/buddy_mood_logic.dart';
import '../services/buddy_chat_service.dart';
import '../utils/error_copy.dart';
import '../utils/gut_feeling_rating.dart';
import '../utils/logger.dart';
import 'auth_provider.dart';
import 'buddy_chat_provider.dart';
import 'chat_card_results.dart';
import 'entries_provider.dart';
import 'entry_log_effects.dart';
import 'ingredient_suggestion_provider.dart';
import 'outbox_provider.dart' show WriteResult;

const _log = AppLogger('ChatCardActions');

/// The German lines of the entry cards' actions.
abstract final class ChatCardCopy {
  /// „Eintragen" on a drink that is no longer in the user's drinks.
  static const drinkNotFound =
      'Dieses Getränk finde ich nicht mehr in deiner Liste. '
      'Wähl über „Ändern“ ein anderes aus.';
  static final saveFailed = ErrorCopy.actionFailed('Das Eintragen');
  static final undoFailed = ErrorCopy.actionFailed('Das Rückgängigmachen');
}

/// An entry saved from a card in this session: what „Rückgängig" takes
/// back. [logged] is null for a note (no Buddy event, no celebration).
class _SavedHere {
  const _SavedHere({
    required this.kind,
    required this.entryId,
    required this.logged,
  });

  final ChatCardKind kind;
  final String entryId;
  final LoggedEntry? logged;
}

/// What the user does with the Belly Buddy's entry cards. Saving goes the
/// trackers' way ([EntryLogEffects]: future-time refusal, outbox, Buddy
/// event, streak celebration); the result is reported to core
/// (`POST /cards/{id}`) and the card replaced in [buddyChatProvider]. A
/// report that fails waits in [chatCardResultsProvider] for the chat's
/// next open; the card shows its new state meanwhile.
class ChatCardActions {
  ChatCardActions(this.ref);

  final Ref ref;

  /// Cards whose action runs: a second tap is ignored.
  final _busy = <String>{};

  /// Cards saved here in this session, by card id.
  final _savedHere = <String, _SavedHere>{};

  /// The state last reported (or being reported) per card: an answer for
  /// an older one does not replace the card.
  final _reporting = <String, ChatCardState>{};

  /// The namespace of the entry ids derived from card ids ([entryIdFor]).
  static const _entryIdNamespace = '3f0b9a52-7c1e-4d8a-9b6f-2e5c4a1d8f73';

  /// The id of the entry saved from card [cardId]: the same for every
  /// attempt, in this session or after a restart, so a write that landed
  /// but answered with an error is not written twice (an insert under an
  /// id that exists is a no-op, see `EntryCrudService.insert`).
  static String entryIdFor(String cardId) =>
      const Uuid().v5(_entryIdNamespace, cardId);

  BuddyChatService get _service => ref.read(buddyChatServiceProvider);
  EntryLogEffects get _effects => ref.read(entryLogEffectsProvider);
  EntriesNotifier get _entries => ref.read(entriesProvider.notifier);

  /// Whether [card] was saved here in this session and can be taken back
  /// ([undo]).
  bool canUndo(ChatCard card) =>
      card.state == ChatCardState.saved && _savedHere.containsKey(card.id);

  /// Whether an action of [card] runs.
  bool isBusy(ChatCard card) => _busy.contains(card.id);

  /// Whether [card]'s entry was saved by [save] in this session: tells a
  /// [save] that saved from one that did nothing.
  bool isSavedHere(ChatCard card) => _savedHere.containsKey(card.id);

  /// Builds the entry from the card and saves it like a tracker would.
  /// Returns the German refusal, or null.
  ///
  /// Null also when nothing happens: the card is not a proposed entry card,
  /// it is saved here already, or an action of it runs; [isSavedHere] tells
  /// the two apart. The entry's id is [entryIdFor] the card. A meal's
  /// [photo] (of type [photoExt]) is attached as the meal tracker attaches
  /// one.
  Future<String?> save(
    ChatCard card, {
    Uint8List? photo,
    String? photoExt,
  }) async {
    final proposal = ChatProposal.tryParse(card.kind, card.payload);
    if (proposal is! EntryProposal ||
        card.state != ChatCardState.proposed ||
        _savedHere.containsKey(card.id) ||
        !_busy.add(card.id)) {
      return null;
    }
    try {
      final refusal = _effects.refusal(proposal.trackedAt);
      if (refusal != null) return refusal;
      final _SavedHere saved;
      try {
        final result = await _write(card, proposal, photo, photoExt);
        if (result == null) return ChatCardCopy.drinkNotFound;
        saved = result;
      } catch (e, st) {
        _log.error('saving a ${card.kind.name} card failed', e, st);
        return ChatCardCopy.saveFailed;
      }
      _savedHere[card.id] = saved;
      await _report(card, ChatCardState.saved, saved.entryId);
      return null;
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Saves [cards] one after the other in time order ([save]). The
  /// refusals in the order of [cards] (null: saved, or nothing to do).
  Future<List<String?>> saveAll(List<ChatCard> cards) async {
    final ordered = [...cards]
      ..sort((a, b) => _trackedAt(a).compareTo(_trackedAt(b)));
    final refusals = <String, String?>{};
    for (final card in ordered) {
      refusals[card.id] = await save(card);
    }
    return [for (final card in cards) refusals[card.id]];
  }

  /// The user does not want [card]'s entry.
  Future<void> dismiss(ChatCard card) async {
    if (card.state != ChatCardState.proposed || !_busy.add(card.id)) return;
    try {
      await _report(card, ChatCardState.dismissed, null);
    } finally {
      _busy.remove(card.id);
    }
  }

  /// After the tracker saved an edited proposal.
  Future<void> markChanged(ChatCard card, String entryId) async {
    if (card.state != ChatCardState.proposed || !_busy.add(card.id)) return;
    try {
      await _report(card, ChatCardState.changed, entryId);
    } finally {
      _busy.remove(card.id);
    }
  }

  /// After the tracker's own „Rückgängig" took back the entry it saved for
  /// [card] ([markChanged]): reports the card `dismissed`. Runs even while
  /// that report still runs (the later result wins, see [_report]).
  Future<void> markUndone(ChatCard card) =>
      _report(card, ChatCardState.dismissed, null);

  /// Takes back the entry of [card], saved here in this session ([canUndo]):
  /// deletes it, withdraws its Buddy event and celebration
  /// ([EntryLogEffects.undo]) and reports the card `dismissed`. Throws
  /// what the delete throws; the card stays saved then.
  Future<void> undo(ChatCard card) async {
    final saved = _savedHere[card.id];
    if (saved == null || !_busy.add(card.id)) return;
    try {
      final delete = _deleter(saved);
      final logged = saved.logged;
      if (logged == null) {
        await delete();
      } else {
        await _effects.undo(logged, delete: delete);
      }
      _savedHere.remove(card.id);
      await _report(card, ChatCardState.dismissed, null);
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Writes [proposal] as a new entry of [kind]; null when it is a drink
  /// no longer in the user's drinks.
  Future<_SavedHere?> _write(
    ChatCard card,
    EntryProposal proposal,
    Uint8List? photo,
    String? photoExt,
  ) async {
    final kind = card.kind;
    final id = entryIdFor(card.id);
    final at = proposal.trackedAt;
    Future<_SavedHere> logged(
      EntryKind entryKind,
      Future<WriteResult> Function() write, {
      LogSentiment sentiment = LogSentiment.good,
      GutFeelingRatingLevel? gutFeeling,
    }) async {
      final entry = await _effects.log(
        kind: entryKind,
        trackedAt: at,
        sentiment: sentiment,
        gutFeeling: gutFeeling,
        save: write,
      );
      return _SavedHere(kind: kind, entryId: id, logged: entry);
    }

    switch (proposal) {
      case MealProposal():
        final meal = mealOf(proposal, id: id);
        return logged(EntryKind.meal, () async {
          final result = await _entries.addMeal(
            meal,
            photo: photo,
            photoExt: photo == null ? null : photoExt,
          );
          if (result == WriteResult.sent) {
            refreshIngredientSuggestionsAfterMeal(ref);
          }
          return result;
        });
      case DrinkProposal():
        final drink = await _drinkOf(proposal);
        if (drink == null) return null;
        final entry = drinkOf(proposal, id: id, drinkName: drink.name);
        return logged(EntryKind.drink, () => _entries.addDrinkEntry(entry));
      case ToiletProposal():
        final entry = toiletOf(proposal, id: id);
        return logged(
          EntryKind.toilet,
          () => _entries.addToiletEntry(entry),
          sentiment: sentimentForToilet(entry),
        );
      case GutFeelingProposal():
        final entry = gutFeelingOf(proposal, id: id);
        return logged(
          EntryKind.gutFeeling,
          () => _entries.addGutFeeling(entry),
          sentiment: sentimentForGutFeeling(entry),
          gutFeeling: calculateGutFeelingRating(entry).level,
        );
      case NoteProposal():
        // A note is no care log: no Buddy event, no celebration.
        await _entries.addNote(noteOf(proposal, id: id));
        return _SavedHere(kind: kind, entryId: id, logged: null);
    }
  }

  /// The proposed drink in the user's drinks: null when it is not among
  /// them any more. Without the list (offline) the proposal's name stands.
  Future<Drink?> _drinkOf(DrinkProposal proposal) async {
    try {
      final drinks = await ref.read(drinkRepositoryProvider).fetchAll();
      return drinks.where((d) => d.id == proposal.drinkId).firstOrNull;
    } catch (e) {
      _log.warn('drinks not loaded for a drink card (${e.runtimeType})');
      return Drink(id: proposal.drinkId, name: proposal.drinkName);
    }
  }

  Future<void> Function() _deleter(_SavedHere saved) {
    final id = saved.entryId;
    return switch (saved.kind) {
      ChatCardKind.meal => () => _entries.deleteMeal(id),
      ChatCardKind.drink => () => _entries.deleteDrinkEntry(id),
      ChatCardKind.toilet => () => _entries.deleteToiletEntry(id),
      ChatCardKind.gutFeeling => () => _entries.deleteGutFeeling(id),
      ChatCardKind.note => () => _entries.deleteNote(id),
      _ => throw StateError('no entry card: ${saved.kind}'),
    };
  }

  /// Shows [card] as [state] at once and reports it to core; the card then
  /// shows as core answered. The result is kept in
  /// [chatCardResultsProvider] first (in place of one of the card's that
  /// still waits) and forgotten once core took it, or found it settled
  /// (`not_found`, `already_resolved`); a report that fails leaves it
  /// there for the chat's next open. An answer for a state the card has
  /// left meanwhile (an undo while it ran) changes nothing.
  Future<void> _report(
    ChatCard card,
    ChatCardState state,
    String? entryId,
  ) async {
    final chat = ref.read(buddyChatProvider.notifier);
    _reporting[card.id] = state;
    chat.replaceCard(card.copyWith(state: state, entryId: entryId));
    final results = ref.read(chatCardResultsProvider);
    final result = PendingCardResult(
      id: card.id,
      state: state,
      entryId: entryId,
    );
    await results.put(result);
    try {
      final answer = await _service.resolveCard(
        card.id,
        state,
        entryId: entryId,
      );
      await results.settle(result);
      if (ref.mounted && _reporting[card.id] == state) {
        chat.replaceCard(answer.card);
      }
    } on ChatException catch (e) {
      if (ChatCardResults.isSettled(e)) {
        _log.warn('card already settled (${e.code})');
        await results.settle(result);
        return;
      }
      _log.warn('card result waits (${e.code})');
    }
  }

  static DateTime _trackedAt(ChatCard card) =>
      switch (ChatProposal.tryParse(card.kind, card.payload)) {
        final EntryProposal p => p.trackedAt,
        _ => DateTime(0),
      };

  /// The meal [proposal] proposes, as the new entry [id].
  static MealEntry mealOf(MealProposal proposal, {required String id}) =>
      MealEntry(
        id: id,
        trackedAt: proposal.trackedAt,
        title: proposal.title,
        ingredients: [for (final i in proposal.ingredients) i.name],
      );

  /// The drink [proposal] proposes, as the new entry [id], named
  /// [drinkName] (the user's drink's name).
  static DrinkEntry drinkOf(
    DrinkProposal proposal, {
    required String id,
    required String drinkName,
  }) => DrinkEntry(
    id: id,
    trackedAt: proposal.trackedAt,
    drinkId: proposal.drinkId,
    drinkName: drinkName,
    amountMl: proposal.amountMl,
  );

  static ToiletEntry toiletOf(ToiletProposal proposal, {required String id}) =>
      ToiletEntry(
        id: id,
        trackedAt: proposal.trackedAt,
        stoolType: proposal.stoolType,
        notes: proposal.notes,
      );

  static GutFeelingEntry gutFeelingOf(
    GutFeelingProposal proposal, {
    required String id,
  }) => GutFeelingEntry(
    id: id,
    trackedAt: proposal.trackedAt,
    bloating: proposal.bloating,
    gas: proposal.gas,
    cramps: proposal.cramps,
    fullness: proposal.fullness,
    stress: proposal.stress,
    happiness: proposal.happiness,
    energy: proposal.energy,
    focus: proposal.focus,
    bodyFeel: proposal.bodyFeel,
    notes: proposal.notes,
  );

  static NoteEntry noteOf(NoteProposal proposal, {required String id}) =>
      NoteEntry(id: id, text: proposal.text, trackedAt: proposal.trackedAt);
}

/// The card actions of the signed-in user (a new user starts without the
/// last one's undo).
final chatCardActionsProvider = Provider<ChatCardActions>((ref) {
  ref.watch(currentUserIdProvider);
  return ChatCardActions(ref);
});
