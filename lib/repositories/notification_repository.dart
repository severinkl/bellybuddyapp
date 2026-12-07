import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/chat/chat_reminder.dart';
import '../services/local_notification_service.dart';
import '../services/notifications/reminder_planner.dart';
import '../services/push_notification_service.dart';
import '../utils/logger.dart';
import '../utils/url_utils.dart';

/// Abstract interface for scheduling/cancelling local notifications.
/// Inject this into [NotificationRepository] to enable testability.
abstract class NotificationScheduler {
  /// Replaces the pending plan with [plan] (empty: cancels it), also the
  /// daily repeats of older builds.
  Future<void> scheduleAll(List<PlannedNotification> plan);

  /// Replaces the pending chat reminders with [reminders] (empty: cancels
  /// them); never touched by [scheduleAll].
  Future<void> scheduleChatReminders(List<ChatReminder> reminders);

  Future<void> cancelAll();
}

/// Production implementation that delegates to [LocalNotificationService].
class LocalNotificationScheduler implements NotificationScheduler {
  @override
  Future<void> scheduleAll(List<PlannedNotification> plan) =>
      LocalNotificationService.scheduleAll(plan);

  @override
  Future<void> scheduleChatReminders(List<ChatReminder> reminders) =>
      LocalNotificationService.scheduleChatReminders(reminders);

  @override
  Future<void> cancelAll() => LocalNotificationService.cancelAll();
}

/// What the OS lets the app do with notifications.
enum NotificationPermission {
  /// Notifications are allowed.
  granted,

  /// Never asked: asking shows the system dialog.
  notDetermined,

  /// Declined or turned off: asking again shows nothing, only the Settings
  /// app can allow them ([NotificationRepository.openNotificationSettings]).
  /// (On Android 13+ a first decline reads so too, though the OS would ask
  /// once more.)
  denied,
}

class NotificationRepository {
  final NotificationScheduler _scheduler;
  final Future<AuthorizationStatus> Function() _authorizationStatus;
  static const _log = AppLogger('NotificationRepository');

  /// [authorizationStatus] reads the OS permission (tests inject it).
  NotificationRepository(
    this._scheduler, {
    Future<AuthorizationStatus> Function()? authorizationStatus,
  }) : _authorizationStatus =
           authorizationStatus ?? PushNotificationService.authorizationStatus;

  /// Schedules [plan] ([planNotifications]) in place of the pending one
  /// while the OS allows notifications on this device ([granted], read by
  /// the caller); without the permission the pending one is only
  /// cancelled. Never writes a switch (a device without permission changes
  /// nothing on the server).
  Future<void> syncNotifications(
    List<PlannedNotification> plan, {
    required bool granted,
  }) async {
    await _scheduler.scheduleAll(granted ? plan : const []);
    _log.debug(
      granted
          ? 'synced: ${plan.length} planned'
          : 'synced: no permission, none planned',
    );
  }

  /// [syncChatReminders] and [cancelAll], one after the other: a sign-out's
  /// cancel waits for a scheduling run in progress, so none of the last
  /// user's reminders is scheduled after it.
  Future<void> _chatQueue = Future.value();

  /// Schedules the open chat [reminders] in place of the pending ones
  /// (the user allowed notifications when they set them), after the
  /// [syncChatReminders] or [cancelAll] before. Never throws: a failure is
  /// logged, the pending ones stay.
  Future<void> syncChatReminders(List<ChatReminder> reminders) =>
      _chatQueue = _chatQueue.then((_) async {
        try {
          await _scheduler.scheduleChatReminders(reminders);
        } catch (e, st) {
          _log.error('scheduling the chat reminders failed', e, st);
        }
      });

  /// How long [cancelAll] waits for a chat scheduling run in progress.
  static const cancelWaitLimit = Duration(seconds: 3);

  /// Cancels every notification of this device, the chat reminders
  /// included (sign-out), once a chat scheduling run in progress is done,
  /// or after [cancelWaitLimit] (a hung platform call). A run that ends
  /// after that may have scheduled chat reminders after the cancel: those
  /// (the chat's range only, so nothing a new user set meanwhile) are
  /// cancelled once it ends (later runs wait for that).
  Future<void> cancelAll() {
    final before = _chatQueue;
    var late = false;
    final run = before
        .timeout(cancelWaitLimit, onTimeout: () => late = true)
        .then((_) => _scheduler.cancelAll());
    _chatQueue = run.then<void>((_) async {
      if (!late) return;
      await before;
      try {
        await _scheduler.scheduleChatReminders(const []);
      } catch (e, st) {
        _log.error('cancelling again after a late run failed', e, st);
      }
    }, onError: (_) {});
    return run;
  }

  Stream<RemoteMessage> get onForegroundMessage =>
      PushNotificationService.onForegroundMessage;

  Stream<RemoteMessage> get onMessageOpenedApp =>
      PushNotificationService.onMessageOpenedApp;

  Future<RemoteMessage?> getInitialMessage() =>
      PushNotificationService.getInitialMessage();

  String? extractRoute(RemoteMessage message) =>
      PushNotificationService.extractRoute(message);

  Future<bool> requestPermission() =>
      PushNotificationService.requestPermission();

  /// The OS notification permission, without asking for it. Unknown (the
  /// check fails) reads as never asked.
  Future<NotificationPermission> permissionStatus() async {
    try {
      return switch (await _authorizationStatus()) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => NotificationPermission.granted,
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently => NotificationPermission.denied,
        AuthorizationStatus.notDetermined =>
          NotificationPermission.notDetermined,
      };
    } catch (e, st) {
      _log.error('reading the notification permission failed', e, st);
      return NotificationPermission.notDetermined;
    }
  }

  /// Request both local and push notification permissions.
  /// Returns true if the OS permission was granted.
  Future<bool> requestAllPermissions() async {
    final granted = await LocalNotificationService.requestPermission();
    if (granted) await PushNotificationService.requestPermission();
    return granted;
  }

  /// Opens the system settings where the user allows this app's
  /// notifications: on iOS the app's page in the Settings app, on Android
  /// its notification settings. Completes with whether they opened; never
  /// throws.
  Future<bool> openNotificationSettings() async {
    try {
      return switch (defaultTargetPlatform) {
        TargetPlatform.iOS => await launchUrl(
          Uri.parse(appSettingsUrl),
          mode: LaunchMode.externalApplication,
        ),
        TargetPlatform.android =>
          await appSettingsChannel.invokeMethod<bool>(
                'openNotificationSettings',
              ) ??
              false,
        _ => false,
      };
    } catch (e, st) {
      _log.error('opening the notification settings failed', e, st);
      return false;
    }
  }

  /// Registers this device's push token while the OS allows notifications
  /// (`pushTokenRegistrationProvider`). Never throws; false when it failed.
  Future<bool> registerToken() => PushNotificationService.registerIfAllowed();

  /// Removes this device's push token; call it while still signed in.
  /// Never throws.
  Future<void> clearToken() => PushNotificationService.clearToken();
}

final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => NotificationRepository(LocalNotificationScheduler()),
);
