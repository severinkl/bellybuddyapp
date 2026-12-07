import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/services/notifications/reminder_planner.dart';

import '../helpers/mocks.dart';

PlannedNotification _n(int id) => PlannedNotification(
  id: id,
  kind: PlannedKind.meal,
  at: DateTime(2099, 1, 1, 12, 30),
  body: 'Hunger?',
  route: '/meal-tracker',
);

void main() {
  late MockNotificationScheduler scheduler;
  late AuthorizationStatus status;
  late NotificationRepository repo;

  setUpAll(() {
    registerFallbackValue(<PlannedNotification>[]);
    registerFallbackValue(<ChatReminder>[]);
  });

  setUp(() {
    scheduler = MockNotificationScheduler();
    status = AuthorizationStatus.authorized;
    repo = NotificationRepository(
      scheduler,
      authorizationStatus: () async => status,
    );
    when(() => scheduler.scheduleAll(any())).thenAnswer((_) async {});
    when(() => scheduler.cancelAll()).thenAnswer((_) async {});
  });

  group('syncNotifications', () {
    test('with permission: schedules the plan', () async {
      final plan = [_n(1100), _n(1101)];
      await repo.syncNotifications(plan, granted: true);

      verify(() => scheduler.scheduleAll(plan)).called(1);
    });

    test('without permission: only cancels the pending plan', () async {
      await repo.syncNotifications([_n(1100)], granted: false);

      final plan =
          verify(() => scheduler.scheduleAll(captureAny())).captured.single
              as List<PlannedNotification>;
      expect(plan, isEmpty);
    });
  });

  group('permissionStatus', () {
    test('denied reads as denied', () async {
      status = AuthorizationStatus.denied;
      expect(await repo.permissionStatus(), NotificationPermission.denied);
    });

    test('a permission that cannot be read counts as never asked', () async {
      repo = NotificationRepository(
        scheduler,
        authorizationStatus: () async => throw StateError('no Firebase'),
      );
      expect(
        await repo.permissionStatus(),
        NotificationPermission.notDetermined,
      );
    });
  });

  group('cancelAll', () {
    test('delegates to scheduler.cancelAll', () async {
      await repo.cancelAll();

      verify(() => scheduler.cancelAll()).called(1);
    });

    test('a hung scheduling run: cancelled after 3 s all the same; the chat '
        'reminders of the run ending later are cancelled again', () {
      fakeAsync((time) {
        // Made in fake time: its queue's futures run there.
        repo = NotificationRepository(
          scheduler,
          authorizationStatus: () async => status,
        );
        final hung = Completer<void>();
        when(
          () => scheduler.scheduleChatReminders(any()),
        ).thenAnswer((_) => hung.future);
        unawaited(repo.syncChatReminders(const []));
        var cancelled = false;
        unawaited(repo.cancelAll().then((_) => cancelled = true));

        time.elapse(const Duration(milliseconds: 2900));
        verifyNever(() => scheduler.cancelAll());
        time.elapse(const Duration(milliseconds: 200));
        verify(() => scheduler.cancelAll()).called(1);
        expect(cancelled, isTrue);
        verify(() => scheduler.scheduleChatReminders(any())).called(1);

        hung.complete();
        time.flushMicrotasks();
        // Only the chat's range: none of the other notifications.
        verifyNever(() => scheduler.cancelAll());
        final again =
            verify(
                  () => scheduler.scheduleChatReminders(captureAny()),
                ).captured.single
                as List<ChatReminder>;
        expect(again, isEmpty);
      });
    });

    test('a run that ends in time: one cancel after it', () {
      fakeAsync((time) {
        // Made in fake time: its queue's futures run there.
        repo = NotificationRepository(
          scheduler,
          authorizationStatus: () async => status,
        );
        final run = Completer<void>();
        when(
          () => scheduler.scheduleChatReminders(any()),
        ).thenAnswer((_) => run.future);
        unawaited(repo.syncChatReminders(const []));
        unawaited(repo.cancelAll());

        time.elapse(const Duration(seconds: 1));
        verifyNever(() => scheduler.cancelAll());
        run.complete();
        time.elapse(const Duration(seconds: 5));
        verify(() => scheduler.cancelAll()).called(1);
      });
    });
  });

  group('push notification delegation', () {
    test('onForegroundMessage returns a Stream<RemoteMessage>', () {
      expect(repo.onForegroundMessage, isA<Stream<RemoteMessage>>());
    });

    test('onMessageOpenedApp returns a Stream<RemoteMessage>', () {
      expect(repo.onMessageOpenedApp, isA<Stream<RemoteMessage>>());
    });

    test('extractRoute returns null when data has no route key', () {
      const message = RemoteMessage(data: {});
      expect(repo.extractRoute(message), isNull);
    });

    test('extractRoute returns route string from message data', () {
      const message = RemoteMessage(data: {'route': '/diary'});
      expect(repo.extractRoute(message), '/diary');
    });
  });
}
