import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/diary_entry.dart';
import '../providers/core_providers.dart';
import 'drink_tracker_provider.dart';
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
/// fails, the outbox's writes for the day still show, on their own.
class DiaryEntriesNotifier extends AsyncNotifier<List<DiaryEntry>> {
  DiaryEntriesNotifier(this.date);

  final DateTime date;

  /// The day as fetched last by this build; null while it fetches.
  EntryQueryResult? _server;

  @override
  Future<List<DiaryEntry>> build() async {
    _server = null;
    ref.listen(pendingOutboxProvider, (previous, next) {
      if ((previous?.isEmpty ?? true) && next.isEmpty) return;
      final server = _server;
      if (server != null) state = AsyncData(_entries(server));
    });
    ref.listen(outboxSentProvider, (_, sent) {
      final server = _server;
      if (server == null) return;
      _server = mergePending(server, sent, date, drinkNames: _drinkNames(sent));
      state = AsyncData(_entries(_server!));
    });
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return [];

    try {
      final result = await ref
          .read(entryRepositoryProvider)
          .fetchForDate(userId: userId, date: date);
      if (!ref.mounted) return const [];
      _server = result;
      return _entries(result);
    } catch (e, st) {
      _log.error('failed to load diary entries for $date', e, st);
      // The outbox's writes for the day show without the server's (a pull
      // fetches again); with none the load fails.
      if (!ref.mounted) rethrow;
      final pending = _entries(EntryQueryResult.empty);
      if (pending.isEmpty) rethrow;
      _server = EntryQueryResult.empty;
      return pending;
    }
  }

  List<DiaryEntry> _entries(EntryQueryResult server) {
    final pending = ref.read(pendingOutboxProvider);
    return DiaryHelpers.buildEntries(
      mergePending(server, pending, date, drinkNames: _drinkNames(pending)),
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
