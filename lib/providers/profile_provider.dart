import 'dart:async';

import 'package:belly_buddy/repositories/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/constants.dart';
import '../models/user_profile.dart';
import '../providers/core_providers.dart';
import '../repositories/profile_repository.dart';
import '../utils/logger.dart';

/// Profile state notifier
class ProfileNotifier extends Notifier<AsyncValue<UserProfile?>> {
  static const _log = AppLogger('ProfileProvider');

  /// Counts the reads started ([fetchProfile]) and the writes that
  /// supersede them ([completeRegistration], [reset]): a read whose number
  /// is no longer the latest answers too late and changes nothing, so an
  /// older (e.g. the sign-up's empty row) never overwrites a newer one.
  int _fetchGeneration = 0;

  /// The user whose profile the last fetch (or update) loaded; null before
  /// the first one and after [reset]. Tells the state of the signed-in user
  /// apart from one left over from before a sign-in (sign-out's `null`).
  String? get loadedFor => _loadedFor;
  String? _loadedFor;

  /// Only [setWeeklyTips] changes the weekly-tips switch here: a save holding
  /// an older profile keeps the switch as it stands, and so does a fetch that
  /// overlapped a switch (its read may predate the write). Kept for that: the
  /// switch's latest value and its user, the writes still on their way, and
  /// a count of switches.
  ({String userId, bool enabled})? _switched;
  int _switchWrites = 0;
  int _switches = 0;

  @override
  AsyncValue<UserProfile?> build() => const AsyncValue.loading();

  /// Falls back to the auth repository if the reactive provider has no value yet.
  String? _resolveUserId() =>
      ref.read(currentUserIdProvider) ??
      ref.read(authRepositoryProvider).currentUser?.id;

  Future<void> fetchProfile() async {
    final generation = ++_fetchGeneration;
    state = const AsyncValue.loading();
    final overlapping = _switchWrites > 0;
    final switches = _switches;
    try {
      final userId = _resolveUserId();
      _loadedFor = userId;
      if (userId == null) {
        state = const AsyncValue.data(null);
        return;
      }

      final profile = await ref
          .read(profileRepositoryProvider)
          .getProfile(userId);
      if (generation != _fetchGeneration) return;
      final switched = _switched;
      state = AsyncValue.data(
        (overlapping || _switches != switches) && switched?.userId == userId
            ? profile?.copyWith(weeklyTipsEnabled: switched!.enabled)
            : profile,
      );
    } catch (e, st) {
      if (generation != _fetchGeneration) return;
      state = AsyncValue.error(e, st);
    }
  }

  /// Finishes the registration wizard: one upsert of [draft]'s answers, the
  /// health consent (the draft's, else the loaded profile's current one)
  /// with the current policy version, and `registered_at` now, then a
  /// fresh read. Reads started before it change nothing once they answer.
  /// Rethrows on failure, after starting a fresh read.
  Future<void> completeRegistration(UserProfile draft) async {
    _fetchGeneration++;
    try {
      final userId = _resolveUserId();
      if (userId == null) throw Exception('Not authenticated');

      final loaded = _loadedFor == userId ? state.value : null;
      final consentAt =
          draft.healthConsentAt ??
          (loaded?.privacyPolicyVersion == AppConstants.privacyPolicyVersion
              ? loaded?.healthConsentAt
              : null);
      _log.debug('completing the registration of $userId');
      await ref
          .read(profileRepositoryProvider)
          .createProfile(
            userId,
            draft.copyWith(
              healthConsentAt: consentAt,
              privacyPolicyVersion: consentAt == null
                  ? null
                  : AppConstants.privacyPolicyVersion,
              registeredAt: DateTime.now().toUtc(),
            ),
          );
      await fetchProfile();
    } catch (e) {
      _log.error('completeRegistration', e);
      // The reads it superseded no longer answer: read the profile anew.
      unawaited(fetchProfile());
      rethrow;
    }
  }

  Future<void> updateProfile(UserProfile profile) async {
    final previous = state;
    final userId = _resolveUserId();
    if (userId == null) throw Exception('Not authenticated');

    // Optimistic update — revert on failure
    final markers = _loadedFor == userId ? state.value : null;
    _loadedFor = userId;
    state = AsyncValue.data(
      _keepSwitch(
        profile.copyWith(
          userId: userId,
          // Never written by profile updates: kept as loaded when the given
          // profile (e.g. an older copy) lacks them.
          patternsUnlockedAt:
              profile.patternsUnlockedAt ?? markers?.patternsUnlockedAt,
          registeredAt: profile.registeredAt ?? markers?.registeredAt,
          notificationOptInAt:
              profile.notificationOptInAt ?? markers?.notificationOptInAt,
          // Server-only: the loaded value wins over an older copy's.
          paywallPreview: markers?.paywallPreview ?? profile.paywallPreview,
        ),
      ),
    );

    try {
      await ref.read(profileRepositoryProvider).updateProfile(userId, profile);
    } catch (e) {
      state = switch (previous) {
        AsyncData(:final value?) => AsyncValue.data(_keepSwitch(value)),
        _ => previous,
      };
      rethrow;
    }
  }

  /// The loaded profile, if any (for callers holding the notifier).
  UserProfile? get loaded => state.value;

