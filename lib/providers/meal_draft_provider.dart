import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/outbox/meal_draft.dart';
import '../utils/logger.dart';
import 'auth_provider.dart';
import 'meal_tracker_provider.dart';
import 'outbox_provider.dart';

/// The signed-in user's meal draft store; null when signed out (or without
/// an outbox root, as in widget tests).
final mealDraftStoreProvider = FutureProvider<MealDraftStore?>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final root = await ref.watch(outboxRootProvider.future);
  return root == null ? null : MealDraftStore(root, userId);
}, retry: (_, _) => null);

/// The signed-in user's one meal draft, as the tracker restores it (never
/// analysed again on its own); null: none.
class MealDraftNotifier extends AsyncNotifier<MealTrackerState?> {
  static const _log = AppLogger('MealDraft');

  @override
  Future<MealTrackerState?> build() async {
    final store = await ref.watch(mealDraftStoreProvider.future);
    return store?.load();
  }

  /// Whether a draft can be kept here (a store on the device).
  Future<bool> get available async =>
      await ref.read(mealDraftStoreProvider.future) != null;

  /// Keeps [meal] as the draft, replacing the one before. False when it
  /// could not be kept (no store, a disk failure).
  Future<bool> keep(MealTrackerState meal) async {
    try {
      final store = await ref.read(mealDraftStoreProvider.future);
      if (store == null) return false;
      await store.save(meal);
      final kept = await store.load();
      if (ref.mounted) state = AsyncData(kept);
      return kept != null;
    } catch (e) {
      _log.warn('keeping the draft failed (${e.runtimeType})');
      return false;
    }
  }

  /// Removes the draft (saved as a meal, or thrown away).
  Future<void> discard() async {
    try {
      final store = await ref.read(mealDraftStoreProvider.future);
      await store?.clear();
      if (ref.mounted) state = const AsyncData(null);
    } catch (e) {
      _log.warn('removing the draft failed (${e.runtimeType})');
    }
  }
}

final mealDraftProvider =
    AsyncNotifierProvider<MealDraftNotifier, MealTrackerState?>(
      MealDraftNotifier.new,
    );
