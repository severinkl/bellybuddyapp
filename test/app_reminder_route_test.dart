import 'dart:async';

import 'package:belly_buddy/app.dart';
import 'package:belly_buddy/config/splash_screen_config.dart';
import 'package:belly_buddy/models/app_config.dart';
import 'package:belly_buddy/providers/app_config_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/pending_route_provider.dart';
import 'package:belly_buddy/providers/splash_screen_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/app_host.dart';
import 'helpers/buddy_chat_fakes.dart';
import 'helpers/fakes.dart';
import 'helpers/logs.dart';

/// What a chat reminder's notification carries as its tap route.
final _route = RoutePaths.buddyChatWith(reminderId: 'r1');

AppConfig _config({required bool chat}) =>
    AppConfig(minimum: '0.0.0', latest: '0.0.0', buddyChatEnabled: chat);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a tap while the app runs opens the chat from the reminder', (
    tester,
  ) async {
    captureLogs();
    final chat = FakeBuddyChatNotifier(const BuddyChatState());
    final container = ProviderContainer.test(
      overrides: [
        ...baseOverrides(),
        appConfigProvider.overrideWith((_) async => _config(chat: true)),
        buddyChatServiceProvider.overrideWithValue(FakeBuddyChatService()),
        buddyChatProvider.overrideWith(() => chat),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AppTestHost(),
      ),
    );
    await tester.pumpAndSettle();

    // What main.dart's onNotificationTap does with the payload.
    container.read(routerProvider).go(_route);
    await tester.pumpAndSettle();

    expect(find.byType(BuddyChatScreen), findsOneWidget);
    expect(chat.opened, ['r1']);
  });

  testWidgets('a tap that launched the app opens the chat from the reminder '
      'once app_config is there', (tester) async {
    captureLogs();
    final chat = FakeBuddyChatNotifier(const BuddyChatState());
    final config = Completer<AppConfig>();
    final container = ProviderContainer.test(
      overrides: [
        ...baseOverrides(),
        splashConfigProvider.overrideWithValue(SplashConfig.test),
        appConfigProvider.overrideWith((_) => config.future),
        buddyChatServiceProvider.overrideWithValue(FakeBuddyChatService()),
        buddyChatProvider.overrideWith(() => chat),
      ],
    );
    // What main.dart does with the launch details.
    container.read(pendingRouteProvider.notifier).set(_route);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const BellyBuddyApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // app_config arrives after the first frames.
    config.complete(_config(chat: true));
    await tester.pumpAndSettle();

    expect(find.byType(BuddyChatScreen), findsOneWidget);
    expect(chat.opened, ['r1']);
  });

  testWidgets('signing out cancels every notification, the chat reminders '
      'included, so the next user finds none of them', (tester) async {
    captureLogs();
    final auth = FakeAuthRepository();
    final notifications = FakeNotificationRepository();
    final container = ProviderContainer.test(
      overrides: [
        ...baseOverrides(auth: auth, notifications: notifications),
        splashConfigProvider.overrideWithValue(SplashConfig.test),
        appConfigProvider.overrideWith((_) async => _config(chat: false)),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const BellyBuddyApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(notifications.cancelAlls, 0);

    await auth.signOut();
    await tester.pumpAndSettle();

    expect(notifications.cancelAlls, 1);
  });

  testWidgets('on start with a signed-in user and the chat on, the '
      'reminders are loaded and scheduled', (tester) async {
    captureLogs();
    final notifications = FakeNotificationRepository();
    final service = FakeBuddyChatService()
      ..reminderList.add(
        testReminder('r1', 'Wasser', DateTime.utc(2099, 3, 6, 7)),
      );
    final container = ProviderContainer.test(
      overrides: [
        ...baseOverrides(notifications: notifications),
        splashConfigProvider.overrideWithValue(SplashConfig.test),
        appConfigProvider.overrideWith((_) async => _config(chat: true)),
        buddyChatServiceProvider.overrideWithValue(service),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const BellyBuddyApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(service.reminderLoads, 1);
    expect(
      [
        for (final s in notifications.chatReminderSyncs)
          [for (final r in s) r.id],
      ],
      [
        ['r1'],
      ],
    );
  });
}
