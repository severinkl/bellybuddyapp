import 'dart:async';

import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_bubble.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_menu.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/message_actions_sheet.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/report_sheet.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';
import '../../helpers/logs.dart';

final _user = testChatMessage('u1', role: ChatRole.user, text: 'Mir ist übel');
final _buddy = testChatMessage('b1', text: 'Das tut mir leid.');
final _opener = testChatMessage(
  'o1',
  role: ChatRole.opener,
  text: 'Hallo! Wie geht es dir?',
);

BuddyChatState _talk({bool sending = false, String streaming = ''}) =>
    BuddyChatState(
      messages: [_user, _buddy],
      sending: sending,
      streamingText: streaming,
    );

/// The chat over a home page; the memory page is a stub.
Future<FakeBuddyMemoryService> _pump(
  WidgetTester tester,
  FakeBuddyChatNotifier fake, {
  FakeBuddyMemoryService? service,
}) async {
  captureLogs();
  final memory = service ?? FakeBuddyMemoryService();
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(path: '/chat', builder: (_, _) => const BuddyChatScreen()),
      GoRoute(
        path: RoutePaths.buddyMemory,
        builder: (_, _) => const Scaffold(body: Text('memory-sentinel')),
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
      currentUserIdProvider.overrideWithValue('u1'),
      buddyChatProvider.overrideWith(() => fake),
      buddyChatServiceProvider.overrideWithValue(memory),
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
  return memory;
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(ChatMenu.menuKey));
  await tester.pumpAndSettle();
}

