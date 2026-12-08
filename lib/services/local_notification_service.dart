import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

import '../models/chat/chat_reminder.dart';
import '../router/route_names.dart';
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

  /// The reminders the user asked the Belly Buddy for in the chat.
  static const _chatReminderChannel = AndroidNotificationChannel(
    'buddy_chat_reminders',
    'Erinnerungen vom Buddy',
    description:
        'Erinnert dich an das, worum du den Belly Buddy im Chat gebeten hast',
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

    await setUpAndroidChannels();

    _log.debug('initialized');
  }

  /// The Bauchgefühl reminders' channel of older builds: deleted, so
  /// upgraded devices don't keep „Bauchgefühl-Erinnerungen" in the system
  /// settings.
  static const _obsoleteChannelIds = ['mood_reminders'];

  /// Creates this build's Android channels and deletes the obsolete ones
  /// ([_obsoleteChannelIds]). Nothing on other platforms.
  static Future<void> setUpAndroidChannels() async {
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidPlugin == null) return;
    for (final channel in [
      _mealReminderChannel,
      _dailyReviewChannel,
      _toleranceTestChannel,
      _chatReminderChannel,
    ]) {
      await androidPlugin.createNotificationChannel(channel);
    }
    for (final id in _obsoleteChannelIds) {
      try {
        await androidPlugin.deleteNotificationChannel(channelId: id);
      } catch (e, st) {
        _log.error('deleting the channel $id failed', e, st);
      }
    }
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

  /// Replaces the pending plan with [plan]: schedules each one-shot at its
  /// wall-clock time in the device zone ([scheduledAt]; an id already
  /// pending is replaced), and cancels the pending [planIds] ids
  /// ([_pendingPlanIds]) the plan doesn't schedule again. A cancel or a
  /// schedule that fails is logged and skipped (its old pending one
  /// cancelled); a time no longer ahead is skipped. An empty [plan] only
  /// cancels. The chat reminders ([chatReminderIds], outside [planIds])
  /// are never touched.
  static Future<void> scheduleAll(List<PlannedNotification> plan) async {
    final now = tz.TZDateTime.now(tz.local);
    final ahead = [
      for (final n in plan)
        if (scheduledAt(n.at).isAfter(now)) n,
    ];
    final rescheduled = {for (final n in ahead) n.id};
    Future<void> cancel(int id) async {
      try {
        await _plugin.cancel(id: id);
      } catch (e, st) {
        _log.error('notification $id failed to cancel', e, st);
      }
    }

    final pending = await _pendingPlanIds();
    for (final id in pending) {
      if (!rescheduled.contains(id)) await cancel(id);
    }
    var scheduled = 0;
    for (final n in ahead) {
      final at = scheduledAt(n.at);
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
        // The old one under this id must not stay pending.
        if (pending.contains(n.id)) await cancel(n.id);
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

  /// The chat reminders' ids ([chatReminderIdBase], [chatReminderIdCount]).
  @visibleForTesting
  static final chatReminderIds = [
    for (var i = 0; i < chatReminderIdCount; i++) chatReminderIdBase + i,
  ];

  /// The longest body of a chat reminder, ellipsis included.
  @visibleForTesting
  static const chatReminderBodyMax = 180;

  /// Replaces the pending chat reminders with [reminders]: the soonest
  /// [chatReminderIdCount] open ones still ahead, each at its instant
  /// (converted to the device zone) under the ids [chatReminderIds] in
  /// time order; its tap opens the chat from it
  /// ([RoutePaths.buddyChatWith]). Pending ids of the range not scheduled
  /// again are cancelled (a delivered one stays in the tray, as with
  /// [scheduleAll]); an id scheduled again is replaced. The only code that
  /// touches the range. A cancel or schedule that fails is logged and
  /// skipped.
  static Future<void> scheduleChatReminders(
    List<ChatReminder> reminders,
  ) async {
    final now = DateTime.now();
    final ahead = [
      for (final r in reminders)
        if (r.state == ChatReminderState.open && r.remindAt.isAfter(now)) r,
    ]..sort((a, b) => a.remindAt.compareTo(b.remindAt));
    final chosen = ahead.take(chatReminderIdCount).toList();
    Future<void> cancel(int id) async {
      try {
        await _plugin.cancel(id: id);
      } catch (e, st) {
        _log.error('chat reminder $id failed to cancel', e, st);
      }
    }

    final pending = await _pendingChatReminderIds();
    for (final id in pending) {
      if (id - chatReminderIdBase >= chosen.length) await cancel(id);
    }
    var scheduled = 0;
    for (final (i, r) in chosen.indexed) {
      final id = chatReminderIdBase + i;
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: 'Belly Buddy',
          body: chatReminderBody(r.text),
          scheduledDate: tz.TZDateTime.from(r.remindAt, tz.local),
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              _chatReminderChannel.id,
              _chatReminderChannel.name,
              channelDescription: _chatReminderChannel.description,
              importance: Importance.high,
              priority: Priority.high,
            ),
            iOS: const DarwinNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: RoutePaths.buddyChatWith(reminderId: r.id),
        );
        scheduled++;
      } catch (e, st) {
        _log.error('chat reminder $id failed to schedule', e, st);
        if (pending.contains(id)) await cancel(id);
      }
    }
    _log.debug('chat reminders scheduled: $scheduled of ${reminders.length}');
  }

  /// The [chatReminderIds] still pending; all of them when they can't be
  /// read.
  static Future<List<int>> _pendingChatReminderIds() async {
    try {
      final pending = {
        for (final p in await _plugin.pendingNotificationRequests()) p.id,
      };
      return [
        for (final id in chatReminderIds)
          if (pending.contains(id)) id,
      ];
    } catch (e, st) {
      _log.error('reading the pending notifications failed', e, st);
      return chatReminderIds;
    }
  }

  /// [text] as a notification shows it: at most [chatReminderBodyMax]
  /// characters, cut with an ellipsis.
  @visibleForTesting
  static String chatReminderBody(String text) {
    final chars = text.trim().characters;
    if (chars.length <= chatReminderBodyMax) return chars.toString();
    return '${chars.take(chatReminderBodyMax - 1).toString().trimRight()}…';
  }

  /// Cancel all notifications.
  static Future<void> cancelAll() async {
    await _plugin.cancelAll();
    _log.debug('cancelled all notifications');
  }
}
