import 'dart:async';
import 'dart:typed_data';

import 'package:belly_buddy/models/chat/buddy_memory.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/logs.dart';
import '../helpers/riverpod_helpers.dart';

const _quota = ChatQuota(plus: false, tasterLeft: 3, dayLeft: 20);

ChatMessage _message(
  String id, {
  ChatRole role = ChatRole.buddy,
  String text = 'Hallo',
  BuddyMood? mood,
  BuddyAction? action,
  List<ChatCard> cards = const [],
}) => ChatMessage(
  id: id,
  role: role,
  text: text,
  mood: mood,
  action: action,
  hadImage: false,
  cards: cards,
  createdAt: DateTime.utc(2026, 12, 6, 9),
);

ChatCard _card(String id, {String messageId = 'b1'}) => ChatCard(
  id: id,
  messageId: messageId,
  groupId: 'g1',
  kind: ChatCardKind.note,
  state: ChatCardState.proposed,
  payload: const {'text': 'Notiz', 'tracked_at': '2026-12-06T09:00:00+00:00'},
);

BuddyMemory _memory(String id) =>
    BuddyMemory(id: id, fact: 'Mag Hafer', createdAt: DateTime.utc(2026, 12));

ChatStateDto _dto(
  List<ChatMessage> messages, {
  bool hasMore = false,
  List<String> chips = const [],
  ChatQuota quota = _quota,
}) => ChatStateDto(
  enabled: true,
  messages: messages,
  hasMore: hasMore,
  chips: chips,
  quota: quota,
);

const _disabled = ChatStateDto(
  enabled: false,
  messages: [],
  hasMore: false,
  chips: [],
  quota: null,
);

ChatException _error(int status, String code) =>
    ChatException(status: status, code: code, message: 'Fehler vom Server');

/// A fake route: `state` answers from [states] (the last one repeats),
/// `send` streams what the test adds to [turn].
class _FakeChatService extends Fake implements BuddyChatService {
  final states = <Object>[]; // ChatStateDto or ChatException
  final stateCalls = <({String? before, String? reminderId})>[];
  final sent = <String>[];
  final deletedMessages = <String>[];
  final deletedMemories = <String>[];
  int conversationDeletes = 0;
  ChatException? deleteError;
  StreamController<ChatEvent>? turn;

  @override
  Future<ChatStateDto> state({
    String? before,
    int limit = 50,
    String? reminderId,
  }) async {
    stateCalls.add((before: before, reminderId: reminderId));
    final answer = states.length > 1 ? states.removeAt(0) : states.first;
    if (answer is ChatException) throw answer;
    return answer as ChatStateDto;
  }

  @override
  Stream<ChatEvent> send({
    required String text,
    Uint8List? image,
    String? imageMime,
  }) {
    sent.add(text);
    turn = StreamController<ChatEvent>();
    return turn!.stream;
  }

  @override
  Future<void> deleteMessage(String id) async {
    if (deleteError case final e?) throw e;
    deletedMessages.add(id);
  }

  @override
  Future<void> deleteConversation() async {
    if (deleteError case final e?) throw e;
    conversationDeletes++;
  }

  @override
  Future<void> deleteMemory(String id) async {
    if (deleteError case final e?) throw e;
    deletedMemories.add(id);
  }
}

