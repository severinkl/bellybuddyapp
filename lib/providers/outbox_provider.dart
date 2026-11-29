import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../repositories/entry_repository.dart';
import '../repositories/meal_media_repository.dart';
import '../services/outbox/entry_writer.dart';
import '../services/outbox/outbox.dart';
import '../services/outbox/outbox_item.dart';
import '../services/outbox/outbox_runner.dart';
import '../utils/date_format_utils.dart';
import '../utils/wall_clock.dart';
import 'core_providers.dart';
import 'diary_provider.dart';
import 'entries_provider.dart';
import 'ingredient_suggestion_provider.dart';

export '../services/outbox/entry_writer.dart' show WriteResult;

/// Where the outboxes live: `<documents>/outbox`, one directory per user.
/// Tests override it with a temporary directory.
final outboxRootProvider = FutureProvider<Directory>((ref) async {
  final docs = await getApplicationDocumentsDirectory();
  return Directory('${docs.path}/outbox');
}, retry: (_, _) => null);

/// The signed-in user's outbox; null when signed out. One instance per
/// user, so its writes stay in order.
final outboxProvider = FutureProvider<Outbox?>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final root = await ref.watch(outboxRootProvider.future);
  return Outbox(root, userId);
}, retry: (_, _) => null);

/// The signed-in user's queued items, in queue order. Loaded by
/// [PendingOutboxNotifier.refresh], which runs after every write that
/// queued and after every flush (a flush at app start loads it); empty
/// until then and after a sign-out.
class PendingOutboxNotifier extends Notifier<List<OutboxItem>> {
  @override
  List<OutboxItem> build() {
    ref.watch(currentUserIdProvider);
    return const [];
  }

  Future<void> refresh() async {
    final outbox = await ref.read(outboxProvider.future);
    final items = outbox == null ? const <OutboxItem>[] : await outbox.items();
    if (!ref.mounted || outbox?.userId != ref.read(currentUserIdProvider)) {
      return;
    }
    state = items;
  }
}

final pendingOutboxProvider =
    NotifierProvider<PendingOutboxNotifier, List<OutboxItem>>(
      PendingOutboxNotifier.new,
    );

/// The ids of the entries waiting in the outbox.
final pendingEntryIdsProvider = Provider<Set<String>>(
  (ref) => {for (final item in ref.watch(pendingOutboxProvider)) item.id},
);

Future<String> _uploadMealPhoto(
  Ref ref,
  String userId,
  Uint8List bytes,
  String extension,
) => ref
    .read(mealMediaRepositoryProvider)
    .uploadMealImage(userId: userId, fileBytes: bytes, extension: extension);

/// Every entry write goes through it (see [EntryWriter]).
final entryWriterProvider = Provider<EntryWriter>(
  (ref) => EntryWriter(
    repo: ref.watch(entryRepositoryProvider),
    upload: (userId, bytes, ext) => _uploadMealPhoto(ref, userId, bytes, ext),
    userId: ref.watch(currentUserIdProvider),
    outbox: () => ref.read(outboxProvider.future),
    isQueued: (id) => ref.read(pendingEntryIdsProvider).contains(id),
    onQueued: () => ref.read(pendingOutboxProvider.notifier).refresh(),
    requestFlush: () => unawaited(ref.read(outboxRunnerProvider).flush()),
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
    currentUserId: () => ref.read(currentUserIdProvider),
    onChanged: () => ref.read(pendingOutboxProvider.notifier).refresh(),
    onSent: (sent) {
      if (!ref.mounted) return;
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
