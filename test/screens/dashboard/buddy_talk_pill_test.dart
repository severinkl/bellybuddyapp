import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/dashboard/widgets/buddy_talk_pill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final _extras = <Object?>[];

Future<List<String>> _pump(WidgetTester tester, {required bool enabled}) async {
  final pushed = <String>[];
  _extras.clear();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(
          body: Column(children: [Text('above'), BuddyTalkPill()]),
        ),
      ),
      GoRoute(
        path: '/buddy-chat',
        builder: (_, state) {
          pushed.add(state.uri.toString());
          _extras.add(state.extra);
          return const Scaffold(body: Text('stub chat'));
        },
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [buddyChatEnabledProvider.overrideWithValue(enabled)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  return pushed;
}

void main() {
  testWidgets('shows the hint with two buttons of at least 48 px', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, enabled: true);
    expect(find.text('Erzähl mir was …'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(
      tester.getSemantics(find.byKey(BuddyTalkPill.pillKey)),
      isSemantics(
        label: 'Mit dem Belly Buddy schreiben',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(BuddyTalkPill.micKey)),
      isSemantics(
        label: 'Dem Belly Buddy diktieren',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSize(find.byKey(BuddyTalkPill.pillKey)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byKey(BuddyTalkPill.micKey)).height,
      greaterThanOrEqualTo(48),
    );
    handle.dispose();
  });

  testWidgets('absent and without space while the switch is off', (
    tester,
  ) async {
    await _pump(tester, enabled: false);
    expect(find.byType(BuddyTalkPill), findsOneWidget);
    expect(find.byKey(BuddyTalkPill.pillKey), findsNothing);
    expect(tester.getSize(find.byType(BuddyTalkPill)), Size.zero);
  });

  testWidgets('a tap on the pill pushes the chat', (tester) async {
    final pushed = await _pump(tester, enabled: true);
    await tester.tap(find.byKey(BuddyTalkPill.pillKey));
    await tester.pumpAndSettle();
    expect(pushed, ['/buddy-chat']);
    // Pushed: back returns.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.text('above'), findsOneWidget);
  });

  testWidgets('a tap on the microphone pushes the chat with dictation '
      '(in the extra, not the URL)', (tester) async {
    final pushed = await _pump(tester, enabled: true);
    await tester.tap(find.byKey(BuddyTalkPill.micKey));
    await tester.pumpAndSettle();
    expect(pushed, ['/buddy-chat']);
    expect(_extras.single, isA<BuddyChatDictation>());
  });
}
