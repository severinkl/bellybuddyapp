import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/chat/chat_card.dart';
import '../models/chat/chat_photo.dart';
import '../models/chat/chat_reminder.dart';
import '../models/drink.dart';
import '../models/drink_entry.dart';
import '../models/gut_feeling_entry.dart';
import '../models/meal_entry.dart';
import '../models/note_entry.dart';
import '../models/toilet_entry.dart';
import '../repositories/drink_repository.dart';
import '../repositories/notification_repository.dart';
import '../services/buddy/buddy_mood_logic.dart';
import '../services/buddy_chat_service.dart';
import '../utils/drink_helpers.dart';
import '../utils/error_copy.dart';
import '../utils/gut_feeling_rating.dart';
import '../utils/logger.dart';
import 'auth_provider.dart';
import 'buddy_chat_provider.dart';
import 'buddy_provider.dart';
import 'chat_card_entry_lookup.dart';
import 'chat_card_results.dart';
import 'chat_reminders_provider.dart';
import 'entries_provider.dart';
import 'entry_log_effects.dart';
import 'ingredient_suggestion_provider.dart';
import 'notification_provider.dart' show notificationPermissionProvider;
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

  /// „Übernehmen" or „Löschen" on a change or delete card failed (or the
  /// entry could not be loaded: offline and not on show).
  static final changeFailed = ErrorCopy.actionFailed('Das Übernehmen');
  static final deleteFailed = ErrorCopy.actionFailed('Das Löschen');

  /// „Erinnern" could not reach core (offline, or it failed).
  static final reminderFailed = ErrorCopy.actionFailed('Die Erinnerung');
}

/// What „Erinnern" on a reminder card came to ([ChatCardActions.saveReminder]).
enum ReminderSaveResult {
  /// Core set the reminder; it is scheduled.
  saved,

  /// Notifications are not allowed: the card stays proposed.
  permissionDenied,

  /// Its time had passed: the card is reported dismissed, or, when core
  /// saved it meanwhile, it can never fire ([ChatCardActions.isTooLate]).
  tooLate,

  /// The user has the most open reminders core keeps (409
  /// `reminder_limit`): the card stays proposed.
  limit,

  /// Core had settled the card already (saved here with a lost answer, or
  /// on another device): the reminders and the chat are loaded again.
  settled,

  /// Core could not be reached or refused: the card stays proposed.
  failed,

  /// Nothing happened: not a proposed reminder card, or an action of it
  /// runs.
  none,
}

/// What „Eintragen" on an entry card came to ([ChatCardActions.save]).
sealed class EntrySaveResult {
  const EntrySaveResult();

  /// The entry was saved and the card reported `saved`.
  static const saved = EntrySaved._();

  /// Nothing happened: not a proposed entry card, saved here already, or
  /// an action of it runs.
  static const none = EntrySaveNone._();
}

final class EntrySaved extends EntrySaveResult {
  const EntrySaved._();
}

final class EntrySaveNone extends EntrySaveResult {
  const EntrySaveNone._();
}

/// Refused: [text] is the German reason; the card stays proposed.
final class EntryRefused extends EntrySaveResult {
  const EntryRefused(this.text);

  final String text;

  @override
  bool operator ==(Object other) => other is EntryRefused && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'EntryRefused($text)';
}

/// An entry saved from a card in this session: what „Rückgängig" takes
/// back. [logged] is null for a note (no Buddy event, no celebration).
class _SavedHere {
  const _SavedHere({
    required this.kind,
    required this.entryId,
    required this.logged,
  });

  final ChatEntryKind kind;
  final String entryId;
  final LoggedEntry? logged;
}

/// One delete of a delete card while its „Rückgängig" is open: the
/// closures of its SnackBar act only while it is the card's current one.
class _PendingDelete {
  _PendingDelete(this.entryId);

  final String entryId;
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

  /// Reminder cards whose time had passed in this session.
  final _tooLate = <String>{};

  /// Cards saved here in this session, by card id.
  final _savedHere = <String, _SavedHere>{};

  /// The state last reported (or being reported) per card: an answer for
  /// an older one does not replace the card.
  final _reporting = <String, ChatCardState>{};

