import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

import '../utils/logger.dart';
import 'notifications/reminder_planner.dart';

class LocalNotificationService {
  static const _log = AppLogger('LocalNotificationService');
  static final _plugin = FlutterLocalNotificationsPlugin();

  // Android channels
  static const _mealReminderChannel = AndroidNotificationChannel(
    'meal_reminders',
    'Mahlzeiten-Erinnerungen',
    description: 'Erinnert dich daran, dein Essen einzutragen',
    importance: Importance.high,
  );

  static const _moodReminderChannel = AndroidNotificationChannel(
    'mood_reminders',
    'Bauchgefühl-Erinnerungen',
    description: 'Erinnert dich daran, dein Bauchgefühl einzutragen',
    importance: Importance.high,
  );

  static const _dailyReviewChannel = AndroidNotificationChannel(
    'daily_review',
    'Tagesrückblick',
    description: 'Sagt dir Bescheid, wenn dein Tagesrückblick da ist',
    importance: Importance.high,
  );

  static const _toleranceTestChannel = AndroidNotificationChannel(
    'tolerance_test',
    'Verträglichkeits-Test',
    description: 'Erinnert dich an die Phasen deines Verträglichkeits-Tests',
    importance: Importance.high,
  );

  /// Initialize the local notification plugin and timezone data.
  static Future<void> initialize({
    required void Function(String? route) onNotificationTap,
  }) async {
    tz.initializeTimeZones();
    final tzInfo = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(tzInfo.identifier));

    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final route = response.payload;
        _log.debug('notification tapped, route=$route');
        if (route != null && route.isNotEmpty) {
          onNotificationTap(route);
        }
      },
    );

    // Create Android notification channels
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      AndroidNotificationChannel(
        _mealReminderChannel.id,
        _mealReminderChannel.name,
        description: _mealReminderChannel.description,
        importance: _mealReminderChannel.importance,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      AndroidNotificationChannel(
        _moodReminderChannel.id,
        _moodReminderChannel.name,
        description: _moodReminderChannel.description,
        importance: _moodReminderChannel.importance,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      AndroidNotificationChannel(
        _dailyReviewChannel.id,
        _dailyReviewChannel.name,
        description: _dailyReviewChannel.description,
        importance: _dailyReviewChannel.importance,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      AndroidNotificationChannel(
        _toleranceTestChannel.id,
        _toleranceTestChannel.name,
        description: _toleranceTestChannel.description,
        importance: _toleranceTestChannel.importance,
      ),
    );

    _log.debug('initialized');
  }

  /// Request notification permissions (iOS + Android 13+).
  static Future<bool> requestPermission() async {
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidPlugin != null) {
      final granted = await androidPlugin.requestNotificationsPermission();
      _log.debug('POST_NOTIFICATIONS granted=$granted');
      final exactAlarm = await androidPlugin.requestExactAlarmsPermission();
      _log.debug('SCHEDULE_EXACT_ALARM granted=$exactAlarm');
      return granted ?? false;
    }

    final iosPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (iosPlugin != null) {
      final granted = await iosPlugin.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      return granted ?? false;
    }

    return false;
  }

  /// Every id a plan can hold ([planNotifications]): meals 1100–1169,
  /// evenings 2100–2106, the test's 3001–3003, the weekly recap 3200; and
  /// the ids of older builds' daily repeats (meals 1000–1099, Bauchgefühl
  /// 2000–2099, the daily review's 3000), which must not outlive an update.
  @visibleForTesting
  static final planIds = <int>[
    for (var id = 1000; id < 1170; id++) id,
    for (var id = 2000; id <= eveningIdBase + plannedDays - 1; id++) id,
    3000,
    testReintroId,
    testResultId,
    testStartId,
    weeklyRecapId,
  ];

  /// Replaces the pending plan with [plan]: cancels every pending
  /// [planIds] id ([_pendingPlanIds]), then schedules each one-shot at its
  /// wall-clock time in the device zone ([scheduledAt]). A cancel or a
  /// schedule that fails is logged and skipped, as is a time no longer
  /// ahead. An empty [plan] only cancels.
  static Future<void> scheduleAll(List<PlannedNotification> plan) async {
    for (final id in await _pendingPlanIds()) {
      try {
        await _plugin.cancel(id: id);
      } catch (e, st) {
        _log.error('notification $id failed to cancel', e, st);
      }
    }
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = 0;
    for (final n in plan) {
      final at = scheduledAt(n.at);
      if (!at.isAfter(now)) continue;
      final channel = channelFor(n.kind);
      try {
        await _plugin.zonedSchedule(
          id: n.id,
          title: 'Belly Buddy',
          body: n.body,
          scheduledDate: at,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              channel.id,
              channel.name,
              channelDescription: channel.description,
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: const DarwinNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: n.route,
        );
        scheduled++;
      } catch (e, st) {
        _log.error('notification ${n.id} failed to schedule', e, st);
      }
    }
    _log.debug('plan scheduled: $scheduled of ${plan.length}');
  }

  /// The [planIds] still pending. A cancel also takes a delivered
  /// notification out of the tray, so one that fired (no longer pending)
  /// is left alone; the old builds' daily repeats stay pending until
  /// cancelled. When the pending ones can't be read: every [planIds] id.
  static Future<List<int>> _pendingPlanIds() async {
    try {
      final pending = await _plugin.pendingNotificationRequests();
      return pendingPlanIds([for (final p in pending) p.id]);
    } catch (e, st) {
      _log.error('reading the pending notifications failed', e, st);
      return planIds;
    }
  }

  /// The ids of [pending] that a plan or an older build holds
  /// ([planIds]), in [planIds] order.
  @visibleForTesting
  static List<int> pendingPlanIds(Iterable<int> pending) {
    final set = pending.toSet();
    return [
      for (final id in planIds)
        if (set.contains(id)) id,
    ];
  }

  /// [at]'s wall-clock fields in the device zone (`tz.local`), not
  /// converted: 12:30 stays 12:30, also across a DST switch.
  @visibleForTesting
  static tz.TZDateTime scheduledAt(DateTime at) =>
      tz.TZDateTime(tz.local, at.year, at.month, at.day, at.hour, at.minute);

  /// The Android channel of [kind]: the evening (Bauchgefühl or the
  /// review) and the weekly recap share the daily review's channel.
  @visibleForTesting
  static AndroidNotificationChannel channelFor(PlannedKind kind) =>
      switch (kind) {
        PlannedKind.meal => _mealReminderChannel,
        PlannedKind.evening || PlannedKind.weeklyRecap => _dailyReviewChannel,
        PlannedKind.testStart ||
        PlannedKind.testReintro ||
        PlannedKind.testResult => _toleranceTestChannel,
      };

  /// Cancel all notifications.
  static Future<void> cancelAll() async {
    await _plugin.cancelAll();
    _log.debug('cancelled all notifications');
  }
}
