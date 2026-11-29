import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/services/push_notification_service.dart';

import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/supabase_mocks.dart';

class _MockMessaging extends Mock implements FirebaseMessaging {}

class _MockSettings extends Mock implements NotificationSettings {}

void main() {
  late MockSupabaseClient client;
  late _MockMessaging messaging;
  late StreamController<String> refreshes;
  String? userId;

  void stubRegister({Object? error}) {
    when(
      () => client.rpc('register_push_token', params: any(named: 'params')),
    ).thenAnswer(
      (_) => SettlableFilterBuilder(
        error == null ? Future.value([]) : Future.error(error),
      ),
    );
  }

  void stubStatus(AuthorizationStatus status) {
    final settings = _MockSettings();
    when(() => settings.authorizationStatus).thenReturn(status);
    when(
      () => messaging.getNotificationSettings(),
    ).thenAnswer((_) async => settings);
    when(
      () => messaging.requestPermission(
        alert: any(named: 'alert'),
        badge: any(named: 'badge'),
        sound: any(named: 'sound'),
      ),
    ).thenAnswer((_) async => settings);
  }

  Future<void> init({String platform = 'android'}) =>
      PushNotificationService.initialize(
        client: client,
        getUserId: () => userId,
        messaging: messaging,
        platform: platform,
        registerOnStart: false,
      );

  void verifyRegistered(String token, String platform, {int times = 1}) =>
      verify(
        () => client.rpc(
          'register_push_token',
          params: {'p_token': token, 'p_platform': platform},
        ),
      ).called(times);

  setUp(() {
    client = MockSupabaseClient();
    messaging = _MockMessaging();
    refreshes = StreamController<String>();
    userId = testUserId;
    // ignore: deprecated_member_use
    when(() => messaging.onTokenRefresh).thenAnswer((_) => refreshes.stream);
    // ignore: deprecated_member_use
    when(() => messaging.getToken()).thenAnswer((_) async => 'token-a');
    when(() => messaging.getAPNSToken()).thenAnswer((_) async => 'apns');
    stubRegister();
  });

  tearDown(() async {
    PushNotificationService.reset();
    await refreshes.close();
  });

  group('registering the token', () {
    test('permission granted: registered through the rpc, with the '
        'platform', () async {
      stubStatus(AuthorizationStatus.authorized);
      await init();

      expect(await PushNotificationService.requestPermission(), isTrue);

      verifyRegistered('token-a', 'android');
      verifyNever(() => client.from(any()));
    });

    test('on iOS the platform is ios', () async {
      stubStatus(AuthorizationStatus.authorized);
      await init(platform: 'ios');

      await PushNotificationService.requestPermission();

      verifyRegistered('token-a', 'ios');
    });

    test('permission declined: nothing registered', () async {
      stubStatus(AuthorizationStatus.denied);
      await init();

      expect(await PushNotificationService.requestPermission(), isFalse);

      verifyNever(() => client.rpc(any(), params: any(named: 'params')));
    });

    test('on start with the permission already granted: registered', () async {
      stubStatus(AuthorizationStatus.authorized);
      await init();

      await PushNotificationService.registerIfAllowed();

      verifyRegistered('token-a', 'android');
    });

    test('allowed in the app (the request and the registration owner both '
        'register): one rpc for the same user and token; another user '
        'registers again', () async {
      stubStatus(AuthorizationStatus.authorized);
      await init();

      await Future.wait([
        PushNotificationService.requestPermission(),
        PushNotificationService.registerIfAllowed(),
      ]);
      await PushNotificationService.registerIfAllowed();
      verifyRegistered('token-a', 'android');

      userId = 'other-user';
      await PushNotificationService.registerIfAllowed();
      verifyRegistered('token-a', 'android');
    });

    test('a failed rpc is tried again next time', () async {
      stubStatus(AuthorizationStatus.authorized);
      stubRegister(error: const PostgrestException(message: 'nope'));
      await init();
      await PushNotificationService.registerIfAllowed();

      stubRegister();
      await PushNotificationService.registerIfAllowed();
      verifyRegistered('token-a', 'android', times: 2);
    });

    test('on start without the permission: nothing registered, nothing '
        'asked', () async {
      stubStatus(AuthorizationStatus.notDetermined);
      await init();

      await PushNotificationService.registerIfAllowed();

      verifyNever(() => client.rpc(any(), params: any(named: 'params')));
      verifyNever(
        () => messaging.requestPermission(
          alert: any(named: 'alert'),
          badge: any(named: 'badge'),
          sound: any(named: 'sound'),
        ),
      );
    });

    test('initialize registers on start by default', () async {
      stubStatus(AuthorizationStatus.authorized);
      await PushNotificationService.initialize(
        client: client,
        getUserId: () => userId,
        messaging: messaging,
        platform: 'android',
      );
      await pumpEventQueue();

      verifyRegistered('token-a', 'android');
    });

    test('a refreshed token is registered again', () async {
      stubStatus(AuthorizationStatus.authorized);
      await init();

      refreshes.add('token-b');
      await pumpEventQueue();

      verifyRegistered('token-b', 'android');
    });

    test('signed out: nothing registered', () async {
      stubStatus(AuthorizationStatus.authorized);
      userId = null;
      await init();

      await PushNotificationService.requestPermission();
      refreshes.add('token-b');
      await pumpEventQueue();

      verifyNever(() => client.rpc(any(), params: any(named: 'params')));
    });

    test('a failing rpc is logged, never thrown', () async {
      stubStatus(AuthorizationStatus.authorized);
      stubRegister(error: const PostgrestException(message: 'nope'));
      await init();

      expect(await PushNotificationService.requestPermission(), isTrue);
      await expectLater(PushNotificationService.registerIfAllowed(), completes);
    });
  });

  group('signing out (clearToken)', () {
    late MockPostgrestFilterBuilder deleted;
    late MockPostgrestFilterBuilder updated;
    late MockSupabaseQueryBuilder tokens;
    late MockSupabaseQueryBuilder profiles;

    MockPostgrestFilterBuilder settled() {
      final filter = SettlableFilterBuilder(Future.value([]));
      when(() => filter.eq(any(), any())).thenAnswer((_) => filter);
      return filter;
    }

    setUp(() {
      tokens = MockSupabaseQueryBuilder();
      profiles = MockSupabaseQueryBuilder();
      deleted = settled();
      updated = settled();
      when(() => client.from('push_tokens')).thenAnswer((_) => tokens);
      when(() => client.from('profiles')).thenAnswer((_) => profiles);
      when(() => tokens.delete()).thenAnswer((_) => deleted);
      when(() => profiles.update(any())).thenAnswer((_) => updated);
    });

    test("deletes only this device's token row, and clears fcm_token only "
        'where it is this token', () async {
      stubStatus(AuthorizationStatus.authorized);
      await init();
      await PushNotificationService.requestPermission();

      await PushNotificationService.clearToken();

      verify(() => deleted.eq('user_id', testUserId)).called(1);
      verify(() => deleted.eq('device_token', 'token-a')).called(1);
      verify(() => profiles.update({'fcm_token': null})).called(1);
      verify(() => updated.eq('user_id', testUserId)).called(1);
      verify(() => updated.eq('fcm_token', 'token-a')).called(1);
    });

    test('the token never registered in this run: asks FCM for it', () async {
      stubStatus(AuthorizationStatus.authorized);
      // ignore: deprecated_member_use
      when(() => messaging.getToken()).thenAnswer((_) async => 'token-c');
      await init();

      await PushNotificationService.clearToken();

      verify(() => deleted.eq('device_token', 'token-c')).called(1);
      verify(() => updated.eq('fcm_token', 'token-c')).called(1);
    });

    test('no token on this device: nothing deleted', () async {
      // ignore: deprecated_member_use
      when(() => messaging.getToken()).thenAnswer((_) async => null);
      await init();

      await PushNotificationService.clearToken();

      verifyNever(() => client.from(any()));
    });

    test('a failing delete is logged, never thrown, and fcm_token is '
        'cleared all the same', () async {
      when(() => tokens.delete()).thenThrow(Exception('offline'));
      await init();

      await expectLater(PushNotificationService.clearToken(), completes);
      verify(() => updated.eq('fcm_token', 'token-a')).called(1);
    });
  });
}
