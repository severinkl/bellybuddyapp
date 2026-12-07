import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat/buddy_memory.dart';
import '../models/chat/chat_card.dart';
import '../models/chat/chat_event.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/chat_quota.dart';
import '../services/buddy_chat_service.dart';
import '../utils/error_copy.dart';
import '../utils/logger.dart';
import '../widgets/buddy/buddy_actions.dart';
import '../widgets/buddy/buddy_pose.dart';
import 'auth_provider.dart';

const _log = AppLogger('BuddyChat');

/// The failure lines above the input (German, no smileys).
abstract final class BuddyChatCopy {
  static const offline =
      'Keine Verbindung zum Internet. Versuch es gleich noch einmal.';
  static const connectionLost =
      'Die Verbindung ist abgebrochen. Versuch es bitte noch einmal.';
  static const busy =
      'Ich antworte gerade noch auf deine letzte Nachricht. Versuch es gleich '
      'noch einmal.';
  static const invalidRequest =
      'Diese Nachricht konnte ich nicht annehmen. Versuch es bitte anders.';
  static final reloadFailed = ErrorCopy.loadFailed('Der Chat');
  static final olderFailed = ErrorCopy.loadFailed(
    'Ältere Nachrichten',
    plural: true,
  );
}

/// The Buddy chat as the screen shows it.
@immutable
class BuddyChatState {
  const BuddyChatState({
    this.messages = const [],
    this.hasMore = false,
    this.chips = const [],
    this.quota = const ChatQuota(plus: false, dayLeft: 0),
    this.enabled = true,
    this.needsConsent = false,
    this.sending = false,
    this.streamingText = '',
    this.streamingCards = const [],
    this.mood = BuddyMood.happy,
    this.action,
    this.failure,
    this.unsentText,
    this.justRemembered = const [],
  });

  /// Oldest first.
  final List<ChatMessage> messages;

  /// Older messages wait on the server ([BuddyChatNotifier.loadOlder]).
  final bool hasMore;

  /// Reply chips under the newest opener.
  final List<String> chips;
  final ChatQuota quota;

  /// False: the chat is switched off (`enabled: false` or the gate
  /// `chat_disabled`); the screen shows it as not available, no input.
  final bool enabled;

  /// The gate `no_consent`: the health consent for the current policy is
  /// missing; the screen asks for it instead of chatting.
  final bool needsConsent;

  /// A turn is running.
  final bool sending;

  /// The reply so far.
  final String streamingText;

  /// The cards of the running reply.
  final List<ChatCard> streamingCards;

  /// How the Buddy looks: the running reply's, else the last reply's.
  final BuddyMood mood;
  final BuddyAction? action;

  /// German line to show above the input.
  final String? failure;

  /// Restored into the input after a failed turn.
  final String? unsentText;

  /// What the Buddy remembered in this session („Gemerkt: …“, undo with
  /// [BuddyChatNotifier.undoMemory]).
  final List<BuddyMemory> justRemembered;

  static const _keep = Object();

  BuddyChatState copyWith({
    List<ChatMessage>? messages,
    bool? hasMore,
    List<String>? chips,
    ChatQuota? quota,
    bool? enabled,
    bool? needsConsent,
    bool? sending,
    String? streamingText,
    List<ChatCard>? streamingCards,
    BuddyMood? mood,
    Object? action = _keep,
    Object? failure = _keep,
    Object? unsentText = _keep,
    List<BuddyMemory>? justRemembered,
  }) => BuddyChatState(
    messages: messages ?? this.messages,
    hasMore: hasMore ?? this.hasMore,
    chips: chips ?? this.chips,
    quota: quota ?? this.quota,
    enabled: enabled ?? this.enabled,
    needsConsent: needsConsent ?? this.needsConsent,
    sending: sending ?? this.sending,
    streamingText: streamingText ?? this.streamingText,
    streamingCards: streamingCards ?? this.streamingCards,
    mood: mood ?? this.mood,
    action: identical(action, _keep) ? this.action : action as BuddyAction?,
    failure: identical(failure, _keep) ? this.failure : failure as String?,
    unsentText: identical(unsentText, _keep)
        ? this.unsentText
        : unsentText as String?,
    justRemembered: justRemembered ?? this.justRemembered,
  );

