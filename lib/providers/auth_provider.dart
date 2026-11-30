import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../repositories/auth_repository.dart';
import '../repositories/notification_repository.dart';
import '../services/outbox/outbox.dart';
import '../services/share_secrets_store.dart';
import '../utils/logger.dart';
import 'outbox_provider.dart' show outboxRootProvider;
import 'plus_provider.dart';

/// Stream of auth state changes
final authStateProvider = StreamProvider<AuthState>((ref) {
  return ref.watch(authRepositoryProvider).onAuthStateChange;
});

/// Current user (nullable) — reactive via authStateProvider
final currentUserProvider = Provider<User?>((ref) {
  final authState = ref.watch(authStateProvider);
  return authState.whenOrNull(data: (state) => state.session?.user) ??
      ref.read(authRepositoryProvider).currentUser;
});

/// Current user ID (nullable) — reactive, derived from currentUserProvider
final currentUserIdProvider = Provider<String?>((ref) {
  return ref.watch(currentUserProvider)?.id;
});

extension CurrentUserRef on Ref {
  /// Whether [userId] is still the signed-in user (null: still signed out),
  /// after an await, and the provider still there: what was fetched for a
  /// previous user lands nowhere.
  bool isCurrentUser(String? userId) =>
      mounted && read(currentUserIdProvider) == userId;
}

/// Whether user is authenticated — reactive
final isAuthenticatedProvider = Provider<bool>((ref) {
  final authState = ref.watch(authStateProvider);
  return authState.when(
    data: (state) => state.session != null,
    loading: () => ref.read(authRepositoryProvider).isAuthenticated,
    error: (_, stackTrace) => false,
  );
});

/// Whether the session ended without the user asking (the server ended it,
/// e.g. while the app was in the background): the sign-in screen then says
/// so ([ErrorCopy.signedOut]). A sign-out or deletion through [AuthNotifier]
/// says nothing ([expectSignOut]). False again once the user signs in or
/// the message is dismissed.
class SignedOutByServerNotifier extends Notifier<bool> {
  /// The next sign-out was asked for; kept until the next sign-in.
  bool _expected = false;

  @override
  bool build() {
    ref.listen(authStateProvider, (_, next) {
      switch (next.value?.event) {
        case AuthChangeEvent.signedOut:
          state = !_expected;
        case AuthChangeEvent.signedIn:
          _expected = false;
          state = false;
        default:
      }
    });
    return false;
  }

  /// The user signs out (or deletes the account) now: no message.
  void expectSignOut() => _expected = true;

  /// The asked-for sign-out did not happen (still signed in).
  void cancelExpectedSignOut() => _expected = false;

  void dismiss() => state = false;
}

final signedOutByServerProvider =
    NotifierProvider<SignedOutByServerNotifier, bool>(
      SignedOutByServerNotifier.new,
    );

