import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_photo.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/providers/app_foreground_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/dictation_provider.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_chips.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_input_bar.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_mic_button.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_notice.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_plus_card.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/services/photo_picker.dart';
import 'package:belly_buddy/services/plus/plus_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_host.dart';
import '../../helpers/buddy_chat_fakes.dart';
import '../../helpers/dictation_fakes.dart';
import '../../helpers/fake_photo_picker.dart';
import '../../helpers/logs.dart';
import '../../helpers/riverpod_helpers.dart';

const _plusLine = 'Mit Belly Buddy Plus kannst du jeden Tag mit mir schreiben.';
const _dayLine =
    'Für heute haben wir genug geplaudert. Morgen bin ich wieder für dich da.';

ChatQuota _taster(int left) =>
    ChatQuota(plus: false, tasterLeft: left, dayLeft: 60);

const _plusUser = ChatQuota(plus: true, dayLeft: 60);
const _plusSpent = ChatQuota(plus: true, dayLeft: 0);

BuddyChatState _state(ChatQuota quota, {List<ChatMessage>? messages}) =>
    BuddyChatState(
      quota: quota,
      messages:
          messages ??
          [
            testChatMessage('u1', role: ChatRole.user, text: 'Hallo'),
            testChatMessage('b1', text: 'Hallo, wie geht es dir?'),
          ],
    );

/// Counts the visits of `/plus`; the page closes on a tap.
final _plusVisits = <int>[];

Future<ProviderContainer> _pump(
  WidgetTester tester,
  BuddyChatNotifier chat, {
  FakeDictationService? dictation,
}) async {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const BuddyChatScreen()),
      GoRoute(
        path: '/plus',
        builder: (context, _) {
          _plusVisits.add(1);
          return Scaffold(
            body: TextButton(
              onPressed: context.pop,
              child: const Text('paywall-close'),
            ),
          );
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      buddyChatProvider.overrideWith(() => chat),
      if (dictation != null)
        dictationServiceProvider.overrideWithValue(dictation),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// A 1x1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// Opens the chat on [container] (and again, after [_leave]).
Future<void> _mount(WidgetTester tester, ProviderContainer container) async {
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const BuddyChatScreen())],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
}

ProviderContainer _containerWith(FakeBuddyChatNotifier chat) =>
    ProviderContainer.test(
      overrides: [buddyChatProvider.overrideWith(() => chat)],
    );

String _fieldText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(ChatInputBar.fieldKey))
    .controller!
    .text;

/// A service for the real notifier: `state` answers [quota], `send` is
/// refused with [refusal].
class _RefusingService extends Fake implements BuddyChatService {
  _RefusingService(this.refusal);

  ChatQuota quota = _taster(2);
  final ChatException refusal;

  /// What `send` was given, and a failure of `state` (null: it answers).
  final sent = <({String text, bool photo})>[];
  ChatException? stateError;
  int stateCalls = 0;

  /// While set, the refusal comes only once the test completes it.
  Completer<void>? hold;

  @override
  Future<ChatStateDto> state({
    String? before,
    int limit = 50,
    String? reminderId,
  }) async {
    stateCalls++;
    if (stateError case final e?) throw e;
    return _dto();
  }

  ChatStateDto _dto() => ChatStateDto(
    enabled: true,
    // A buddy reply: no large Buddy (its animation never settles).
    messages: [testChatMessage('b1', text: 'Hallo, wie geht es dir?')],
    hasMore: false,
    chips: const [],
    quota: quota,
    busy: false,
  );

  @override
  Stream<ChatEvent> send({
    required String text,
    Uint8List? image,
    String? imageMime,
  }) {
    sent.add((text: text, photo: image != null));
    final hold = this.hold;
    return hold == null
        ? Stream.error(refusal)
        : Stream.fromFuture(hold.future.then<ChatEvent>((_) => throw refusal));
  }
}

