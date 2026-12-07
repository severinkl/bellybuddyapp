import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/fakes.dart';
import '../helpers/logs.dart';
import '../helpers/mocks.dart';

const _base = 'https://api.example.test/functions/v1';

String fixtureText(String name) =>
    File('test/fixtures/chat/$name').readAsStringSync();

/// One answer of the fake server.
class _Answer {
  _Answer.json(this.status, Object body)
    : contentType = 'application/json',
      chunks = Stream.value(utf8.encode(jsonEncode(body)));

  _Answer.events(this.chunks) : status = 200, contentType = 'text/event-stream';

  final int status;
  final String contentType;
  final Stream<List<int>> chunks;
}

/// The fake server's stream answer of [events] (name, JSON data).
_Answer _sse(List<(String, Object)> events) => _Answer.events(
  Stream.value(
    utf8.encode(
      [
        for (final (name, data) in events)
          'event: $name\ndata: ${jsonEncode(data)}\n\n',
      ].join(),
    ),
  ),
);

Map<String, dynamic> messageJson(String id, {String role = 'buddy'}) => {
  'id': id,
  'role': role,
  'text': 'Hallo',
  'mood': 'happy',
  'action': null,
  'had_image': false,
  'cards': <Object>[],
  'created_at': '2026-12-06T09:00:00+01:00',
};

const quotaJson = {'plus': false, 'taster_left': null, 'day_left': 19};

Map<String, dynamic> cardJson({
  String kind = 'note',
  String state = 'proposed',
}) => {
  'id': 'c1',
  'message_id': 'm1',
  'group_id': 'g1',
  'kind': kind,
  'state': state,
  'payload': {'text': 'Viel Stress', 'tracked_at': '2026-12-06T12:30:00+00:00'},
  'entry_id': null,
};

/// The service on a functions client whose every call answers with
/// [answer]'s future: the time-outs are measured in fake time (the real
/// client encodes the body on an isolate, outside it).
BuddyChatService _timedService(Future<FunctionResponse> Function() answer) {
  final functions = MockFunctionsClient();
  when(
    () => functions.invoke(
      any(),
      method: any(named: 'method'),
      body: any(named: 'body'),
      queryParameters: any(named: 'queryParameters'),
    ),
  ).thenAnswer((_) => answer());
  final client = MockSupabaseClient();
  when(() => client.functions).thenReturn(functions);
  return BuddyChatService(client, FakeAppVersionService());
}

/// Moves [time] on by [by] and lets everything due run: the fake
/// microtasks, and the real ones a stream's cancel completes on (outside
/// fake time).
Future<void> _elapse(FakeAsync time, Duration by) async {
  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      time.flushMicrotasks();
      await pumpEventQueue(times: 2);
    }
  }

  await settle();
  time.elapse(by);
  await settle();
}

/// What [_timedService] answers with for a turn: [server]'s bytes.
Future<FunctionResponse> _streaming(Stream<List<int>> server) async =>
    FunctionResponse(data: server, status: 200);

