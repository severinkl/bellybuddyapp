import 'dart:async';
import 'dart:typed_data';

import 'package:belly_buddy/models/chat/buddy_memory.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_photo.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/chat_card_results.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fixtures.dart';
import '../helpers/logs.dart';
import '../helpers/riverpod_helpers.dart';

/// Five rounds, a millisecond apart.
const _polling = BuddyChatPolling(
  interval: Duration(milliseconds: 1),
  limit: Duration(milliseconds: 5),
);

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
  bool busy = false,
}) => ChatStateDto(
  enabled: true,
  messages: messages,
  hasMore: hasMore,
  chips: chips,
  quota: quota,
  busy: busy,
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
  /// ChatStateDto, ChatException, or a `Completer<ChatStateDto>` the test
  /// completes (an answer in flight).
  final states = <Object>[];
  final stateCalls = <({String? before, String? reminderId})>[];
  final sent = <String>[];
  final deletedMessages = <String>[];
  final deletedMemories = <String>[];
  int conversationDeletes = 0;
  ChatException? deleteError;
  StreamController<ChatEvent>? turn;
  final resolved = <(String, ChatCardState, String?)>[];

  /// Thrown by [resolveCard] when set.
  ChatException? resolveError;

  @override
  Future<({ChatCard card, ChatReminder? reminder})> resolveCard(
    String id,
    ChatCardState state, {
    String? entryId,
  }) async {
    resolved.add((id, state, entryId));
    if (resolveError case final e?) throw e;
    return (
      card: _card(id).copyWith(state: state, entryId: entryId),
      reminder: null,
    );
  }

  @override
  Future<ChatStateDto> state({
    String? before,
    int limit = 50,
    String? reminderId,
  }) async {
    stateCalls.add((before: before, reminderId: reminderId));
    final answer = states.length > 1 ? states.removeAt(0) : states.first;
    if (answer is ChatException) throw answer;
    if (answer is Completer<ChatStateDto>) return answer.future;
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
    SharedPreferences.setMockInitialValues({});
    logs = captureLogs();
    service = _FakeChatService()..states.add(_dto([opener], chips: ['Tag']));
    user = SwitchableUserId();
    container = createContainer(
      overrides: [
        buddyChatServiceProvider.overrideWithValue(service),
        buddyChatPollingProvider.overrideWithValue(_polling),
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
    final sending = notifier().send(text)!;
    await pumpEventQueue();
    return (sending,);
  }

  Future<void> emit(List<ChatEvent> events) async {
    for (final event in events) {
      service.turn!.add(event);
    }
    await pumpEventQueue();
  }

  group('card results that wait', () {
    const key = '${AppConstants.keyChatCardResultsPrefix}$testUserId';

    test('open reports them before it loads', () async {
      SharedPreferences.setMockInitialValues({
        key: '[{"id":"c1","state":"saved","entry_id":"e1"}]',
      });
      service.states
        ..clear()
        ..add(
          _dto([
            _message('b1', cards: [_card('c1')]),
          ]),
        );
      await container.read(buddyChatProvider.future);
      await notifier().open();

      expect(service.resolved, [('c1', ChatCardState.saved, 'e1')]);
      expect(await container.read(chatCardResultsProvider).pending(), isEmpty);
      expect(
        current().messages.single.cards.single.state,
        ChatCardState.proposed,
      );
    });

    test(
      'one still waiting shows over the card core has as proposed',
      () async {
        SharedPreferences.setMockInitialValues({
          key: '[{"id":"c1","state":"saved","entry_id":"e1"}]',
        });
        service
          ..resolveError = _error(0, ChatException.network)
          ..states.clear()
          ..states.add(
            _dto([
              _message('b1', cards: [_card('c1'), _card('c2')]),
            ]),
          );
        await container.read(buddyChatProvider.future);
        await notifier().open();

        final cards = current().messages.single.cards;
        expect(cards[0].state, ChatCardState.saved);
        expect(cards[0].entryId, 'e1');
        expect(cards[1].state, ChatCardState.proposed);
        expect(
          await container.read(chatCardResultsProvider).pending(),
          hasLength(1),
        );
      },
    );
  });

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

    test('a second send while sending is ignored and says so', () async {
      final (sending,) = await startTurn('Eins');
      expect(notifier().send('Zwei'), isNull, reason: 'not begun');

      expect(service.sent, ['Eins']);
      await emit([ChatStarted(userMessage), ChatDone(_message('b1'), _quota)]);
      await sending;
    });

    test('an empty message is not sent', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      expect(notifier().send('   '), isNull, reason: 'not begun');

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

    test('takeUnsent hands the text over once and forgets it', () async {
      final (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(429, 'daily_limit'));
      await sending;

      expect(notifier().takeUnsent().text, 'Hallo');
      expect(current().unsentText, isNull);
      expect(notifier().takeUnsent(), (text: null, photo: null));
    });

    test('plus_required sets no taster left and no failure', () async {
      final (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(402, 'plus_required'));
      await sending;

      expect(current().quota.tasterLeft, 0);
      expect(current().failure, isNull);
    });

    test('no_consent is not a turn failure; sending then does '
        'nothing', () async {
      final (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(403, 'no_consent'));
      await sending;
      expect(current().needsConsent, isTrue);
      expect(current().failure, isNull);
      expect(current().unsentText, 'Hallo');

      await notifier().send('Nochmal');
      expect(service.sent, ['Hallo']);
      expect(current().sending, isFalse);
    });

    test('chat_disabled is not a turn failure', () async {
      final (sending,) = await startTurn('Hallo');
      service.turn!.addError(_error(503, 'chat_disabled'));
      await sending;
      expect(current().enabled, isFalse);
      expect(current().failure, isNull);
      expect(current().unsentText, 'Hallo');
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

  test(
    'deleteConversation also drops a leftover failure and unsent text',
    () async {
      final (sending,) = await startTurn('Mein Bauch');
      await emit([
        ChatStarted(userMessage),
        const ChatFailed('ai_busy', 'Gerade ist viel los.'),
      ]);
      await sending;
      expect(current().failure, isNotNull);
      expect(current().unsentText, 'Mein Bauch');

      await notifier().deleteConversation();

      expect(current().failure, isNull);
      expect(current().unsentText, isNull);
    },
  );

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

  group('a turn still running on the server', () {
    final reply = _message('b1', mood: BuddyMood.zen);

    /// Every state the provider showed.
    List<BuddyChatState> record() {
      final seen = <BuddyChatState>[];
      container.listen(buddyChatProvider, (_, next) {
        if (next.value case final value?) seen.add(value);
      });
      return seen;
    }

    test('a lost stream waits while busy, then shows the finished '
        'turn', () async {
      final (sending,) = await startTurn();
      final seen = record();
      service.states
        ..clear()
        ..add(_dto([opener], busy: true))
        ..add(_dto([opener], busy: true))
        ..add(_dto([opener, userMessage, reply]));
      await emit([ChatStarted(userMessage), const ChatDelta('Mü')]);
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      expect(
        seen.where((s) => s.sending && s.streamingText.isEmpty),
        contains(
          isA<BuddyChatState>().having((s) => s.messages, 'messages', [
            opener,
            userMessage,
          ]),
        ),
      );
      final state = current();
      expect(state.sending, isFalse);
      expect(state.messages, [opener, userMessage, reply]);
      expect(state.failure, isNull);
      expect(state.unsentText, isNull);
      expect(state.mood, BuddyMood.zen);
      expect(service.stateCalls, hasLength(4));
    });

    test('a lost stream whose turn failed on the server: the message goes, '
        'the text comes back', () async {
      final (sending,) = await startTurn('Mein Bauch');
      service.states
        ..clear()
        ..add(_dto([opener], busy: true))
        ..add(_dto([opener]));
      await emit([ChatStarted(userMessage)]);
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      expect(current().sending, isFalse);
      expect(current().messages, [opener]);
      expect(current().failure, chatFailedFallbackText);
      expect(current().unsentText, 'Mein Bauch');
    });

    test('waiting runs out: a slow line, the text does not come '
        'back', () async {
      final (sending,) = await startTurn('Mein Bauch');
      service.states
        ..clear()
        ..add(_dto([opener], busy: true));
      await emit([ChatStarted(userMessage)]);
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      // open, the reload, five rounds.
      expect(service.stateCalls, hasLength(7));
      expect(current().sending, isFalse);
      expect(current().failure, BuddyChatCopy.slow);
      expect(current().unsentText, isNull);
    });

    test('a failed ask while waiting is asked again', () async {
      final (sending,) = await startTurn();
      service.states
        ..clear()
        ..add(_dto([opener], busy: true))
        ..add(_error(0, ChatException.network))
        ..add(_dto([opener, userMessage, reply]));
      await emit([ChatStarted(userMessage)]);
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      expect(current().messages, [opener, userMessage, reply]);
      expect(current().failure, isNull);
    });

    test('a gate while waiting ends the wait', () async {
      final (sending,) = await startTurn('Mein Bauch');
      service.states
        ..clear()
        ..add(_dto([opener], busy: true))
        ..add(_error(403, 'no_consent'));
      await emit([ChatStarted(userMessage)]);
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      expect(current().sending, isFalse);
      expect(current().needsConsent, isTrue);
      expect(current().failure, isNull);
      expect(current().unsentText, 'Mein Bauch');
      expect(service.stateCalls, hasLength(3));
    });

    test('409 busy: a new user message with the same text means the turn '
        'went through', () async {
      final (sending,) = await startTurn('Müsli');
      service.states
        ..clear()
        ..add(_dto([opener], busy: true))
        ..add(_dto([opener, userMessage, reply]));
      service.turn!.addError(_error(409, 'busy'));
      await sending;

      expect(current().messages, [opener, userMessage, reply]);
      expect(current().failure, isNull);
      expect(current().unsentText, isNull);
    });

    test('409 busy: another turn finished, the text comes back', () async {
      final (sending,) = await startTurn('Noch was');
      service.states
        ..clear()
        ..add(_dto([opener], busy: true))
        ..add(_dto([opener, userMessage, reply]));
      service.turn!.addError(_error(409, 'busy'));
      await sending;

      expect(current().messages, [opener, userMessage, reply]);
      expect(current().failure, isNotNull);
      expect(current().unsentText, 'Noch was');
    });

    test('open while the server runs a turn shows sending until it '
        'ends', () async {
      service.states
        ..clear()
        ..add(_dto([opener, userMessage], busy: true))
        ..add(_dto([opener, userMessage, reply]));
      await container.read(buddyChatProvider.future);
      final seen = record();
      await notifier().open();

      expect(current().sending, isTrue);
      expect(current().messages, [opener, userMessage]);
      await notifier().send('Zwischendurch');
      expect(service.sent, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(current().sending, isFalse);
      expect(current().messages, [opener, userMessage, reply]);
      expect(current().failure, isNull);
      expect(seen.where((s) => s.sending), isNotEmpty);
    });

    test('refresh while the server runs a turn waits for it too', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      service.states
        ..clear()
        ..add(_dto([opener], busy: true))
        ..add(_dto([opener, userMessage, reply]));
      await notifier().refresh();

      expect(current().sending, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(current().sending, isFalse);
      expect(current().messages, [opener, userMessage, reply]);
    });

    void inFakeTime(
      void Function(FakeAsync async, ProviderContainer container) body,
    ) {
      fakeAsync((async) {
        service.states
          ..clear()
          ..add(_dto([opener], busy: true));
        final container = ProviderContainer(
          overrides: [
            buddyChatServiceProvider.overrideWithValue(service),
            user.override,
          ],
        );
        container.listen(buddyChatProvider, (_, _) {});
        unawaited(container.read(buddyChatProvider.notifier).open());
        async.flushMicrotasks();
        expect(container.read(buddyChatProvider).value?.sending, isTrue);
        async.elapse(const Duration(seconds: 2));
        expect(service.stateCalls, hasLength(2));
        expect(async.pendingTimers, hasLength(1));
        body(async, container);
        container.dispose();
      });
    }

    test('waits every 2 seconds for at most 90 seconds', () {
      inFakeTime((async, container) {
        async.elapse(const Duration(seconds: 100));
        // open, then 45 rounds.
        expect(service.stateCalls, hasLength(46));
        expect(container.read(buddyChatProvider).value?.sending, isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a user change stops the wait', () {
      inFakeTime((async, container) {
        user.set(container, 'other-user');
        // Riverpod rebuilds on a zero timer.
        async.elapse(Duration.zero);
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(seconds: 10));
        expect(service.stateCalls, hasLength(2));
        expect(container.read(buddyChatProvider).value?.sending, isFalse);
      });
    });

    test('disposing stops the wait', () {
      inFakeTime((async, container) {
        container.dispose();
        expect(async.pendingTimers, isEmpty);
        async.elapse(const Duration(seconds: 10));
        expect(service.stateCalls, hasLength(2));
      });
    });
  });

  group('a send that timed out before its response started', () {
    final photo = ChatPhoto(
      bytes: Uint8List.fromList([1, 2, 3]),
      mime: 'image/png',
    );

    /// Starts a turn with [photo] whose request times out; [late]
    /// completes when the request itself ends.
    Future<(Future<void>,)> timeOut(Completer<bool> late) async {
      container.listen(buddyChatProvider, (_, _) {});
      await container.read(buddyChatProvider.future);
      await notifier().open();
      final sending = notifier().send('Müsli', photo: photo)!;
      await pumpEventQueue();
      service.turn!.addError(ChatSendTimedOut(late.future));
      await pumpEventQueue();
      return (sending,);
    }

    test('it waits for the request: no failure line, no second send; '
        'arrived late, the turn is found', () async {
      final late = Completer<bool>();
      final (sending,) = await timeOut(late);
      final asked = service.stateCalls.length;

      expect(current().sending, isTrue);
      expect(current().failure, isNull);
      expect(current().unsentText, isNull);
      expect(service.stateCalls, hasLength(asked), reason: 'not settled yet');
      expect(notifier().send('Müsli'), isNull);
      expect(service.sent, ['Müsli']);

      final reply = _message('b1');
      service.states
        ..clear()
        ..add(_dto([opener, userMessage, reply]));
      late.complete(true);
      await sending;

      expect(current().sending, isFalse);
      expect(current().messages, [opener, userMessage, reply]);
      expect(current().failure, isNull);
      expect(current().unsentText, isNull);
      expect(current().unsentPhoto, isNull);
      expect(service.sent, ['Müsli']);
    });

    test('the request failed after all: text and photo come back, '
        'once', () async {
      final late = Completer<bool>();
      final (sending,) = await timeOut(late);
      final seen = <BuddyChatState>[];
      container.listen(buddyChatProvider, (_, next) {
        if (next.value case final value?) seen.add(value);
      });

      late.complete(false);
      await sending;

      expect(current().sending, isFalse);
      expect(current().failure, BuddyChatCopy.connectionLost);
      expect(current().unsentText, 'Müsli');
      expect(current().unsentPhoto, photo);
      expect(notifier().holdsTurnPhoto, isFalse);
      expect(seen.where((s) => s.unsentText != null), hasLength(1));
    });

    test('the wait is bounded: then the lost turn is settled as '
        'before', () async {
      expect(
        const BuddyChatPolling().lateSendLimit,
        const Duration(seconds: 90),
      );
      container = createContainer(
        overrides: [
          buddyChatServiceProvider.overrideWithValue(service),
          buddyChatPollingProvider.overrideWithValue(
            const BuddyChatPolling(
              interval: Duration(milliseconds: 1),
              limit: Duration(milliseconds: 5),
              lateSendLimit: Duration(milliseconds: 1),
            ),
          ),
          user.override,
        ],
      );
      final (sending,) = await timeOut(Completer<bool>());
      final asked = service.stateCalls.length;

      await sending;

      expect(service.stateCalls.length, greaterThan(asked));
      expect(current().sending, isFalse);
      expect(current().failure, BuddyChatCopy.connectionLost);
      expect(current().unsentText, 'Müsli');
      expect(current().unsentPhoto, photo);
    });
  });

  group('answers that land late', () {
    test('a refresh answer that lands during a turn is dropped', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      final inFlight = Completer<ChatStateDto>();
      service.states
        ..clear()
        ..add(inFlight)
        ..add(_dto([opener]));
      final refreshing = notifier().refresh();
      await pumpEventQueue();

      final sending = notifier().send('Müsli');
      await pumpEventQueue();
      await emit([ChatStarted(userMessage)]);
      inFlight.complete(_dto([opener]));
      await refreshing;
      expect(current().messages, [opener, userMessage]);

      final reply = _message('b1');
      await emit([ChatDone(reply, _quota)]);
      await sending;
      expect(current().messages, [opener, userMessage, reply]);
    });

    test('an answer asked for before a turn that already ended is '
        'dropped', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      final inFlight = Completer<ChatStateDto>();
      service.states
        ..clear()
        ..add(inFlight)
        ..add(_dto([opener]));
      final opening = notifier().open();
      await pumpEventQueue();

      final sending = notifier().send('Müsli');
      await pumpEventQueue();
      await emit([
        ChatStarted(userMessage),
        const ChatFailed('ai_busy', 'Gerade ist viel los.'),
      ]);
      await sending;
      inFlight.complete(_dto([opener]));
      await opening;

      expect(current().failure, 'Gerade ist viel los.');
      expect(current().unsentText, 'Müsli');
    });

    test('an older page is dropped when a reload replaced the list', () async {
      final inFlight = Completer<ChatStateDto>();
      service.states
        ..clear()
        ..add(_dto([opener], hasMore: true))
        ..add(inFlight)
        ..add(_dto([_message('n1'), _message('n2')], hasMore: true));
      await container.read(buddyChatProvider.future);
      await notifier().open();
      final loading = notifier().loadOlder();
      await pumpEventQueue();
      await notifier().refresh();

      inFlight.complete(_dto([_message('old1')]));
      await loading;

      expect(current().messages.map((m) => m.id), ['n1', 'n2']);
      expect(current().hasMore, isTrue);
    });

    test('an older page that says disabled empties the chat', () async {
      service.states
        ..clear()
        ..add(_dto([opener], hasMore: true, chips: ['Tag']))
        ..add(_disabled);
      await container.read(buddyChatProvider.future);
      await notifier().open();
      await notifier().loadOlder();

      expect(current().enabled, isFalse);
      expect(current().messages, isEmpty);
      expect(current().chips, isEmpty);
      expect(current().hasMore, isFalse);
    });
  });

  group('a failed turn takes back its memories', () {
    final earlier = _memory('k0');
    // The earlier turn, still stored on a reload.
    final earlierTurn = [
      _message('u0', role: ChatRole.user, text: 'Eins'),
      _message('b0'),
    ];

    /// A turn that remembered k0 and ended well, then one that remembers
    /// k1 and is ended by [end].
    Future<void> rememberThenFail(Future<void> Function() end) async {
      var (sending,) = await startTurn('Eins');
      await emit([
        ChatStarted(_message('u0', role: ChatRole.user, text: 'Eins')),
        ChatMemoryAdded(earlier),
        ChatDone(_message('b0'), _quota),
      ]);
      await sending;
      sending = notifier().send('Müsli')!;
      await pumpEventQueue();
      await emit([ChatStarted(userMessage), ChatMemoryAdded(_memory('k1'))]);
      expect(current().justRemembered.map((m) => m.id), ['k0', 'k1']);
      await end();
      await sending;
    }

    test('on an error event', () async {
      await rememberThenFail(
        () => emit([const ChatFailed('ai_unavailable', 'Fehler')]),
      );
      expect(current().justRemembered, [earlier]);
    });

    test('on an exception', () async {
      await rememberThenFail(() async {
        service.turn!.addError(_error(0, ChatException.network));
      });
      expect(current().justRemembered, [earlier]);
    });

    test('on a lost turn that failed on the server', () async {
      await rememberThenFail(() async {
        service.states
          ..clear()
          ..add(_dto([opener, ...earlierTurn]));
        service.turn!.addError(_error(200, ChatException.connectionLost));
      });
      expect(current().failure, isNotNull);
      expect(current().justRemembered, [earlier]);
    });

    test('not on a lost turn that completed', () async {
      await rememberThenFail(() async {
        service.states
          ..clear()
          ..add(_dto([opener, ...earlierTurn, userMessage, _message('b1')]));
        service.turn!.addError(_error(200, ChatException.connectionLost));
      });
      expect(current().failure, isNull);
      expect(current().justRemembered.map((m) => m.id), ['k0', 'k1']);
    });
  });

  group('refreshIfStale (back in the app)', () {
    late DateTime now;

    setUp(() {
      now = DateTime(2026, 12, 7, 10);
      container = createContainer(
        overrides: [
          buddyChatServiceProvider.overrideWithValue(service),
          buddyChatPollingProvider.overrideWithValue(_polling),
          user.override,
          buddyClockProvider.overrideWithValue(() => now),
        ],
      );
    });

    test('a load younger than 5 minutes: nothing asked', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      now = now.add(const Duration(minutes: 4, seconds: 59));

      await notifier().refreshIfStale();

      expect(service.stateCalls, hasLength(1));
    });

    test('older: asked again and shown', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      service.states
        ..clear()
        ..add(_dto([opener, _message('b9')]));
      now = now.add(BuddyChatNotifier.staleAfter);

      await notifier().refreshIfStale();

      expect(service.stateCalls, hasLength(2));
      expect(current().messages.map((m) => m.id), ['o1', 'b9']);
      // Fresh again.
      await notifier().refreshIfStale();
      expect(service.stateCalls, hasLength(2));
    });

    test('a failure is silent', () async {
      await container.read(buddyChatProvider.future);
      await notifier().open();
      service.states
        ..clear()
        ..add(_error(0, ChatException.network));
      now = now.add(const Duration(minutes: 6));

      await notifier().refreshIfStale();

      expect(current().failure, isNull);
      expect(current().messages.map((m) => m.id), ['o1']);
    });

    test('not while a reply runs', () async {
      final (sending,) = await startTurn();
      now = now.add(const Duration(minutes: 6));

      await notifier().refreshIfStale();

      expect(service.stateCalls, hasLength(1));
      await emit([ChatDone(_message('b1'), _quota)]);
      await sending;
    });
  });

  group('„Gemerkt" lines stay with their reply', () {
    /// The reply each bound „Gemerkt" line is bound to, by memory id.
    Map<String, String> boundTo() => {
      for (final r in current().remembered) r.memory.id: ?r.replyId,
    };

    test(
      'unbound while the reply runs; bound to the stored reply at done',
      () async {
        final (sending,) = await startTurn();
        await emit([ChatStarted(userMessage), ChatMemoryAdded(_memory('k1'))]);
        expect(boundTo(), isEmpty);
        expect(current().justRemembered.map((m) => m.id), ['k1']);

        await emit([ChatDone(_message('b1'), _quota)]);
        await sending;
        expect(boundTo(), {'k1': 'b1'});
        expect(current().rememberedFor('b1').map((m) => m.id), ['k1']);
        expect(current().rememberedFor(null), isEmpty);
      },
    );

    test('deleting the reply drops its lines, not the others', () async {
      var (sending,) = await startTurn('Eins');
      await emit([
        ChatStarted(_message('u0', role: ChatRole.user, text: 'Eins')),
        ChatMemoryAdded(_memory('k0')),
        ChatDone(_message('b0'), _quota),
      ]);
      await sending;
      sending = notifier().send('Müsli')!;
      await pumpEventQueue();
      await emit([
        ChatStarted(userMessage),
        ChatMemoryAdded(_memory('k1')),
        ChatDone(_message('b1'), _quota),
      ]);
      await sending;

      await notifier().deleteMessage('b1');

      expect(current().justRemembered.map((m) => m.id), ['k0']);
      expect(boundTo(), {'k0': 'b0'});
    });

    test('a reload keeps the lines of the messages still there', () async {
      var (sending,) = await startTurn('Eins');
      await emit([
        ChatStarted(_message('u0', role: ChatRole.user, text: 'Eins')),
        ChatMemoryAdded(_memory('k0')),
        ChatDone(_message('b0'), _quota),
      ]);
      await sending;
      sending = notifier().send('Müsli')!;
      await pumpEventQueue();
      await emit([
        ChatStarted(userMessage),
        ChatMemoryAdded(_memory('k1')),
        ChatDone(_message('b1'), _quota),
      ]);
      await sending;
      // b0 deleted on another device.
      service.states
        ..clear()
        ..add(_dto([opener, userMessage, _message('b1')]));

      await notifier().refresh();

      expect(current().justRemembered.map((m) => m.id), ['k1']);
      expect(boundTo(), {'k1': 'b1'});
    });

    test('a lost turn found completed binds its lines to its reply', () async {
      final (sending,) = await startTurn();
      await emit([ChatStarted(userMessage), ChatMemoryAdded(_memory('k1'))]);
      service.states
        ..clear()
        ..add(_dto([opener, userMessage, _message('b1')]));
      service.turn!.addError(_error(200, ChatException.connectionLost));
      await sending;

      expect(boundTo(), {'k1': 'b1'});
    });
  });

  test('a lost turn whose reload says disabled: no failure line', () async {
    final (sending,) = await startTurn('Mein Bauch');
    service.states
      ..clear()
      ..add(_disabled);
    await emit([ChatStarted(userMessage)]);
    service.turn!.addError(_error(200, ChatException.connectionLost));
    await sending;

    expect(current().enabled, isFalse);
    expect(current().sending, isFalse);
    expect(current().failure, isNull);
    expect(current().unsentText, 'Mein Bauch');
  });

  test('a lost turn whose reload needs consent: no failure line', () async {
    final (sending,) = await startTurn('Mein Bauch');
    service.states
      ..clear()
      ..add(_error(403, 'no_consent'));
    await emit([ChatStarted(userMessage)]);
    service.turn!.addError(_error(200, ChatException.connectionLost));
    await sending;

    expect(current().needsConsent, isTrue);
    expect(current().sending, isFalse);
    expect(current().failure, isNull);
    expect(current().unsentText, 'Mein Bauch');
  });
}