const _failed = ChatException(
  status: 500,
  code: 'server_error',
  message: 'Fehler vom Server',
);
const _noPlus = ChatException(
  status: 402,
  code: 'plus_required',
  message: 'Plus nötig',
);
const _noDay = ChatException(
  status: 429,
  code: 'daily_limit',
  message: 'Limit',
);

/// The chat on the real notifier over [service], with a photo to pick.
Future<ProviderContainer> _pumpReal(
  WidgetTester tester,
  _RefusingService service,
) async {
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const BuddyChatScreen())],
  );
  addTearDown(router.dispose);
  captureLogs();
  SharedPreferences.setMockInitialValues({});
  final user = SwitchableUserId();
  final container = createContainer(
    overrides: [
      buddyChatServiceProvider.overrideWithValue(service),
      photoPickerProvider.overrideWithValue(
        FakePhotoPicker(result: MemoryXFile(_png, 'teller.png')),
      ),
      user.override,
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _pickPhoto(WidgetTester tester) async {
  await tester.tap(find.byKey(ChatInputBar.photoKey));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Aus Galerie wählen'));
  await tester.pumpAndSettle();
}

Future<void> _tapSend(WidgetTester tester, {String? text}) async {
  if (text != null) {
    await tester.enterText(find.byKey(ChatInputBar.fieldKey), text);
    await tester.pump();
  }
  await tester.tap(find.byKey(ChatInputBar.sendKey));
  await tester.pumpAndSettle();
}

BuddyChatState _chatState(ProviderContainer c) =>
    c.read(buddyChatProvider).requireValue;

void main() {
  setUp(_plusVisits.clear);

  group('the taster line', () {
    testWidgets('shows from 5 down to 1, under the input', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_state(_taster(5))));
      expect(find.text('Noch 5 Nachrichten zum Ausprobieren'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Noch 5 Nachrichten zum Ausprobieren')).dy,
        greaterThan(tester.getBottomLeft(find.byType(TextField)).dy),
      );
    });

    testWidgets('one message left is singular', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_state(_taster(1))));
      expect(find.text('Noch 1 Nachricht zum Ausprobieren'), findsOneWidget);
      expect(find.byKey(ChatInputBar.fieldKey), findsOneWidget);
    });

    testWidgets('above 5 nothing shows', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_state(_taster(6))));
      expect(find.textContaining('zum Ausprobieren'), findsNothing);
      expect(find.byKey(ChatInputBar.fieldKey), findsOneWidget);
    });

    testWidgets('no taster (paywall off) and Plus show no line', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(_state(const ChatQuota(plus: false, dayLeft: 9))),
      );
      expect(find.textContaining('zum Ausprobieren'), findsNothing);
      await _pump(tester, FakeBuddyChatNotifier(_state(_plusUser)));
      expect(find.textContaining('zum Ausprobieren'), findsNothing);
    });

    testWidgets('appearing between turns keeps the field and its focus', (
      tester,
    ) async {
      final chat = FakeBuddyChatNotifier(_state(_taster(8)));
      await _pump(tester, chat);
      await tester.tap(find.byKey(ChatInputBar.fieldKey));
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Noch ein');
      await tester.pump();

      chat.emit(_state(_taster(5)));
      await tester.pump();

      expect(find.text('Noch 5 Nachrichten zum Ausprobieren'), findsOneWidget);
      expect(_fieldText(tester), 'Noch ein');
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
    });

    testWidgets('a Plus user never sees taster wording', (tester) async {
      // Core sends no taster for Plus; a stale one must not show.
      await _pump(
        tester,
        FakeBuddyChatNotifier(
          _state(const ChatQuota(plus: true, tasterLeft: 3, dayLeft: 60)),
        ),
      );
      expect(find.textContaining('zum Ausprobieren'), findsNothing);
      expect(find.byKey(ChatInputBar.fieldKey), findsOneWidget);
    });
  });

  group('the taster is used up', () {
    testWidgets('a card replaces the whole input', (tester) async {
      await _pump(tester, FakeBuddyChatNotifier(_state(_taster(0))));

      expect(find.text(_plusLine), findsOneWidget);
      expect(find.text('Plus ansehen'), findsOneWidget);
      expect(find.byKey(ChatInputBar.fieldKey), findsNothing);
      expect(find.byKey(ChatInputBar.photoKey), findsNothing);
      expect(find.byKey(ChatInputBar.sendKey), findsNothing);
      expect(find.byKey(ChatMicButtonKeys.button), findsNothing);
      expect(find.textContaining('zum Ausprobieren'), findsNothing);
      expect(find.textContaining('geplaudert'), findsNothing);
    });

    testWidgets('the card is announced as a live region', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, FakeBuddyChatNotifier(_state(_taster(0))));
      final node = tester.getSemantics(find.text(_plusLine));
      expect(node.flagsCollection.isLiveRegion, isTrue);
      expect(find.bySemanticsLabel('Plus ansehen'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('Plus ansehen opens the paywall; a return without a purchase '
        'loads again and shows no error', (tester) async {
      final chat = FakeBuddyChatNotifier(_state(_taster(0)));
      await _pump(tester, chat);
      expect(chat.opened, [null]);

      await tester.tap(find.byKey(ChatPlusCard.openKey));
      await tester.pumpAndSettle();
      expect(_plusVisits, hasLength(1));
      expect(find.text('paywall-close'), findsOneWidget);

      await tester.tap(find.text('paywall-close'));
      await tester.pumpAndSettle();

      expect(chat.opened, [null, null]);
      expect(find.text(_plusLine), findsOneWidget);
      expect(find.byType(ChatNotice), findsNothing);
      expect(chat.current.failure, isNull);
    });

    testWidgets('after a purchase the input is back, without leaving', (
      tester,
    ) async {
      final chat = _OpeningChat(_state(_taster(0)), after: _state(_plusUser));
      await _pump(tester, chat);

      await tester.tap(find.byKey(ChatPlusCard.openKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('paywall-close'));
      await tester.pumpAndSettle();

      expect(find.byKey(ChatInputBar.fieldKey), findsOneWidget);
      expect(find.text(_plusLine), findsNothing);
    });

    testWidgets('older messages and cards stay usable; chips are gone', (
      tester,
    ) async {
      final opener = testChatMessage(
        'o1',
        role: ChatRole.opener,
        text: 'Hallo! Wie geht es dir?',
      );
      final reply = testChatMessage(
        'b1',
        text: 'Ich schlage das vor.',
        cards: [
          testChatCard('c1', ChatCardKind.reminder, {
            'remind_at': DateTime.now()
                .add(const Duration(hours: 3))
                .toUtc()
                .toIso8601String(),
            'text': 'Tee trinken',
          }),
        ],
      );
      final chat = FakeBuddyChatNotifier(
        _state(
          _taster(0),
          messages: [opener, reply],
        ).copyWith(chips: const ['Tag erzählen']),
      );
      await _pump(tester, chat);

      expect(find.text('Ich schlage das vor.'), findsOneWidget);
      expect(find.text('Tee trinken'), findsOneWidget);
      expect(find.byType(ChatChips), findsNothing);
      expect(find.text('Tag erzählen'), findsNothing);
      // The list still scrolls and long press still opens its actions.
      await tester.longPress(find.text('Ich schlage das vor.'));
      await tester.pumpAndSettle();
      expect(find.text('Kopieren'), findsOneWidget);
    });

    testWidgets('typed text is kept and back with the input', (tester) async {
      final chat = FakeBuddyChatNotifier(_state(_taster(2)));
      await _pump(tester, chat);
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Mein Entwurf');
      await tester.pump();

      chat.emit(_state(_taster(0)));
      await tester.pump();
      expect(find.byKey(ChatInputBar.fieldKey), findsNothing);

      chat.emit(_state(_plusUser));
      await tester.pump();
      expect(_fieldText(tester), 'Mein Entwurf');
    });

    testWidgets('running dictation stops when the input goes', (tester) async {
      final dictation = FakeDictationService();
      final chat = FakeBuddyChatNotifier(_state(_taster(2)));
      final container = await _pump(tester, chat, dictation: dictation);
      await tester.tap(find.byKey(ChatMicButtonKeys.button));
      await tester.pumpAndSettle();
      expect(dictation.listening, isTrue);

      chat.emit(_state(_taster(0)));
      await tester.pumpAndSettle();

      expect(dictation.listening, isFalse);
      expect(container.read(dictationProvider), DictationState.idle);
    });
  });

  group('a refusal during send', () {
    Future<void> sendHallo(WidgetTester tester) async {
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Hallo Buddy');
      await tester.pump();
      await tester.tap(find.byKey(ChatInputBar.sendKey));
      await tester.pumpAndSettle();
    }

    Future<void> pumpReal(WidgetTester tester, BuddyChatService service) async {
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const BuddyChatScreen()),
        ],
      );
      addTearDown(router.dispose);
      captureLogs();
      SharedPreferences.setMockInitialValues({});
      final user = SwitchableUserId();
      final container = createContainer(
        overrides: [
          buddyChatServiceProvider.overrideWithValue(service),
          user.override,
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

    testWidgets('402 plus_required: the card, no failure line', (tester) async {
      await pumpReal(
        tester,
        _RefusingService(
          const ChatException(
            status: 402,
            code: 'plus_required',
            message: 'Plus nötig',
          ),
        ),
      );
      await sendHallo(tester);

      expect(find.text(_plusLine), findsOneWidget);
      expect(find.byKey(ChatInputBar.fieldKey), findsNothing);
      expect(find.text('Nochmal'), findsNothing);
      expect(find.text('Plus nötig'), findsNothing);
    });

    testWidgets('429 daily_limit: the friendly line, no failure line', (
      tester,
    ) async {
      final service = _RefusingService(
        const ChatException(status: 429, code: 'daily_limit', message: 'Limit'),
      )..quota = _plusUser;
      await pumpReal(tester, service);
      await sendHallo(tester);

      expect(find.text(_dayLine), findsOneWidget);
      expect(find.byKey(ChatInputBar.fieldKey), findsNothing);
      expect(find.text('Nochmal'), findsNothing);
    });

    testWidgets(
      '429 daily_limit for a taster user: the line, no failure line',
      (tester) async {
        final service = _RefusingService(
          const ChatException(
            status: 429,
            code: 'daily_limit',
            message: 'Limit',
          ),
        )..quota = _taster(3);
        await pumpReal(tester, service);
        await sendHallo(tester);

        expect(find.text(_dayLine), findsOneWidget);
        expect(find.byKey(ChatInputBar.fieldKey), findsNothing);
        expect(find.byKey(ChatPlusCard.openKey), findsNothing);
        expect(find.text('Nochmal'), findsNothing);
        expect(find.text('Limit'), findsNothing);
      },
    );

    testWidgets('the refused text is back in the field with the input', (
      tester,
    ) async {
      final chat = FakeBuddyChatNotifier(_state(_plusUser));
      await _pump(tester, chat);
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Hallo Buddy');
      await tester.pump();

      // What the notifier does with a 429: no day left, the text unsent.
      chat.emit(_state(_plusSpent).copyWith(unsentText: 'Hallo Buddy'));
      await tester.pump();
      expect(find.text(_dayLine), findsOneWidget);

      chat.emit(_state(_plusUser));
      await tester.pump();
      expect(_fieldText(tester), 'Hallo Buddy');
    });
  });

  group('a failed turn with a photo (real notifier)', () {
    testWidgets('text and photo are back in the input', (tester) async {
      final service = _RefusingService(_failed)..quota = _plusUser;
      final container = await _pumpReal(tester, service);
      await _pickPhoto(tester);
      await _tapSend(tester, text: 'Mein Teller');

      expect(_fieldText(tester), 'Mein Teller');
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
      final state = _chatState(container);
      expect(state.unsentText, isNull);
      expect(state.unsentPhoto, isNull);
      // The failed message's photo is not a sent photo.
      expect(state.photoTurns, isEmpty);
      expect(service.sent.single, (text: 'Mein Teller', photo: true));
    });

    testWidgets('a photo alone comes back', (tester) async {
      final service = _RefusingService(_failed)..quota = _plusUser;
      final container = await _pumpReal(tester, service);
      await _pickPhoto(tester);
      await _tapSend(tester);

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
      expect(_fieldText(tester), isEmpty);
      expect(_chatState(container).photoTurns, isEmpty);
      expect(_chatState(container).unsentPhoto, isNull);
      // „Nochmal“ sends the photo again.
      await tester.tap(find.text('Nochmal'));
      await tester.pumpAndSettle();
      expect(service.sent.map((s) => s.photo), [true, true]);
    });

    testWidgets('402 and 429 keep text and photo for the input', (
      tester,
    ) async {
      final service = _RefusingService(_noPlus);
      final container = await _pumpReal(tester, service);
      await _pickPhoto(tester);
      await _tapSend(tester, text: 'Mein Teller');
      expect(find.text(_plusLine), findsOneWidget);
      expect(_chatState(container).photoTurns, isEmpty);

      // The user got Plus; the day is spent.
      service
        ..quota = _plusSpent
        ..stateError = null;
      await container.read(buddyChatProvider.notifier).open();
      await tester.pumpAndSettle();
      expect(find.text(_dayLine), findsOneWidget);

      service.quota = _plusUser;
      await container.read(buddyChatProvider.notifier).open();
      await tester.pumpAndSettle();
      expect(_fieldText(tester), 'Mein Teller');
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
    });

    testWidgets('429 with text and photo: the line, both back with the '
        'input', (tester) async {
      final service = _RefusingService(_noDay)..quota = _plusUser;
      final container = await _pumpReal(tester, service);
      await _pickPhoto(tester);
      await _tapSend(tester, text: 'Mein Teller');
      expect(find.text(_dayLine), findsOneWidget);
      expect(_chatState(container).photoTurns, isEmpty);

      service.quota = _plusUser;
      await container.read(buddyChatProvider.notifier).open();
      // The refusal set no day left; core says there is room again.
      await tester.pumpAndSettle();
      expect(_fieldText(tester), 'Mein Teller');
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
    });

    testWidgets('a failure while typing: „Nochmal“ sends what the field '
        'holds; a later unrelated failure does not send', (tester) async {
      final service = _RefusingService(_failed)
        ..quota = _plusUser
        ..hold = Completer<void>();
      final container = await _pumpReal(tester, service);
      await _tapSend(tester, text: 'Alt');
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Neu');
      service.hold!.complete();
      await tester.pumpAndSettle();

      expect(_fieldText(tester), 'Neu');
      expect(_chatState(container).unsentText, isNull);
      service.hold = null;
      await tester.tap(find.text('Nochmal'));
      await tester.pumpAndSettle();
      expect(service.sent.map((s) => s.text), ['Alt', 'Neu']);

      // The retry failed again, then an unrelated failure line shows.
      service.stateError = _failed;
      await container.read(buddyChatProvider.notifier).refresh();
      await tester.pumpAndSettle();
      final calls = service.stateCalls;
      await tester.tap(find.text('Nochmal'));
      await tester.pumpAndSettle();
      expect(service.sent.map((s) => s.text), ['Alt', 'Neu']);
      expect(service.stateCalls, greaterThan(calls));
    });

    testWidgets('„Nochmal“ with the field empty sends the failed text', (
      tester,
    ) async {
      final service = _RefusingService(_failed)
        ..quota = _plusUser
        ..hold = Completer<void>();
      await _pumpReal(tester, service);
      await _tapSend(tester, text: 'Alt');
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), '  ');
      service.hold!.complete();
      await tester.pumpAndSettle();
      service.hold = null;

      await tester.tap(find.text('Nochmal'));
      await tester.pumpAndSettle();
      expect(service.sent.map((s) => s.text), ['Alt', 'Alt']);
    });
  });

  group('the daily limit', () {
    testWidgets('a line replaces the input; the Plus card does not show', (
      tester,
    ) async {
      await _pump(tester, FakeBuddyChatNotifier(_state(_plusSpent)));

      expect(find.text(_dayLine), findsOneWidget);
      expect(find.byKey(ChatInputBar.fieldKey), findsNothing);
      expect(find.byKey(ChatInputBar.sendKey), findsNothing);
      expect(find.byKey(ChatPlusCard.openKey), findsNothing);
    });

    testWidgets('the line is a live region', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, FakeBuddyChatNotifier(_state(_plusSpent)));
      expect(
        tester.getSemantics(find.text(_dayLine)).flagsCollection.isLiveRegion,
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('a user without Plus and without taster is limited by the '
        'day too (paywall off)', (tester) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(_state(const ChatQuota(plus: false, dayLeft: 0))),
      );
      expect(find.text(_dayLine), findsOneWidget);
    });

    testWidgets('a taster user with no day left sees the line too', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(
          _state(const ChatQuota(plus: false, tasterLeft: 3, dayLeft: 0)),
        ),
      );
      expect(find.text(_dayLine), findsOneWidget);
      expect(find.byKey(ChatInputBar.fieldKey), findsNothing);
      expect(find.byKey(ChatPlusCard.openKey), findsNothing);
      expect(find.textContaining('zum Ausprobieren'), findsNothing);
    });

    testWidgets('a used-up taster wins over the day: the Plus card', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeBuddyChatNotifier(
          _state(const ChatQuota(plus: false, tasterLeft: 0, dayLeft: 0)),
        ),
      );
      expect(find.text(_plusLine), findsOneWidget);
      expect(find.text(_dayLine), findsNothing);
    });

    testWidgets('coming back to the app asks again; with room left the '
        'input returns', (tester) async {
      final chat = _OpeningChat(_state(_plusSpent), after: _state(_plusUser));
      final container = await _pump(tester, chat);
      expect(chat.opened, [null]);
      expect(find.text(_dayLine), findsOneWidget);

      container.read(appForegroundProvider.notifier).state++;
      await tester.pumpAndSettle();

      expect(chat.opened, [null, null]);
      expect(find.byKey(ChatInputBar.fieldKey), findsOneWidget);
    });

    testWidgets('coming back asks again for a taster user too', (tester) async {
      final chat = _OpeningChat(
        _state(const ChatQuota(plus: false, tasterLeft: 3, dayLeft: 0)),
        after: _state(_taster(3)),
      );
      final container = await _pump(tester, chat);
      expect(find.text(_dayLine), findsOneWidget);

      container.read(appForegroundProvider.notifier).state++;
      await tester.pumpAndSettle();

      expect(chat.opened, [null, null]);
      expect(find.byKey(ChatInputBar.fieldKey), findsOneWidget);
    });

    testWidgets('coming back asks nothing while the input is there', (
      tester,
    ) async {
      final chat = FakeBuddyChatNotifier(_state(_plusUser));
      final container = await _pump(tester, chat);

      container.read(appForegroundProvider.notifier).state++;
      await tester.pumpAndSettle();

      expect(chat.opened, [null]);
    });
  });

  group('opening the chat again', () {
    testWidgets('an unsent text of the notifier goes into the input', (
      tester,
    ) async {
      final chat = FakeBuddyChatNotifier(
        _state(_plusUser).copyWith(unsentText: 'Hallo Buddy'),
      );
      await _pump(tester, chat);
      expect(_fieldText(tester), 'Hallo Buddy');
      expect(chat.sent, isEmpty);
    });

    testWidgets('a deleted restored text does not come back', (tester) async {
      final chat = FakeBuddyChatNotifier(
        _state(_plusUser).copyWith(unsentText: 'Hallo Buddy'),
      );
      final container = _containerWith(chat);
      await _mount(tester, container);
      expect(_fieldText(tester), 'Hallo Buddy');
      // The notifier handed it over.
      expect(chat.current.unsentText, isNull);

      await tester.enterText(find.byKey(ChatInputBar.fieldKey), '');
      await _leave(tester);
      await _mount(tester, container);

      expect(_fieldText(tester), isEmpty);
    });

    testWidgets('a removed restored photo does not come back', (tester) async {
      final chat = FakeBuddyChatNotifier(
        _state(_plusUser).copyWith(
          unsentText: 'Teller',
          unsentPhoto: ChatPhoto(bytes: _png, mime: 'image/png'),
        ),
      );
      final container = _containerWith(chat);
      await _mount(tester, container);
      expect(find.byKey(ChatInputBar.photoPreviewKey), findsOneWidget);
      expect(chat.current.unsentPhoto, isNull);

      await tester.tap(find.byKey(ChatInputBar.removePhotoKey));
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), '');
      await _leave(tester);
      await _mount(tester, container);

      expect(find.byKey(ChatInputBar.photoPreviewKey), findsNothing);
      expect(_fieldText(tester), isEmpty);
    });

    testWidgets('at most 4000 characters (code points); the counter from '
        '3600 on', (tester) async {
      final container = _containerWith(
        FakeBuddyChatNotifier(_state(_plusUser)),
      );
      await _mount(tester, container);
      final field = find.byKey(ChatInputBar.fieldKey);

      await tester.enterText(field, 'a' * 3599);
      await tester.pump();
      expect(find.textContaining('/ 4000'), findsNothing);

      await tester.enterText(field, 'a' * 3600);
      await tester.pump();
      expect(find.text('3600 / 4000'), findsOneWidget);

      // Emoji are one code point each, two UTF-16 units.
      await tester.enterText(field, '😀' * 4100);
      await tester.pump();
      expect(_fieldText(tester).runes.length, 4000);
      expect(find.text('4000 / 4000'), findsOneWidget);
    });

    testWidgets('a failed turn arriving while the screen is open comes back '
        'once, and „Nochmal“ still sends it', (tester) async {
      final chat = FakeBuddyChatNotifier(_state(_plusUser));
      final container = _containerWith(chat);
      await _mount(tester, container);

      chat.emit(
        _state(_plusUser).copyWith(
          failure: BuddyChatCopy.connectionLost,
          unsentText: 'Hallo Buddy',
        ),
      );
      await tester.pumpAndSettle();
      expect(_fieldText(tester), 'Hallo Buddy');
      expect(chat.current.unsentText, isNull);

      await tester.tap(find.text('Nochmal'));
      await tester.pumpAndSettle();
      expect(chat.sent, ['Hallo Buddy']);
    });

    testWidgets('typing: the field is not overwritten, and „Nochmal“ sends '
        'what it holds', (tester) async {
      final chat = FakeBuddyChatNotifier(_state(_plusUser));
      final container = _containerWith(chat);
      await _mount(tester, container);
      await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Neu');

      chat.emit(
        _state(
          _plusUser,
        ).copyWith(failure: BuddyChatCopy.connectionLost, unsentText: 'Alt'),
      );
      await tester.pumpAndSettle();

      // The field is not overwritten and the notifier keeps nothing ...
      expect(_fieldText(tester), 'Neu');
      expect(chat.current.unsentText, isNull);
      // ... and „Nochmal“ sends the field's text.
      await tester.tap(find.text('Nochmal'));
      await tester.pumpAndSettle();
      expect(chat.sent, ['Neu']);
    });

    testWidgets('it waits behind the line until the input is back', (
      tester,
    ) async {
      final chat = FakeBuddyChatNotifier(
        _state(_plusSpent).copyWith(unsentText: 'Hallo Buddy'),
      );
      await _pump(tester, chat);
      expect(find.text(_dayLine), findsOneWidget);
      chat.emit(_state(_plusUser).copyWith(unsentText: 'Hallo Buddy'));
      await tester.pump();
      expect(_fieldText(tester), 'Hallo Buddy');
      expect(chat.sent, isEmpty);
    });
  });

  test('the Plus benefit list has the chat line: daily, not unlimited '
      '(Plus has a day limit too)', () {
    const line = 'Jeden Tag mit dem Belly Buddy schreiben';
    expect(PlusCopy.benefits, contains(line));
    expect(PlusCopy.benefits.last, isNot(line));
  });

  test('the free line offers a taster, not messages every day', () {
    expect(
      PlusCopy.free,
      'Immer gratis: Mahlzeiten, Getränke, Bauchgefühl und Klo eintragen, '
      'dein Tagebuch, Streaks und ein paar Nachrichten zum Ausprobieren an '
      'den Belly Buddy.',
    );
  });

  group('ChatQuota', () {
    test('the taster hint is for 1 to 5 without Plus', () {
      expect(_taster(0).tasterHint, isNull);
      expect(_taster(1).tasterHint, 1);
      expect(_taster(5).tasterHint, 5);
      expect(_taster(6).tasterHint, isNull);
      expect(
        const ChatQuota(plus: true, tasterLeft: 3, dayLeft: 5).tasterHint,
        isNull,
      );
    });

    test('the day limit counts for everyone but a used-up taster', () {
      expect(_plusSpent.dayLimitReached, isTrue);
      expect(const ChatQuota(plus: false, dayLeft: 0).dayLimitReached, isTrue);
      expect(
        const ChatQuota(plus: false, tasterLeft: 3, dayLeft: 0).dayLimitReached,
        isTrue,
      );
      expect(
        const ChatQuota(plus: false, tasterLeft: 0, dayLeft: 0).dayLimitReached,
        isFalse,
      );
      expect(_plusUser.dayLimitReached, isFalse);
      expect(_taster(3).dayLimitReached, isFalse);
    });

    test('the whole table for a user without Plus', () {
      // tasterLeft -> (dayLeft 0 shows, dayLeft 1 shows)
      const cases = <int?, (String, String)>{
        null: ('day', 'input'),
        0: ('card', 'card'),
        1: ('day', 'input'),
        5: ('day', 'input'),
        6: ('day', 'input'),
      };
      String shows(ChatQuota q) => q.tasterUsedUp
          ? 'card'
          : q.dayLimitReached
          ? 'day'
          : 'input';
      cases.forEach((taster, expected) {
        expect(
          shows(ChatQuota(plus: false, tasterLeft: taster, dayLeft: 0)),
          expected.$1,
          reason: 'tasterLeft $taster, dayLeft 0',
        );
        expect(
          shows(ChatQuota(plus: false, tasterLeft: taster, dayLeft: 1)),
          expected.$2,
          reason: 'tasterLeft $taster, dayLeft 1',
        );
      });
    });

    test('the quota before the first answer refuses nothing', () {
      expect(ChatQuota.open.inputReplaced, isFalse);
      expect(const BuddyChatState().quota.inputReplaced, isFalse);
    });
  });
}

/// A chat that answers the first open with [initial] and every later one
/// with [after].
class _OpeningChat extends FakeBuddyChatNotifier {
  _OpeningChat(super.initial, {required this.after});

  final BuddyChatState after;

  @override
  Future<void> open({String? reminderId}) async {
    await super.open(reminderId: reminderId);
    if (opened.length > 1) emit(after);
  }
}
