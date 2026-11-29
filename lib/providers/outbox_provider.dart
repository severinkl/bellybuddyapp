import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../repositories/entry_repository.dart';
import '../repositories/meal_media_repository.dart';
import '../services/outbox/entry_writer.dart';
import '../services/outbox/outbox.dart';
import '../services/outbox/outbox_item.dart';
import '../services/outbox/outbox_runner.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import '../utils/wall_clock.dart';
import 'core_providers.dart';
import 'diary_provider.dart';
import 'entries_provider.dart';
import 'ingredient_suggestion_provider.dart';

export '../services/outbox/entry_writer.dart' show WriteResult;

/// Finds the outboxes' root: `<documents>/outbox`. Tests set it (see
/// `test/flutter_test_config.dart`) to find none, as the documents
/// directory never answers inside a widget test; a test of the outbox
/// overrides [outboxRootProvider] with a temporary directory.
@visibleForTesting
Future<Directory?> Function() resolveOutboxRoot = () async {
  final docs = await getApplicationDocumentsDirectory();
  return Directory('${docs.path}/outbox');
};

/// Where the outboxes live, one directory per user; null: none (tests).
final outboxRootProvider = FutureProvider<Directory?>(
  (ref) => resolveOutboxRoot(),
  retry: (_, _) => null,
);

/// The signed-in user's outbox; null when signed out (or without a root).
/// One instance per user ([Outbox.forUser], also across a sign-out and
/// back in), so its writes stay in order.
final outboxProvider = FutureProvider<Outbox?>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final root = await ref.watch(outboxRootProvider.future);
  return root == null ? null : Outbox.forUser(root, userId);
}, retry: (_, _) => null);

/// The signed-in user's queued items, in queue order. Read from the device
/// once per user as it is created ([ready]), and again by [refresh] after
/// every write that queued and every flush; empty when signed out. A refresh that reads the
/// same items again notifies no one.
class PendingOutboxNotifier extends Notifier<List<OutboxItem>> {
  static const _log = AppLogger('PendingOutbox');

  Future<void> _ready = Future.value();

  /// Completes once this user's queued items were read from the device;
  /// a write awaits it before it decides whether the entry is queued.
  Future<void> get ready => _ready;

  @override
  List<OutboxItem> build() {
    ref.watch(currentUserIdProvider);
    _ready = refresh();
    return const [];
  }

  Future<void> refresh() async {
    try {
      final outbox = await ref.read(outboxProvider.future);
      final items = outbox == null
          ? const <OutboxItem>[]
          : await outbox.items();
      if (!ref.mounted || outbox?.userId != ref.read(currentUserIdProvider)) {
        return;
      }
      state = items;
    } catch (e) {
      // No content in the log: only the kind of failure.
      _log.warn('queued items unreadable (${e.runtimeType})');
    }
  }

  @override
  bool updateShouldNotify(List<OutboxItem> previous, List<OutboxItem> next) =>
      !identical(previous, next) && _encode(previous) != _encode(next);

  /// The queue as it is stored; a handful of items, so cheap to compare.
  static String _encode(List<OutboxItem> items) =>
      jsonEncode([for (final i in items) i.toJson()]);
}

final pendingOutboxProvider =
    NotifierProvider<PendingOutboxNotifier, List<OutboxItem>>(
      PendingOutboxNotifier.new,
    );

/// The writes the outbox sent last (one pass), announced before they
/// leave [pendingOutboxProvider]: what shows the day's entries folds them
/// into its server copy, so a sent entry stays in view until the day is
/// fetched again.
class OutboxSentNotifier extends Notifier<List<OutboxItem>> {
  @override
  List<OutboxItem> build() => const [];

  void announce(List<OutboxItem> sent) => state = List.unmodifiable(sent);
}

final outboxSentProvider =
    NotifierProvider<OutboxSentNotifier, List<OutboxItem>>(
      OutboxSentNotifier.new,
    );

