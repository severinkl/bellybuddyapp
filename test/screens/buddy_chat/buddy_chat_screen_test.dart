import 'dart:async';

import 'package:belly_buddy/models/chat/buddy_memory.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/outbox_triggers_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_header.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_input_bar.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_notice.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_states.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/buddy/animated_buddy.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_controller.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';
import '../../helpers/logs.dart';
import '../../helpers/reduce_motion.dart';

final _opener = testChatMessage(
  'o1',
  role: ChatRole.opener,
  text: 'Hallo! Wie geht es deinem Bauch heute?',
  mood: BuddyMood.happy,
);

const _chips = ['Tag erzählen', 'Mir geht es nicht gut'];

BuddyChatState _openerState() =>
    BuddyChatState(messages: [_opener], chips: _chips);

/// Opens [BuddyChatScreen] over a home page with the chat [fake].
Future<void> _pump(
  WidgetTester tester,
  FakeBuddyChatNotifier fake, {
  BuddyChatScreen screen = const BuddyChatScreen(),
  bool offline = false,
}) async {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(path: '/chat', builder: (_, _) => screen),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      buddyChatProvider.overrideWith(() => fake),
      if (offline)
        connectivityChangesProvider.overrideWithValue(
          Stream.value([ConnectivityResult.none]),
        ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  unawaited(router.push('/chat'));
  await tester.pumpAndSettle();
}

BuddyController _headerBuddy(WidgetTester tester) => tester
    .widget<AnimatedBuddy>(
      find.descendant(
        of: find.byType(ChatHeader),
        matching: find.byType(AnimatedBuddy),
      ),
    )
    .controller;

TextField _field(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(ChatInputBar.fieldKey));

void main() {
  testWidgets('opens the chat with the reminder, once', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake, screen: const BuddyChatScreen(reminderId: 'r1'));

    expect(fake.opened, ['r1']);
    expect(find.text('Belly Buddy'), findsOneWidget);
  });

  testWidgets('the opener shows the large Buddy above it and its chips', (
    tester,
  ) async {
    await _pump(tester, FakeBuddyChatNotifier(_openerState()));

    expect(find.text(_opener.text), findsOneWidget);
    for (final chip in _chips) {
      expect(find.text(chip), findsOneWidget);
    }
    // The header's Buddy and the large one above the opener.
    expect(find.byType(AnimatedBuddy), findsNWidgets(2));
    final hero = tester.getRect(find.byType(AnimatedBuddy).last);
    final opener = tester.getRect(find.text(_opener.text));
    expect(hero.bottom, lessThanOrEqualTo(opener.top));
  });

  testWidgets('chips only under the newest message when it is an opener', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeBuddyChatNotifier(
        BuddyChatState(
          messages: [
            _opener,
            testChatMessage('u1', role: ChatRole.user, text: 'Müde'),
          ],
          chips: _chips,
        ),
      ),
    );

    expect(find.text('Müde'), findsOneWidget);
    expect(find.text(_chips.first), findsNothing);
  });

  testWidgets('tapping a chip sends its text', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);

    await tester.tap(find.text(_chips.last));
    await tester.pump();

    expect(fake.sent, [_chips.last]);
  });

  testWidgets('typed text is sent and the field empties', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);

    await tester.enterText(find.byKey(ChatInputBar.fieldKey), '  Müsli  ');
    await tester.pump();
    await tester.tap(find.byKey(ChatInputBar.sendKey));
    await tester.pump();

    expect(fake.sent, ['Müsli']);
    expect(_field(tester).controller!.text, isEmpty);
  });

  testWidgets('initialText fills the input without sending', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(
      tester,
      fake,
      screen: const BuddyChatScreen(initialText: 'Bauchweh seit Mittag'),
    );

    expect(_field(tester).controller!.text, 'Bauchweh seit Mittag');
    expect(fake.sent, isEmpty);
  });

  testWidgets('while sending: the Buddy thinks, the reply grows, no chips', (
    tester,
  ) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);
    final asked = testChatMessage('u1', role: ChatRole.user, text: 'Hallo');

    fake.emit(fake.current.copyWith(messages: [_opener, asked], sending: true));
    await tester.pump();
    expect(find.text('Belly Buddy denkt nach …'), findsOneWidget);
    expect(_headerBuddy(tester).currentAction, BuddyAction.think);
    expect(find.text(_chips.first), findsNothing);

    fake.emit(fake.current.copyWith(streamingText: 'Schön, dass'));
    await tester.pump();
    expect(find.text('Schön, dass'), findsOneWidget);
    fake.emit(fake.current.copyWith(streamingText: 'Schön, dass du da bist.'));
    await tester.pump();
    expect(find.text('Schön, dass du da bist.'), findsOneWidget);
    expect(find.text('Belly Buddy denkt nach …'), findsNothing);
  });

  testWidgets('a reply in a running turn does not send twice', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);
    fake.emit(fake.current.copyWith(sending: true));
    await tester.pump();

    await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Noch was');
    await tester.pump();
    await tester.tap(find.byKey(ChatInputBar.sendKey));
    await tester.pump();

    expect(fake.sent, isEmpty);
    expect(_field(tester).controller!.text, 'Noch was');
  });

  testWidgets('mood and action of the state reach the header Buddy', (
    tester,
  ) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);
    expect(_headerBuddy(tester).mood, BuddyMood.happy);

    fake.emit(
      fake.current.copyWith(mood: BuddyMood.sad, action: BuddyAction.hug),
    );
    await tester.pump();

    expect(_headerBuddy(tester).mood, BuddyMood.sad);
    expect(_headerBuddy(tester).currentAction, BuddyAction.hug);
  });

  testWidgets('a failure shows above the input; „Nochmal“ sends again', (
    tester,
  ) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);

    fake.emit(
      fake.current.copyWith(
        failure: BuddyChatCopy.connectionLost,
        unsentText: 'Müsli mit Banane',
      ),
    );
    await tester.pump();

    expect(find.text(BuddyChatCopy.connectionLost), findsOneWidget);
    // The text comes back into the input.
    expect(_field(tester).controller!.text, 'Müsli mit Banane');

    await tester.tap(find.text(ErrorCopy.retryShort));
    await tester.pump();

    expect(fake.sent, ['Müsli mit Banane']);
    expect(_field(tester).controller!.text, isEmpty);
  });

  testWidgets('„Nochmal“ after a failed reload reloads', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);
    fake.emit(fake.current.copyWith(failure: BuddyChatCopy.reloadFailed));
    await tester.pump();

    await tester.tap(find.text(ErrorCopy.retryShort));
    await tester.pump();

    expect(fake.refreshes, 1);
    expect(fake.sent, isEmpty);
  });

  testWidgets('offline: the input is disabled with a hint', (tester) async {
    await _pump(tester, FakeBuddyChatNotifier(_openerState()), offline: true);

    expect(find.text(ChatNotice.offline), findsOneWidget);
    expect(_field(tester).enabled, isFalse);
  });

  testWidgets('online: the input is enabled, no hint', (tester) async {
    await _pump(tester, FakeBuddyChatNotifier(_openerState()));

    expect(find.text(ChatNotice.offline), findsNothing);
    expect(_field(tester).enabled, isTrue);
  });

  testWidgets('a remembered fact shows with „Rückgängig“, which undoes it', (
    tester,
  ) async {
    final fake = FakeBuddyChatNotifier(
      _openerState().copyWith(
        justRemembered: [
          BuddyMemory(
            id: 'm1',
            fact: 'Mag keinen Knoblauch',
            createdAt: DateTime.utc(2026, 12, 6),
          ),
        ],
      ),
    );
    await _pump(tester, fake);

    expect(find.text('Gemerkt: Mag keinen Knoblauch'), findsOneWidget);
    await tester.tap(find.text('Rückgängig'));
    await tester.pump();

    expect(fake.undone, ['m1']);
  });

  testWidgets('switched off on the server: a quiet line, no input', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeBuddyChatNotifier(const BuddyChatState(enabled: false)),
    );

    expect(find.text(ChatClosed.unavailable), findsOneWidget);
    expect(find.byType(ChatInputBar), findsNothing);
  });

  testWidgets('no consent: the explanation and a way to it, no input', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeBuddyChatNotifier(const BuddyChatState(needsConsent: true)),
    );

    expect(find.text(ChatClosed.needsConsent), findsOneWidget);
    expect(find.text(ChatClosed.consentButton), findsOneWidget);
    expect(find.byType(ChatInputBar), findsNothing);
  });

  testWidgets('a failed first load shows the error with retry', (tester) async {
    final fake = _FailingChatNotifier();
    await _pump(tester, fake);

    expect(find.text(BuddyChatCopy.reloadFailed), findsOneWidget);
    await tester.tap(find.text(ErrorCopy.retry));
    await tester.pump();

    expect(fake.opened, hasLength(2));
  });

  testWidgets('while the first load runs: the skeleton', (tester) async {
    // Still: the shimmer would never settle.
    reduceMotion(tester);
    final fake = _SlowChatNotifier();
    await _pump(tester, fake);

    expect(find.byType(ChatSkeleton), findsOneWidget);
    fake.loaded.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ChatSkeleton), findsNothing);
    expect(find.text(_opener.text), findsOneWidget);
  });

  group('route', () {
    Future<GoRouter> openRoute(
      WidgetTester tester, {
      required bool enabled,
      String path = RoutePaths.buddyChat,
    }) async {
      captureLogs();
      final container = ProviderContainer.test(
        overrides: [
          ...baseOverrides(),
          buddyChatEnabledProvider.overrideWithValue(enabled),
          buddyChatProvider.overrideWith(
            () => FakeBuddyChatNotifier(_openerState()),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      await tester.pumpAndSettle();
      final router = container.read(routerProvider)..go(path);
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('the switch off: /buddy-chat goes to Home', (tester) async {
      final router = await openRoute(tester, enabled: false);

      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        RoutePaths.dashboard,
      );
      expect(find.byType(BuddyChatScreen), findsNothing);
    });

    testWidgets('the switch on: the chat with its query parameters', (
      tester,
    ) async {
      await openRoute(
        tester,
        enabled: true,
        path: RoutePaths.buddyChatWith(
          reminderId: 'r1',
          text: 'Hallo Buddy',
          mic: true,
        ),
      );

      final screen = tester.widget<BuddyChatScreen>(
        find.byType(BuddyChatScreen),
      );
      expect(screen.reminderId, 'r1');
      expect(screen.initialText, 'Hallo Buddy');
      expect(screen.startDictation, isTrue);
    });

    test('buddyChatWith leaves out what is not given', () {
      expect(RoutePaths.buddyChatWith(), RoutePaths.buddyChat);
    });
  });
}

/// A first load that fails: the provider's error state.
class _FailingChatNotifier extends FakeBuddyChatNotifier {
  _FailingChatNotifier() : super(const BuddyChatState());

  @override
  Future<void> open({String? reminderId}) async {
    await super.open(reminderId: reminderId);
    state = AsyncError(StateError('offline'), StackTrace.empty);
  }
}

/// A first load that waits for [loaded].
class _SlowChatNotifier extends FakeBuddyChatNotifier {
  _SlowChatNotifier() : super(const BuddyChatState());

  final loaded = Completer<void>();

  @override
  Future<void> open({String? reminderId}) async {
    await super.open(reminderId: reminderId);
    state = const AsyncLoading<BuddyChatState>();
    await loaded.future;
    emit(_openerState());
  }
}
