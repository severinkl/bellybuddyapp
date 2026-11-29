import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/logger.dart';

/// FCM: the OS permission, incoming pushes and this device's token. The
/// token is registered per device (`register_push_token`, with the
/// platform) whenever the permission is granted: when allowed, on start
/// while allowed already, and on every refresh. Sign-out removes this
/// device's token only. Token errors are logged (never the token), never
/// thrown.
class PushNotificationService {
  static const _log = AppLogger('PushNotificationService');
  static FirebaseMessaging? _messagingInstance;
  static FirebaseMessaging get _messaging =>
      _messagingInstance ??= FirebaseMessaging.instance;
  static StreamSubscription<String>? _tokenRefreshSub;

  static SupabaseClient? _client;
  static String? Function()? _getUserId;
  static String? _platform;

  /// The token last registered in this run: the one sign-out removes.
  static String? _token;

  /// 'ios' or 'android', as `register_push_token` takes it.
  static String get _devicePlatform =>
      _platform ?? (Platform.isIOS ? 'ios' : 'android');

  /// Stream of foreground messages for the UI layer to listen to.
  static Stream<RemoteMessage> get onForegroundMessage =>
      FirebaseMessaging.onMessage;

  /// Stream of notification taps (when app was in background/terminated).
  static Stream<RemoteMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp;

  /// Initialize FCM: listen for token refresh and (unless
  /// [registerOnStart] is false) register the token in the background
  /// while the OS allows notifications already. [messaging] and
  /// [platform] stand in for FCM and the OS in tests.
  static Future<void> initialize({
    required SupabaseClient client,
    required String? Function() getUserId,
    @visibleForTesting FirebaseMessaging? messaging,
    @visibleForTesting String? platform,
    bool registerOnStart = true,
  }) async {
    _client = client;
    _getUserId = getUserId;
    if (messaging != null) _messagingInstance = messaging;
    _platform = platform;

    await _tokenRefreshSub?.cancel();
    // FCM v17 deprecates token APIs in favor of register()/onRegistered, which
    // yield a Firebase Installation ID. The backend sends to FCM tokens, so
    // migrating needs a server-side change too.
    // ignore: deprecated_member_use
    _tokenRefreshSub = _messaging.onTokenRefresh.listen(
      _register,
      onError: (Object e) => _log.error('token refresh error', e),
    );

    if (registerOnStart) unawaited(registerIfAllowed());
    _log.debug('initialized');
  }

  /// Forgets everything [initialize] set (tests).
  @visibleForTesting
  static void reset() {
    unawaited(_tokenRefreshSub?.cancel());
    _tokenRefreshSub = null;
    _messagingInstance = null;
    _client = null;
    _getUserId = null;
    _platform = null;
    _token = null;
    _registered = null;
  }

  /// The OS notification permission, without asking for it.
  static Future<AuthorizationStatus> authorizationStatus() async =>
      (await _messaging.getNotificationSettings()).authorizationStatus;

  static bool _isGranted(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  /// Request push notification permission. Returns true if granted; then
  /// the token is registered.
  static Future<bool> requestPermission() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final granted = _isGranted(settings.authorizationStatus);
    _log.debug('permission: ${settings.authorizationStatus}');
    if (granted) await _registerCurrentToken();
    return granted;
  }

  /// Registers this device's token while the OS allows notifications
  /// already (asks nothing): on start, and after a sign-in. Never throws.
  /// False when it tried and failed (worth trying again); true when the
  /// token is registered or there was nothing to register (no permission).
  static Future<bool> registerIfAllowed() async {
    try {
      if (!_isGranted(await authorizationStatus())) return true;
    } catch (e) {
      _log.error('reading the permission failed', e);
      return false;
    }
    return _registerCurrentToken();
  }

  /// This device's FCM token; null where there is none (e.g. an iOS
  /// simulator without an APNs token) or it can't be read. Unless
  /// [waitForApns] is false, iOS first waits a few seconds for the APNs
  /// token.
  static Future<String?> _currentToken({bool waitForApns = true}) async {
    try {
      // On iOS, the APNs token must be available before requesting the FCM
      // token. Wait and retry a few times to give the system time to register.
      if (waitForApns && _devicePlatform == 'ios') {
        String? apnsToken;
        for (var i = 0; i < 10; i++) {
          apnsToken = await _messaging.getAPNSToken();
          if (apnsToken != null) break;
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        if (apnsToken == null) {
          // APNs tokens are not available on iOS simulators — this is expected.
          _log.debug(
            'APNs token not available — push notifications require a physical device on iOS',
          );
          return null;
        }
      }
      // ignore: deprecated_member_use — see note in initialize().
      return await _messaging.getToken();
    } catch (e) {
      _log.error('failed to get FCM token', e);
      return null;
    }
  }

  static Future<bool> _registerCurrentToken() async {
    final token = await _currentToken();
    return token != null && await _register(token);
  }

  /// Registers [token] for the signed-in user and this platform.
  /// Skipped while [token] is registered (or registering) for this user
  /// already in this run: the request and the registration owner may both
  /// ask for it. Whether the token is registered now.
  static Future<bool> _register(String token) async {
    final client = _client;
    final userId = _getUserId?.call();
    if (client == null || userId == null) return false;
    final key = (token: token, userId: userId);
    if (_registered == key) return true;
    _registered = key;
    try {
      await client.rpc(
        'register_push_token',
        params: {'p_token': token, 'p_platform': _devicePlatform},
      );
      _token = token;
      _log.debug('registered FCM token');
      return true;
    } catch (e) {
      if (_registered == key) _registered = null;
      _log.error('failed to register FCM token', e);
      return false;
    }
  }

  /// The token and user registered (or registering) in this run.
  static ({String token, String userId})? _registered;

  /// Get the initial message if the app was opened from a terminated state
  /// via a notification tap.
  static Future<RemoteMessage?> getInitialMessage() async {
    return _messaging.getInitialMessage();
  }

  /// Extract the deep-link route from a RemoteMessage.
  static String? extractRoute(RemoteMessage message) {
    return message.data['route'] as String?;
  }

  /// Removes this device's token (before signing out, while still signed
  /// in): its `push_tokens` row, and the old `profiles.fcm_token` only
  /// where it is this token (another device's stays). Never throws.
  static Future<void> clearToken() async {
    final client = _client;
    final userId = _getUserId?.call();
    if (client == null || userId == null) return;
    // Not registered in this run: FCM's, without waiting for APNs (none
    // there means no token to remove).
    final token = _token ?? await _currentToken(waitForApns: false);
    if (token == null) return;
    // Each on its own: a failing one never skips the other.
    await Future.wait([
      () async {
        try {
          await client
              .from('push_tokens')
              .delete()
              .eq('user_id', userId)
              .eq('device_token', token);
        } catch (e) {
          _log.error('failed to delete the push token', e);
        }
      }(),
      () async {
        try {
          await client
              .from('profiles')
              .update({'fcm_token': null})
              .eq('user_id', userId)
              .eq('fcm_token', token);
        } catch (e) {
          _log.error('failed to clear fcm_token', e);
        }
      }(),
    ]);
    _token = null;
    _registered = null;
    _log.debug('cleared FCM token');
  }
}
