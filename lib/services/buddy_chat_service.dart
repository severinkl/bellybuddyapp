import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/constants.dart';
import '../models/chat/buddy_memory.dart';
import '../models/chat/chat_card.dart';
import '../models/chat/chat_event.dart';
import '../models/chat/chat_json.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/chat_quota.dart';
import '../models/chat/chat_reminder.dart';
import '../providers/core_providers.dart';
import '../utils/error_copy.dart';
import '../utils/function_exception_utils.dart';
import '../utils/json_values.dart';
import '../utils/logger.dart';
import 'app_version_service.dart';
import 'chat/sse_parser.dart';

/// A failed Buddy chat call. [status] is the HTTP status of core's answer
/// (0: none came); [code] is the body's machine `code` (the gates
/// `chat_disabled`, `no_consent`; the refusals `invalid_request`,
/// `plus_required`, `daily_limit`, `busy`; `not_found`,
/// `already_resolved`) or one of this class's own codes; [message] is
/// core's German text, or a generic one. Never carries chat text.
class ChatException implements Exception {
  const ChatException({
    required this.status,
    required this.code,
    required this.message,
  });

  /// No answer reached the app.
  static const network = 'network';

  /// An error answer without a `code`.
  static const unknown = 'unknown';

  /// A success answer the app cannot read.
  static const invalidResponse = 'invalid_response';

  /// The event stream broke off or ended without `done` or `error`; core
  /// still finishes the turn, `state()` finds it.
  static const connectionLost = 'connection_lost';

  /// The turn's stream was lost ([connectionLost]).
  static const connectionLostError = ChatException(
    status: 200,
    code: connectionLost,
    message: ErrorCopy.generic,
  );

  /// A success answer the app cannot read ([invalidResponse]).
  static const invalidResponseError = ChatException(
    status: 200,
    code: invalidResponse,
    message: ErrorCopy.generic,
  );

  final int status;
  final String code;
  final String message;

  @override
  String toString() => 'ChatException($status, $code)';
}

/// [BuddyChatService.send]'s response did not start in time: the turn
/// counts as lost ([ChatException.connectionLost]), but its request may
/// still be under way (a slow upload). [reached] completes when that
/// request has ended: true when its response started after all (the turn
/// reached core; the response's stream is cancelled), false when it failed
/// (no turn was begun). It never fails.
class ChatSendTimedOut extends ChatException {
  const ChatSendTimedOut(this.reached)
    : super(
        status: 0,
        code: ChatException.connectionLost,
        message: ErrorCopy.generic,
      );

  final Future<bool> reached;
}

/// The answer of `GET /state`. With [enabled] false the chat is off and
/// the rest is empty.
class ChatStateDto {
  const ChatStateDto({
    required this.enabled,
    required this.messages,
    required this.hasMore,
    required this.chips,
    required this.quota,
    this.busy = false,
  });

  final bool enabled;

  /// Oldest first.
  final List<ChatMessage> messages;
  final bool hasMore;

  /// Reply chips; non-empty only when the newest message is an opener.
  final List<String> chips;

  /// Null when the chat is off.
  final ChatQuota? quota;

  /// A turn of the user is still running on the server (a `POST /` would
  /// answer 409 `busy`); its messages are stored when it ends.
  final bool busy;
}

/// The Buddy chat's backend route `/functions/v1/buddy-chat` (see the
/// contract `docs/superpowers/specs/2026-12-06-buddy-chat-contract.md`).
/// Every failure is a [ChatException].
class BuddyChatService {
  BuddyChatService(
    this._client,
    this._appVersion, {
    this.idleTimeout = const Duration(seconds: 45),
  });

  final SupabaseClient _client;
  final AppVersionService _appVersion;

  /// How long a turn's stream may go without any bytes (core pings at
  /// least every 15 seconds) before it counts as a lost connection.
  final Duration idleTimeout;

  /// How long a call other than [send] may take before it counts as
  /// failed ([ChatException.network]).
  static const callTimeout = AppConstants.backendRequestTimeout;

  /// How long [send] waits for the response to start (its headers): then
  /// the turn counts as lost ([ChatException.connectionLost]; it may have
  /// reached core). [photoSendStartTimeout] with a photo to upload.
  static const sendStartTimeout = Duration(seconds: 30);
  static const photoSendStartTimeout = Duration(seconds: 60);

  static const _log = AppLogger('BuddyChatService');
  static const _route = 'buddy-chat';