void main() {
  setUpAll(() => registerFallbackValue(HttpMethod.post));

  late MockSupabaseClient client;
  late FunctionsClient functions;
  late BuddyChatService service;
  late List<http.Request> requests;
  late _Answer Function(http.Request) answer;
  late List<String> logs;

  setUp(() {
    logs = captureLogs();
    requests = [];
    answer = (_) => _Answer.json(200, {'ok': true});
    functions = FunctionsClient(
      _base,
      {'Authorization': 'Bearer token'},
      httpClient: MockClient.streaming((request, bodyStream) async {
        final body = await bodyStream.bytesToString();
        final copy = http.Request(request.method, request.url)
          ..headers.addAll(request.headers);
        if (body.isNotEmpty) copy.body = body;
        requests.add(copy);
        final a = answer(copy);
        return http.StreamedResponse(
          a.chunks,
          a.status,
          headers: {'content-type': a.contentType},
        );
      }),
    );
    client = MockSupabaseClient();
    when(() => client.functions).thenReturn(functions);
    service = BuddyChatService(
      client,
      FakeAppVersionService(version: '1.20.0'),
    );
  });

  tearDown(() => functions.dispose());

  Map<String, dynamic> sentBody() =>
      jsonDecode(requests.single.body) as Map<String, dynamic>;

  TypeMatcher<ChatException> chatException(int status, String code) =>
      isA<ChatException>()
          .having((e) => e.status, 'status', status)
          .having((e) => e.code, 'code', code);

  group('state', () {
    test('GETs /state with the limit and reads the answer', () async {
      answer = (_) =>
          _Answer.json(200, jsonDecode(fixtureText('state.json')) as Object);

      final state = await service.state();

      final request = requests.single;
      expect(request.method, 'GET');
      expect(request.url.toString(), '$_base/buddy-chat/state?limit=50');
      expect(request.headers['Authorization'], 'Bearer token');
      expect(state.enabled, isTrue);
      expect(state.messages.single.role, ChatRole.opener);
      expect(state.messages.single.action, BuddyAction.wave);
      expect(state.hasMore, isFalse);
      expect(state.chips, hasLength(4));
      expect(state.quota!.plus, isTrue);
      expect(state.quota!.tasterLeft, isNull);
      expect(state.busy, isFalse);
    });

    test('reads busy; a missing busy is false', () async {
      final json = jsonDecode(fixtureText('state.json')) as Map;
      answer = (_) => _Answer.json(200, json);
      json['busy'] = true;
      expect((await service.state()).busy, isTrue);

      json.remove('busy');
      expect((await service.state()).busy, isFalse);
    });

    test('a busy that is not a bool is invalid_response', () async {
      final json = jsonDecode(fixtureText('state.json')) as Map;
      json['busy'] = 'yes';
      answer = (_) => _Answer.json(200, json);

      await expectLater(
        service.state(),
        throwsA(chatException(200, ChatException.invalidResponse)),
      );
    });

    test('sends before, limit and reminder as query parameters', () async {
      answer = (_) =>
          _Answer.json(200, jsonDecode(fixtureText('state.json')) as Object);

      await service.state(before: 'm9', limit: 20, reminderId: 'r1');

      final url = requests.single.url;
      expect(url.path, '/functions/v1/buddy-chat/state');
      expect(url.queryParameters, {
        'limit': '20',
        'before': 'm9',
        'reminder': 'r1',
      });
    });

    test('a message that cannot be read is left out', () async {
      final json = jsonDecode(fixtureText('state.json')) as Map;
      (json['messages'] as List).add(messageJson('m2', role: 'system'));
      answer = (_) => _Answer.json(200, json);

      expect((await service.state()).messages, hasLength(1));
    });

    test('enabled false: the chat is off, the rest empty', () async {
      answer = (_) => _Answer.json(200, {'enabled': false});

      final state = await service.state();

      expect(state.enabled, isFalse);
      expect(state.messages, isEmpty);
      expect(state.chips, isEmpty);
      expect(state.quota, isNull);
    });

    test('an answer without quota is invalid_response', () async {
      answer = (_) => _Answer.json(200, {'enabled': true, 'messages': []});

      await expectLater(
        service.state(),
        throwsA(chatException(200, ChatException.invalidResponse)),
      );
    });

    test('the gates surface with status and code', () async {
      answer = (_) => _Answer.json(403, {
        'error': 'Bitte stimm zuerst zu.',
        'code': 'no_consent',
      });

      await expectLater(
        service.state(),
        throwsA(
          chatException(
            403,
            'no_consent',
          ).having((e) => e.message, 'message', 'Bitte stimm zuerst zu.'),
        ),
      );
    });

    test('no answer at all is a network ChatException (status 0)', () async {
      answer = (_) => throw const SocketException('offline');

      await expectLater(
        service.state(),
        throwsA(
          chatException(
            0,
            ChatException.network,
          ).having((e) => e.message, 'message', ErrorCopy.generic),
        ),
      );
    });

    test('an error answer without a code is unknown', () async {
      answer = (_) => _Answer.json(502, {'message': 'Bad gateway'});

      await expectLater(
        service.state(),
        throwsA(chatException(502, ChatException.unknown)),
      );
    });
  });

  group('send', () {
    test('POSTs text and image (a data URL) to the route', () async {
      answer = (_) => _sse([
        ('done', {'message': messageJson('m2'), 'quota': quotaJson}),
      ]);

      await service
          .send(
            text: 'Was ist das?',
            image: Uint8List.fromList([1, 2, 3]),
            imageMime: 'image/png',
          )
          .toList();

      expect(requests.single.method, 'POST');
      expect(requests.single.url.toString(), '$_base/buddy-chat');
      expect(sentBody(), {
        'text': 'Was ist das?',
        'image': 'data:image/png;base64,AQID',
      });
    });

    test('without image, image is null; mime defaults to JPEG', () async {
      answer = (_) => _sse([
        ('done', {'message': messageJson('m2'), 'quota': quotaJson}),
      ]);

      await service.send(text: 'Hallo').toList();
      expect(sentBody()['image'], isNull);

      requests.clear();
      await service.send(text: '', image: Uint8List.fromList([255])).toList();
      expect(sentBody()['image'], 'data:image/jpeg;base64,/w==');
    });

    test(
      'maps each event to its ChatEvent; an unknown one is ignored',
      () async {
        answer = (_) => _sse([
          ('start', {'user_message': messageJson('m1', role: 'user')}),
          ('delta', {'text': 'Hallo '}),
          ('thinking', {'text': 'hmm'}),
          ('mood', {'mood': 'empathetic', 'action': 'hug'}),
          ('card', {'card': cardJson()}),
          (
            'memory',
            {
              'memory': {
                'id': 'f1',
                'fact': 'Mag Tee',
                'created_at': '2026-12-06T09:00:00+01:00',
              },
            },
          ),
          ('memory_removed', {'id': 'f0'}),
          ('done', {'message': messageJson('m2'), 'quota': quotaJson}),
        ]);

        final events = await service.send(text: 'Hallo').toList();

        expect(events, [
          isA<ChatStarted>().having((e) => e.userMessage.id, 'id', 'm1'),
          isA<ChatDelta>().having((e) => e.text, 'text', 'Hallo '),
          isA<ChatMood>()
              .having((e) => e.mood, 'mood', BuddyMood.empathetic)
              .having((e) => e.action, 'action', BuddyAction.hug),
          isA<ChatCardShown>().having(
            (e) => e.card.kind,
            'kind',
            ChatCardKind.note,
          ),
          isA<ChatMemoryAdded>().having(
            (e) => e.memory.fact,
            'fact',
            'Mag Tee',
          ),
          isA<ChatMemoryRemoved>().having((e) => e.id, 'id', 'f0'),
          isA<ChatDone>()
              .having((e) => e.message.id, 'message', 'm2')
              .having((e) => e.quota.dayLeft, 'day_left', 19),
        ]);
      },
    );

    test('events this build cannot show are left out', () async {
      answer = (_) => _sse([
        ('mood', {'mood': 'grumpy', 'action': null}),
        ('mood', {'mood': 'zen', 'action': 'dance'}),
        ('card', {'card': cardJson(kind: 'recipe')}),
        ('delta', {'text': 3}),
        ('done', {'message': messageJson('m2'), 'quota': quotaJson}),
      ]);

      final events = await service.send(text: 'Hallo').toList();

      expect(events, [
        isA<ChatMood>()
            .having((e) => e.mood, 'mood', BuddyMood.zen)
            .having((e) => e.action, 'action', isNull),
        isA<ChatDone>(),
      ]);
    });

    test('an error event ends the turn with ChatFailed', () async {
      answer = (_) => _sse([
        ('delta', {'text': 'Hal'}),
        ('error', {'code': 'ai_busy', 'error': 'Gerade ist viel los.'}),
      ]);

      final events = await service.send(text: 'Hallo').toList();

      expect(
        events.last,
        isA<ChatFailed>()
            .having((e) => e.code, 'code', 'ai_busy')
            .having((e) => e.message, 'message', 'Gerade ist viel los.'),
      );
    });

    test(
      'a 402 throws ChatException(plus_required) before any event',
      () async {
        answer = (_) => _Answer.json(402, {
          'error': 'Mit Plus kannst du weiterschreiben.',
          'code': 'plus_required',
        });

        final events = <ChatEvent>[];
        await expectLater(
          service.send(text: 'Hallo').forEach(events.add),
          throwsA(chatException(402, 'plus_required')),
        );
        expect(events, isEmpty);
      },
    );

    for (final (status, code) in [
      (400, 'invalid_request'),
      (429, 'daily_limit'),
      (409, 'busy'),
      (503, 'chat_disabled'),
      (403, 'no_consent'),
    ]) {
      test('a $status $code throws its ChatException', () async {
        answer = (_) => _Answer.json(status, {'error': 'Nein.', 'code': code});

        await expectLater(
          service.send(text: 'Hallo').toList(),
          throwsA(chatException(status, code)),
        );
      });
    }

    test('a stream that ends without done is connection_lost', () async {
      answer = (_) => _sse([
        ('delta', {'text': 'Hal'}),
      ]);

      final events = <ChatEvent>[];
      await expectLater(
        service.send(text: 'Hallo').forEach(events.add),
        throwsA(chatException(200, ChatException.connectionLost)),
      );
      expect(events.single, isA<ChatDelta>());
    });

    test('a stream cut inside an umlaut is connection_lost', () async {
      final bytes = utf8.encode('event: delta\ndata: {"text": "Bauchgefühl"}');
      final ue = bytes.indexOf(0xC3); // first byte of „ü"
      answer = (_) => _Answer.events(Stream.value(bytes.sublist(0, ue + 1)));

      await expectLater(
        service.send(text: 'Hallo').toList(),
        throwsA(chatException(200, ChatException.connectionLost)),
      );
    });

    group('keep-alive', () {
      late StreamController<List<int>> server;
      late bool cancelled;

      setUp(() {
        cancelled = false;
        server = StreamController<List<int>>(onCancel: () => cancelled = true);
        addTearDown(server.close);
        service = _timedService(() => _streaming(server.stream));
      });

      test('no bytes for the idle time is connection_lost, the stream '
          'is cancelled', () async {
        final time = FakeAsync();
        Object? error;
        time.run((_) {
          service
              .send(text: 'Hallo')
              .toList()
              .then<void>((_) {}, onError: (Object e) => error = e);
          server.add(utf8.encode(': ping\n\n'));
        });
        await _elapse(time, const Duration(seconds: 44));
        expect(error, isNull);
        expect(cancelled, isFalse);

        await _elapse(time, const Duration(seconds: 2));
        expect(error, chatException(200, ChatException.connectionLost));
        expect(cancelled, isTrue);
      });

      test('pings keep a long turn alive', () async {
        final time = FakeAsync();
        List<ChatEvent>? events;
        time.run((_) {
          service.send(text: 'Hallo').toList().then((e) => events = e);
        });
        for (var i = 0; i < 6; i++) {
          await _elapse(time, const Duration(seconds: 30));
          server.add(utf8.encode(': ping\n\n'));
        }
        server.add(
          utf8.encode(
            'event: done\ndata: ${jsonEncode({'message': messageJson('m2'), 'quota': quotaJson})}\n\n',
          ),
        );
        await _elapse(time, Duration.zero);

        expect(events!.single, isA<ChatDone>());
      });
    });

    group('until the response starts', () {
      setUp(() => service = _timedService(() => Completer<Never>().future));

      test('no answer in 30 s is connection_lost (the turn may run)', () async {
        final time = FakeAsync();
        Object? error;
        time.run((_) {
          service
              .send(text: 'Hallo')
              .toList()
              .then<void>((_) {}, onError: (Object e) => error = e);
        });
        await _elapse(time, const Duration(seconds: 29));
        expect(error, isNull);

        await _elapse(time, const Duration(seconds: 2));
        expect(error, chatException(0, ChatException.connectionLost));
      });

      test('with a photo it waits 60 s', () async {
        final time = FakeAsync();
        Object? error;
        time.run((_) {
          service
              .send(text: 'Hallo', image: Uint8List.fromList([1]))
              .toList()
              .then<void>((_) {}, onError: (Object e) => error = e);
        });
        await _elapse(time, const Duration(seconds: 59));
        expect(error, isNull);

        await _elapse(time, const Duration(seconds: 2));
        expect(error, chatException(0, ChatException.connectionLost));
      });

      test('a response after the time-out has its stream cancelled', () async {
        final late = Completer<FunctionResponse>();
        var cancelled = false;
        final server = StreamController<List<int>>(
          onCancel: () => cancelled = true,
        );
        addTearDown(server.close);
        service = _timedService(() => late.future);
        final time = FakeAsync();
        Object? error;
        time.run((_) {
          service
              .send(text: 'Hallo')
              .toList()
              .then<void>((_) {}, onError: (Object e) => error = e);
        });
        await _elapse(time, const Duration(seconds: 31));
        expect(error, chatException(0, ChatException.connectionLost));
        expect(server.hasListener, isFalse);

        time.run((_) {
          late.complete(FunctionResponse(data: server.stream, status: 200));
        });
        await _elapse(time, Duration.zero);

        expect(cancelled, isTrue);
      });

      test('the time-out tells when its request ended: a late response '
          'reached core', () async {
        final late = Completer<FunctionResponse>();
        final server = StreamController<List<int>>();
        addTearDown(server.close);
        service = _timedService(() => late.future);
        final time = FakeAsync();
        Object? error;
        bool? reached;
        time.run((_) {
          service
              .send(text: 'Hallo', image: Uint8List.fromList([1]))
              .toList()
              .then<void>((_) {}, onError: (Object e) => error = e);
        });
        await _elapse(time, const Duration(seconds: 61));
        expect(error, isA<ChatSendTimedOut>());
        time.run((_) {
          (error! as ChatSendTimedOut).reached.then((r) => reached = r);
        });
        await _elapse(time, const Duration(seconds: 10));
        expect(reached, isNull, reason: 'still under way');

        time.run((_) {
          late.complete(FunctionResponse(data: server.stream, status: 200));
        });
        await _elapse(time, Duration.zero);

        expect(reached, isTrue);
      });

      test('a request that fails after the time-out did not reach '
          'core', () async {
        final late = Completer<FunctionResponse>();
        service = _timedService(() => late.future);
        final time = FakeAsync();
        Object? error;
        bool? reached;
        time.run((_) {
          service
              .send(text: 'Hallo')
              .toList()
              .then<void>((_) {}, onError: (Object e) => error = e);
        });
        await _elapse(time, const Duration(seconds: 31));
        time.run((_) {
          (error! as ChatSendTimedOut).reached.then((r) => reached = r);
          late.completeError(const SocketException('reset'));
        });
        await _elapse(time, Duration.zero);

        expect(reached, isFalse);
      });
    });

    test('a stream that breaks off is connection_lost', () async {
      answer = (_) => _Answer.events(
        Stream.multi((c) {
          c.add(utf8.encode('event: delta\ndata: {"text": "Hal"}\n\n'));
          c.addError(const SocketException('reset'));
          c.close();
        }),
      );

      await expectLater(
        service.send(text: 'Hallo').toList(),
        throwsA(chatException(200, ChatException.connectionLost)),
      );
    });

    test('an unreadable done is invalid_response', () async {
      answer = (_) => _sse([
        ('done', {'message': messageJson('m2')}),
      ]);

      await expectLater(
        service.send(text: 'Hallo').toList(),
        throwsA(chatException(200, ChatException.invalidResponse)),
      );
    });

    test('a JSON answer instead of a stream is invalid_response', () async {
      answer = (_) => _Answer.json(200, {'ok': true});

      await expectLater(
        service.send(text: 'Hallo').toList(),
        throwsA(chatException(200, ChatException.invalidResponse)),
      );
    });

    test('never logs the chat text', () async {
      answer = (_) => _sse([
        ('delta', {'text': 'geheime Antwort'}),
      ]);

      await expectLater(
        service.send(text: 'geheime Frage').toList(),
        throwsA(isA<ChatException>()),
      );

      expect(logs.join('\n'), isNot(contains('geheim')));
    });
  });

  group('resolveCard', () {
    test('POSTs the state and entry id and reads the card', () async {
      answer = (_) => _Answer.json(200, {
        'card': cardJson(state: 'saved')..['entry_id'] = 'e1',
      });

      final result = await service.resolveCard(
        'c1',
        ChatCardState.saved,
        entryId: 'e1',
      );

      expect(requests.single.method, 'POST');
      expect(requests.single.url.toString(), '$_base/buddy-chat/cards/c1');
      expect(sentBody(), {'state': 'saved', 'entry_id': 'e1'});
      expect(result.card.state, ChatCardState.saved);
      expect(result.card.entryId, 'e1');
      expect(result.reminder, isNull);
    });

    test('a saved reminder card answers with its reminder', () async {
      answer = (_) => _Answer.json(200, {
        'card': {
          ...cardJson(kind: 'reminder', state: 'saved'),
          'payload': {
            'remind_at': '2026-12-07T18:00:00+01:00',
            'text': 'Abendessen',
          },
        },
        'reminder': jsonDecode(fixtureText('reminder.json')),
      });

      final result = await service.resolveCard('c1', ChatCardState.saved);

      expect(sentBody(), {'state': 'saved', 'entry_id': null});
      expect(result.reminder!.state, ChatReminderState.open);
    });

    test('409 already_resolved surfaces', () async {
      answer = (_) => _Answer.json(409, {
        'error': 'Schon erledigt.',
        'code': 'already_resolved',
      });

      await expectLater(
        service.resolveCard('c1', ChatCardState.dismissed),
        throwsA(chatException(409, 'already_resolved')),
      );
    });
  });

  group('messages, memory, reminders', () {
    Future<void> expectCall(
      Future<void> Function() call,
      String method,
      String path,
    ) async {
      requests.clear();
      await call();
      expect(requests.single.method, method, reason: path);
      expect(requests.single.url.toString(), '$_base/buddy-chat/$path');
    }

    test('each call goes to its path with its method', () async {
      await expectCall(
        () => service.deleteMessage('m1'),
        'DELETE',
        'messages/m1',
      );
      await expectCall(service.deleteConversation, 'DELETE', 'messages');
      await expectCall(
        () => service.deleteMemory('f1'),
        'DELETE',
        'memories/f1',
      );
      await expectCall(service.deleteAllMemories, 'DELETE', 'memories');
      await expectCall(
        () => service.cancelReminder('r1'),
        'DELETE',
        'reminders/r1',
      );
    });

    test('reportMessage sends comment, app version and platform', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      await service.reportMessage('m1', comment: 'Stimmt nicht');

      expect(requests.single.method, 'POST');
      expect(
        requests.single.url.toString(),
        '$_base/buddy-chat/messages/m1/report',
      );
      expect(sentBody(), {
        'comment': 'Stimmt nicht',
        'app_version': '1.20.0',
        'platform': 'ios',
      });
    });

    test('a failing app version read is a ChatException', () async {
      service = BuddyChatService(
        client,
        FakeAppVersionService()..versionThrows = true,
      );

      await expectLater(
        service.reportMessage('m1'),
        throwsA(isA<ChatException>()),
      );
      expect(requests, isEmpty);
    });

    test('reportMessage on Android without a comment', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      await service.reportMessage('m1');

      expect(sentBody()['comment'], isNull);
      expect(sentBody()['platform'], 'android');
    });

    test('memories are read, one that cannot be read is left out', () async {
      answer = (_) => _Answer.json(200, {
        'memories': [
          jsonDecode(fixtureText('memory.json')),
          {'id': 'f2'},
        ],
      });

      final memories = await service.memories();

      expect(requests.single.method, 'GET');
      expect(requests.single.url.toString(), '$_base/buddy-chat/memories');
      expect(memories.single.fact, 'Verträgt Hafermilch gut');
    });

    test('reminders are read', () async {
      answer = (_) => _Answer.json(200, {
        'reminders': [jsonDecode(fixtureText('reminder.json'))],
      });

      final reminders = await service.reminders();

      expect(requests.single.method, 'GET');
      expect(requests.single.url.toString(), '$_base/buddy-chat/reminders');
      expect(reminders.single.text, 'Abendessen eintragen');
    });

    test('a JSON call without an answer in 20 s is network', () async {
      service = _timedService(() => Completer<Never>().future);
      final time = FakeAsync();
      final errors = <Object>[];
      time.run((_) {
        for (final call in [
          service.state(),
          service.resolveCard('c1', ChatCardState.dismissed),
          service.memories(),
        ]) {
          call.then<void>((_) {}, onError: (Object e) => errors.add(e));
        }
      });
      await _elapse(time, const Duration(seconds: 19));
      expect(errors, isEmpty);

      await _elapse(time, const Duration(seconds: 2));
      expect(errors, [
        for (var i = 0; i < 3; i++) chatException(0, ChatException.network),
      ]);
    });

    test('404 not_found surfaces on a delete', () async {
      answer = (_) => _Answer.json(404, {'error': 'Weg.', 'code': 'not_found'});

      await expectLater(
        service.deleteMessage('m1'),
        throwsA(chatException(404, 'not_found')),
      );
    });
  });
}