Future<void> _longPress(WidgetTester tester, String text) async {
  await tester.longPress(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  group('header menu', () {
    testWidgets('has its three entries in order', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_talk()));
      await _openMenu(tester);

      final memory = tester.getTopLeft(find.text('Was Buddy über mich weiß'));
      final reminders = tester.getTopLeft(find.text('Erinnerungen'));
      final delete = tester.getTopLeft(find.text('Gespräch löschen'));
      expect(memory.dy, lessThan(reminders.dy));
      expect(reminders.dy, lessThan(delete.dy));
    });

    testWidgets('„Erinnerungen“ opens the reminders page', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_talk()));
      await _openMenu(tester);

      await tester.tap(find.text('Erinnerungen'));
      await tester.pumpAndSettle();

      expect(find.text('reminders-sentinel'), findsOneWidget);
    });

    testWidgets('„Was Buddy über mich weiß“ opens the memory page', (
      tester,
    ) async {
      await _pump(tester, FakeBuddyChatNotifier(_talk()));
      await _openMenu(tester);

      await tester.tap(find.text('Was Buddy über mich weiß'));
      await tester.pumpAndSettle();

      expect(find.text('memory-sentinel'), findsOneWidget);
    });

    testWidgets('no „Gespräch löschen“ while a reply runs', (tester) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(_talk(sending: true, streaming: 'Hm …')),
      );
      await _openMenu(tester);

      expect(find.text('Was Buddy über mich weiß'), findsOneWidget);
      expect(find.text('Gespräch löschen'), findsNothing);
    });

    testWidgets('the confirmation can be cancelled', (tester) async {
      final fake = FakeBuddyChatNotifier(_talk());
      await _pump(tester, fake);
      await _openMenu(tester);

      await tester.tap(find.text('Gespräch löschen'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Das ganze Gespräch löschen? Was der Buddy sich gemerkt hat, '
          'bleibt.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      expect(fake.conversationDeletes, 0);
      expect(find.text(_buddy.text), findsOneWidget);
    });

    testWidgets('deleting the conversation empties it and asks for a fresh '
        'opener', (tester) async {
      final fake = FakeBuddyChatNotifier(_talk());
      await _pump(tester, fake);
      final opensBefore = fake.opened.length;
      await _openMenu(tester);

      await tester.tap(find.text('Gespräch löschen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();

      expect(fake.conversationDeletes, 1);
      expect(fake.opened.length, opensBefore + 1);
      expect(find.text(_buddy.text), findsNothing);
      expect(find.text(_user.text), findsNothing);
    });

    testWidgets('a fresh opener shows after the delete', (tester) async {
      final fake = _OpenerAfterDelete(_talk(), _opener);
      await _pump(tester, fake);
      await _openMenu(tester);

      await tester.tap(find.text('Gespräch löschen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();

      expect(find.text(_opener.text), findsOneWidget);
      expect(find.text(_buddy.text), findsNothing);
    });

    testWidgets('a failed delete keeps the chat and says so', (tester) async {
      final fake = FakeBuddyChatNotifier(_talk())..deleteError = chatOffline;
      await _pump(tester, fake);
      await _openMenu(tester);

      await tester.tap(find.text('Gespräch löschen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();

      expect(find.text(_buddy.text), findsOneWidget);
      expect(find.text(ErrorCopy.actionFailed('Löschen')), findsOneWidget);
    });
  });

  group('long press on a message', () {
    testWidgets('a Buddy message: copy, report, delete', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_talk()));
      await _longPress(tester, _buddy.text);

      expect(find.byKey(MessageActionsCopy.copyKey), findsOneWidget);
      expect(find.byKey(MessageActionsCopy.reportKey), findsOneWidget);
      expect(find.byKey(MessageActionsCopy.deleteKey), findsOneWidget);
    });

    testWidgets('the opener can be reported too', (tester) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(BuddyChatState(messages: [_opener])),
      );
      await _longPress(tester, _opener.text);

      expect(find.byKey(MessageActionsCopy.reportKey), findsOneWidget);
    });

    testWidgets('a photo-only message has no „Kopieren“; with nothing to '
        'offer no sheet opens', (tester) async {
      final photoOnly = testChatMessage(
        'u2',
        role: ChatRole.user,
        text: '',
      ).copyWith(hadImage: true);
      final fake = FakeBuddyChatNotifier(
        BuddyChatState(messages: [photoOnly, _buddy]),
      );
      await _pump(tester, fake);

      await tester.longPress(find.byKey(ChatBubble.photoTagKey));
      await tester.pumpAndSettle();
      expect(find.byKey(MessageActionsCopy.copyKey), findsNothing);
      expect(find.byKey(MessageActionsCopy.deleteKey), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      // A reply runs: no delete, no report for the user's, no text.
      fake.emit(
        BuddyChatState(
          messages: [photoOnly, _buddy],
          sending: true,
          streamingText: 'Hm',
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(ChatBubble.photoTagKey));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('the bubble exposes the long press to assistive tech', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, FakeBuddyChatNotifier(_talk()));

      final bubble = find.byType(ChatBubble).last;
      final node = find
          .descendant(of: bubble, matching: find.byType(Semantics))
          .first;
      final exposed = tester.widget<Semantics>(node);
      expect(exposed.properties.onLongPress, isNotNull);
      expect(ChatBubble.longPressHint, 'Aktionen für diese Nachricht');
      expect(
        tester
            .getSemantics(node)
            .getSemanticsData()
            .hasAction(SemanticsAction.longPress),
        isTrue,
      );

      tester.semantics.longPress(
        find.semantics.byAction(SemanticsAction.longPress).last,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(MessageActionsCopy.copyKey), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a visible „more“ button on Buddy and opener messages opens '
        'the same sheet; none on the user\'s or the streaming reply', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        FakeBuddyChatNotifier(
          BuddyChatState(
            messages: [_opener, _user, _buddy],
            sending: true,
            streamingText: 'Ich schaue',
          ),
        ),
      );

      expect(find.byKey(const ValueKey('more-o1')), findsOneWidget);
      expect(find.byKey(const ValueKey('more-b1')), findsOneWidget);
      expect(find.byKey(const ValueKey('more-u1')), findsNothing);
      expect(find.bySemanticsLabel(ChatBubble.longPressHint), findsNWidgets(2));
      expect(
        tester.getSize(find.byKey(const ValueKey('more-b1'))),
        const Size(48, 48),
      );

      await tester.tap(find.byKey(const ValueKey('more-b1')));
      await tester.pumpAndSettle();
      expect(find.byKey(MessageActionsCopy.reportKey), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the user message has no „Antwort melden“', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_talk()));
      await _longPress(tester, _user.text);

      expect(find.byKey(MessageActionsCopy.reportKey), findsNothing);
      expect(find.byKey(MessageActionsCopy.deleteKey), findsOneWidget);
    });

    testWidgets('while a reply runs: no delete, report stays', (tester) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(_talk(sending: true, streaming: 'Hm …')),
      );
      await _longPress(tester, _buddy.text);

      expect(find.byKey(MessageActionsCopy.deleteKey), findsNothing);
      expect(find.byKey(MessageActionsCopy.reportKey), findsOneWidget);
    });

    testWidgets('the reply that still streams has no actions', (tester) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(_talk(sending: true, streaming: 'Ich denke …')),
      );
      await tester.longPress(find.text('Ich denke …'));
      await tester.pumpAndSettle();

      expect(find.byKey(MessageActionsCopy.copyKey), findsNothing);
      // It stays plain selectable text.
      expect(find.widgetWithText(SelectableText, 'Ich denke …'), findsOne);
    });

    testWidgets('a stored message is no selectable text (no fight)', (
      tester,
    ) async {
      await _pump(tester, FakeBuddyChatNotifier(_talk()));

      expect(find.widgetWithText(SelectableText, _buddy.text), findsNothing);
      expect(
        tester
            .widget<GestureDetector>(
              find
                  .descendant(
                    of: find.byType(ChatBubble).last,
                    matching: find.byType(GestureDetector),
                  )
                  .first,
            )
            .onLongPress,
        isNotNull,
      );
    });

    testWidgets('„Löschen“ removes the message', (tester) async {
      final fake = FakeBuddyChatNotifier(_talk());
      await _pump(tester, fake);
      await _longPress(tester, _buddy.text);

      await tester.tap(find.byKey(MessageActionsCopy.deleteKey));
      await tester.pumpAndSettle();

      expect(fake.deletedMessages, ['b1']);
      expect(find.text(_buddy.text), findsNothing);
      expect(find.text(_user.text), findsOneWidget);
    });

    testWidgets('a failed delete keeps the message and says so', (
      tester,
    ) async {
      final fake = FakeBuddyChatNotifier(_talk())..deleteError = chatOffline;
      await _pump(tester, fake);
      await _longPress(tester, _buddy.text);

      await tester.tap(find.byKey(MessageActionsCopy.deleteKey));
      await tester.pumpAndSettle();

      expect(find.text(_buddy.text), findsOneWidget);
      expect(find.text(ErrorCopy.actionFailed('Löschen')), findsOneWidget);
    });

    testWidgets('„Kopieren“ puts the text on the clipboard', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _pump(tester, FakeBuddyChatNotifier(_talk()));
      await _longPress(tester, _buddy.text);

      await tester.tap(find.byKey(MessageActionsCopy.copyKey));
      await tester.pumpAndSettle();

      expect(copied, _buddy.text);
    });
  });

  group('report', () {
    Future<FakeBuddyMemoryService> openReport(
      WidgetTester tester, {
      FakeBuddyMemoryService? service,
    }) async {
      final memory = await _pump(
        tester,
        FakeBuddyChatNotifier(_talk()),
        service: service,
      );
      await _longPress(tester, _buddy.text);
      await tester.tap(find.byKey(MessageActionsCopy.reportKey));
      await tester.pumpAndSettle();
      return memory;
    }

    testWidgets('sends the comment, closes and thanks', (tester) async {
      final service = await openReport(tester);
      await tester.enterText(
        find.byKey(ReportSheet.commentKey),
        '  Das war falsch.  ',
      );

      await tester.tap(find.byKey(ReportSheet.sendKey));
      await tester.pumpAndSettle();

      expect(service.reports, [(id: 'b1', comment: 'Das war falsch.')]);
      expect(find.byType(ReportSheet), findsNothing);
      expect(find.text('Danke, das schauen wir uns an.'), findsOneWidget);
    });

    testWidgets('without a comment it sends none', (tester) async {
      final service = await openReport(tester);

      await tester.tap(find.byKey(ReportSheet.sendKey));
      await tester.pumpAndSettle();

      expect(service.reports, [(id: 'b1', comment: null)]);
    });

    testWidgets('the comment stops at 2000 characters, with a counter', (
      tester,
    ) async {
      await openReport(tester);
      await tester.enterText(
        find.byKey(ReportSheet.commentKey),
        List.filled(2100, 'a').join(),
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(ReportSheet.commentKey),
      );
      expect(field.controller!.text.length, 2000);
      expect(find.text('2000 / 2000'), findsOneWidget);
    });

    testWidgets('a failure keeps the sheet open with the line', (tester) async {
      final service = FakeBuddyMemoryService();
      await openReport(tester, service: service);
      service.error = chatOffline;
      await tester.enterText(find.byKey(ReportSheet.commentKey), 'Falsch');

      await tester.tap(find.byKey(ReportSheet.sendKey));
      await tester.pumpAndSettle();

      expect(find.byType(ReportSheet), findsOneWidget);
      expect(find.text(BuddyChatCopy.offline), findsOneWidget);
      // The text is still there to send again.
      expect(find.text('Falsch'), findsOneWidget);
      expect(find.text('Danke, das schauen wir uns an.'), findsNothing);

      service.error = const ChatException(
        status: 500,
        code: ChatException.unknown,
        message: 'x',
      );
      await tester.tap(find.byKey(ReportSheet.sendKey));
      await tester.pumpAndSettle();
      expect(find.text(ReportSheet.failed), findsOneWidget);
    });

    testWidgets('„Senden“ is off while sending, and sends once', (
      tester,
    ) async {
      final service = FakeBuddyMemoryService();
      await openReport(tester, service: service);
      service.gate = Completer<void>();

      await tester.tap(find.byKey(ReportSheet.sendKey));
      await tester.pump();
      final button = tester.widget<ElevatedButton>(
        find.byKey(ReportSheet.sendKey),
      );
      expect(button.onPressed, isNull);

      service.gate!.complete();
      await tester.pumpAndSettle();
      expect(service.reports, hasLength(1));
    });

    testWidgets('a reply can be reported again', (tester) async {
      final service = await openReport(tester);
      await tester.tap(find.byKey(ReportSheet.sendKey));
      await tester.pumpAndSettle();

      await _longPress(tester, _buddy.text);
      await tester.tap(find.byKey(MessageActionsCopy.reportKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ReportSheet.sendKey));
      await tester.pumpAndSettle();

      expect(service.reports, hasLength(2));
    });
  });

  group('route', () {
    Future<GoRouter> openRoute(
      WidgetTester tester,
      bool enabled, {
      String path = RoutePaths.buddyMemory,
    }) async {
      captureLogs();
      final container = ProviderContainer.test(
        overrides: [
          ...baseOverrides(),
          buddyChatEnabledProvider.overrideWithValue(enabled),
          buddyChatServiceProvider.overrideWithValue(FakeBuddyMemoryService()),
          buddyChatProvider.overrideWith(() => FakeBuddyChatNotifier(_talk())),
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

    testWidgets('the switch off: the memory page goes to Home', (tester) async {
      final router = await openRoute(tester, false);

      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        RoutePaths.dashboard,
      );
    });

    testWidgets('the switch on: the memory page opens', (tester) async {
      final router = await openRoute(tester, true);

      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        RoutePaths.buddyMemory,
      );
    });

    testWidgets('the reminders page: Home while off, open while on', (
      tester,
    ) async {
      var router = await openRoute(
        tester,
        false,
        path: RoutePaths.buddyReminders,
      );
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        RoutePaths.dashboard,
      );

      router = await openRoute(tester, true, path: RoutePaths.buddyReminders);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        RoutePaths.buddyReminders,
      );
    });
  });
}

/// After the conversation delete, `open()` brings [opener] (the backend
/// creates one when due).
class _OpenerAfterDelete extends FakeBuddyChatNotifier {
  _OpenerAfterDelete(super.initial, this.opener);

  final ChatMessage opener;

  @override
  Future<void> open({String? reminderId}) async {
    await super.open(reminderId: reminderId);
    if (conversationDeletes > 0) {
      emit(current.copyWith(messages: [opener]));
    }
  }
}
