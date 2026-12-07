import 'dart:async';

import 'package:belly_buddy/models/chat/buddy_memory.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/app_foreground_provider.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/outbox_triggers_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_group_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_header.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_input_bar.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_notice.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_states.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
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
  bool loadedBefore = false,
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
      currentUserIdProvider.overrideWithValue(null),
      // Offline before the chat opened: only the check says so, the
      // changes stay silent.
      if (offline)
        currentConnectivityProvider.overrideWithValue(
          () async => const [ConnectivityResult.none],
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
  // The chat was loaded before (e.g. opened earlier): its state is there
  // as the screen starts.
  if (loadedBefore) await container.read(buddyChatProvider.future);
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

  testWidgets('opened while a reply runs: the Buddy thinks', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState().copyWith(sending: true));
    await _pump(tester, fake, loadedBefore: true);

    expect(find.text('Belly Buddy denkt nach …'), findsOneWidget);
    expect(_headerBuddy(tester).currentAction, BuddyAction.think);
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

  testWidgets('another reminder while the chat shows: opened with it', (
    tester,
  ) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    final router = GoRouter(
      initialLocation: '/chat?reminder=r1',
      routes: [
        GoRoute(
          path: '/chat',
          builder: (_, state) => BuddyChatScreen(
            reminderId: state.uri.queryParameters['reminder'],
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer.test(
      overrides: [
        buddyChatProvider.overrideWith(() => fake),
        currentUserIdProvider.overrideWithValue(null),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: germanRouterApp(router),
      ),
    );
    await tester.pumpAndSettle();
    expect(fake.opened, ['r1']);

    router.go('/chat?reminder=r2');
    await tester.pumpAndSettle();
    expect(fake.opened, ['r1', 'r2']);

    // The same again: nothing.
    router.go('/chat?reminder=r2');
    await tester.pumpAndSettle();
    expect(fake.opened, ['r1', 'r2']);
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

  testWidgets('opened offline: the input is disabled with a hint', (
    tester,
  ) async {
    await _pump(tester, FakeBuddyChatNotifier(_openerState()), offline: true);

    expect(find.text(ChatNotice.offline), findsOneWidget);
    expect(_field(tester).enabled, isFalse);
  });

  testWidgets('offline: the chips show, but a tap sends nothing', (
    tester,
  ) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake, offline: true);

    expect(find.text('Tag erzählen'), findsOneWidget);
    await tester.tap(find.text('Tag erzählen'));
    await tester.pump();
    expect(fake.sent, isEmpty);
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
        remembered: [
          (
            memory: BuddyMemory(
              id: 'm1',
              fact: 'Mag keinen Knoblauch',
              createdAt: DateTime.utc(2026, 12, 6),
            ),
            replyId: null,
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

  testWidgets('a „Gemerkt" line shows under its own reply, not at the end', (
    tester,
  ) async {
    BuddyMemory fact(String id, String text) =>
        BuddyMemory(id: id, fact: text, createdAt: DateTime.utc(2026, 12, 6));
    await _pump(
      tester,
      FakeBuddyChatNotifier(
        BuddyChatState(
          messages: [
            testChatMessage('u1', role: ChatRole.user, text: 'Kein Knoblauch'),
            testChatMessage('b1', text: 'Gemerkt, danke.'),
            testChatMessage('u2', role: ChatRole.user, text: 'Und heute?'),
            testChatMessage('b2', text: 'Heute passt Reis.'),
          ],
          remembered: [
            (memory: fact('m1', 'Mag keinen Knoblauch'), replyId: 'b1'),
          ],
        ),
      ),
    );

    final line = tester.getTopLeft(find.text('Gemerkt: Mag keinen Knoblauch'));
    expect(
      line.dy,
      greaterThan(tester.getTopLeft(find.text('Gemerkt, danke.')).dy),
    );
    expect(line.dy, lessThan(tester.getTopLeft(find.text('Und heute?')).dy));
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

  testWidgets('a first open offline: the offline line with retry; back '
      'online, it opens by itself', (tester) async {
    final fake = _FailingChatNotifier(
      error: const ChatException(
        status: 0,
        code: ChatException.network,
        message: ErrorCopy.generic,
      ),
    );
    final connectivity = StreamController<List<ConnectivityResult>>();
    addTearDown(connectivity.close);
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const BuddyChatScreen())],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer.test(
      overrides: [
        buddyChatProvider.overrideWith(() => fake),
        currentUserIdProvider.overrideWithValue(null),
        currentConnectivityProvider.overrideWithValue(
          () async => const [ConnectivityResult.none],
        ),
        connectivityChangesProvider.overrideWithValue(connectivity.stream),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: germanRouterApp(router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(ChatNotice.offline), findsOneWidget);
    expect(find.text(BuddyChatCopy.reloadFailed), findsNothing);
    await tester.tap(find.text(ErrorCopy.retry));
    await tester.pumpAndSettle();
    expect(fake.opened, hasLength(2));

    fake.error = null;
    connectivity.add(const [ConnectivityResult.wifi]);
    await tester.pumpAndSettle();
    expect(fake.opened, hasLength(3));
  });

  testWidgets('back in the app: a stale chat is asked for, only while it '
      'shows and no reply runs; the input stays', (tester) async {
    final fake = FakeBuddyChatNotifier(_openerState());
    await _pump(tester, fake);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BuddyChatScreen)),
    );
    await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Halb getippt');

    container.read(appForegroundProvider.notifier).state++;
    await tester.pump();
    expect(fake.staleChecks, 1);
    expect(_field(tester).controller!.text, 'Halb getippt');

    fake.emit(fake.current.copyWith(sending: true));
    await tester.pump();
    container.read(appForegroundProvider.notifier).state++;
    await tester.pump();
    expect(fake.staleChecks, 1);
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

  group('scrolling', () {
    List<ChatMessage> numbered(int from, int to) => [
      for (var i = from; i < to; i++)
        testChatMessage('m$i', text: 'Nachricht $i'),
    ];

    ScrollPosition list(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(RefreshIndicator),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    testWidgets('at the newest message, a growing reply stays in view', (
      tester,
    ) async {
      final fake = FakeBuddyChatNotifier(
        BuddyChatState(messages: numbered(10, 40), hasMore: true),
      );
      await _pump(tester, fake);
      expect(list(tester).pixels, list(tester).maxScrollExtent);

      fake.emit(
        fake.current.copyWith(
          sending: true,
          streamingText: List.filled(40, 'Wort').join(' '),
        ),
      );
      await tester.pumpAndSettle();

      expect(list(tester).maxScrollExtent, greaterThan(0));
      expect(list(tester).pixels, list(tester).maxScrollExtent);
    });

    testWidgets('scrolled up, a growing reply does not pull the user down', (
      tester,
    ) async {
      final fake = FakeBuddyChatNotifier(
        BuddyChatState(messages: numbered(10, 40), hasMore: true),
      );
      await _pump(tester, fake);
      await tester.drag(find.text('Nachricht 35'), const Offset(0, 300));
      await tester.pumpAndSettle();
      final reading = list(tester).pixels;
      expect(reading, lessThan(list(tester).maxScrollExtent));

      fake.emit(fake.current.copyWith(sending: true, streamingText: 'Schön'));
      await tester.pumpAndSettle();
      fake.emit(
        fake.current.copyWith(streamingText: List.filled(40, 'Wort').join(' ')),
      );
      await tester.pumpAndSettle();

      expect(list(tester).pixels, reading);
      expect(list(tester).pixels, lessThan(list(tester).maxScrollExtent));
    });

    testWidgets('a drag under way is not pulled down by a reply', (
      tester,
    ) async {
      final fake = FakeBuddyChatNotifier(
        BuddyChatState(messages: numbered(10, 40), hasMore: true),
      );
      await _pump(tester, fake);
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Nachricht 35')),
      );
      await drag.moveBy(const Offset(0, 30));
      await drag.moveBy(const Offset(0, 10));
      await tester.pump();
      final held = list(tester).pixels;

      fake.emit(
        fake.current.copyWith(
          sending: true,
          streamingText: List.filled(40, 'Wort').join(' '),
        ),
      );
      // Past any scroll the reply would start.
      await tester.pumpAndSettle();

      expect(list(tester).pixels, held);
      expect(list(tester).pixels, lessThan(list(tester).maxScrollExtent));
      await drag.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a drag that starts before a reply shows is not pulled down', (
      tester,
    ) async {
      final fake = FakeBuddyChatNotifier(
        BuddyChatState(messages: numbered(10, 40), hasMore: true),
      );
      await _pump(tester, fake);

      // The reply lands; before its frame the user starts to drag.
      fake.emit(
        fake.current.copyWith(
          sending: true,
          streamingText: List.filled(40, 'Wort').join(' '),
        ),
      );
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Nachricht 35')),
      );
      await drag.moveBy(const Offset(0, 30));
      await drag.moveBy(const Offset(0, 10));
      await tester.pumpAndSettle();

      expect(list(tester).pixels, lessThan(list(tester).maxScrollExtent));
      await drag.up();
      await tester.pumpAndSettle();
    });

    testWidgets('older messages load above, the reading position stays', (
      tester,
    ) async {
      final fake = _PagingChatNotifier(
        BuddyChatState(messages: numbered(10, 40), hasMore: true),
        older: numbered(0, 10),
      );
      await _pump(tester, fake);
      // To the top, then the pull.
      list(tester).jumpTo(0);
      await tester.pumpAndSettle();
      expect(find.text('Nachricht 10').hitTestable(), findsOneWidget);

      await tester.fling(find.text('Nachricht 10'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      expect(fake.olderLoads, 1);
      expect(fake.current.messages.first.id, 'm0');
      expect(find.text('Nachricht 10').hitTestable(), findsOneWidget);
      expect(find.text('Nachricht 0').hitTestable(), findsNothing);
    });
  });

  group('route', () {
    Future<GoRouter> openRoute(
      WidgetTester tester, {
      required bool enabled,
      String path = RoutePaths.buddyChat,
      Object? extra,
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
      final router = container.read(routerProvider)..go(path, extra: extra);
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

    testWidgets('the switch on: the reminder from the query, dictation '
        'from the extra', (tester) async {
      await openRoute(
        tester,
        enabled: true,
        path: RoutePaths.buddyChatWith(reminderId: 'r1'),
        extra: const BuddyChatDictation(),
      );

      final screen = tester.widget<BuddyChatScreen>(
        find.byType(BuddyChatScreen),
      );
      expect(screen.reminderId, 'r1');
      expect(screen.startDictation, isTrue);
    });

    testWidgets('a link\'s mic=1 or text= does nothing', (tester) async {
      await openRoute(
        tester,
        enabled: true,
        path: '${RoutePaths.buddyChat}?mic=1&text=Hallo',
      );

      final screen = tester.widget<BuddyChatScreen>(
        find.byType(BuddyChatScreen),
      );
      expect(screen.startDictation, isFalse);
      expect(_field(tester).controller!.text, isEmpty);
    });

    test('buddyChatWith leaves out what is not given', () {
      expect(RoutePaths.buddyChatWith(), RoutePaths.buddyChat);
    });
  });

  group('cards', _cardsTests);
}

/// A first load that fails: the provider's error state.
class _FailingChatNotifier extends FakeBuddyChatNotifier {
  _FailingChatNotifier({this.error = const _Opaque()})
    : super(const BuddyChatState());

  /// What the open fails with; null: it opens.
  Object? error;

  @override
  Future<void> open({String? reminderId}) async {
    await super.open(reminderId: reminderId);
    if (error case final e?) {
      state = AsyncError(e, StackTrace.empty);
    } else {
      state = const AsyncData(BuddyChatState());
    }
  }
}

class _Opaque implements Exception {
  const _Opaque();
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

/// [loadOlder] puts [older] above the messages on show.
class _PagingChatNotifier extends FakeBuddyChatNotifier {
  _PagingChatNotifier(super.initial, {required this.older});

  final List<ChatMessage> older;

  @override
  Future<void> loadOlder() async {
    await super.loadOlder();
    emit(
      current.copyWith(
        messages: [...older, ...current.messages],
        hasMore: false,
      ),
    );
  }
}

void _cardsTests() {
  final cards = fixtureEntryCards();

  testWidgets('a message\'s entry cards show under its bubble', (tester) async {
    final reply = testChatMessage('b1', text: 'Fünf Einträge', cards: cards);
    await _pump(
      tester,
      FakeBuddyChatNotifier(BuddyChatState(messages: [reply])),
    );

    expect(find.text('Alle 5 eintragen'), findsOneWidget);
    final bubble = tester.getRect(find.text('Fünf Einträge'));
    final group = tester.getRect(find.byType(EntryGroupCard));
    expect(group.top, greaterThan(bubble.bottom));
  });

  testWidgets('unreadable cards show nothing', (tester) async {
    // A reminder without its time.
    const reminder = ChatCard(
      id: 'r1',
      messageId: 'b1',
      groupId: 'g9',
      kind: ChatCardKind.reminder,
      state: ChatCardState.proposed,
      payload: {'text': 'Tee'},
    );
    final broken = cards[4].copyWith(groupId: 'g8', payload: const {});
    await _pump(
      tester,
      FakeBuddyChatNotifier(
        BuddyChatState(
          messages: [
            testChatMessage('b1', cards: [reminder, broken]),
          ],
        ),
      ),
    );

    expect(find.byType(ChatReplyCards), findsNothing);
  });

  testWidgets('a card of the running reply shows without any action; '
      'stored, it has them', (tester) async {
    final card = cards[4].copyWith(groupId: 'alone');
    final fake = FakeBuddyChatNotifier(
      BuddyChatState(
        messages: [_opener],
        sending: true,
        streamingText: 'Daraus habe ich',
        streamingCards: [card, cards[0], cards[1]],
      ),
    );
    await _pump(tester, fake);

    expect(find.text('Daraus habe ich'), findsOneWidget);
    expect(find.text('Schlecht geschlafen'), findsOneWidget);
    expect(find.text('250 ml Kaffee'), findsOneWidget);
    expect(find.text(EntryCardCopy.save), findsNothing);
    expect(find.text(EntryCardCopy.change), findsNothing);
    expect(find.byTooltip(EntryCardCopy.dismiss), findsNothing);
    expect(find.textContaining('eintragen'), findsNothing);
    expect(find.text(EntryGroupCard.checkOneByOne), findsNothing);
    expect(find.byIcon(Icons.check), findsNothing);

    // `done`: the stored message brings the cards.
    fake.emit(
      BuddyChatState(
        messages: [
          _opener,
          testChatMessage(
            'b1',
            text: 'Daraus habe ich',
            cards: [card, cards[0], cards[1]],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(EntryCardCopy.save), findsOneWidget);
    expect(find.text('Alle 2 eintragen'), findsOneWidget);
  });

  testWidgets('a card plays the header Buddy', (tester) async {
    await _pump(
      tester,
      FakeBuddyChatNotifier(
        BuddyChatState(messages: [testChatMessage('b1', cards: cards)]),
      ),
    );

    tester
        .widget<ChatReplyCards>(find.byType(ChatReplyCards))
        .onBuddy(BuddyAction.eat);
    await tester.pump();

    expect(_headerBuddy(tester).currentAction, BuddyAction.eat);
  });
}
