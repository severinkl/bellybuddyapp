import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/chat_card_results.dart';
import 'package:belly_buddy/providers/chat_reminders_provider.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_group_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/reminder_card.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/buddy_chat_fakes.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/logs.dart';

const _cardId = 'c0000000-0000-4000-8000-000000000095';
const _text = 'Trink ein Glas Wasser';

/// The device's now: 7 December 2026, 10:00.
final _now = DateTime(2026, 12, 7, 10);

/// Tomorrow 08:00 on the device, as the real instant core sends.
final _tomorrow8 = DateTime(2026, 12, 8, 8);

ChatCard _reminder({DateTime? at, ChatCardState? state}) => testChatCard(
  _cardId,
  ChatCardKind.reminder,
  {'remind_at': (at ?? _tomorrow8).toUtc().toIso8601String(), 'text': _text},
  state: state ?? ChatCardState.proposed,
);

/// The cards of the one message on show.
class _Host extends ConsumerWidget {
  const _Host({this.actionable = true});

  final bool actionable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref
        .watch(buddyChatProvider)
        .requireValue
        .messages
        .single
        .cards;
    return Scaffold(
      body: ListView(
        children: [
          ChatReplyCards(cards: cards, onBuddy: (_) {}, actionable: actionable),
        ],
      ),
    );
  }
}

class _Harness {
  _Harness(this.container, this.service, this.notifications);

  final ProviderContainer container;
  final FakeBuddyChatService service;
  final FakeNotificationRepository notifications;

  ChatCard get card => container
      .read(buddyChatProvider)
      .requireValue
      .messages
      .single
      .cards
      .single;
}