  /// The conversation: the newest [limit] messages, or those before the
  /// message [before]. [reminderId]: the user arrived from that reminder.
  Future<ChatStateDto> state({
    String? before,
    int limit = 50,
    String? reminderId,
  }) async {
    final data = await _call(
      'state',
      'state',
      method: HttpMethod.get,
      query: {'limit': '$limit', 'before': ?before, 'reminder': ?reminderId},
    );
    return _readAnswer('state', () {
      final json = data as Map;
      if (json['enabled'] == false) {
        return const ChatStateDto(
          enabled: false,
          messages: [],
          hasMore: false,
          chips: [],
          quota: null,
        );
      }
      if (json['enabled'] != true) throw const FormatException('enabled');
      return ChatStateDto(
        enabled: true,
        messages: parseLenientList(json['messages'], ChatMessage.tryParse),
        hasMore: json['has_more'] as bool? ?? false,
        chips: jsonStrings(json['chips']).toList(),
        quota:
            ChatQuota.tryParse(json['quota']) ??
            (throw const FormatException('quota')),
        busy: json['busy'] as bool? ?? false,
      );
    });
  }

  /// Sends a message ([text], and [image] of type [imageMime], JPEG when
  /// not given) and streams the turn. The request goes out when the stream
  /// is listened to. A refusal (and a gate) is a [ChatException] before the
  /// first event; a turn that fails in the model ends with [ChatFailed]; a
  /// response that does not start within [sendStartTimeout]
  /// ([photoSendStartTimeout] with an image; a [ChatSendTimedOut] that
  /// tells when the request itself ended), a stream that breaks off, goes
  /// [idleTimeout] without any bytes, or ends
  /// without [ChatDone] or [ChatFailed] ends with a [ChatException] of
  /// [ChatException.connectionLost]; an unreadable [ChatDone] is
  /// [ChatException.invalidResponse]. Events this
  /// build cannot show are left out.
  Stream<ChatEvent> send({
    required String text,
    Uint8List? image,
    String? imageMime,
  }) async* {
    final data = await _call(
      'send',
      '',
      body: {
        'text': text,
        'image': image == null
            ? null
            : 'data:${imageMime ?? 'image/jpeg'};base64,${base64Encode(image)}',
      },
      timeout: image == null ? sendStartTimeout : photoSendStartTimeout,
      startsTurn: true,
    );
    if (data is! Stream<List<int>>) {
      _log.warn('send: not an event stream');
      throw ChatException.invalidResponseError;
    }
    // Inactivity is measured on bytes: core's `: ping` comments keep the
    // turn alive without producing an event. On a timeout the error ends
    // the loop below, which cancels the HTTP stream.
    final bytes = data.timeout(
      idleTimeout,
      onTimeout: (sink) {
        sink.addError(TimeoutException('no bytes', idleTimeout));
        sink.close();
      },
    );
    try {
      await for (final sse in parseSse(bytes)) {
        final event = ChatEvent.decode(sse.event, sse.data);
        if (event == null) {
          if (sse.event == 'done') throw const _UnreadableDone();
          _log.debug('send: skipped event ${sse.event}');
          continue;
        }
        yield event;
        if (event is ChatDone || event is ChatFailed) return;
      }
    } on _UnreadableDone {
      _log.warn('send: unreadable done');
      throw ChatException.invalidResponseError;
    } catch (e) {
      // Everything else comes from the transport: a cut (also inside a
      // character), a reset, silence. Only the outcome is logged: the
      // error could echo the stream.
      _log.warn('send: stream broke off (${e.runtimeType})');
      throw ChatException.connectionLostError;
    }
    _log.warn('send: stream ended without done');
    throw ChatException.connectionLostError;
  }

  /// Reports what the user did with card [id] ([ChatCardState.saved] or
  /// [ChatCardState.changed] with the entry's [entryId], none for a
  /// reminder; or [ChatCardState.dismissed]). A saved reminder card answers
  /// with the [ChatReminder] it set.
  Future<({ChatCard card, ChatReminder? reminder})> resolveCard(
    String id,
    ChatCardState state, {
    String? entryId,
  }) async {
    assert(state != ChatCardState.proposed, 'a card cannot go back');
    final data = await _call(
      'resolveCard',
      'cards/${Uri.encodeComponent(id)}',
      body: {'state': state.name, 'entry_id': entryId},
    );
    return _readAnswer('resolveCard', () {
      final json = data as Map;
      final card =
          ChatCard.tryParse(json['card']) ??
          (throw const FormatException('card'));
      final reminder = json['reminder'];
      return (
        card: card,
        reminder: reminder == null
            ? null
            : ChatReminder.tryParse(reminder) ??
                  (throw const FormatException('reminder')),
      );
    });
  }

  Future<void> deleteMessage(String id) => _call(
    'deleteMessage',
    'messages/${Uri.encodeComponent(id)}',
    method: HttpMethod.delete,
  );

  /// Deletes the whole conversation; memory and reminders stay.
  Future<void> deleteConversation() =>
      _call('deleteConversation', 'messages', method: HttpMethod.delete);