void main() {
  late _FakeChatService service;
  late SwitchableUserId user;
  late ProviderContainer container;
  late List<String> logs;

  final opener = _message('o1', role: ChatRole.opener, mood: BuddyMood.happy);
  final userMessage = _message('u1', role: ChatRole.user, text: 'Müsli');

  setUp(() {
    logs = captureLogs();
    service = _FakeChatService()..states.add(_dto([opener], chips: ['Tag']));
    user = SwitchableUserId();
    container = createContainer(
      overrides: [
        buddyChatServiceProvider.overrideWithValue(service),
        user.override,
      ],
    );
  });

  BuddyChatNotifier notifier() => container.read(buddyChatProvider.notifier);
  BuddyChatState current() => container.read(buddyChatProvider).requireValue;

  /// Opens the chat and starts sending [text] (the send in a record: a
  /// future of a future would flatten); the turn waits on
  /// [service.turn].
  Future<(Future<void>,)> startTurn([String text = 'Müsli']) async {
    container.listen(buddyChatProvider, (_, _) {});
    await container.read(buddyChatProvider.future);
    await notifier().open();
    final sending = notifier().send(text);
    await pumpEventQueue();
    return (sending,);
  }

  Future<void> emit(List<ChatEvent> events) async {
    for (final event in events) {
      service.turn!.add(event);
    }
    await pumpEventQueue();
  }

  group('open', () {
    test('loads messages, chips and quota', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open(reminderId: 'r1');

      final state = current();
      expect(state.messages, [opener]);
      expect(state.chips, ['Tag']);
      expect(state.quota, _quota);
      expect(state.enabled, isTrue);
      expect(state.sending, isFalse);
      expect(state.mood, BuddyMood.happy);
      expect(service.stateCalls.single.reminderId, 'r1');
    });

    test('is loading until the first answer', () async {
      await container.read(buddyChatProvider.future);
      final opening = notifier().open();

      expect(container.read(buddyChatProvider).isLoading, isTrue);
      await opening;
      expect(container.read(buddyChatProvider).hasValue, isTrue);
    });

    test('a first failure is the error', () async {
      service.states
        ..clear()
        ..add(_error(0, ChatException.network));
      await container.read(buddyChatProvider.future);
      await notifier().open();

      expect(container.read(buddyChatProvider).hasError, isTrue);
    });

    test('a switched-off chat shows as not enabled', () async {
      service.states
        ..clear()
        ..add(_disabled);
      await container.read(buddyChatProvider.future);
      await notifier().open();

      expect(current().enabled, isFalse);
      expect(current().messages, isEmpty);
    });

    test('the gates show as not enabled and as missing consent', () async {
      service.states
        ..clear()
        ..add(_error(503, 'chat_disabled'));
      await container.read(buddyChatProvider.future);
      await notifier().open();
      expect(current().enabled, isFalse);

      service.states
        ..clear()
        ..add(_error(403, 'no_consent'));
      await notifier().open();
      expect(current().needsConsent, isTrue);

      service.states
        ..clear()
        ..add(_dto([opener]));
      await notifier().open();
      expect(current().enabled, isTrue);
      expect(current().needsConsent, isFalse);
    });
  });

  group('send', () {
    test('a full turn ends with two more messages and empty streaming '
        'fields', () async {
      final (sending,) = await startTurn();
      await emit([ChatStarted(userMessage)]);

      expect(current().sending, isTrue);
      expect(current().messages, [opener, userMessage]);

      await emit([
        const ChatDelta('Müsli '),
        const ChatMood(BuddyMood.energetic, BuddyAction.celebrate),
        const ChatDelta('klingt gut.'),
      ]);
      expect(current().streamingText, 'Müsli klingt gut.');
      expect(current().mood, BuddyMood.energetic);
      expect(current().action, BuddyAction.celebrate);

      final reply = _message(
        'b1',
        text: 'Müsli klingt gut.',
        mood: BuddyMood.energetic,
        action: BuddyAction.celebrate,
      );
      const newQuota = ChatQuota(plus: false, tasterLeft: 2, dayLeft: 19);
      await emit([ChatDone(reply, newQuota)]);
      await service.turn!.close();
      await sending;

      final state = current();
      expect(state.messages, [opener, userMessage, reply]);
      expect(state.sending, isFalse);
      expect(state.streamingText, isEmpty);
      expect(state.streamingCards, isEmpty);
      expect(state.quota, newQuota);
      expect(state.mood, BuddyMood.energetic);
      expect(state.chips, isEmpty);
      expect(state.failure, isNull);
      expect(state.unsentText, isNull);
      expect(service.sent, ['Müsli']);
    });

    test('cards arriving mid-stream show in streamingCards and end up on '
        'the message', () async {
      final (sending,) = await startTurn();
      final card = _card('c1');
      await emit([ChatStarted(userMessage), ChatCardShown(card)]);

      expect(current().streamingCards, [card]);

      final reply = _message('b1', cards: [card]);
      await emit([ChatDone(reply, _quota)]);
      await sending;

      expect(current().streamingCards, isEmpty);
      expect(current().messages.last.cards, [card]);
    });

    test('a failed turn removes the message and restores the text', () async {
      final (sending,) = await startTurn('Mein Bauch');
      await emit([
        ChatStarted(userMessage),
        const ChatDelta('Hm'),
        const ChatFailed('ai_busy', 'Gerade ist viel los.'),
      ]);
      await sending;

      final state = current();
      expect(state.messages, [opener]);
      expect(state.failure, 'Gerade ist viel los.');
      expect(state.unsentText, 'Mein Bauch');
      expect(state.sending, isFalse);
      expect(state.streamingText, isEmpty);
    });

    test('a broken stream whose turn completed on the server: no duplicate, '
        'no restored text', () async {
      final (sending,) = await startTurn();
      final reply = _message('b1');
      service.states
        ..clear()
        ..add(_dto([opener, userMessage, reply]));
      await emit([ChatStarted(userMessage), const ChatDelta('Mü')]);
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      final state = current();
      expect(state.messages, [opener, userMessage, reply]);
      expect(state.failure, isNull);
      expect(state.unsentText, isNull);
      expect(state.sending, isFalse);
      expect(state.streamingText, isEmpty);
    });

    test('a broken stream whose turn did not complete restores the '
        'text', () async {
      final (sending,) = await startTurn('Mein Bauch');
      service.states
        ..clear()
        ..add(_dto([opener]));
      await emit([ChatStarted(userMessage)]);
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      expect(current().messages, [opener]);
      expect(current().failure, isNotNull);
      expect(current().unsentText, 'Mein Bauch');
      // Only the outcome is logged, never the chat text.
      expect(logs, isNotEmpty);
      expect(logs.join('\n'), isNot(contains('Bauch')));
    });

    test('busy refreshes and restores the text', () async {
      final (sending,) = await startTurn('Mein Bauch');
      service.turn!.addError(_error(409, 'busy'));
      await sending;

      expect(service.stateCalls, hasLength(2));
      expect(current().failure, isNotNull);
      expect(current().unsentText, 'Mein Bauch');
    });

    test('a second send while sending is ignored', () async {
      final (sending,) = await startTurn('Eins');
      await notifier().send('Zwei');

      expect(service.sent, ['Eins']);
      await emit([ChatStarted(userMessage), ChatDone(_message('b1'), _quota)]);
      await sending;
    });

    test('an empty message is not sent', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      await notifier().send('   ');

      expect(service.sent, isEmpty);
    });

    test('daily_limit sets no day left and no failure', () async {
      final (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(429, 'daily_limit'));
      await sending;

      expect(current().quota.dayLeft, 0);
      expect(current().quota.tasterLeft, 3);
      expect(current().failure, isNull);
      expect(current().unsentText, 'Hallo');
      expect(current().sending, isFalse);
    });

    test('plus_required sets no taster left and no failure', () async {
      final (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(402, 'plus_required'));
      await sending;

      expect(current().quota.tasterLeft, 0);
      expect(current().failure, isNull);
    });

    test('the gates are not turn failures', () async {
      var (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(403, 'no_consent'));
      await sending;
      expect(current().needsConsent, isTrue);
      expect(current().failure, isNull);
      expect(current().unsentText, 'Hallo');

      sending = notifier().send('Nochmal');
      await pumpEventQueue();
      service.turn!.addError(_error(503, 'chat_disabled'));
      await sending;
      expect(current().enabled, isFalse);
      expect(current().failure, isNull);
    });

    test('a network failure sets a failure line', () async {
      final (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(0, ChatException.network));
      await sending;

      expect(current().failure, isNotNull);
      expect(current().unsentText, 'Hallo');
    });

    test('memories of the turn are collected; a removed one goes', () async {
      final (sending,) = await startTurn();
      await emit([
        ChatStarted(userMessage),
        ChatMemoryAdded(_memory('k1')),
        ChatMemoryAdded(_memory('k2')),
        const ChatMemoryRemoved('k1'),
        ChatDone(_message('b1'), _quota),
      ]);
      await sending;

      expect(current().justRemembered.map((m) => m.id), ['k2']);
    });
  });

  test('user change clears the state', () async {
    final (sending,) = await startTurn();
    await emit([ChatStarted(userMessage), const ChatDelta('Mü')]);

    user.set(container, 'other-user');
    await container.read(buddyChatProvider.future);
    expect(current().messages, isEmpty);
    expect(current().sending, isFalse);

    // The old turn's rest lands nowhere.
    await emit([ChatDone(_message('b1'), _quota)]);
    await sending;
    expect(current().messages, isEmpty);
  });

  test('undoMemory deletes and removes from justRemembered', () async {
    final (sending,) = await startTurn();
    await emit([
      ChatStarted(userMessage),
      ChatMemoryAdded(_memory('k1')),
      ChatDone(_message('b1'), _quota),
    ]);
    await sending;

    await notifier().undoMemory('k1');

    expect(service.deletedMemories, ['k1']);
    expect(current().justRemembered, isEmpty);
  });

  test('loadOlder prepends', () async {
    service.states
      ..clear()
      ..add(_dto([opener], hasMore: true, chips: ['Tag']))
      ..add(_dto([_message('old1'), _message('old2')]));
    await container.read(buddyChatProvider.future);
    await notifier().open();
    await notifier().loadOlder();

    expect(service.stateCalls.last.before, 'o1');
    expect(current().messages.map((m) => m.id), ['old1', 'old2', 'o1']);
    expect(current().hasMore, isFalse);
    expect(current().chips, ['Tag']);

    await notifier().loadOlder();
    expect(service.stateCalls, hasLength(2));
  });

  test('replaceCard replaces a card in a message and while '
      'streaming', () async {
    final stored = _card('c1', messageId: 'o1');
    service.states
      ..clear()
      ..add(
        _dto([
          _message('o1', cards: [stored]),
        ]),
      );
    final (sending,) = await startTurn();
    final streaming = _card('c2');
    await emit([ChatStarted(userMessage), ChatCardShown(streaming)]);

    notifier().replaceCard(stored.copyWith(state: ChatCardState.saved));
    notifier().replaceCard(streaming.copyWith(state: ChatCardState.dismissed));

    expect(current().messages.first.cards.single.state, ChatCardState.saved);
    expect(current().streamingCards.single.state, ChatCardState.dismissed);
    await emit([ChatDone(_message('b1'), _quota)]);
    await sending;
  });

  test('deleteMessage removes the message', () async {
    await container.read(buddyChatProvider.future);
    await notifier().open();
    await notifier().deleteMessage('o1');

    expect(service.deletedMessages, ['o1']);
    expect(current().messages, isEmpty);
  });

  test('a failed delete keeps the message and throws', () async {
    await container.read(buddyChatProvider.future);
    await notifier().open();
    service.deleteError = _error(0, ChatException.network);

    await expectLater(
      notifier().deleteMessage('o1'),
      throwsA(isA<ChatException>()),
    );
    expect(current().messages, [opener]);
  });

  test('deleteConversation empties the chat', () async {
    await container.read(buddyChatProvider.future);
    await notifier().open();
    await notifier().deleteConversation();

    expect(service.conversationDeletes, 1);
    expect(current().messages, isEmpty);
    expect(current().chips, isEmpty);
    expect(current().hasMore, isFalse);
  });

  test('refresh replaces the messages', () async {
    await container.read(buddyChatProvider.future);
    await notifier().open();
    service.states
      ..clear()
      ..add(_dto([opener, _message('b9')]));
    await notifier().refresh();

    expect(current().messages.map((m) => m.id), ['o1', 'b9']);
  });

  test('refresh while a turn runs does nothing', () async {
    final (sending,) = await startTurn();
    await emit([ChatStarted(userMessage)]);
    await notifier().refresh();

    expect(service.stateCalls, hasLength(1));
    expect(current().messages, [opener, userMessage]);
    await emit([ChatDone(_message('b1'), _quota)]);
    await sending;
  });
}
