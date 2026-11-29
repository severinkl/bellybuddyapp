import '../utils/logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local_notification_service.dart';
import 'push_notification_service.dart';

/// Top-level facade that initializes both local and push notification services.
class NotificationService {
  static const _log = AppLogger('NotificationService');

  /// Initialize both local notifications and FCM.
  /// [onNotificationTap] is called when a local notification is tapped,
  /// with the route path as argument.
  /// [client] and [getUserId] are injected into [PushNotificationService].
  static Future<void> initialize({
    required void Function(String? route) onNotificationTap,
    required SupabaseClient client,
    required String? Function() getUserId,
  }) async {
    await LocalNotificationService.initialize(
      onNotificationTap: onNotificationTap,
    );
    // The token is registered by `pushTokenRegistrationProvider` (signed
    // in and allowed), not on start here.
    await PushNotificationService.initialize(
      client: client,
      getUserId: getUserId,
      registerOnStart: false,
    );
    _log.debug('all notification services initialized');
  }
}