  /// Saves [change] applied to the latest loaded profile (not to one read
  /// earlier), through [updateProfile]; nothing while none is loaded.
  Future<void> updateWith(UserProfile Function(UserProfile) change) async {
    final latest = state.value;
    if (latest == null) return;
    await updateProfile(change(latest));
  }

  /// [profile] with the weekly-tips switch as it stands: the loaded
  /// profile's, else (mid-fetch) the one a switch still writing set.
  UserProfile _keepSwitch(UserProfile profile) {
    final switched = _switched;
    final enabled =
        state.value?.weeklyTipsEnabled ??
        (_switchWrites > 0 && switched?.userId == profile.userId
            ? switched!.enabled
            : null);
    return enabled == null
        ? profile
        : profile.copyWith(weeklyTipsEnabled: enabled);
  }

  /// Stores the user's health-data consent for the current privacy policy
  /// version and applies it to the loaded profile, which lifts the consent
  /// gate. Rethrows on failure so the caller can show an error.
  Future<void> acceptHealthConsent() async {
    final userId = _resolveUserId();
    if (userId == null) throw Exception('Not authenticated');

    _log.debug('recording health consent for $userId');
    final acceptedAt = await ref
        .read(profileRepositoryProvider)
        .acceptHealthConsent(userId);
    final profile = state.value;
    if (profile != null) {
      state = AsyncValue.data(
        profile.copyWith(
          healthConsentAt: acceptedAt,
          privacyPolicyVersion: AppConstants.privacyPolicyVersion,
        ),
      );
    } else {
      await fetchProfile();
    }
  }

  /// Records that the first Muster unlocked (`patterns_unlocked_at`) and
  /// applies it to the loaded profile, if still [userId]'s. Nothing while a
  /// write for [userId] runs already. Rethrows on failure.
  Future<void> markPatternsUnlocked(String userId) async {
    if (!_markingPatterns.add(userId)) return;
    try {
      final at = await ref
          .read(profileRepositoryProvider)
          .markPatternsUnlocked(userId);
      if (_loadedFor != userId) return;
      if (state case AsyncData(
        :final value?,
      ) when value.patternsUnlockedAt == null) {
        state = AsyncValue.data(value.copyWith(patternsUnlockedAt: at));
      }
    } finally {
      _markingPatterns.remove(userId);
    }
  }

  /// The users whose `patterns_unlocked_at` is being written.
  final _markingPatterns = <String>{};

  /// Records that the user answered the notification opt-in
  /// (`notification_opt_in_at`, set once, never cleared) and applies it to
  /// the loaded profile, if still the signed-in user's. Completes with
  /// whether this was the first answer (the server had none yet); false
  /// without a signed-in user or while the loaded profile has one. Calls
  /// while one runs share it. Rethrows on failure.
  Future<bool> markNotificationOptIn() {
    final userId = _resolveUserId();
    if (userId == null) return Future.value(false);
    final loaded = state.value;
    if (loaded?.userId == userId && loaded?.notificationOptInAt != null) {
      return Future.value(false);
    }
    final running = _markingOptIn;
    if (running != null && running.userId == userId) return running.done;
    final done = _writeOptIn(userId);
    _markingOptIn = (userId: userId, done: done);
    return done.whenComplete(() {
      if (_markingOptIn?.done == done) _markingOptIn = null;
    });
  }

  Future<bool> _writeOptIn(String userId) async {
    final marked = await ref
        .read(profileRepositoryProvider)
        .markNotificationOptIn(userId);
    if (!ref.mounted) return marked.first;
    if (state case AsyncData(
      :final value?,
    ) when value.userId == userId && value.notificationOptInAt == null) {
      state = AsyncValue.data(value.copyWith(notificationOptInAt: marked.at));
    }
    return marked.first;
  }

  /// The `notification_opt_in_at` write running, and its user.
  ({String userId, Future<bool> done})? _markingOptIn;

  /// Switches the weekly tips on or off: optimistic, the switch reverted
  /// and rethrown on failure (e.g. a backend without the column). Touches
  /// nothing else: a profile write meanwhile stays.
  Future<void> setWeeklyTips(bool enabled) async {
    final profile = state.value;
    final userId = _resolveUserId();
    if (profile == null || userId == null) {
      throw StateError('setWeeklyTips needs a loaded profile');
    }
    final was = profile.weeklyTipsEnabled;
    _switched = (userId: userId, enabled: enabled);
    _switches++;
    _switchWrites++;
    state = AsyncValue.data(profile.copyWith(weeklyTipsEnabled: enabled));
    try {
      await ref.read(profileRepositoryProvider).setWeeklyTips(userId, enabled);
    } catch (e) {
      if (_switched?.userId == userId) {
        _switched = (userId: userId, enabled: was);
        if (state case AsyncData(:final value?)) {
          state = AsyncValue.data(value.copyWith(weeklyTipsEnabled: was));
        }
      }
      rethrow;
    } finally {
      _switchWrites--;
    }
  }

  void reset() {
    _fetchGeneration++;
    _loadedFor = null;
    _switched = null;
    state = const AsyncValue.data(null);
  }
}

final profileProvider =
    NotifierProvider<ProfileNotifier, AsyncValue<UserProfile?>>(
      ProfileNotifier.new,
    );

/// Whether the weekly tips are on; null while the profile is loading, failed
/// or missing.
final weeklyTipsEnabledProvider = Provider<bool?>(
  (ref) => ref.watch(profileProvider).value?.weeklyTipsEnabled,
);