  /// Reports the Buddy message [id] to the team, with the user's
  /// [comment].
  Future<void> reportMessage(String id, {String? comment}) async {
    final String appVersion;
    try {
      appVersion = await _appVersion.currentVersion();
    } catch (e) {
      _log.warn('reportMessage: no app version (${e.runtimeType})');
      throw const ChatException(
        status: 0,
        code: ChatException.unknown,
        message: ErrorCopy.generic,
      );
    }
    await _call(
      'reportMessage',
      'messages/${Uri.encodeComponent(id)}/report',
      body: {
        'comment': comment,
        'app_version': appVersion,
        'platform': defaultTargetPlatform == TargetPlatform.iOS
            ? 'ios'
            : 'android',
      },
    );
  }

  /// What the Buddy remembers about the user, newest first.
  Future<List<BuddyMemory>> memories() async {
    final data = await _call('memories', 'memories', method: HttpMethod.get);
    return _readAnswer(
      'memories',
      () => parseLenientList((data as Map)['memories'], BuddyMemory.tryParse),
    );
  }

  Future<void> deleteMemory(String id) => _call(
    'deleteMemory',
    'memories/${Uri.encodeComponent(id)}',
    method: HttpMethod.delete,
  );

  Future<void> deleteAllMemories() =>
      _call('deleteAllMemories', 'memories', method: HttpMethod.delete);

  /// The open reminders still to come, soonest first.
  Future<List<ChatReminder>> reminders() async {
    final data = await _call('reminders', 'reminders', method: HttpMethod.get);
    return _readAnswer(
      'reminders',
      () => parseLenientList((data as Map)['reminders'], ChatReminder.tryParse),
    );
  }

  Future<void> cancelReminder(String id) => _call(
    'cancelReminder',
    'reminders/${Uri.encodeComponent(id)}',
    method: HttpMethod.delete,
  );

  /// Calls [path] under the route and returns the answer's data; any
  /// failure becomes a [ChatException], logged as [op] (never with a
  /// body). No answer within [timeout] is [ChatException.network] (status
  /// 0); for a call that [startsTurn], a [ChatSendTimedOut].
  Future<Object?> _call(
    String op,
    String path, {
    HttpMethod method = HttpMethod.post,
    Map<String, Object?>? body,
    Map<String, String>? query,
    Duration timeout = callTimeout,
    bool startsTurn = false,
  }) async {
    Future<FunctionResponse>? invoke;
    try {
      invoke = _client.functions.invoke(
        path.isEmpty ? _route : '$_route/$path',
        method: method,
        body: body,
        queryParameters: query,
      );
      final response = await invoke.timeout(timeout);
      return response.data;
    } on TimeoutException {
      _log.warn('$op timed out');
      final reached = invoke == null ? Future.value(false) : _dropLate(invoke);
      if (startsTurn) throw ChatSendTimedOut(reached);
      unawaited(reached);
      throw const ChatException(
        status: 0,
        code: ChatException.network,
        message: ErrorCopy.generic,
      );
    } on FunctionException catch (e) {
      _log.warn('$op failed (${e.status})');
      throw ChatException(
        status: e.status,
        code:
            e.errorCode ??
            (e.status == 0 ? ChatException.network : ChatException.unknown),
        message: e.errorMessage(orMessage: true) ?? ErrorCopy.generic,
      );
    } catch (e) {
      // Only the outcome: the error object could echo the request.
      _log.warn('$op failed (${e.runtimeType})');
      throw const ChatException(
        status: 0,
        code: ChatException.network,
        message: ErrorCopy.generic,
      );
    }
  }

  /// The response of a call that timed out, when it comes after all: its
  /// stream (a turn's events) is cancelled, so its connection closes. True
  /// when the response came (a turn reached core), false when the request
  /// failed.
  static Future<bool> _dropLate(Future<FunctionResponse> late) async {
    final FunctionResponse response;
    try {
      response = await late;
    } catch (_) {
      // A late failure (also a refusal): no turn began, nothing is open.
      return false;
    }
    try {
      if (response.data case final Stream data) {
        await data.listen(null).cancel();
      }
    } catch (_) {
      // Closing it failed: it reached core all the same.
    }
    return true;
  }

  /// [read]'s value; an answer it cannot read is a [ChatException] of
  /// [ChatException.invalidResponse].
  T _readAnswer<T>(String op, T Function() read) {
    try {
      return read();
    } on Object catch (e) {
      _log.warn('$op: unreadable answer (${e.runtimeType})');
      throw ChatException.invalidResponseError;
    }
  }
}

/// A `done` event the app cannot read (as opposed to a transport failure).
class _UnreadableDone implements Exception {
  const _UnreadableDone();
}

final buddyChatServiceProvider = Provider<BuddyChatService>(
  (ref) => BuddyChatService(
    ref.watch(supabaseClientProvider),
    ref.watch(appVersionServiceProvider),
  ),
);