  /// Without the running turn's parts.
  BuddyChatState _turnEnded() =>
      copyWith(sending: false, streamingText: '', streamingCards: const []);
}

/// The Buddy chat of the signed-in user: the conversation, the running
/// turn and its outcome. Nothing is fetched until [open].
class BuddyChatNotifier extends AsyncNotifier<BuddyChatState> {
  /// Changes with every build (a user change): late results of an older
  /// one land nowhere.
  Object _session = Object();
  bool _opened = false;
  bool _loadingOlder = false;

  BuddyChatService get _service => ref.read(buddyChatServiceProvider);

  @override
  Future<BuddyChatState> build() async {
    ref.watch(currentUserIdProvider);
    _session = Object();
    _opened = false;
    _loadingOlder = false;
    return const BuddyChatState();
  }

  bool _live(Object session) => ref.mounted && identical(session, _session);

  BuddyChatState? get _current => state.value;

  void _set(BuddyChatState value) => state = AsyncData(value);

  /// Loads the conversation (`GET /state`; [reminderId]: the user came from
  /// that reminder). Loading until the first answer; a first failure is
  /// the error, a later one keeps what is on show. Does nothing while a
  /// turn runs.
  Future<void> open({String? reminderId}) async {
    if (ref.read(currentUserIdProvider) == null) return;
    if (_current?.sending ?? false) return;
    final session = _session;
    if (!_opened) state = const AsyncLoading<BuddyChatState>();
    try {
      final dto = await _service.state(reminderId: reminderId);
      if (!_live(session)) return;
      _opened = true;
      _set(_withState(_current ?? const BuddyChatState(), dto));
    } on ChatException catch (e, st) {
      if (!_live(session)) return;
      final gated = _gated(_current ?? const BuddyChatState(), e);
      if (gated != null) {
        _opened = true;
        _set(gated);
      } else if (!_opened) {
        state = AsyncError(e, st);
      } else {
        _log.warn('open failed (${e.code})');
      }
    }
  }

  /// Loads the page of messages before the oldest on show.
  Future<void> loadOlder() async {
    final current = _current;
    if (current == null || !current.hasMore || current.messages.isEmpty) {
      return;
    }
    if (_loadingOlder) return;
    _loadingOlder = true;
    final session = _session;
    try {
      final dto = await _service.state(before: current.messages.first.id);
      if (!_live(session)) return;
      final now = _current!;
      if (!dto.enabled) {
        _set(now.copyWith(enabled: false));
        return;
      }
      _set(
        now.copyWith(
          messages: [...dto.messages, ...now.messages],
          hasMore: dto.hasMore,
        ),
      );
    } on ChatException catch (e) {
      if (!_live(session)) return;
      _set(
        _gated(_current!, e) ??
            _current!.copyWith(failure: BuddyChatCopy.olderFailed),
      );
    } finally {
      if (_live(session)) _loadingOlder = false;
    }
  }

