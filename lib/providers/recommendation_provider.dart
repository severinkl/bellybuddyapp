import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/recommendation.dart';
import '../repositories/recommendation_repository.dart';
import '../utils/coalesced_runner.dart';
import '../utils/logger.dart';
import 'auth_provider.dart';

class RecommendationNotifier
    extends Notifier<AsyncValue<List<Recommendation>>> {
  static const _log = AppLogger('RecommendationNotifier');

  /// The sets [markAllAsSeen] stamped, by id, with their stamp. A fetch that
  /// started before the server stored the mark still returns them unseen;
  /// they keep the stamp.
  final _seenLocally = <String, DateTime>{};

  /// The loads, coalesced per user.
  final _fetches = CoalescedRunner();

  @override
  AsyncValue<List<Recommendation>> build() {
    _seenLocally.clear();
    return const AsyncValue.loading();
  }

  /// Loads the sets. A failed reload keeps the loaded ones as they are (it
  /// is only logged), so an offline resume blanks neither the open Tipps
  /// nor Entdecken nor Home; only a first load shows the error.
  ///
  /// Coalesced per user: a call while a load runs (a push, a pull to
  /// refresh, a screen opening) makes exactly one more after it and
  /// completes once that one is done. Never throws.
  Future<void> fetchRecommendations() {
    final userId = ref.read(currentUserIdProvider);
    return _fetches.run(key: userId, () => _fetch(userId));
  }

  Future<void> _fetch(String? userId) async {
    // Only flip to loading when we have no cached data. On re-entry / refresh
    // we keep the previous list visible so the PageView doesn't dismount —
    // remounting resets scroll position to initialPage 0 and the "open
    // on newest" anchor loses its target.
    if (!state.hasValue) {
      state = const AsyncValue.loading();
    }
    if (userId == null) {
      _log.debug('fetchRecommendations: no user');
      state = const AsyncValue.data([]);
      return;
    }
    try {
      final sets = await ref
          .read(recommendationRepositoryProvider)
          .fetchByUserId(userId);
      if (ref.isCurrentUser(userId)) state = AsyncValue.data(_keepSeen(sets));
    } catch (e, st) {
      _log.error('fetchRecommendations failed', e, st);
      if (ref.isCurrentUser(userId) && !state.hasValue) {
        state = AsyncValue.error(e, st);
      }
    }
  }

  /// [sets] with the stamps [markAllAsSeen] gave them.
  List<Recommendation> _keepSeen(List<Recommendation> sets) => [
    for (final set in sets)
      switch (_seenLocally[set.id]) {
        final seenAt? when set.seenAt == null => set.copyWith(seenAt: seenAt),
        _ => set,
      },
  ];

  /// Marks the loaded sets seen: here at once, so „Neu" and whatever
  /// follows [unseenTipSetProvider] go as the Tipps open, then on the server
  /// (only these: a set that arrived since stays new). A failed write takes
  /// the stamps back, so the sets show as new again like on the server, and
  /// rethrows.
  Future<void> markAllAsSeen() async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null) return;
    final sets = state.value ?? const <Recommendation>[];
    final ids = [
      for (final set in sets)
        if (set.seenAt == null) set.id,
    ];
    if (ids.isEmpty) return;
    final now = DateTime.now().toUtc();
    for (final id in ids) {
      _seenLocally[id] = now;
    }
    state = AsyncValue.data(_keepSeen(sets));
    try {
      await ref.read(recommendationRepositoryProvider).markSeen(userId, ids);
    } catch (_) {
      if (!ref.mounted) rethrow;
      final ours = [
        for (final id in ids)
          if (_seenLocally[id] == now) id,
      ];
      ours.forEach(_seenLocally.remove);
      final current = state.value;
      if (ref.isCurrentUser(userId) && current != null) {
        state = AsyncValue.data([
          for (final set in current)
            ours.contains(set.id) && set.seenAt == now
                ? set.copyWith(seenAt: null)
                : set,
        ]);
      }
      rethrow;
    }
  }

  Future<void> setRecommendationState({
    required String id,
    required RecommendationState state,
    String? comment,
  }) async {
    final previous = this.state;
    final currentList = previous.value;
    if (currentList == null) return;

    // Optimistic update. When the user transitions off disliked (e.g. to
    // liked), comment is null — the service call below writes that as an
    // explicit null so the server row matches.
    final List<Recommendation> next;
    if (state == RecommendationState.hidden) {
      next = currentList.where((r) => r.id != id).toList();
    } else {
      next = currentList
          .map(
            (r) => r.id == id
                ? r.copyWith(
                    state: state,
                    dislikeComment: comment,
                    ratedAt: DateTime.now().toUtc(),
                  )
                : r,
          )
          .toList();
    }
    this.state = AsyncValue.data(next);

    try {
      await ref
          .read(recommendationRepositoryProvider)
          .updateFeedback(id: id, state: state, dislikeComment: comment);
    } catch (e, st) {
      _log.error('setRecommendationState failed for id=$id', e, st);
      this.state = previous;
      rethrow;
    }
  }

  Future<void> setDislikeComment({required String id, String? comment}) async {
    final previous = state;
    final currentList = previous.value;
    if (currentList == null) return;

    final target = currentList.where((r) => r.id == id).firstOrNull;
    if (target == null) return;
    // Early-return on no-op so repeated debounce firings with an unchanged
    // comment don't fire needless network writes or list rebuilds.
    if (target.dislikeComment == comment) return;

    final next = currentList
        .map(
          (r) => r.id == id
              ? r.copyWith(
                  dislikeComment: comment,
                  ratedAt: DateTime.now().toUtc(),
                )
              : r,
        )
        .toList();
    state = AsyncValue.data(next);

    try {
      await ref
          .read(recommendationRepositoryProvider)
          .updateFeedback(id: id, state: target.state, dislikeComment: comment);
    } catch (e, st) {
      _log.error('setDislikeComment failed for id=$id', e, st);
      state = previous;
      rethrow;
    }
  }
}

final recommendationProvider =
    NotifierProvider<RecommendationNotifier, AsyncValue<List<Recommendation>>>(
      RecommendationNotifier.new,
    );

/// The loaded sets that have tips, newest first: the Tipps' pages. A set
/// without tips (core's fallback, or an admin broadcast whose summary is a
/// link) is skipped as if it weren't there. Without a loaded list: as
/// [recommendationProvider]; a loaded one stays through a refresh. The raw
/// [recommendationProvider] stays for seen-marking, which needs every set.
final tipSetsProvider = Provider<AsyncValue<List<Recommendation>>>((ref) {
  final state = ref.watch(recommendationProvider);
  final sets = state.value;
  if (sets == null) return state;
  return AsyncData([
    for (final set in sets)
      if (set.recommendations.isNotEmpty) set,
  ]);
});

/// The newest loaded tip set with tips: Entdecken's Tipps card. Null
/// while the first load runs, after it failed, or without a set with
/// tips; a loaded one stays through a refresh, loading or failed.
final newestTipSetProvider = Provider<Recommendation?>(
  (ref) => ref.watch(tipSetsProvider).value?.firstOrNull,
);

/// [newestTipSetProvider]'s set while it is unseen: Home's „Neue Tipps"
/// row, the Entdecken dot, the Tipps card's „Neu" and the Buddy's
/// announcement. An older unseen set behind a seen newest one is not new.
final unseenTipSetProvider = Provider<Recommendation?>((ref) {
  final newest = ref.watch(newestTipSetProvider);
  return newest != null && newest.seenAt == null ? newest : null;
});
