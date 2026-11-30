import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/constants.dart';
import '../models/avoided_food.dart';
import '../models/tolerance_test.dart';
import '../services/avoided_food_service.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import '../models/user_profile.dart';
import 'auth_provider.dart';
import 'profile_provider.dart';

/// The signed-in user's profile as last loaded: a reload (which starts as a
/// plain [AsyncLoading], without the value) keeps the previous one, so the
/// avoid list does not flip away and back on every profile fetch. Null
/// until a profile loaded for the current user.
class _KeptProfileNotifier extends Notifier<UserProfile?> {
  @override
  UserProfile? build() {
    ref.watch(currentUserIdProvider);
    ref.listen<AsyncValue<UserProfile?>>(profileProvider, (_, next) {
      if (next case AsyncData(:final value)) state = value;
    });
    return switch (ref.read(profileProvider)) {
      AsyncData(:final value) => value,
      _ => null,
    };
  }
}

final _keptProfileProvider =
    NotifierProvider<_KeptProfileNotifier, UserProfile?>(
      _KeptProfileNotifier.new,
    );

/// Whether the avoid list is open for the user: signed in, health consent
/// given, and the accepted privacy policy newer than
/// [AppConstants.avoidListAfterPolicy] (the condition the server checks on
/// insert). False until the profile loaded; a reload keeps the answer.
final avoidListAvailableProvider = Provider<bool>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return false;
  final profile = ref.watch(_keptProfileProvider);
  final version = profile?.privacyPolicyVersion;
  return profile?.healthConsentAt != null &&
      version != null &&
      version.compareTo(AppConstants.avoidListAfterPolicy) > 0;
});

/// Whether [state] is the loaded list: a value and no error (a failed load
/// keeps an earlier placeholder value, which is no list).
bool avoidListLoaded(AsyncValue<List<AvoidedFood>> state) =>
    state.hasValue && !state.hasError && !state.isLoading;

class AvoidedFoodsNotifier extends AsyncNotifier<List<AvoidedFood>> {
  static const _log = AppLogger('AvoidedFoods');

  int _localIds = 0;

  @override
  Future<List<AvoidedFood>> build() async {
    final userId = ref.watch(currentUserIdProvider);
    if (userId == null || !ref.watch(avoidListAvailableProvider)) {
      return const [];
    }
    final rows = await ref.read(avoidedFoodServiceProvider).fetch(userId);
    return [for (final r in rows) AvoidedFood.fromRow(r)];
  }

  bool _same(AvoidedFood f, TestSubject s) => f.subject.sameAs(s);

  /// The list, loading it first (again after a failed load: its error may
  /// still hold an earlier placeholder value); null when that fails or the
  /// user changed meanwhile.
  Future<List<AvoidedFood>?> _loaded(String userId) async {
    if (state.hasError) ref.invalidateSelf();
    final current = state.hasError ? null : state.value;
    if (current != null && !state.isLoading) return current;
    try {
      final list = await future;
      return ref.isCurrentUser(userId) ? list : null;
    } catch (e, st) {
      _log.error('loading the list failed', e, st);
      return null;
    }
  }

  /// Adds [s] to the list: in at once ([AvoidedFood.isPending]), then
  /// replaced by the stored row. Always asks the server (its upsert ignores
  /// duplicates), so a list that is stale here (removed on another device)
  /// never swallows it; one already stored is taken from the server. `false` means „not
  /// written" for any reason: the list is unavailable (profile still
  /// loading, old policy, no consent; a no-op), the load failed, or the
  /// write failed (the list is as before). Callers gate their UI on
  /// [avoidListAvailableProvider] and show ErrorCopy on `false` only when
  /// it is available.
  Future<bool> avoid(
    TestSubject s, {
    AvoidSource source = AvoidSource.manual,
    String? testId,
  }) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null || !ref.read(avoidListAvailableProvider)) {
      _log.debug('avoid: list unavailable, ignored');
      return false;
    }
    final before = await _loaded(userId);
    if (before == null) return false;

    state = AsyncData([
      AvoidedFood(
        id: '${AvoidedFood.pendingIdPrefix}${_localIds++}',
        subject: s,
        source: source,
        testId: testId,
        createdAt: DateTime.now().toUtc(),
      ),
      for (final f in before)
        if (!_same(f, s)) f,
    ]);
    try {
      final service = ref.read(avoidedFoodServiceProvider);
      final row = await service.add(
        userId: userId,
        subject: s,
        source: source,
        testId: testId,
      );
      if (!ref.isCurrentUser(userId)) return false;
      if (row == null) {
        // Avoided already on the server (another device): take its row.
        final rows = await service.fetch(userId);
        if (!ref.isCurrentUser(userId)) return false;
        state = AsyncData([for (final r in rows) AvoidedFood.fromRow(r)]);
      } else {
        final stored = AvoidedFood.fromRow(row);
        state = AsyncData([
          for (final f in state.value ?? const <AvoidedFood>[])
            _same(f, s) ? stored : f,
        ]);
      }
      return true;
    } catch (e, st) {
      _log.error('avoid failed', e, st);
      if (ref.isCurrentUser(userId)) state = AsyncData(before);
      return false;
    }
  }

  /// Removes the entry: out of the list at once; on failure it is back.
  /// `false` means „not removed" for any reason (unavailable list, unknown
  /// id, an entry not stored yet ([AvoidedFood.isPending]: no server id),
  /// failed load or write); same caller rule as [avoid].
  Future<bool> stopAvoiding(String id) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null || !ref.read(avoidListAvailableProvider)) {
      _log.debug('stopAvoiding: list unavailable, ignored');
      return false;
    }
    final before = await _loaded(userId);
    if (before == null) return false;
    final index = before.indexWhere((f) => f.id == id);
    if (index < 0 || before[index].isPending) return false;
    final removed = before[index];

    state = AsyncData([
      for (final f in before)
        if (f.id != id) f,
    ]);
    try {
      await ref.read(avoidedFoodServiceProvider).delete(id);
      return true;
    } catch (e, st) {
      _log.error('stopAvoiding failed', e, st);
      if (ref.isCurrentUser(userId)) {
        final rest = state.value ?? const <AvoidedFood>[];
        final at = index.clamp(0, rest.length);
        state = AsyncData([...rest.take(at), removed, ...rest.skip(at)]);
      }
      return false;
    }
  }
}

/// No automatic retry (as the alternative choices): a failed load stays an
/// error until a call loads it again.
final avoidedFoodsProvider =
    AsyncNotifierProvider<AvoidedFoodsNotifier, List<AvoidedFood>>(
      AvoidedFoodsNotifier.new,
      retry: noRetry,
    );
