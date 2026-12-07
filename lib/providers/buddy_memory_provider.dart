import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat/buddy_memory.dart';
import '../services/buddy_chat_service.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import 'auth_provider.dart';
import 'buddy_chat_provider.dart';

/// What the Belly Buddy remembers about the user, newest first. Loaded from
/// the server each time the memory page opens (the provider lives only
/// while it is watched). Deleting is optimistic: the fact leaves the list
/// at once and comes back, with the error thrown, when the call fails.
class BuddyMemoryNotifier extends AsyncNotifier<List<BuddyMemory>> {
  static const _log = AppLogger('BuddyMemory');

  BuddyChatService get _service => ref.read(buddyChatServiceProvider);

  @override
  Future<List<BuddyMemory>> build() {
    ref.watch(currentUserIdProvider);
    return _service.memories();
  }

  /// Loads the list again (the error state's „Nochmal“).
  Future<void> reload() async {
    state = const AsyncLoading<List<BuddyMemory>>();
    state = await AsyncValue.guard(_service.memories);
  }

  /// Makes the Buddy forget the fact [id]. Throws when the call fails (the
  /// fact is back on the list then).
  Future<void> delete(String id) async {
    final before = state.value;
    if (before == null) return;
    final index = before.indexWhere((m) => m.id == id);
    if (index < 0) return;
    final chat = ref.read(buddyChatProvider.notifier);
    state = AsyncData([
      for (final m in before)
        if (m.id != id) m,
    ]);
    try {
      await _service.deleteMemory(id);
    } catch (e) {
      _log.warn('delete failed (${e.runtimeType})');
      if (ref.mounted) {
        final now = state.value ?? const <BuddyMemory>[];
        if (!now.any((m) => m.id == id)) {
          state = AsyncData(
            [...now]..insert(index.clamp(0, now.length), before[index]),
          );
        }
      }
      rethrow;
    }
    // No „Gemerkt“ line with an undo stays for a fact that is gone.
    chat.dropRemembered({id});
  }

  /// Makes the Buddy forget everything. Throws like [delete].
  Future<void> deleteAll() async {
    final before = state.value;
    if (before == null || before.isEmpty) return;
    final chat = ref.read(buddyChatProvider.notifier);
    state = const AsyncData(<BuddyMemory>[]);
    try {
      await _service.deleteAllMemories();
    } catch (e) {
      _log.warn('delete all failed (${e.runtimeType})');
      if (ref.mounted) state = AsyncData(before);
      rethrow;
    }
    chat.dropRemembered(null);
  }
}

final buddyMemoryProvider =
    AsyncNotifierProvider.autoDispose<BuddyMemoryNotifier, List<BuddyMemory>>(
      BuddyMemoryNotifier.new,
      // A failed load is the page's error with its own „Nochmal“.
      retry: noRetry,
    );