  /// Sends [text] (and [image] of type [imageMime]) and follows the turn.
  /// Ignored while a turn runs, and for an empty message.
  Future<void> send(String text, {Uint8List? image, String? imageMime}) async {
    final start = _current;
    final trimmed = text.trim();
    if (start == null || start.sending || !start.enabled) return;
    if (trimmed.isEmpty && image == null) return;
    final session = _session;
    _set(
      start.copyWith(
        sending: true,
        streamingText: '',
        streamingCards: const [],
        action: null,
        failure: null,
        unsentText: null,
      ),
    );
    ChatMessage? started;
    try {
      await for (final event in _service.send(
        text: trimmed,
        image: image,
        imageMime: imageMime,
      )) {
        if (!_live(session)) return;
        final now = _current!;
        switch (event) {
          case ChatStarted(:final userMessage):
            started = userMessage;
            _set(now.copyWith(messages: [...now.messages, userMessage]));
          case ChatDelta(text: final delta):
            _set(now.copyWith(streamingText: now.streamingText + delta));
          case ChatMood(:final mood, :final action):
            _set(now.copyWith(mood: mood, action: action));
          case ChatCardShown(:final card):
            _set(
              now.copyWith(
                streamingCards: [
                  for (final c in now.streamingCards)
                    if (c.id != card.id) c,
                  card,
                ],
              ),
            );
          case ChatMemoryAdded(:final memory):
            _set(now.copyWith(justRemembered: [...now.justRemembered, memory]));
          case ChatMemoryRemoved(:final id):
            _set(
              now.copyWith(
                justRemembered: [
                  for (final m in now.justRemembered)
                    if (m.id != id) m,
                ],
              ),
            );
          case ChatDone(:final message, :final quota):
            _set(
              now._turnEnded().copyWith(
                messages: [...now.messages, message],
                chips: const [],
                quota: quota,
                mood: message.mood,
                action: message.action,
              ),
            );
            return;
          case ChatFailed(:final message):
            _set(
              _withoutMessage(
                now._turnEnded(),
                started,
              ).copyWith(failure: message, unsentText: trimmed),
            );
            return;
        }
      }
      // The service ends every turn with done, failed or an exception.
      throw const ChatException(
        status: 200,
        code: ChatException.connectionLost,
        message: ErrorCopy.generic,
      );
    } on ChatException catch (e) {
      if (!_live(session)) return;
      await _afterFailedTurn(e, trimmed, started, session);
    } catch (e) {
      // Not the service's: never leave the turn running.
      _log.warn('send failed (${e.runtimeType})');
      if (!_live(session)) return;
      _set(
        _withoutMessage(
          _current!._turnEnded(),
          started,
        ).copyWith(failure: chatFailedFallbackText, unsentText: trimmed),
      );
    }
  }

  Future<void> _afterFailedTurn(
    ChatException e,
    String text,
    ChatMessage? started,
    Object session,
  ) async {
    final ended = _withoutMessage(_current!._turnEnded(), started);
    _log.warn('turn failed (${e.code})');
    switch (e.code) {
      case 'plus_required':
        _set(
          ended.copyWith(
            quota: ended.quota.copyWith(plus: false, tasterLeft: 0),
            unsentText: text,
          ),
        );
      case 'daily_limit':
        _set(
          ended.copyWith(
            quota: ended.quota.copyWith(dayLeft: 0),
            unsentText: text,
          ),
        );
      case ChatException.connectionLost ||
          ChatException.invalidResponse ||
          'busy':
        // The turn may have run on (or finished) on the server.
        _set(ended);
        final reloaded = await _reload(session);
        if (!_live(session)) return;
        final now = _current!;
        if (reloaded &&
            started != null &&
            now.messages.any((m) => m.id == started.id)) {
          return;
        }
        if (now.needsConsent || !now.enabled) {
          _set(now.copyWith(unsentText: text));
          return;
        }
        _set(
          now.copyWith(
            failure: e.code == 'busy'
                ? BuddyChatCopy.busy
                : BuddyChatCopy.connectionLost,
            unsentText: text,
          ),
        );
      default:
        _set(
          _gated(ended, e)?.copyWith(unsentText: text) ??
              ended.copyWith(failure: _failureFor(e), unsentText: text),
        );
    }
  }

  /// Reloads the conversation (`GET /state`) and replaces the messages.
  /// A failure shows as [BuddyChatState.failure]. Does nothing while a
  /// turn runs (its messages are not stored yet).
  Future<void> refresh() async {
    if (_current?.sending ?? true) return;
    final session = _session;
    if (await _reload(session) || !_live(session)) return;
    final now = _current;
    if (now == null || now.needsConsent || !now.enabled) return;
    _set(now.copyWith(failure: BuddyChatCopy.reloadFailed));
  }

