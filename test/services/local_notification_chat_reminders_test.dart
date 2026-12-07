import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/services/local_notification_service.dart';
import 'package:belly_buddy/services/notifications/reminder_planner.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../helpers/buddy_chat_fakes.dart';
import '../helpers/logs.dart';

const _channel = MethodChannel('dexterous.com/flutter/local_notifications');

void main() {
  setUpAll(() {
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Europe/Vienna'));
  });

  late List<MethodCall> calls;

  /// What the plugin holds pending, by id: scheduling adds, a cancel
  /// removes, `cancelAll` clears.
  late Map<int, Map<Object?, Object?>> pending;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    captureLogs();
    calls = [];
    pending = {};
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'pendingNotificationRequests':
              return [
                for (final id in pending.keys)
                  {'id': id, 'title': 'Belly Buddy', 'body': '', 'payload': ''},
              ];
            case 'zonedSchedule':
              final args = call.arguments as Map<Object?, Object?>;
              pending[args['id']! as int] = args;
            case 'cancel':
              pending.remove((call.arguments as Map)['id']);
            case 'cancelAll':
              pending.clear();
          }
          return null;
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null),
  );

  List<Map<Object?, Object?>> scheduled() => [
    for (final c in calls)
      if (c.method == 'zonedSchedule') c.arguments as Map<Object?, Object?>,
  ];

  List<Object?> cancelled() => [
    for (final c in calls)
      if (c.method == 'cancel') (c.arguments as Map)['id'],
  ];

  Iterable<int> pendingChatIds() => pending.keys.where(isChatReminderId);

  group('scheduleChatReminders', () {
    test('soonest first under 4000.., at the instant in the device zone, '
        'on the chat reminders\' channel, the tap opening the chat', () async {
      await LocalNotificationService.scheduleChatReminders([
        // 18:30 UTC = 19:30 in Vienna.
        testReminder(
          'r2',
          'Bauchgefühl eintragen',
          DateTime.utc(2099, 3, 6, 18, 30),
        ),
        testReminder(
          'r1',
          'Trink ein Glas Wasser',
          DateTime.utc(2099, 3, 6, 7),
        ),
      ]);

      final s = scheduled();
      expect([for (final n in s) n['id']], [4000, 4001]);
      expect(
        [for (final n in s) n['scheduledDateTime']],
        ['2099-03-06T08:00:00', '2099-03-06T19:30:00'],
      );
      expect({for (final n in s) n['timeZoneName']}, {'Europe/Vienna'});
      expect({for (final n in s) n['title']}, {'Belly Buddy'});
      expect(
        [for (final n in s) n['body']],
        ['Trink ein Glas Wasser', 'Bauchgefühl eintragen'],
      );
      expect(
        [for (final n in s) n['payload']],
        ['/buddy-chat?reminder=r1', '/buddy-chat?reminder=r2'],
      );
      expect(s.first['payload'], RoutePaths.buddyChatWith(reminderId: 'r1'));
      expect(
        {for (final n in s) (n['platformSpecifics'] as Map)['channelId']},
        {'buddy_chat_reminders'},
      );
      expect(
        {for (final n in s) (n['platformSpecifics'] as Map)['channelName']},
        {'Erinnerungen vom Buddy'},
      );
      expect({for (final n in s) n['matchDateTimeComponents']}, {null});
    });

    test('pending chat ids it does not schedule again are cancelled; '
        'nothing outside 4000..4019', () async {
      pending = {
        for (final id in [1100, 2100, 3200, 4000, 4001, 4002, 4019]) id: {},
      };

      await LocalNotificationService.scheduleChatReminders([
        testReminder('r1', 'Wasser', DateTime.utc(2099, 3, 6, 7)),
      ]);

      expect(cancelled(), [4001, 4002, 4019]);
      expect([for (final n in scheduled()) n['id']], [4000]);
      expect(pending.keys, containsAll([1100, 2100, 3200]));
    });

    test('an empty list cancels every pending chat reminder', () async {
      pending = {4000: {}, 4005: {}, 1100: {}};

      await LocalNotificationService.scheduleChatReminders(const []);

      expect(cancelled(), [4000, 4005]);
      expect(pendingChatIds(), isEmpty);
      expect(pending.keys, [1100]);
    });

    test('past and no longer open reminders are skipped', () async {
      await LocalNotificationService.scheduleChatReminders([
        testReminder('past', 'Vorbei', DateTime.utc(2020, 3, 6, 7)),
        testReminder(
          'done',
          'Erledigt',
          DateTime.utc(2099, 3, 6, 6),
        ).copyWith(state: ChatReminderState.done),
        testReminder('r1', 'Wasser', DateTime.utc(2099, 3, 6, 7)),
      ]);

      expect(
        [for (final n in scheduled()) n['payload']],
        ['/buddy-chat?reminder=r1'],
      );
      expect([for (final n in scheduled()) n['id']], [4000]);
    });

    test('at most the soonest twenty', () async {
      await LocalNotificationService.scheduleChatReminders([
        for (var i = 24; i >= 0; i--)
          testReminder('r$i', 'Nummer $i', DateTime.utc(2099, 3, 6, 0, i)),
      ]);

      final s = scheduled();
      expect(
        [for (final n in s) n['id']],
        [for (var i = 0; i < 20; i++) 4000 + i],
      );
      expect(s.last['payload'], '/buddy-chat?reminder=r19');
    });

    test('a long text is cut with an ellipsis', () {
      final long = 'a' * 400;
      final body = LocalNotificationService.chatReminderBody(long);
      expect(body.length, LocalNotificationService.chatReminderBodyMax);
      expect(body, endsWith('…'));
      expect(LocalNotificationService.chatReminderBody('  Wasser  '), 'Wasser');
    });
  });

  group('the general plan leaves the chat reminders alone', () {
    test('no plan id lies in 4000..4019', () {
      expect(LocalNotificationService.planIds.where(isChatReminderId), isEmpty);
      expect(LocalNotificationService.chatReminderIds, [
        for (var i = 0; i < 20; i++) 4000 + i,
      ]);
    });

    test(
      'scheduleAll with a new plan, or none, keeps 4000..4019 pending',
      () async {
        await LocalNotificationService.scheduleChatReminders([
          testReminder('r1', 'Wasser', DateTime.utc(2099, 3, 6, 7)),
          testReminder('r2', 'Tee', DateTime.utc(2099, 3, 6, 8)),
        ]);
        calls.clear();

        await LocalNotificationService.scheduleAll([
          PlannedNotification(
            id: mealIdBase,
            kind: PlannedKind.meal,
            at: DateTime(2099, 3, 6, 12, 30),
            body: 'Hunger?',
            route: RoutePaths.mealTracker,
          ),
        ]);
        await LocalNotificationService.scheduleAll(const []);

        expect(
          cancelled().where((id) => isChatReminderId(id! as int)),
          isEmpty,
        );
        expect(pendingChatIds(), [4000, 4001]);
      },
    );
  });

  test(
    'a second user after sign-out has no pending chat notification',
    () async {
      // User A set two reminders.
      await LocalNotificationService.scheduleChatReminders([
        testReminder('a1', 'Wasser', DateTime.utc(2099, 3, 6, 7)),
        testReminder('a2', 'Tee', DateTime.utc(2099, 3, 6, 8)),
      ]);
      expect(pendingChatIds(), [4000, 4001]);

      // Sign-out: the app cancels every notification (app.dart).
      await LocalNotificationService.cancelAll();
      // User B signs in without reminders: their (empty) list is scheduled.
      await LocalNotificationService.scheduleChatReminders(const []);

      expect(pendingChatIds(), isEmpty);
    },
  );
}
