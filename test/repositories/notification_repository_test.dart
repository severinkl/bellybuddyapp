import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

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

  setUpAll(() => registerFallbackValue(<PlannedNotification>[]));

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
      await repo.syncNotifications(plan);

      verify(() => scheduler.scheduleAll(plan)).called(1);
    });

    for (final s in [
      AuthorizationStatus.denied,
      AuthorizationStatus.notDetermined,
    ]) {
      test('without permission ($s): only cancels the pending plan', () async {
        status = s;
        await repo.syncNotifications([_n(1100)]);

        final plan =
            verify(() => scheduler.scheduleAll(captureAny())).captured.single
                as List<PlannedNotification>;
        expect(plan, isEmpty);
      });
    }

    test('a permission that cannot be read counts as missing', () async {
      repo = NotificationRepository(
        scheduler,
        authorizationStatus: () async => throw StateError('no Firebase'),
      );
      await repo.syncNotifications([_n(1100)]);

      final plan =
          verify(() => scheduler.scheduleAll(captureAny())).captured.single
              as List<PlannedNotification>;
      expect(plan, isEmpty);
    });
  });

  group('cancelAll', () {
    test('delegates to scheduler.cancelAll', () async {
      await repo.cancelAll();

      verify(() => scheduler.cancelAll()).called(1);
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