  /// Reloads the conversation; true when it did. A gate is applied.
  Future<bool> _reload(Object session) async {
    try {
      final dto = await _service.state();
      if (!_live(session) || _current == null) return false;
      _set(_withState(_current!, dto));
      return true;
    } on ChatException catch (e) {
      _log.warn('refresh failed (${e.code})');
      if (_live(session) && _current != null) {
        if (_gated(_current!, e) case final gated?) _set(gated);
      }
      return false;
    }
  }

  /// Puts [card] in the place of the card with its id, in a stored message
  /// or the running reply.
  void replaceCard(ChatCard card) {
    final now = _current;
    if (now == null) return;
    List<ChatCard> swap(List<ChatCard> cards) => [
      for (final c in cards) c.id == card.id ? card : c,
    ];
    _set(
      now.copyWith(
        messages: [
          for (final m in now.messages)
            m.cards.any((c) => c.id == card.id)
                ? m.copyWith(cards: swap(m.cards))
                : m,
        ],
        streamingCards: swap(now.streamingCards),
      ),
    );
  }

  /// Deletes the message [id]. Throws the [ChatException] of a failed
  /// call (a gate is applied too); the message stays then.
  Future<void> deleteMessage(String id) async {
    if (!await _guarded(() => _service.deleteMessage(id))) return;
    final now = _current!;
    _set(
      now.copyWith(
        messages: [
          for (final m in now.messages)
            if (m.id != id) m,
        ],
      ),
    );
  }

  /// Deletes the whole conversation (memory and reminders stay). Throws
  /// like [deleteMessage].
  Future<void> deleteConversation() async {
    if (!await _guarded(_service.deleteConversation)) return;
    final now = _current!;
    _set(
      now.copyWith(
        messages: const [],
        hasMore: false,
        chips: const [],
        justRemembered: const [],
      ),
    );
  }

  /// Makes the Buddy forget the fact [id] he just remembered. Throws like
  /// [deleteMessage].
  Future<void> undoMemory(String id) async {
    if (!await _guarded(() => _service.deleteMemory(id))) return;
    final now = _current!;
    _set(
      now.copyWith(
        justRemembered: [
          for (final m in now.justRemembered)
            if (m.id != id) m,
        ],
      ),
    );
  }

  /// Runs [call]; a [ChatException] applies its gate and is rethrown. True
  /// when the state may take the result: the session it started in still
  /// shows a conversation.
  Future<bool> _guarded(Future<void> Function() call) async {
    final session = _session;
    try {
      await call();
    } on ChatException catch (e) {
      if (_live(session) && _current != null) {
        if (_gated(_current!, e) case final gated?) _set(gated);
      }
      rethrow;
    }
    return _live(session) && _current != null;
  }

  /// [base] with the answer of `GET /state`.
  static BuddyChatState _withState(BuddyChatState base, ChatStateDto dto) {
    if (!dto.enabled) {
      return base.copyWith(
        enabled: false,
        needsConsent: false,
        messages: const [],
        hasMore: false,
        chips: const [],
      );
    }
    return base.copyWith(
      enabled: true,
      needsConsent: false,
      messages: dto.messages,
      hasMore: dto.hasMore,
      chips: dto.chips,
      quota: dto.quota,
      failure: null,
    );
  }

  /// [base] with the gate [e] stands for; null when it is no gate.
  static BuddyChatState? _gated(BuddyChatState base, ChatException e) =>
      switch (e.code) {
        'chat_disabled' => base.copyWith(enabled: false, failure: null),
        'no_consent' => base.copyWith(needsConsent: true, failure: null),
        _ => null,
      };

  static BuddyChatState _withoutMessage(
    BuddyChatState base,
    ChatMessage? message,
  ) => message == null
      ? base
      : base.copyWith(
          messages: [
            for (final m in base.messages)
              if (m.id != message.id) m,
          ],
        );

  static String _failureFor(ChatException e) => switch (e.code) {
    ChatException.network => BuddyChatCopy.offline,
    'invalid_request' => BuddyChatCopy.invalidRequest,
    _ => chatFailedFallbackText,
  };
}

final buddyChatProvider =
    AsyncNotifierProvider<BuddyChatNotifier, BuddyChatState>(
      BuddyChatNotifier.new,
    );