  /// Change and delete cards dismissed in this session because their entry
  /// is gone.
  final _gone = <String>{};

  /// Delete cards whose entry is hidden for its delete while its
  /// „Rückgängig" is open ([applyDelete]): the delete by card id.
  final _deleting = <String, _PendingDelete>{};

  /// What takes the „Rückgängig" SnackBar of a delete card away, by card
  /// id ([showsDeleteUndo]).
  final _deleteSnacks = <String, void Function()>{};

  /// Delete cards whose delete was made final in this session.
  final _deleted = <String>{};

  /// Change and delete cards whose entry [checkEntry] found there or gone
  /// in this session: not looked up again as they show again.
  final _checked = <String>{};

  /// The namespace of the entry ids derived from card ids ([entryIdFor]).
  static const _entryIdNamespace = '3f0b9a52-7c1e-4d8a-9b6f-2e5c4a1d8f73';

  /// The id of the entry saved from card [cardId]: the same for every
  /// attempt, in this session or after a restart, so a write that landed
  /// but answered with an error is not written twice (an insert under an
  /// id that exists is a no-op, see `EntryCrudService.insert`).
  static String entryIdFor(String cardId) =>
      const Uuid().v5(_entryIdNamespace, cardId);

  BuddyChatService get _service => ref.read(buddyChatServiceProvider);
  ChatCardEntryLookup get _lookup => ChatCardEntryLookup(ref);
  EntryLogEffects get _effects => ref.read(entryLogEffectsProvider);
  EntriesNotifier get _entries => ref.read(entriesProvider.notifier);

  /// Whether [card] was saved here in this session and can be taken back
  /// ([undo]).
  bool canUndo(ChatCard card) =>
      card.state == ChatCardState.saved && _savedHere.containsKey(card.id);

  /// Whether [card] (change or delete) was dismissed in this session because
  /// its entry is gone ([checkEntry], [applyChange], [applyDelete]).
  bool isGone(ChatCard card) => _gone.contains(card.id);

  /// Whether [card] (a delete card) has hidden its entry and its
  /// „Rückgängig" is still open ([undoDelete]).
  bool isDeletePending(ChatCard card) => _deleting.containsKey(card.id);

  /// The pending delete of [card] ([isDeletePending]), null when none: what
  /// its SnackBar passes to [undoDelete] and [finishDelete], so a SnackBar
  /// that closes late does not act on a later delete of the same card.
  Object? pendingDelete(ChatCard card) => _deleting[card.id];

  /// Whether [card] (a reminder) found its time passed in this session
  /// ([saveReminder]): dismissed, or saved too late to fire.
  bool isTooLate(ChatCard card) => _tooLate.contains(card.id);

