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

  /// What the server holds as far as the app knows, in its order.
  List<BuddyMemory> _server = const [];

  /// The facts whose single delete is in flight.
  final _removing = <String>{};

  /// „Alles löschen“ is in flight.
  bool _clearing = false;

  /// What the page shows: the server's list minus what is being removed,
  /// so a failure puts a fact back in its place and a call that ends
  /// after another never restores a stale snapshot.
  List<BuddyMemory> get _visible => _clearing
      ? const []
      : [
          for (final m in _server)
            if (!_removing.contains(m.id)) m,
        ];

  void _publish() {
    if (ref.mounted) state = AsyncData(_visible);
  }

  Future<List<BuddyMemory>> _load() async {
    final loaded = await _service.memories();
    _server = loaded;
    _removing.clear();
    _clearing = false;
    return _visible;
  }

  @override
  Future<List<BuddyMemory>> build() {
    ref.watch(currentUserIdProvider);
    _server = const [];
    _removing.clear();
    _clearing = false;
    return _load();
  }

  /// Loads the list again (the error state's „Nochmal“).
  Future<void> reload() async {
    state = const AsyncLoading<List<BuddyMemory>>();
    final loaded = await AsyncValue.guard(_load);
    // The page closed meanwhile: nobody to show it to.
    if (ref.mounted) state = loaded;
  }

  /// Makes the Buddy forget the fact [id]. Throws when the call fails and
  /// the fact is still there (it is back on the list then).
  Future<void> delete(String id) async {
    if (state.value == null ||
        _clearing ||
        _removing.contains(id) ||
        !_server.any((m) => m.id == id)) {
      return;
    }
    final chat = ref.read(buddyChatProvider.notifier);
    _removing.add(id);
    _publish();
    try {
      await _service.deleteMemory(id);
    } catch (e) {
      _log.warn('delete failed (${e.runtimeType})');
      _removing.remove(id);
      final stillThere = _server.any((m) => m.id == id);
      _publish();
      // A fact that „Alles löschen“ took meanwhile is gone: nothing failed.
      if (stillThere) rethrow;
      return;
    }
    _server = [
      for (final m in _server)
        if (m.id != id) m,
    ];
    _removing.remove(id);
    _publish();
    // No „Gemerkt“ line with an undo stays for a fact that is gone.
    chat.dropRemembered({id});
  }

  /// Makes the Buddy forget everything. Throws like [delete]; a failure
  /// brings back what the server still has, less the single deletes that
  /// went through meanwhile.
  Future<void> deleteAll() async {
    if (state.value == null || _clearing || _visible.isEmpty) return;
    final chat = ref.read(buddyChatProvider.notifier);
    _clearing = true;
    _publish();
    try {
      await _service.deleteAllMemories();
    } catch (e) {
      _log.warn('delete all failed (${e.runtimeType})');
      _clearing = false;
      _publish();
      rethrow;
    }
    _server = const [];
    _clearing = false;
    _publish();
    chat.dropRemembered(null);
  }
}

final buddyMemoryProvider =
    AsyncNotifierProvider.autoDispose<BuddyMemoryNotifier, List<BuddyMemory>>(
      BuddyMemoryNotifier.new,
      // A failed load is the page's error with its own „Nochmal“.
      retry: noRetry,
    );
