import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/diary_entry.dart';
import '../providers/core_providers.dart';
import 'drink_tracker_provider.dart';
import 'entries_provider.dart'
    show
        EntriesRevision,
        EntriesTouch,
        entriesRevisionProvider,
        hiddenEntryIdsProvider;
import 'outbox_provider.dart';
import '../repositories/entry_repository.dart';
import '../services/entry_query_service.dart';
import '../services/outbox/outbox_item.dart';
import '../services/outbox/pending_merge.dart';
import '../utils/diary_helpers.dart';
import '../utils/logger.dart';

export '../models/diary_entry.dart';

const _log = AppLogger('DiaryProvider');

/// Selected date for the diary view
class _DiaryDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  void set(DateTime date) {
    if (state == date) return;
    state = date;
  }
}

final diaryDateProvider = NotifierProvider<_DiaryDateNotifier, DateTime>(
  _DiaryDateNotifier.new,
);

/// The entries of one local day [date] for the diary, newest first: the
/// server's, with the writes waiting in the outbox ([mergePending]). A
/// change of the outbox merges them again without fetching the day again;
/// invalidated, it fetches it again. What the outbox sent
/// ([outboxSentProvider]) is folded into the day as fetched, so it stays
/// in view until the next fetch brings it from the server. When the fetch
/// fails, the outbox's writes for the day still show, on their own, with
/// [loadFailed] set (the diary says the day could not be loaded); with none
/// the load fails. An entry write ([entriesRevisionProvider]: a tracker's
/// log, an undo, a diary edit) that concerns the day (dated on it, or of an
/// entry it shows: [EntriesRevision.touched]) fetches the day again, so no
/// writer has to invalidate it by hand. While that fetch runs the day stays
/// in view; when it fails (offline) the day stays as fetched before.
class DiaryEntriesNotifier extends AsyncNotifier<List<DiaryEntry>> {
  DiaryEntriesNotifier(this.date);

  final DateTime date;

  /// Counts fetches (builds and refetches); only the latest one publishes
  /// its result. (`ref.mounted` alone is no guard: the notifier keeps its
  /// ref through a rebuild.)
  int _fetch = 0;

  /// The day as fetched last by this build; null while it fetches.
  EntryQueryResult? _server;

  /// The fetch's failure while only the outbox's writes show.
  ({Object error, StackTrace stack})? _failure;

  /// The day's fetch failed: the entries shown are only those waiting in
  /// the outbox.
  bool get loadFailed => _failure != null;

  @override
  Future<List<DiaryEntry>> build() async {
    final fetch = ++_fetch;
    _server = null;
    _failure = null;
    ref.listen(entriesRevisionProvider, (_, _) {
      if (_concerns(ref.read(entriesRevisionProvider.notifier).touched)) {
        unawaited(_refetch());
      }
    });
    ref.listen(pendingOutboxProvider, (previous, next) {
      if ((previous?.isEmpty ?? true) && next.isEmpty) return;
      final server = _server;
      if (server != null) _publish(server);
    });
    ref.listen(outboxSentProvider, (_, sent) {
      final server = _server;
      if (server == null) return;
      _server = mergePending(server, sent, date, drinkNames: _drinkNames(sent));
      _publish(_server!);
    });
    ref.listen(hiddenEntryIdsProvider, (_, _) {
      final server = _server;
      if (server != null) _publish(server);
    });
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return [];

    try {
      final result = await ref
          .read(entryRepositoryProvider)
          .fetchForDate(userId: userId, date: date);
      if (!_isLatest(fetch)) return const [];
      _server = result;
      return _entries(result);
    } catch (e, st) {
      _log.error('failed to load diary entries for $date', e, st);
      // The outbox's writes for the day show without the server's (a pull
      // fetches again); with none the load fails.
      if (!_isLatest(fetch)) rethrow;
      final pending = _entries(EntryQueryResult.empty);
      if (pending.isEmpty) rethrow;
      _server = EntryQueryResult.empty;
      _failure = (error: e, stack: st);
      return pending;
    }
  }

  bool _isLatest(int fetch) => ref.mounted && fetch == _fetch;

  /// Whether a write that [touched] these entries and days concerns this
  /// day: null (not known) always does.
  bool _concerns(EntriesTouch? touched) {
    if (touched == null) return true;
    final day = DateTime(date.year, date.month, date.day);
    if (touched.days.contains(day)) return true;
    final shown = state.value ?? const [];
    return (_server?.containsAny(touched.ids) ?? false) ||
        shown.any((e) => touched.ids.contains(e.id));
  }

  /// Fetches the day again after a write, keeping it in view meanwhile.
  /// A failure keeps the day as fetched before. Before the first fetch is
  /// in, the build starts over.
  Future<void> _refetch() async {
    final server = _server;
    if (server == null) return ref.invalidateSelf();
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final fetch = ++_fetch;
    try {
      final result = await ref
          .read(entryRepositoryProvider)
          .fetchForDate(userId: userId, date: date);
      if (!_isLatest(fetch)) return;
      _server = result;
      _failure = null;
      _publish(result);
    } catch (e) {
      // The day stays as fetched before (with the outbox's writes); the
      // next write, pull or visit fetches again.
      _log.warn('failed to refetch diary entries for $date: $e');
    }
  }

  /// Shows [server]'s entries with the outbox's; after a failed fetch with
  /// none left to show, the failure.
  void _publish(EntryQueryResult server) {
    final entries = _entries(server);
    final failure = _failure;
    state = failure != null && entries.isEmpty
        ? AsyncError(failure.error, failure.stack)
        : AsyncData(entries);
  }

  List<DiaryEntry> _entries(EntryQueryResult server) {
    final pending = ref.read(pendingOutboxProvider);
    return DiaryHelpers.buildEntries(
      mergePending(
        server,
        pending,
        date,
        drinkNames: _drinkNames(pending),
      ).without(ref.read(hiddenEntryIdsProvider)),
    );
  }

  /// Drink id → name, looked up only when [items] hold a drink.
  Map<String, String> _drinkNames(List<OutboxItem> items) =>
      items.any((i) => i.type == DiaryEntryType.drink)
      ? {for (final d in ref.read(drinkTrackerProvider).allDrinks) d.id: d.name}
      : const {};
}

final diaryEntriesProvider =
    AsyncNotifierProvider.family<
      DiaryEntriesNotifier,
      List<DiaryEntry>,
      DateTime
    >(DiaryEntriesNotifier.new);