/// The ids of the entries waiting in the outbox; notifies only when they
/// change (not when a queued item only changes its fields).
class _PendingEntryIds extends Notifier<Set<String>> {
  @override
  Set<String> build() => {
    for (final item in ref.watch(pendingOutboxProvider)) item.id,
  };

  @override
  bool updateShouldNotify(Set<String> previous, Set<String> next) =>
      !setEquals(previous, next);
}

final pendingEntryIdsProvider = NotifierProvider<_PendingEntryIds, Set<String>>(
  _PendingEntryIds.new,
);

Future<String> _uploadMealPhoto(
  Ref ref,
  String userId,
  Uint8List bytes,
  String extension,
) => ref
    .read(mealMediaRepositoryProvider)
    .uploadMealImage(userId: userId, fileBytes: bytes, extension: extension);

const _log = AppLogger('OutboxProvider');

Future<void> _refreshPending(Ref ref) async {
  if (ref.mounted) await ref.read(pendingOutboxProvider.notifier).refresh();
}

/// Sends the outbox in the background ([OutboxRunner.flush]); a failure is
/// logged by its kind only. Nothing once [ref] is gone (the next trigger
/// sends it).
void flushOutboxInBackground(Ref ref) {
  if (!ref.mounted) return;
  unawaited(
    ref
        .read(outboxRunnerProvider)
        .flush()
        .catchError((Object e) => _log.warn('flush failed (${e.runtimeType})')),
  );
}

/// Every entry write goes through it (see [EntryWriter]).
final entryWriterProvider = Provider<EntryWriter>(
  (ref) => EntryWriter(
    repo: ref.watch(entryRepositoryProvider),
    upload: (userId, bytes, ext) => _uploadMealPhoto(ref, userId, bytes, ext),
    userId: ref.watch(currentUserIdProvider),
    outbox: () => ref.read(outboxProvider.future),
    isQueued: (id) async {
      await ref.read(pendingOutboxProvider.notifier).ready;
      return ref.mounted && ref.read(pendingEntryIdsProvider).contains(id);
    },
    onQueued: () => _refreshPending(ref),
    requestFlush: () => flushOutboxInBackground(ref),
  ),
);

/// Sends the outbox. After a flush that sent something, everything showing
/// entries catches up: the entries' revision and the loaded day (as after
/// any write), the diary days and, for meals, the ingredient suggestions.
final outboxRunnerProvider = Provider<OutboxRunner>(
  (ref) => OutboxRunner(
    repo: ref.watch(entryRepositoryProvider),
    upload: (userId, bytes, ext) => _uploadMealPhoto(ref, userId, bytes, ext),
    outbox: () => ref.read(outboxProvider.future),
    // Gone (signed out, the app closed): another user's or none; the pass
    // stops.
    currentUserId: () => ref.mounted ? ref.read(currentUserIdProvider) : null,
    onChanged: () => _refreshPending(ref),
    onSent: (sent) {
      if (!ref.mounted) return;
      ref.read(outboxSentProvider.notifier).announce(sent);
      ref.read(entriesProvider.notifier).announceReplayed();
      _invalidateDiaryDays(ref, sent);
      if (sent.any((i) => i.type == DiaryEntryType.meal)) {
        refreshIngredientSuggestionsAfterMeal(ref);
      }
    },
  ),
);

/// Invalidates the diary days [sent] touched: an insert's `tracked_at`
/// day (wall clock); an edit or delete may have moved or left any day, so
/// then all of them.
void _invalidateDiaryDays(Ref ref, List<OutboxItem> sent) {
  final days = <DateTime>{};
  for (final item in sent) {
    final trackedAt = item.row['tracked_at'];
    if (item.op != OutboxOp.upsert || trackedAt is! String) {
      ref.invalidate(diaryEntriesProvider);
      return;
    }
    days.add(startOfDay(wallClockFromWire(trackedAt)));
  }
  for (final day in days) {
    ref.invalidate(diaryEntriesProvider(day));
  }
}