/// Centralized auth operations — screens call this instead of AuthService
class AuthNotifier extends Notifier<AsyncValue<void>> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  static const _log = AppLogger('AuthNotifier');

  /// Forgets this device's share links and codes of [userId], after a
  /// sign-out or deletion that succeeded. Best effort: a failure is logged
  /// and never turns the success into a failure.
  Future<void> _clearShareSecrets(String? userId) async {
    if (userId == null) return;
    try {
      await ref.read(shareSecretsStoreProvider).clearFor(userId);
    } catch (e, st) {
      _log.error('clearing share secrets failed', e, st);
    }
  }

  /// Wipes [userId]'s outbox and meal draft on this device after a
  /// successful deletion (a sign-out keeps them for the same user's return).
  /// Best effort, like [_clearShareSecrets].
  Future<void> _clearOutbox(String? userId) async {
    if (userId == null) return;
    try {
      final root = await ref.read(outboxRootProvider.future);
      if (root != null) await Outbox.forUser(root, userId).clear();
    } catch (e) {
      _log.warn('clearing the outbox failed (${e.runtimeType})');
    }
  }

  /// Signs out (or deletes) through [action], announced first so the
  /// sign-in screen shows no message ([signedOutByServerProvider]).
  Future<void> _deliberately(Future<void> Function() action) async {
    final notice = ref.read(signedOutByServerProvider.notifier)
      ..expectSignOut();
    try {
      await action();
    } catch (_) {
      if (_repo.currentUser != null) notice.cancelExpectedSignOut();
      rethrow;
    }
  }

  /// Logs the purchases SDK out after a successful deletion (R18). Never
  /// built in this run → the SDK was never configured, nothing to do.
  Future<void> _forgetPurchases() async {
    if (!ref.read(plusProvider.exists)) return;
    await ref.read(plusProvider.notifier).forgetDevice();
  }

  /// At most this long the sign-out waits for this device's push token to
  /// go ([_clearPushToken]).
  static const tokenClearTimeout = Duration(seconds: 5);

  /// Removes this device's push token while still signed in (it needs the
  /// session), for [tokenClearTimeout] at most: a dead network never holds
  /// „Abmelden" back longer. Never throws.
  Future<void> _clearPushToken() async {
    try {
      await ref
          .read(notificationRepositoryProvider)
          .clearToken()
          .timeout(tokenClearTimeout);
    } catch (e) {
      _log.error('removing the push token failed', e);
    }
  }

  @override
  AsyncValue<void> build() => const AsyncValue.data(null);

  Future<AuthResponse> signInWithEmail(String email, String password) async {
    state = const AsyncValue.loading();
    try {
      final response = await _repo.signInWithEmail(email, password);
      state = const AsyncValue.data(null);
      return response;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<AuthResponse> signUpWithEmail(String email, String password) async {
    state = const AsyncValue.loading();
    try {
      final response = await _repo.signUpWithEmail(email, password);
      state = const AsyncValue.data(null);
      return response;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<AuthResponse> signInWithGoogle() async {
    state = const AsyncValue.loading();
    try {
      final response = await _repo.signInWithGoogle();
      state = const AsyncValue.data(null);
      return response;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<AuthResponse> signInWithApple() async {
    state = const AsyncValue.loading();
    try {
      final response = await _repo.signInWithApple();
      state = const AsyncValue.data(null);
      return response;
    } catch (e, st) {
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  /// Signs out; with [discardUnsent] the user's outbox and meal draft on
  /// this device are wiped first (otherwise they stay for the same user's
  /// return).
  Future<void> signOut({bool discardUnsent = false}) async {
    state = const AsyncValue.loading();
    final userId = ref.read(currentUserIdProvider);
    try {
      if (discardUnsent) await _clearOutbox(userId);
      await _clearPushToken();
      await _deliberately(_repo.signOut);
      await _clearShareSecrets(userId);
      state = const AsyncValue.data(null);
    } catch (e, st) {
      // gotrue drops the local session before its server call: signed out
      // on this device although the call failed, the secrets go too.
      if (_repo.currentUser == null) await _clearShareSecrets(userId);
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  Future<void> resetPassword(String email) => _repo.resetPassword(email);

  Future<UserResponse> updatePassword(String newPassword) =>
      _repo.updatePassword(newPassword);

  Future<void> deleteAccount() async {
    state = const AsyncValue.loading();
    final userId = ref.read(currentUserIdProvider);
    try {
      await _deliberately(_repo.deleteAccount);
      await _clearShareSecrets(userId);
      await _clearOutbox(userId);
      await _forgetPurchases();
      state = const AsyncValue.data(null);
    } catch (e, st) {
      // gotrue drops the local session before its server call: signed out
      // on this device although the call failed, the secrets go too.
      if (_repo.currentUser == null) {
        await _clearShareSecrets(userId);
        // The account may be gone already: its entries on the device too.
        await _clearOutbox(userId);
      }
      state = AsyncValue.error(e, st);
      rethrow;
    }
  }

  String? detectAuthMethod() => _repo.detectAuthMethod();
}

final authNotifierProvider = NotifierProvider<AuthNotifier, AsyncValue<void>>(
  AuthNotifier.new,
);
