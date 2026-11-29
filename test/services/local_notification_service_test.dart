import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/services/local_notification_service.dart';
import 'package:belly_buddy/services/notifications/reminder_planner.dart';

PlannedNotification _n(
  int id,
  DateTime at, {
  PlannedKind kind = PlannedKind.meal,
  String body = 'Hunger?',
  String route = RoutePaths.mealTracker,
}) => PlannedNotification(id: id, kind: kind, at: at, body: body, route: route);

void main() {
  setUpAll(() {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Vienna'));
  });

  group('planIds', () {
    test('every id a plan can hold and the old builds\' repeats', () {
      final ids = LocalNotificationService.planIds.toSet();
      expect(ids, hasLength(LocalNotificationService.planIds.length));
      // Old builds: meals 1000–1099, Bauchgefühl 2000–2099, review 3000.
      for (final id in [1000, 1099, 2000, 2099, 3000]) {
        expect(ids, contains(id));
      }
      // The plan: meals 1100–1169, evenings 2100–2106, test, recap.
      for (final id in [
        mealIdBase,
        mealIdBase + 69,
        eveningIdBase,
        eveningIdBase + plannedDays - 1,
        testReintroId,
        testResultId,
        testStartId,
        weeklyRecapId,
      ]) {
        expect(ids, contains(id));
      }
      expect(ids, isNot(contains(1170)));
      expect(ids, isNot(contains(eveningIdBase + plannedDays)));
    });
  });

  group('scheduledAt', () {
    test('the wall-clock fields in the device zone, also across DST', () {
      // 29 March 2027: Vienna moved to summer time the day before.
      final at = LocalNotificationService.scheduledAt(
        DateTime(2027, 3, 29, 12, 30),
      );
      expect(at.location.name, 'Europe/Vienna');
      expect(
        (at.year, at.month, at.day, at.hour, at.minute),
        (2027, 3, 29, 12, 30),
      );
      expect(at.timeZoneOffset, const Duration(hours: 2));
    });

    test('a UTC value keeps its fields (never converted)', () {
      final at = LocalNotificationService.scheduledAt(
        DateTime.utc(2026, 12, 1, 9),
      );
      expect((at.day, at.hour), (1, 9));
    });
  });

  test('channels: meals, the evening and recap on the daily review\'s, '
      'the test on its own', () {
    String channel(PlannedKind k) => LocalNotificationService.channelFor(k).id;
    expect(channel(PlannedKind.meal), 'meal_reminders');
    expect(channel(PlannedKind.evening), 'daily_review');
    expect(channel(PlannedKind.weeklyRecap), 'daily_review');
    for (final k in [
      PlannedKind.testStart,
      PlannedKind.testReintro,
      PlannedKind.testResult,
    ]) {
      expect(channel(k), 'tolerance_test');
    }
  });

  group('scheduleAll', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    late List<MethodCall> calls;

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      calls = [];
      FlutterLocalNotificationsPlatform.instance =
          AndroidFlutterLocalNotificationsPlugin();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    List<Map<Object?, Object?>> scheduled() => [
      for (final c in calls)
        if (c.method == 'zonedSchedule') c.arguments as Map<Object?, Object?>,
    ];

    List<Object?> cancelled() => [
      for (final c in calls)
        if (c.method == 'cancel') (c.arguments as Map)['id'],
    ];

    test('cancels every plan and legacy id first, then schedules each '
        'one-shot at its wall-clock time', () async {
      await LocalNotificationService.scheduleAll([
        _n(1100, DateTime(2099, 3, 6, 12, 30)),
        _n(
          2100,
          DateTime(2099, 3, 6, 20),
          kind: PlannedKind.evening,
          body: 'Wie geht\'s deinem Bauch heute?',
          route: RoutePaths.gutFeelingTracker,
        ),
      ]);

      expect(cancelled(), LocalNotificationService.planIds);
      final firstSchedule = calls.indexWhere(
        (c) => c.method == 'zonedSchedule',
      );
      expect(
        calls.take(firstSchedule).every((c) => c.method == 'cancel'),
        isTrue,
      );

      final s = scheduled();
      expect([for (final n in s) n['id']], [1100, 2100]);
      expect(
        [for (final n in s) n['scheduledDateTime']],
        ['2099-03-06T12:30:00', '2099-03-06T20:00:00'],
      );
      expect({for (final n in s) n['timeZoneName']}, {'Europe/Vienna'});
      expect(
        [for (final n in s) n['payload']],
        [RoutePaths.mealTracker, RoutePaths.gutFeelingTracker],
      );
      expect({for (final n in s) n['title']}, {'Belly Buddy'});
      expect(s[1]['body'], 'Wie geht\'s deinem Bauch heute?');
      // One-shots: never repeating.
      expect({for (final n in s) n['matchDateTimeComponents']}, {null});
      expect(
        [
          for (final n in s)
            ((n['platformSpecifics'] as Map)['channelId'] as String),
        ],
        ['meal_reminders', 'daily_review'],
      );
    });

    test('an empty plan only cancels', () async {
      await LocalNotificationService.scheduleAll(const []);

      expect(cancelled(), LocalNotificationService.planIds);
      expect(scheduled(), isEmpty);
    });

    test('a time no longer ahead is skipped', () async {
      await LocalNotificationService.scheduleAll([
        _n(1100, DateTime(2020, 3, 6, 12, 30)),
        _n(1101, DateTime(2099, 3, 6, 18, 30)),
      ]);

      expect([for (final n in scheduled()) n['id']], [1101]);
    });
  });
}