Future<_Harness> _pump(
  WidgetTester tester,
  ChatCard card, {
  NotificationPermission permission = NotificationPermission.granted,
  bool grantOnRequest = true,
  bool actionable = true,
}) async {
  captureLogs();
  SharedPreferences.setMockInitialValues({});
  final service = FakeBuddyChatService()..cards.add(card);
  final notifications = FakeNotificationRepository()
    ..permission = permission
    ..grantOnRequest = grantOnRequest;
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => _Host(actionable: actionable),
      ),
      GoRoute(
        path: RoutePaths.buddyReminders,
        builder: (_, _) => const Scaffold(body: Text('reminders-sentinel')),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      currentUserIdProvider.overrideWithValue(testUserId),
      buddyChatEnabledProvider.overrideWithValue(true),
      buddyClockProvider.overrideWithValue(() => _now),
      buddyChatServiceProvider.overrideWithValue(service),
      notificationRepositoryProvider.overrideWithValue(notifications),
      buddyChatProvider.overrideWith(
        () => FakeBuddyChatNotifier(
          BuddyChatState(
            messages: [
              testChatMessage('b1', cards: [card]),
            ],
          ),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(buddyChatProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(container, service, notifications);
}

Finder _button(String label) => find.bySemanticsLabel(label);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('reminder card', () {
    test('times: heute, morgen, else the date', () {
      final now = DateTime(2026, 12, 7, 10);
      expect(
        ReminderCardCopy.time(DateTime(2026, 12, 7, 15).toUtc(), now),
        'heute 15:00',
      );
      expect(
        ReminderCardCopy.time(DateTime(2026, 12, 8, 8).toUtc(), now),
        'morgen 08:00',
      );
      expect(
        ReminderCardCopy.time(DateTime(2026, 12, 10, 19, 30).toUtc(), now),
        '10. Dez. 19:30',
      );
    });

    testWidgets('shows „Erinnerung“, the time and the text with „Nicht '
        'nötig“ and „Erinnern“', (tester) async {
      await _pump(tester, _reminder());

      expect(find.text('Erinnerung · morgen 08:00'), findsOneWidget);
      expect(find.text(_text), findsOneWidget);
      expect(find.text('Nicht nötig'), findsOneWidget);
      expect(find.text('Erinnern'), findsOneWidget);
      expect(_button('Erinnern: $_text'), findsOneWidget);
      expect(_button('Nicht nötig: $_text'), findsOneWidget);
    });

    testWidgets('while the reply runs it has no buttons', (tester) async {
      await _pump(tester, _reminder(), actionable: false);

      expect(find.text(_text), findsOneWidget);
      expect(find.text('Erinnern'), findsNothing);
      expect(find.text('Nicht nötig'), findsNothing);
    });

    testWidgets('„Erinnern“ with the permission: reported saved, the '
        'reminder core set is scheduled, the card says so', (tester) async {
      final h = await _pump(tester, _reminder());

      await _tap(tester, _button('Erinnern: $_text'));

      expect(h.service.resolved.single.state, ChatCardState.saved);
      expect(h.service.resolved.single.entryId, isNull);
      expect(h.card.state, ChatCardState.saved);
      expect(find.text('Erinnerung gesetzt'), findsOneWidget);
      expect(find.text('Erinnern'), findsNothing);
      expect(
        h.notifications.chatReminderSyncs.last.map((r) => r.id),
        contains('r-$_cardId'),
      );
      expect(
        h.container.read(chatRemindersProvider).requireValue.map((r) => r.id),
        ['r-$_cardId'],
      );
      // Nothing was asked: the permission was there.
      expect(h.notifications.requests, 0);
    });

    testWidgets('never asked: the OS dialog comes first; allowed, it saves', (
      tester,
    ) async {
      final h = await _pump(
        tester,
        _reminder(),
        permission: NotificationPermission.notDetermined,
      );

      await _tap(tester, _button('Erinnern: $_text'));

      expect(h.notifications.requests, 1);
      expect(h.card.state, ChatCardState.saved);
      expect(find.text('Erinnerung gesetzt'), findsOneWidget);
    });

    testWidgets('denied permission keeps the card proposed, says why and '
        'offers the settings; allowed there, „Erinnern“ works', (tester) async {
      final h = await _pump(
        tester,
        _reminder(),
        permission: NotificationPermission.notDetermined,
        grantOnRequest: false,
      );

      await _tap(tester, _button('Erinnern: $_text'));

      expect(h.service.resolved, isEmpty);
      expect(h.card.state, ChatCardState.proposed);
      expect(
        find.text('Dafür brauche ich die Erlaubnis für Mitteilungen.'),
        findsOneWidget,
      );
      expect(h.notifications.chatReminderSyncs, isEmpty);

      await _tap(tester, _button('Einstellungen öffnen'));
      expect(h.notifications.settingsOpened, 1);
      // Nothing saves by itself on the way back.
      expect(h.service.resolved, isEmpty);

      h.notifications.permission = NotificationPermission.granted;
      await _tap(tester, _button('Erinnern: $_text'));

      expect(h.card.state, ChatCardState.saved);
      expect(
        find.text('Dafür brauche ich die Erlaubnis für Mitteilungen.'),
        findsNothing,
      );
    });

    testWidgets('denied for good: no dialog, the line and the settings', (
      tester,
    ) async {
      final h = await _pump(
        tester,
        _reminder(),
        permission: NotificationPermission.denied,
      );

      await _tap(tester, _button('Erinnern: $_text'));

      expect(h.notifications.requests, 0);
      expect(h.service.resolved, isEmpty);
      expect(find.text('Einstellungen öffnen'), findsOneWidget);
    });

    testWidgets('offline: the card stays proposed with the failure line and '
        'nothing is queued', (tester) async {
      final h = await _pump(tester, _reminder());
      h.service.resolveErrors.add(chatOffline);

      await _tap(tester, _button('Erinnern: $_text'));

      expect(h.card.state, ChatCardState.proposed);
      expect(find.text(ChatCardCopy.reminderFailed), findsOneWidget);
      expect(find.text('Erinnern'), findsOneWidget);
      expect(await h.container.read(chatCardResultsProvider).pending(), []);
      expect(h.notifications.chatReminderSyncs, isEmpty);
    });

    testWidgets('a time already passed is reported dismissed and says so', (
      tester,
    ) async {
      final h = await _pump(
        tester,
        _reminder(at: _now.subtract(const Duration(minutes: 1))),
      );

      await _tap(tester, find.text('Erinnern'));

      expect(h.service.resolved.single.state, ChatCardState.dismissed);
      expect(h.notifications.requests, 0);
      expect(
        find.text('Erinnerung · Die Zeit ist schon vorbei.'),
        findsOneWidget,
      );
      expect(h.notifications.chatReminderSyncs, isEmpty);
    });

    testWidgets('„Nicht nötig“ dismisses it', (tester) async {
      final h = await _pump(tester, _reminder());

      await _tap(tester, _button('Nicht nötig: $_text'));

      expect(h.service.resolved.single.state, ChatCardState.dismissed);
      expect(find.text('Erinnerung · nicht nötig'), findsOneWidget);
    });

    testWidgets('saved: no undo, „Erinnerungen ansehen“ opens the page', (
      tester,
    ) async {
      await _pump(tester, _reminder(state: ChatCardState.saved));

      expect(find.text('Erinnerung gesetzt'), findsOneWidget);
      expect(find.text('Rückgängig'), findsNothing);

      await _tap(tester, _button('Erinnerungen ansehen'));

      expect(find.text('reminders-sentinel'), findsOneWidget);
    });
  });
}
