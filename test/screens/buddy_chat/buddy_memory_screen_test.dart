import 'dart:async';

import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/buddy_memory_provider.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_memory_screen.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/common/bb_async_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';
import '../../helpers/logs.dart';

final _facts = [
  testMemory('m1', 'Mag keinen Knoblauch'),
  testMemory('m2', 'Trinkt morgens Kaffee'),
];

/// The memory page over a home page, the chat showing [chat].
Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeBuddyMemoryService service, {
  FakeBuddyChatNotifier? chat,
}) async {
  // The failures log their outcome; keep it off the console.
  captureLogs();
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(path: '/memory', builder: (_, _) => const BuddyMemoryScreen()),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      currentUserIdProvider.overrideWithValue('u1'),
      buddyChatServiceProvider.overrideWithValue(service),
      buddyChatProvider.overrideWith(
        () => chat ?? FakeBuddyChatNotifier(const BuddyChatState()),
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
  unawaited(router.push('/memory'));
  await tester.pumpAndSettle();
  return container;
}

void main() {
  test('a reload that answers after the page closed is dropped', () async {
    captureLogs();
    final service = FakeBuddyMemoryService(_facts);
    final container = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue('u1'),
        buddyChatServiceProvider.overrideWithValue(service),
      ],
    );
    final page = container.listen(buddyMemoryProvider, (_, _) {});
    await container.read(buddyMemoryProvider.future);
    final gate = service.gate = Completer<void>();
    final reloading = container.read(buddyMemoryProvider.notifier).reload();
    // The page closes while the answer is under way.
    page.close();
    await pumpEventQueue();

    gate.complete();
    await expectLater(reloading, completes);
  });

  testWidgets('lists the facts as the server gives them, with the intro', (
    tester,
  ) async {
    final service = FakeBuddyMemoryService(_facts);
    await _pump(tester, service);

    expect(find.text(BuddyMemoryScreen.title), findsOneWidget);
    expect(find.text(BuddyMemoryScreen.intro), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Mag keinen Knoblauch')).dy,
      lessThan(tester.getTopLeft(find.text('Trinkt morgens Kaffee')).dy),
    );
    expect(find.byKey(BuddyMemoryScreen.deleteAllKey), findsOneWidget);
    expect(service.loads, 1);
  });

  testWidgets('loads again each time it opens', (tester) async {
    final service = FakeBuddyMemoryService(_facts);
    await _pump(tester, service);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    service.memoryList.add(testMemory('m3', 'Neu dazu'));

    final context = tester.element(find.text('home-sentinel'));
    unawaited(GoRouter.of(context).push('/memory'));
    await tester.pumpAndSettle();

    expect(service.loads, 2);
    expect(find.text('Neu dazu'), findsOneWidget);
  });

  testWidgets('each delete control names its fact', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, FakeBuddyMemoryService(_facts));

    expect(
      find.bySemanticsLabel('Löschen: Mag keinen Knoblauch'),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('deleting one fact removes it and its „Gemerkt“ line', (
    tester,
  ) async {
    final service = FakeBuddyMemoryService(_facts);
    final chat = FakeBuddyChatNotifier(
      BuddyChatState(
        remembered: [
          (memory: _facts[0], replyId: null),
          (memory: _facts[1], replyId: null),
        ],
      ),
    );
    await _pump(tester, service, chat: chat);

    await tester.tap(find.byKey(BuddyMemoryScreen.deleteKey('m1')));
    await tester.pumpAndSettle();

    expect(service.deletedMemories, ['m1']);
    expect(find.text('Mag keinen Knoblauch'), findsNothing);
    expect(find.text('Trinkt morgens Kaffee'), findsOneWidget);
    expect(chat.current.justRemembered.map((m) => m.id), ['m2']);
  });

  testWidgets('a failed delete brings the fact back and says so', (
    tester,
  ) async {
    final service = FakeBuddyMemoryService(_facts);
    final chat = FakeBuddyChatNotifier(
      BuddyChatState(remembered: [(memory: _facts[0], replyId: null)]),
    );
    await _pump(tester, service, chat: chat);
    service.error = chatOffline;

    await tester.tap(find.byKey(BuddyMemoryScreen.deleteKey('m1')));
    await tester.pumpAndSettle();

    expect(find.text('Mag keinen Knoblauch'), findsOneWidget);
    expect(find.text(ErrorCopy.actionFailed('Löschen')), findsOneWidget);
    expect(service.deletedMemories, isEmpty);
    // The line with its undo stays: the fact is not gone.
    expect(chat.current.justRemembered.map((m) => m.id), ['m1']);
  });

  testWidgets('the fact is gone from the list while the call runs', (
    tester,
  ) async {
    final service = FakeBuddyMemoryService(_facts);
    await _pump(tester, service);
    service.gate = Completer<void>();

    await tester.tap(find.byKey(BuddyMemoryScreen.deleteKey('m1')));
    await tester.pump();

    expect(find.text('Mag keinen Knoblauch'), findsNothing);
    service.gate!.complete();
    await tester.pumpAndSettle();
  });

  group('overlapping deletes', () {
    final threeFacts = [..._facts, testMemory('m3', 'Isst abends spät')];

    Future<void> confirmDeleteAll(WidgetTester tester) async {
      await tester.tap(find.byKey(BuddyMemoryScreen.deleteAllKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pump();
    }

    testWidgets('two single deletes, one failing: only it comes back, in '
        'its place', (tester) async {
      final service = FakeBuddyMemoryService(threeFacts)
        ..deleteGates['m1'] = Completer<void>()
        ..deleteGates['m2'] = Completer<void>()
        ..failingDeletes.add('m1');
      await _pump(tester, service);

      await tester.tap(find.byKey(BuddyMemoryScreen.deleteKey('m1')));
      await tester.pump();
      await tester.tap(find.byKey(BuddyMemoryScreen.deleteKey('m2')));
      await tester.pump();
      expect(find.text('Isst abends spät'), findsOneWidget);
      expect(find.text('Mag keinen Knoblauch'), findsNothing);
      expect(find.text('Trinkt morgens Kaffee'), findsNothing);

      service.deleteGates['m2']!.complete();
      await tester.pump();
      service.deleteGates['m1']!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Mag keinen Knoblauch'), findsOneWidget);
      expect(find.text('Trinkt morgens Kaffee'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Mag keinen Knoblauch')).dy,
        lessThan(tester.getTopLeft(find.text('Isst abends spät')).dy),
      );
      expect(find.text(ErrorCopy.actionFailed('Löschen')), findsOneWidget);
    });

    testWidgets('„Alles löschen“ went through, a single delete fails after '
        'it: nothing comes back, no failure line', (tester) async {
      final service = FakeBuddyMemoryService(threeFacts)
        ..deleteGates['m1'] = Completer<void>()
        ..failingDeletes.add('m1')
        ..deleteAllGate = Completer<void>();
      await _pump(tester, service);

      await tester.tap(find.byKey(BuddyMemoryScreen.deleteKey('m1')));
      await tester.pump();
      await confirmDeleteAll(tester);
      service.deleteAllGate!.complete();
      await tester.pump();
      service.deleteGates['m1']!.complete();
      await tester.pumpAndSettle();

      expect(find.text(BuddyMemoryScreen.empty), findsOneWidget);
      expect(find.text('Mag keinen Knoblauch'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('„Alles löschen“ fails after a single delete went '
        'through: only what the server still has comes back', (tester) async {
      final service = FakeBuddyMemoryService(threeFacts)
        ..deleteGates['m1'] = Completer<void>()
        ..deleteAllGate = Completer<void>()
        ..failDeleteAll = true;
      await _pump(tester, service);

      await tester.tap(find.byKey(BuddyMemoryScreen.deleteKey('m1')));
      await tester.pump();
      await confirmDeleteAll(tester);
      service.deleteGates['m1']!.complete();
      await tester.pump();
      service.deleteAllGate!.complete();
      await tester.pumpAndSettle();

      expect(find.text('Mag keinen Knoblauch'), findsNothing);
      expect(find.text('Trinkt morgens Kaffee'), findsOneWidget);
      expect(find.text('Isst abends spät'), findsOneWidget);
      expect(find.text(ErrorCopy.actionFailed('Löschen')), findsOneWidget);
    });
  });

  group('alles löschen', () {
    testWidgets('asks first; cancel keeps everything', (tester) async {
      final service = FakeBuddyMemoryService(_facts);
      await _pump(tester, service);

      await tester.tap(find.byKey(BuddyMemoryScreen.deleteAllKey));
      await tester.pumpAndSettle();
      expect(find.text(BuddyMemoryScreen.deleteAllBody), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      expect(service.deletedAll, 0);
      expect(find.text('Mag keinen Knoblauch'), findsOneWidget);
    });

    testWidgets('confirmed: empties the list, the chat lines and shows the '
        'empty state', (tester) async {
      final service = FakeBuddyMemoryService(_facts);
      final chat = FakeBuddyChatNotifier(
        BuddyChatState(remembered: [(memory: _facts[0], replyId: null)]),
      );
      await _pump(tester, service, chat: chat);

      await tester.tap(find.byKey(BuddyMemoryScreen.deleteAllKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();

      expect(service.deletedAll, 1);
      expect(find.text(BuddyMemoryScreen.empty), findsOneWidget);
      expect(find.byKey(BuddyMemoryScreen.deleteAllKey), findsNothing);
      expect(chat.current.justRemembered, isEmpty);
    });

    testWidgets('a failure brings the facts back', (tester) async {
      final service = FakeBuddyMemoryService(_facts);
      await _pump(tester, service);
      service.error = chatOffline;

      await tester.tap(find.byKey(BuddyMemoryScreen.deleteAllKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();

      expect(find.text('Mag keinen Knoblauch'), findsOneWidget);
      expect(find.text('Trinkt morgens Kaffee'), findsOneWidget);
      expect(find.text(ErrorCopy.actionFailed('Löschen')), findsOneWidget);
    });
  });

  testWidgets('no facts: the empty state and no „Alles löschen“', (
    tester,
  ) async {
    await _pump(tester, FakeBuddyMemoryService());

    expect(find.text(BuddyMemoryScreen.empty), findsOneWidget);
    expect(find.byKey(BuddyMemoryScreen.deleteAllKey), findsNothing);
  });

  testWidgets('a failed load shows the error with a retry that works', (
    tester,
  ) async {
    final service = FakeBuddyMemoryService(_facts)..error = chatOffline;
    await _pump(tester, service);
    expect(find.byType(BbErrorState), findsOneWidget);

    await tester.tap(find.text(ErrorCopy.retry));
    await tester.pumpAndSettle();

    expect(find.text('Mag keinen Knoblauch'), findsOneWidget);
    expect(service.loads, 2);
  });

  testWidgets('shows the loading state while it loads', (tester) async {
    final service = FakeBuddyMemoryService(_facts)..gate = Completer<void>();
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const BuddyMemoryScreen()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserIdProvider.overrideWithValue('u1'),
          buddyChatServiceProvider.overrideWithValue(service),
        ],
        child: germanRouterApp(router),
      ),
    );
    await tester.pump();

    expect(find.byType(BbLoadingState), findsOneWidget);
    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Mag keinen Knoblauch'), findsOneWidget);
  });
}
