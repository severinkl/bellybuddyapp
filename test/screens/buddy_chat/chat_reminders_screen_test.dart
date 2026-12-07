import 'dart:async';

import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/screens/buddy_chat/chat_reminders_screen.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';
import '../../helpers/fakes.dart';
import '../../helpers/logs.dart';

/// The device's now: 7 December 2026, 10:00.
final _now = DateTime(2026, 12, 7, 10);

/// The page's clock; [_pump] sets it to [_now].
DateTime _clock = _now;

final _water = testReminder(
  'r1',
  'Trink ein Glas Wasser',
  DateTime(2026, 12, 7, 15).toUtc(),
);
final _tea = testReminder(
  'r2',
  'Fencheltee kochen',
  DateTime(2026, 12, 8, 8).toUtc(),
);
final _later = testReminder(
  'r3',
  'Bauchgefühl eintragen',
  DateTime(2026, 12, 10, 19, 30).toUtc(),
);

class _Harness {
  _Harness(this.service, this.notifications);

  final FakeBuddyChatService service;
  final FakeNotificationRepository notifications;
}

/// The reminders page over a home page.
Future<_Harness> _pump(
  WidgetTester tester, {
  List<ChatReminder> reminders = const [],
  ChatException? loadError,
}) async {
  captureLogs();
  _clock = _now;
  final service = FakeBuddyChatService()
    ..reminderList.addAll(reminders)
    ..reminderError = loadError;
  final notifications = FakeNotificationRepository();
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(
        path: '/reminders',
        builder: (_, _) => const ChatRemindersScreen(),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      currentUserIdProvider.overrideWithValue('u1'),
      buddyChatEnabledProvider.overrideWithValue(true),
      buddyClockProvider.overrideWithValue(() => _clock),
      buddyChatServiceProvider.overrideWithValue(service),
      notificationRepositoryProvider.overrideWithValue(notifications),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  unawaited(router.push('/reminders'));
  await tester.pumpAndSettle();
  return _Harness(service, notifications);
}

void main() {
  testWidgets('lists the open reminders soonest first, with their times', (
    tester,
  ) async {
    await _pump(tester, reminders: [_water, _tea, _later]);

    expect(find.text('Erinnerungen'), findsOneWidget);
    expect(find.text('heute 15:00'), findsOneWidget);
    expect(find.text('morgen 08:00'), findsOneWidget);
    expect(find.text('10. Dez. 19:30'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Trink ein Glas Wasser')).dy,
      lessThan(tester.getTopLeft(find.text('Fencheltee kochen')).dy),
    );
  });

  testWidgets('loads again each time it opens', (tester) async {
    final h = await _pump(tester, reminders: [_water]);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    h.service.reminderList.add(_tea);

    final context = tester.element(find.text('home-sentinel'));
    unawaited(GoRouter.of(context).push('/reminders'));
    await tester.pumpAndSettle();

    expect(h.service.reminderLoads, 2);
    expect(find.text('Fencheltee kochen'), findsOneWidget);
  });

  testWidgets('each cancel control names its reminder', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, reminders: [_water]);

    expect(
      find.bySemanticsLabel('Erinnerung löschen: Trink ein Glas Wasser'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('cancelling removes the reminder and its notification', (
    tester,
  ) async {
    final h = await _pump(tester, reminders: [_water, _tea]);

    await tester.tap(find.byKey(ChatRemindersScreen.cancelKey('r1')));
    await tester.pumpAndSettle();

    expect(h.service.cancelledReminders, ['r1']);
    expect(find.text('Trink ein Glas Wasser'), findsNothing);
    expect(find.text('Fencheltee kochen'), findsOneWidget);
    expect(h.notifications.chatReminderSyncs.last.map((r) => r.id), ['r2']);
  });

  testWidgets('a failed cancel brings it back and says so', (tester) async {
    final h = await _pump(tester, reminders: [_water]);
    final syncs = h.notifications.chatReminderSyncs.length;
    h.service.reminderError = chatOffline;

    await tester.tap(find.byKey(ChatRemindersScreen.cancelKey('r1')));
    await tester.pumpAndSettle();

    expect(find.text('Trink ein Glas Wasser'), findsOneWidget);
    expect(find.text(ErrorCopy.actionFailed('Das Löschen')), findsOneWidget);
    expect(h.notifications.chatReminderSyncs.length, syncs);
  });

  testWidgets('none open: the empty state says how to get one', (tester) async {
    await _pump(tester);

    expect(find.text('Keine offenen Erinnerungen.'), findsOneWidget);
    expect(
      find.text('Bitte mich im Chat darum, dann erinnere ich dich.'),
      findsOneWidget,
    );
  });

  testWidgets('a failed load shows the error; retrying loads again', (
    tester,
  ) async {
    final h = await _pump(tester, reminders: [_water], loadError: chatOffline);

    expect(
      find.text(ErrorCopy.loadFailed('Die Erinnerungen', plural: true)),
      findsOneWidget,
    );
    expect(h.notifications.chatReminderSyncs, isEmpty);

    await tester.tap(find.text(ErrorCopy.retry));
    await tester.pumpAndSettle();

    expect(find.text('Trink ein Glas Wasser'), findsOneWidget);
  });

  testWidgets('the skeleton while it loads', (tester) async {
    captureLogs();
    final service = FakeBuddyChatService()..reminderGate = Completer<void>();
    final container = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue('u1'),
        buddyChatEnabledProvider.overrideWithValue(true),
        buddyChatServiceProvider.overrideWithValue(service),
        notificationRepositoryProvider.overrideWithValue(
          FakeNotificationRepository(),
        ),
      ],
    );
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: germanRouterApp(
          GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const ChatRemindersScreen(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel(ChatRemindersScreen.loading), findsOneWidget);
    service.reminderGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Keine offenen Erinnerungen.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a reminder whose time has come leaves the page', (tester) async {
    final soon = testReminder(
      'r0',
      'Gleich',
      _now.add(const Duration(minutes: 1)).toUtc(),
    );
    final past = testReminder(
      'rp',
      'Schon vorbei',
      _now.subtract(const Duration(minutes: 1)).toUtc(),
    );
    await _pump(tester, reminders: [past, soon, _tea]);

    expect(find.text('Schon vorbei'), findsNothing);
    expect(find.text('Gleich'), findsOneWidget);

    _clock = _now.add(const Duration(minutes: 1, seconds: 1));
    await tester.pump(const Duration(minutes: 1));

    expect(find.text('Gleich'), findsNothing);
    expect(find.text('Fencheltee kochen'), findsOneWidget);
  });
}
