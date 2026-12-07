import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_bubble.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_memory_line.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';

/// Opens [BuddyChatScreen] with the chat [fake].
Future<void> _pump(WidgetTester tester, FakeBuddyChatNotifier fake) async {
  final router = GoRouter(
    initialLocation: '/chat',
    routes: [
      GoRoute(path: '/chat', builder: (_, _) => const BuddyChatScreen()),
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
}

void main() {
  testWidgets('a growing reply rebuilds only its own bubble', (tester) async {
    final fake = FakeBuddyChatNotifier(
      BuddyChatState(
        messages: [
          testChatMessage('u1', role: ChatRole.user, text: 'Kein Knoblauch'),
          testChatMessage('b1', text: 'Gemerkt, danke.'),
          testChatMessage('u2', role: ChatRole.user, text: 'Und heute?'),
        ],
        remembered: [
          (memory: testMemory('k1', 'Mag keinen Knoblauch'), replyId: 'b1'),
        ],
        sending: true,
      ),
    );
    await _pump(tester, fake);

    Widget stored(String id) =>
        tester.widget<ChatBubble>(find.byKey(ValueKey(id)));
    Widget memoryLine() =>
        tester.widget<ChatMemoryLine>(find.byKey(const ValueKey('memory-k1')));
    final before = [stored('u1'), stored('b1'), stored('u2'), memoryLine()];

    for (final text in ['Heute', 'Heute passt', 'Heute passt Reis.']) {
      fake.emit(fake.current.copyWith(streamingText: text));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(find.text('Heute passt Reis.'), findsOneWidget);
    final after = [stored('u1'), stored('b1'), stored('u2'), memoryLine()];
    for (final (i, widget) in after.indexed) {
      expect(identical(widget, before[i]), isTrue, reason: 'item $i rebuilt');
    }
  });

  testWidgets('a new message still shows (the list follows the chat)', (
    tester,
  ) async {
    final fake = FakeBuddyChatNotifier(
      BuddyChatState(
        messages: [testChatMessage('b1', text: 'Hallo')],
        sending: true,
        streamingText: 'Gleich',
      ),
    );
    await _pump(tester, fake);

    fake.emit(
      fake.current.copyWith(
        sending: false,
        streamingText: '',
        messages: [
          ...fake.current.messages,
          testChatMessage('b2', text: 'Gleich da.'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gleich da.'), findsOneWidget);
    expect(find.text('Gleich'), findsNothing);
  });

  testWidgets('older messages above keep the bubbles on show', (tester) async {
    final fake = FakeBuddyChatNotifier(
      BuddyChatState(
        messages: [testChatMessage('b5', text: 'Neu')],
        hasMore: true,
      ),
    );
    await _pump(tester, fake);
    final shown = tester.element(find.byKey(const ValueKey('b5')));

    fake.emit(
      fake.current.copyWith(
        messages: [
          testChatMessage('b4', text: 'Alt'),
          ...fake.current.messages,
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alt'), findsOneWidget);
    expect(
      identical(tester.element(find.byKey(const ValueKey('b5'))), shown),
      isTrue,
    );
  });
}
