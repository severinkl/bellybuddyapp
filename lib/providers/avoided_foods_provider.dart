import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/constants.dart';
import '../models/avoided_food.dart';
import '../models/tolerance_test.dart';
import '../services/avoided_food_service.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import 'auth_provider.dart';
import 'profile_provider.dart';

/// Whether the avoid list is open for the user: signed in, health consent
/// given, and the accepted privacy policy newer than
/// [AppConstants.avoidListAfterPolicy] (the condition the server checks on
/// insert). False while the profile is loading.
final avoidListAvailableProvider = Provider<bool>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return false;
  final profile = ref.watch(profileProvider).value;
  final version = profile?.privacyPolicyVersion;
  return profile?.healthConsentAt != null &&
      version != null &&
      version.compareTo(AppConstants.avoidListAfterPolicy) > 0;
});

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

  bool _same(AvoidedFood f, TestSubject s) =>
      f.subject.kind == s.kind && f.subject.key == s.key;

  /// The list, loading it first (again after a failed load); null when that
  /// fails or the user changed meanwhile.
  Future<List<AvoidedFood>?> _loaded(String userId) async {
    final current = state.value;
    if (current != null) return current;
    if (state.hasError) ref.invalidateSelf();
    try {
      final list = await future;
      return ref.isCurrentUser(userId) ? list : null;
    } catch (e, st) {
      _log.error('loading the list failed', e, st);
      return null;
    }
  }

  /// Adds [s] to the list: in at once, then replaced by the stored row. A
  /// subject already there changes nothing (true). `false` means „not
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
    if (before.any((f) => _same(f, s))) return true;

    state = AsyncData([
      AvoidedFood(
        id: 'local-${_localIds++}',
        subject: s,
        source: source,
        testId: testId,
        createdAt: DateTime.now().toUtc(),
      ),
      ...before,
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
      if (ref.isCurrentUser(userId)) {
        state = AsyncData([
          for (final f in state.value ?? const <AvoidedFood>[])
            if (!_same(f, s)) f,
        ]);
      }
      return false;
    }
  }

  /// Removes the entry: out of the list at once; on failure it is back.
  /// `false` means „not removed" for any reason (unavailable list, unknown
  /// id, failed load or write); same caller rule as [avoid].
  Future<bool> stopAvoiding(String id) async {
    final userId = ref.read(currentUserIdProvider);
    if (userId == null || !ref.read(avoidListAvailableProvider)) {
      _log.debug('stopAvoiding: list unavailable, ignored');
      return false;
    }
    final before = await _loaded(userId);
    if (before == null) return false;
    final index = before.indexWhere((f) => f.id == id);
    if (index < 0) return false;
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