  /// Builds the entry from the card and saves it like a tracker would:
  /// [EntrySaveResult.saved], an [EntryRefused] with the German reason, or
  /// [EntrySaveResult.none] when nothing happens (the card is not a
  /// proposed entry card, it is saved here already, or an action of it
  /// runs). The entry's id is [entryIdFor] the card. A meal's
  /// [photo] (of type [photoExt]) is attached as the meal tracker attaches
  /// one; a card with `has_photo` takes the photo of its turn from the
  /// chat when none is given, and saves without when it is no longer in
  /// memory.
  Future<EntrySaveResult> save(
    ChatCard card, {
    Uint8List? photo,
    String? photoExt,
  }) async {
    final proposal = card.proposal;
    if (proposal is! EntryProposal ||
        card.state != ChatCardState.proposed ||
        _savedHere.containsKey(card.id) ||
        !_busy.add(card.id)) {
      return EntrySaveResult.none;
    }
    try {
      if (photo == null && proposal is MealProposal && proposal.hasPhoto) {
        // The photo the user sent with this turn, while in memory; an
        // older turn's meal saves without.
        final held = ref
            .read(buddyChatProvider)
            .value
            ?.photoTurns
            .photoOfCard(card.id);
        photo = held?.bytes;
        photoExt = held?.ext;
      }
      final refusal = _effects.refusal(proposal.trackedAt);
      if (refusal != null) return EntryRefused(refusal);
      final _SavedHere saved;
      try {
        final result = await _write(card, proposal, photo, photoExt);
        if (result == null) {
          return const EntryRefused(ChatCardCopy.drinkNotFound);
        }
        saved = result;
      } catch (e, st) {
        _log.error('saving a ${card.kind.name} card failed', e, st);
        return EntryRefused(ChatCardCopy.saveFailed);
      }
      _savedHere[card.id] = saved;
      await _report(card, ChatCardState.saved, saved.entryId);
      return EntrySaveResult.saved;
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Saves [cards] one after the other in time order ([save]): whether
  /// any of them was saved, and the first refusal in the order of [cards].
  Future<({bool anySaved, String? refusal})> saveAll(
    List<ChatCard> cards,
  ) async {
    final ordered = [...cards]
      ..sort((a, b) => _trackedAt(a).compareTo(_trackedAt(b)));
    final results = <String, EntrySaveResult>{};
    for (final card in ordered) {
      results[card.id] = await save(card);
    }
    return (
      anySaved: results.values.any((r) => r is EntrySaved),
      refusal: [
        for (final card in cards)
          if (results[card.id] case EntryRefused(:final text)) text,
      ].firstOrNull,
    );
  }

  /// „Erinnern" on a proposed reminder [card]: asks for the notification
  /// permission as the app's opt-in does
  /// ([NotificationRepository.requestAllPermissions] while never asked);
  /// allowed, reports the card `saved` and adds the reminder core set
  /// ([ChatRemindersNotifier.add], which schedules it). Online only and
  /// never queued ([chatCardResultsProvider]): the reminder is core's
  /// answer, so a failure leaves the card proposed; saving it again after
  /// a lost answer gets the same reminder. A time already passed (before
  /// or after the OS dialog, core's `invalid_request` once it has passed
  /// here too, or the reminder core answers with) is
  /// [ReminderSaveResult.tooLate] ([isTooLate]); 20 open reminders are
  /// [ReminderSaveResult.limit]; a
  /// card core has settled otherwise ([ChatCardResults.isSettled]) is
  /// [ReminderSaveResult.settled]: the reminders and the chat load again
  /// and show the server's state.
  Future<ReminderSaveResult> saveReminder(ChatCard card) async {
    final proposal = card.proposal;
    if (proposal is! ReminderProposal ||
        card.state != ChatCardState.proposed ||
        !_busy.add(card.id)) {
      return ReminderSaveResult.none;
    }
    bool passed(DateTime at) => !at.isAfter(ref.read(buddyClockProvider)());
    try {
      if (passed(proposal.remindAt)) return await _tooLateFor(card);
      if (!await _notificationsAllowed()) {
        return ReminderSaveResult.permissionDenied;
      }
      // The OS dialog may have stayed open past it.
      if (passed(proposal.remindAt)) return await _tooLateFor(card);
      final chat = ref.read(buddyChatProvider.notifier);
      final ({ChatCard card, ChatReminder? reminder}) answer;
      try {
        answer = await _service.resolveCard(card.id, ChatCardState.saved);
      } on ChatException catch (e) {
        _log.warn('reminder card failed (${e.code})');
        // Core refuses a time that has passed; any other refusal is not
        // the card's fault and keeps it.
        if (e.code == 'invalid_request' && passed(proposal.remindAt)) {
          return await _tooLateFor(card);
        }
        if (e.code == _reminderLimitCode) return ReminderSaveResult.limit;
        if (!ChatCardResults.isSettled(e)) return ReminderSaveResult.failed;
        if (ref.mounted) {
          await Future.wait([
            ref.read(chatRemindersProvider.notifier).load(),
            chat.refresh(),
          ]);
        }
        return ReminderSaveResult.settled;
      }
      if (ref.mounted) chat.replaceCard(answer.card);
      final reminder = answer.reminder;
      // Its time passed during the call: it can never fire.
      if (reminder != null && passed(reminder.remindAt)) {
        _tooLate.add(card.id);
        return ReminderSaveResult.tooLate;
      }
      if (reminder != null && ref.mounted) {
        await ref.read(chatRemindersProvider.notifier).add(reminder);
      }
      return ReminderSaveResult.saved;
    } finally {
      _busy.remove(card.id);
    }
  }

  /// [card]'s time has passed: reported `dismissed` ([isTooLate]).
  Future<ReminderSaveResult> _tooLateFor(ChatCard card) async {
    _tooLate.add(card.id);
    await _report(card, ChatCardState.dismissed, null);
    return ReminderSaveResult.tooLate;
  }

  /// Core's code for a reminder card refused because the user has 20
  /// open reminders (409; not a settled card).
  static const _reminderLimitCode = 'reminder_limit';

  /// Whether this device may show notifications; asks the OS while it
  /// never did.
  Future<bool> _notificationsAllowed() async {
    final notifications = ref.read(notificationRepositoryProvider);
    switch (await notifications.permissionStatus()) {
      case NotificationPermission.granted:
        return true;
      case NotificationPermission.denied:
        return false;
      case NotificationPermission.notDetermined:
        final granted = await notifications.requestAllPermissions();
        if (ref.mounted) ref.invalidate(notificationPermissionProvider);
        return granted;
    }
  }

  /// The user does not want [card]'s entry.
  Future<void> dismiss(ChatCard card) async {
    if (card.state != ChatCardState.proposed) return;
    await _locked(card, () => _report(card, ChatCardState.dismissed, null));
  }

  /// Runs [action] holding [card]'s lock; nothing when an action of it
  /// runs.
  Future<void> _locked(ChatCard card, Future<void> Function() action) async {
    if (!_busy.add(card.id)) return;
    try {
      await action();
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Settles a proposed entry [card] whose entry exists all the same: saved
  /// under its id ([entryIdFor]) by the tracker of its „Ändern" after the
  /// tracker had closed (its save went through, but nobody heard it), or
  /// on another device. Found ([ChatCardEntryLookup.find]: loaded, or on
  /// the server with the outbox's writes), the card is reported `changed`
  /// with it. Looked for once as the card shows, until the chat opens
  /// again ([chatEntryLookupsProvider]); [again] (back from „Ändern")
  /// looks once more. Takes no lock while it looks;
  /// a card an action of it ran or runs for is left alone.
  Future<void> settleIfSaved(ChatCard card, {bool again = false}) async {
    final kind = card.kind.entryKind;
    if (kind == null ||
        ref.read(currentUserIdProvider) == null ||
        card.state != ChatCardState.proposed ||
        _savedHere.containsKey(card.id) ||
        _reporting.containsKey(card.id) ||
        (!ref.read(chatEntryLookupsProvider).add(card.id) && !again)) {
      return;
    }
    final id = entryIdFor(card.id);
    final found = await _find(kind, id);
    if (found == null ||
        found.status != CardEntryStatus.found ||
        !ref.mounted ||
        _savedHere.containsKey(card.id) ||
        _reporting.containsKey(card.id)) {
      return;
    }
    await _locked(card, () => _report(card, ChatCardState.changed, id));
  }

  /// [ChatCardEntryLookup.find]; null when the lookup failed (could not
  /// tell).
  Future<CardEntry?> _find(ChatEntryKind kind, String id) async {
    try {
      return await _lookup.find(kind, id);
    } catch (e) {
      _log.warn('entry of a card not looked up (${e.runtimeType})');
      return null;
    }
  }

  /// After the tracker saved an edited proposal.
  Future<void> markChanged(ChatCard card, String entryId) async {
    if (card.state != ChatCardState.proposed) return;
    await _locked(card, () => _report(card, ChatCardState.changed, entryId));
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
      await _effects.undo(
        saved.logged,
        delete: () =>
            _entries.deleteByType(saved.kind.diaryType.name, saved.entryId),
      );
      _savedHere.remove(card.id);
      await _report(card, ChatCardState.dismissed, null);
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Looks up the entry of a proposed change or delete [card] as the card
  /// shows ([ChatCardEntryLookup.find]): gone, the card is reported
  /// `dismissed` ([isGone]). Not to be told (offline and not loaded, a write
  /// for it in the outbox) is not gone. An answer (there, or gone) is kept
  /// for the session: the card showing again asks no more; one that could
  /// not be told is asked again. Takes no lock: a tap meanwhile runs, and
  /// the card is left alone when an action of it ran or runs.
  Future<void> checkEntry(ChatCard card) async {
    final target = _targetOf(card);
    if (target == null ||
        card.state != ChatCardState.proposed ||
        _checked.contains(card.id)) {
      return;
    }
    final current = await _find(target.kind, target.id);
    if (current == null) return;
    final gone = current.status == CardEntryStatus.gone;
    if (gone || current.status == CardEntryStatus.found) {
      _checked.add(card.id);
    }
    if (!gone || !ref.mounted || _reporting.containsKey(card.id)) return;
    await _locked(card, () => _dismissGone(card));
  }

  /// Applies a proposed change [card] to its entry: the entry as it is now
  /// with the fields that differ between `before` and `after`
  /// ([ChangeProposal.changed]) taken from `after`, written as the
  /// Verlauf's edit of that kind writes it (outbox as usual). Reports the
  /// card `saved` with the entry's id. Returns the German refusal, or null:
  /// a changed time in the future, a drink no longer among the user's, the
  /// entry not to be loaded or the write failed. The entry gone, the card
  /// is reported `dismissed` ([isGone]). Applying it again writes the same.
  ///
  /// Null also when nothing happens (not a proposed change card, or an
  /// action of it runs).
  Future<String?> applyChange(ChatCard card) async {
    final change = card.proposal;
    if (change is! ChangeProposal ||
        card.state != ChatCardState.proposed ||
        !_busy.add(card.id)) {
      return null;
    }
    try {
      final fields = change.changed;
      if (fields.contains(EntryField.trackedAt)) {
        final refusal = _effects.refusal(change.after.trackedAt);
        if (refusal != null) return refusal;
      }
      final current = await _find(change.entryKind, change.entryId);
      if (current == null) return ChatCardCopy.changeFailed;
      if (!ref.mounted) return null;
      if (current.status == CardEntryStatus.gone) {
        await _dismissGone(card);
        return null;
      }
      final entry = current.entry;
      if (entry == null) return ChatCardCopy.changeFailed;
      try {
        final written = await _applyTo(entry, change.after, fields.toSet());
        if (!written) return ChatCardCopy.drinkNotFound;
      } catch (e, st) {
        _log.error('changing a ${change.entryKind.wire} failed', e, st);
        return ChatCardCopy.changeFailed;
      }
      await _report(card, ChatCardState.saved, change.entryId);
      return null;
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Deletes the entry of a proposed delete [card] the way the Verlauf's
  /// delete does: hidden at once ([EntriesNotifier.hideForDelete]), the
  /// card shown as deleted, with „Rückgängig" open ([isDeletePending]:
  /// [undoDelete] brings it back, [finishDelete] makes it final and only
  /// then reports the card `saved`). Leaving the app meanwhile makes it
  /// final too. Returns the German refusal, or null. The entry gone, the
  /// card is reported `dismissed` ([isGone]); not to be loaded (offline),
  /// it is deleted all the same. Deleted from the Verlauf with its
  /// „Rückgängig" still open, it is refused (the failure line): that
  /// „Rückgängig" could not undo it.
  ///
  /// Null also when nothing happens (not a proposed delete card, its
  /// delete already pending, or an action of it runs).
  Future<String?> applyDelete(ChatCard card) async {
    final delete = card.proposal;
    if (delete is! DeleteProposal ||
        card.state != ChatCardState.proposed ||
        _deleting.containsKey(card.id) ||
        !_busy.add(card.id)) {
      return null;
    }
    try {
      final current = await _find(delete.entryKind, delete.entryId);
      if (current == null) return ChatCardCopy.deleteFailed;
      if (!ref.mounted) return null;
      switch (current.status) {
        case CardEntryStatus.gone:
          await _dismissGone(card);
          return null;
        // Its „Rückgängig" may still bring it back.
        case CardEntryStatus.deleting:
          return ChatCardCopy.deleteFailed;
        case CardEntryStatus.found || CardEntryStatus.unknown:
          break;
      }
      final entryId = delete.entryId;
      final pending = _deleting[card.id] = _PendingDelete(entryId);
      _entries.hideForDelete(
        delete.entryKind.diaryType,
        entryId,
        // Queued as the app was left (or the user changed): final,
        // „Rückgängig" goes. Told while the entries may be going away:
        // reported after that.
        onQueued: () {
          if (!identical(_deleting[card.id], pending)) return;
          _deleteSnacks.remove(card.id)?.call();
          scheduleMicrotask(() {
            if (ref.mounted) {
              unawaited(_finishDelete(card, delete: pending, queued: true));
            }
          });
        },
      );
      ref
          .read(buddyChatProvider.notifier)
          .replaceCard(
            card.copyWith(state: ChatCardState.saved, entryId: entryId),
          );
      return null;
    } finally {
      _busy.remove(card.id);
    }
  }

  /// Keeps [hide], what takes the „Rückgängig" SnackBar of the pending
  /// delete [card] away: an undo on the card, or the delete queued, hides
  /// it.
  void showsDeleteUndo(ChatCard card, void Function() hide) {
    if (_deleting.containsKey(card.id)) _deleteSnacks[card.id] = hide;
  }

  /// „Rückgängig" of the pending delete [card] ([applyDelete]): the entry
  /// comes back, the card is proposed again; nothing is reported. The
  /// SnackBar's offer goes, unless it is the SnackBar's own [fromSnack]
  /// (it goes by itself). False when it is too late (the delete was made
  /// final meanwhile). With [delete] ([pendingDelete]) only that delete is
  /// undone: one that is no longer pending is left alone.
  bool undoDelete(ChatCard card, {bool fromSnack = false, Object? delete}) {
    if (delete != null && !identical(_deleting[card.id], delete)) {
      return !_deleted.contains(card.id);
    }
    final entryId = _deleting.remove(card.id)?.entryId;
    final hideSnack = _deleteSnacks.remove(card.id);
    if (!fromSnack) hideSnack?.call();
    if (entryId == null) return !_deleted.contains(card.id);
    if (!_entries.restore(entryId)) {
      // Queued meanwhile: final after all.
      unawaited(_finishDelete(card, entryId: entryId, queued: true));
      return false;
    }
    ref
        .read(buddyChatProvider.notifier)
        .replaceCard(
          card.copyWith(state: ChatCardState.proposed, entryId: null),
        );
    return true;
  }

  /// The „Rückgängig" of the pending delete [card] has gone without being
  /// used: the delete is made ([EntriesNotifier.commitDelete]; what it
  /// came to: null when it was queued already) and the card reported
  /// `saved`. Once; nothing when the delete is not pending (with [delete]
  /// ([pendingDelete]): when that delete is not). A failure brings the
  /// entry and the proposed card back and is rethrown.
  Future<WriteResult?> finishDelete(ChatCard card, {Object? delete}) =>
      _finishDelete(card, delete: delete);

  /// [queued]: the entries queued the delete already; only reported.
  Future<WriteResult?> _finishDelete(
    ChatCard card, {
    String? entryId,
    Object? delete,
    bool queued = false,
  }) async {
    if (delete != null && !identical(_deleting[card.id], delete)) return null;
    final id = entryId ?? _deleting.remove(card.id)?.entryId;
    _deleteSnacks.remove(card.id);
    // Gone with its user: the entries queued it as the user changed.
    if (id == null || !ref.mounted) return null;
    _deleted.add(card.id);
    final WriteResult? result;
    try {
      result = queued ? null : await _entries.commitDelete(id);
    } catch (e, st) {
      _log.error('deleting a card\'s entry failed', e, st);
      _deleted.remove(card.id);
      if (ref.mounted) {
        ref
            .read(buddyChatProvider.notifier)
            .replaceCard(
              card.copyWith(state: ChatCardState.proposed, entryId: null),
            );
      }
      rethrow;
    }
    if (ref.mounted) await _report(card, ChatCardState.saved, id);
    return result;
  }

  Future<void> _dismissGone(ChatCard card) async {
    _gone.add(card.id);
    await _report(card, ChatCardState.dismissed, null);
  }

  /// The entry a change or delete [card] is about.
  static ({ChatEntryKind kind, String id})? _targetOf(ChatCard card) =>
      switch (card.proposal) {
        ChangeProposal(:final entryKind, :final entryId) ||
        DeleteProposal(
          :final entryKind,
          :final entryId,
        ) => (kind: entryKind, id: entryId),
        _ => null,
      };

  /// Writes [after]'s [fields] onto [entry] through the Verlauf's edit of
  /// its kind; the time only when it changed (moved, as the Verlauf passes
  /// it). False when the new drink is no longer among the user's.
  Future<bool> _applyTo(
    Object entry,
    EntryProposal after,
    Set<EntryField> fields,
  ) async {
    bool has(EntryField f) => fields.contains(f);
    final movedTo = has(EntryField.trackedAt) ? after.trackedAt : null;
    switch ((entry, after)) {
      case (final MealEntry e, final MealProposal a):
        final result = await _entries.updateMeal(
          e.copyWith(
            title: has(EntryField.title) ? a.title : e.title,
            ingredients: has(EntryField.ingredients)
                ? [for (final i in a.ingredients) i.name]
                : e.ingredients,
            trackedAt: movedTo ?? e.trackedAt,
          ),
        );
        if (result == WriteResult.sent) {
          refreshIngredientSuggestionsAfterMeal(ref);
        }
      case (final DrinkEntry e, final DrinkProposal a):
        Drink? drink;
        if (has(EntryField.drink)) {
          drink = await _drinkOf(a);
          if (drink == null) return false;
        }
        await _entries.updateDrinkById(
          e.id,
          amountMl: has(EntryField.amount) ? a.amountMl : e.amountMl,
          drinkId: drink?.id,
          drinkName: drink?.name,
          notes: e.notes,
          trackedAt: movedTo,
          current: e,
        );
      case (final ToiletEntry e, final ToiletProposal a):
        await _entries.updateToiletById(
          e.id,
          stoolType: has(EntryField.stoolType) ? a.stoolType : e.stoolType,
          notes: has(EntryField.notes)
              ? ChangeProposal.noteText(a.notes)
              : e.notes,
          trackedAt: movedTo,
          current: e,
        );
      case (final GutFeelingEntry e, final GutFeelingProposal a):
        int? pick(EntryField f, int? proposed, int? now) =>
            has(f) ? proposed : now;
        await _entries.updateGutFeelingById(
          e.id,
          bloating: pick(EntryField.bloating, a.bloating, e.bloating)!,
          gas: pick(EntryField.gas, a.gas, e.gas)!,
          cramps: pick(EntryField.cramps, a.cramps, e.cramps)!,
          fullness: pick(EntryField.fullness, a.fullness, e.fullness)!,
          stress: pick(EntryField.stress, a.stress, e.stress),
          happiness: pick(EntryField.happiness, a.happiness, e.happiness),
          energy: pick(EntryField.energy, a.energy, e.energy),
          focus: pick(EntryField.focus, a.focus, e.focus),
          bodyFeel: pick(EntryField.bodyFeel, a.bodyFeel, e.bodyFeel),
          notes: has(EntryField.notes)
              ? ChangeProposal.noteText(a.notes)
              : e.notes,
          trackedAt: movedTo,
          current: e,
        );
      case (final NoteEntry e, final NoteProposal a):
        await _entries.updateNote(
          e.copyWith(
            text: has(EntryField.text) ? a.text : e.text,
            trackedAt: movedTo ?? e.trackedAt,
          ),
        );
      default:
        throw StateError('the entry is not of the change\'s kind');
    }
    return true;
  }

  /// Writes [proposal] as a new entry of [kind]; null when it is a drink
  /// no longer in the user's drinks.
  Future<_SavedHere?> _write(
    ChatCard card,
    EntryProposal proposal,
    Uint8List? photo,
    String? photoExt,
  ) async {
    final kind = card.kind.entryKind!;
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
        final meal = _mealEntryOf(proposal, id: id);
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
        final entry = _drinkEntryOf(proposal, id: id, drink: drink);
        return logged(EntryKind.drink, () => _entries.addDrinkEntry(entry));
      case ToiletProposal():
        final entry = _toiletEntryOf(proposal, id: id);
        return logged(
          EntryKind.toilet,
          () => _entries.addToiletEntry(entry),
          sentiment: sentimentForToilet(entry),
        );
      case GutFeelingProposal():
        final entry = _gutFeelingEntryOf(proposal, id: id);
        return logged(
          EntryKind.gutFeeling,
          () => _entries.addGutFeeling(entry),
          sentiment: sentimentForGutFeeling(entry),
          gutFeeling: calculateGutFeelingRating(entry).level,
        );
      case NoteProposal():
        // A note is no care log: no Buddy event, no celebration.
        await _entries.addNote(_noteEntryOf(proposal, id: id));
        return _SavedHere(kind: kind, entryId: id, logged: null);
    }
  }

  /// The drink [proposal] is entered under: null when it is a drink of
  /// the app that is not among the user's drinks any more.
  Future<Drink?> _drinkOf(DrinkProposal proposal) {
    final id = proposal.drinkId;
    return id == null
        ? _newDrink(proposal.drinkName)
        : _listedDrink(id, proposal);
  }

  /// A new drink ([DrinkProposal.isNew]): the drink of that name on the
  /// list if there is one by now (the group's earlier card added it; the
  /// name as core matches it, ignoring case), else it is added to the
  /// user's own drinks as the drink tracker adds one. An add that fails
  /// looks again: another card's save of the same name at the same moment
  /// may have added it (one own drink per name), and that one is taken.
  /// That needs the server, so offline it throws.
  Future<Drink> _newDrink(String name) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) throw StateError('a new drink needs a user');
    final repo = ref.read(drinkRepositoryProvider);
    if (DrinkHelpers.named(name, await repo.fetchAll()) case final listed?) {
      return listed;
    }
    try {
      return await repo.addOwnDrink(name, userId: userId);
    } catch (_) {
      final added = DrinkHelpers.named(name, await repo.fetchAll());
      if (added == null) rethrow;
      return added;
    }
  }

  /// The drink [id] in the user's drinks, null when it is not among them
  /// any more. Without the list (offline) the proposal's name stands.
  Future<Drink?> _listedDrink(String id, DrinkProposal proposal) async {
    try {
      final drinks = await ref.read(drinkRepositoryProvider).fetchAll();
      return drinks.where((d) => d.id == id).firstOrNull;
    } catch (e) {
      _log.warn('drinks not loaded for a drink card (${e.runtimeType})');
      return Drink(id: id, name: proposal.drinkName);
    }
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

  static DateTime _trackedAt(ChatCard card) => switch (card.proposal) {
    final EntryProposal p => p.trackedAt,
    _ => DateTime(0),
  };

  /// The meal [proposal] proposes, as the new entry [id].
  static MealEntry _mealEntryOf(MealProposal proposal, {required String id}) =>
      MealEntry(
        id: id,
        trackedAt: proposal.trackedAt,
        title: proposal.title,
        ingredients: [for (final i in proposal.ingredients) i.name],
      );

  /// What [proposal] proposes, as the new entry [id] of [drink] (the
  /// user's drink: the proposed one, or the one just added for a new one).
  static DrinkEntry _drinkEntryOf(
    DrinkProposal proposal, {
    required String id,
    required Drink drink,
  }) => DrinkEntry(
    id: id,
    trackedAt: proposal.trackedAt,
    drinkId: drink.id,
    drinkName: drink.name,
    amountMl: proposal.amountMl,
  );

  static ToiletEntry _toiletEntryOf(
    ToiletProposal proposal, {
    required String id,
  }) => ToiletEntry(
    id: id,
    trackedAt: proposal.trackedAt,
    stoolType: proposal.stoolType,
    notes: proposal.notes,
  );

  static GutFeelingEntry _gutFeelingEntryOf(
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

  static NoteEntry _noteEntryOf(NoteProposal proposal, {required String id}) =>
      NoteEntry(id: id, text: proposal.text, trackedAt: proposal.trackedAt);
}

/// The card actions of the signed-in user (a new user starts without the
/// last one's undo).
final chatCardActionsProvider = Provider<ChatCardActions>((ref) {
  ref.watch(currentUserIdProvider);
  return ChatCardActions(ref);
});
