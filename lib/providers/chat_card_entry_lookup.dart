import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat/chat_card.dart';
import '../repositories/entry_repository.dart';
import '../services/entry_query_service.dart';
import '../services/outbox/outbox_item.dart';
import '../services/outbox/pending_merge.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import '../utils/wall_clock.dart';
import 'auth_provider.dart';
import 'entries_provider.dart';
import 'outbox_provider.dart' show outboxSentProvider, pendingOutboxProvider;

const _log = AppLogger('ChatCardEntryLookup');

/// What is known of the entry a change or delete card is about.
enum CardEntryStatus {
  /// There: [CardEntry.entry] is the entry as it is now.
  found,

  /// The server answered that there is no such row, and no write for it
  /// waited in the outbox or was just sent when it was asked.
  gone,

  /// Cannot be told (offline and not loaded, or a write for it in the
  /// outbox the server answer may not show yet).
  unknown,

  /// Deleted from the Verlauf, its „Rückgängig" still open.
  deleting,
}

/// The entry a change or delete card is about, as it is now.
class CardEntry {
  const CardEntry._(this.status, [this.entry]);

  const CardEntry.found(Object entry) : this._(CardEntryStatus.found, entry);
  static const gone = CardEntry._(CardEntryStatus.gone);
  static const unknown = CardEntry._(CardEntryStatus.unknown);
  static const deleting = CardEntry._(CardEntryStatus.deleting);

  final CardEntryStatus status;

  /// The entry ([MealEntry], [DrinkEntry], …) when [status] is found.
  final Object? entry;
}

/// Finds the entry of a change or delete card: in the loaded entries, else
/// on the server with the outbox's writes for it applied.
class ChatCardEntryLookup {
  const ChatCardEntryLookup(this.ref);

  final Ref ref;

  /// Entry [id] of [kind] as it is now. Gone only when the server answered
  /// that there is no such row and no outbox write for [id] (queued, or
  /// just sent) was seen before it was asked; such a write builds the
  /// entry when it can ([mergePending]), else the entry is unknown.
  Future<CardEntry> find(ChatEntryKind kind, String id) async {
    final entries = ref.read(entriesProvider.notifier);
    if (entries.isDeletePending(id)) return CardEntry.deleting;
    final loaded = ref.read(entriesProvider);
    final shown = entryIn(
      EntryQueryResult(
        meals: loaded.meals,
        toiletEntries: loaded.toiletEntries,
        gutFeelings: loaded.gutFeelings,
        drinks: loaded.drinks,
        notes: loaded.notes,
      ),
      kind,
      id,
    );
    if (shown != null) return CardEntry.found(shown.entry);
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return CardEntry.unknown;
    // The queue as read from the device, and what was sent last, taken
    // before the server is asked: a write sent meanwhile is in neither the
    // answer (asked before it landed) nor the queue (gone from it).
    await ref.read(pendingOutboxProvider.notifier).ready;
    final writes = [
      for (final i in ref.read(outboxSentProvider))
        if (i.id == id) i,
      for (final i in ref.read(pendingOutboxProvider))
        if (i.id == id) i,
    ];
    final EntryQueryResult server;
    try {
      server = await ref
          .read(entryRepositoryProvider)
          .fetchEntry(userId: userId, type: kind.diaryType, id: id);
    } catch (e) {
      _log.warn('entry of a card not loaded (${e.runtimeType})');
      return CardEntry.unknown;
    }
    final found = entryIn(_withWrites(server, writes, kind, id), kind, id);
    if (found != null) return CardEntry.found(found.entry);
    return writes.isEmpty ? CardEntry.gone : CardEntry.unknown;
  }

  /// [server] (holding entry [id], or not) as [writes] change it
  /// ([mergePending]), on the day the entry is dated on after them.
  static EntryQueryResult _withWrites(
    EntryQueryResult server,
    List<OutboxItem> writes,
    ChatEntryKind kind,
    String id,
  ) {
    if (writes.isEmpty) return server;
    var at = entryIn(server, kind, id)?.trackedAt;
    for (final item in writes) {
      if (item.op == OutboxOp.delete) continue;
      final trackedAt = {...item.display, ...item.row}['tracked_at'];
      if (trackedAt is! String) continue;
      try {
        at = wallClockFromWire(trackedAt);
      } on FormatException {
        // Unreadable: the merge leaves it out as well.
      }
    }
    if (at == null) return server;
    return mergePending(server, writes, startOfDay(at));
  }

  /// Entry [id] of [kind] in [entries] (only in that kind's list), with
  /// its time.
  static ({Object entry, DateTime trackedAt})? entryIn(
    EntryQueryResult entries,
    ChatEntryKind kind,
    String id,
  ) {
    ({Object entry, DateTime trackedAt})? first<T extends Object>(
      List<T> list,
      String Function(T) idOf,
      DateTime Function(T) at,
    ) {
      for (final e in list) {
        if (idOf(e) == id) return (entry: e, trackedAt: at(e));
      }
      return null;
    }

    return switch (kind) {
      ChatEntryKind.meal => first(
        entries.meals,
        (e) => e.id,
        (e) => e.trackedAt,
      ),
      ChatEntryKind.drink => first(
        entries.drinks,
        (e) => e.id,
        (e) => e.trackedAt,
      ),
      ChatEntryKind.toilet => first(
        entries.toiletEntries,
        (e) => e.id,
        (e) => e.trackedAt,
      ),
      ChatEntryKind.gutFeeling => first(
        entries.gutFeelings,
        (e) => e.id,
        (e) => e.trackedAt,
      ),
      ChatEntryKind.note => first(
        entries.notes,
        (e) => e.id,
        (e) => e.trackedAt,
      ),
    };
  }
}

/// The entry cards whose entry `ChatCardActions.settleIfSaved` looked for
/// since the chat opened last ([BuddyChatNotifier.open] empties it), of
/// the signed-in user.
final chatEntryLookupsProvider = Provider<Set<String>>((ref) {
  ref.watch(currentUserIdProvider);
  return <String>{};
});
