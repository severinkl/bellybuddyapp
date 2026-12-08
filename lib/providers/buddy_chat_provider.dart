import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat/buddy_memory.dart';
import '../models/chat/chat_card.dart';
import '../models/chat/chat_event.dart';
import '../models/chat/chat_message.dart';
import '../models/chat/chat_photo.dart';
import '../models/chat/chat_quota.dart';
import '../services/buddy_chat_service.dart';
import '../utils/error_copy.dart';
import '../utils/logger.dart';
import '../widgets/buddy/buddy_actions.dart';
import '../widgets/buddy/buddy_pose.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'chat_card_entry_lookup.dart';
import 'chat_card_results.dart';
import 'chat_reminders_provider.dart';

const _log = AppLogger('BuddyChat');

/// The failure lines above the input (German, no smileys).
abstract final class BuddyChatCopy {
  static const offline =
      'Keine Verbindung zum Internet. Versuch es gleich noch einmal.';
  static const connectionLost =
      'Die Verbindung ist abgebrochen. Versuch es bitte noch einmal.';
  static const invalidRequest =
      'Diese Nachricht konnte ich nicht annehmen. Versuch es bitte anders.';
  static const slow =
      'Meine Antwort braucht gerade ungewöhnlich lange. Schau in einem Moment '
      'noch einmal rein.';
  static final reloadFailed = ErrorCopy.loadFailed('Der Chat');
  static final olderFailed = ErrorCopy.loadFailed(
    'Ältere Nachrichten',
    plural: true,
  );
}

/// How the app waits for a turn that still runs on the server (`busy` in
/// `GET /state`): it asks every [interval], for at most [limit]. A send
/// whose response did not start in time ([ChatSendTimedOut]) is waited for
/// [lateSendLimit] at most before that.
class BuddyChatPolling {
  const BuddyChatPolling({
    this.interval = const Duration(seconds: 2),
    this.limit = const Duration(seconds: 90),
    this.lateSendLimit = defaultLateSendLimit,
  });

  /// How long a timed-out send's request may still take to end.
  static const defaultLateSendLimit = Duration(seconds: 90);

  final Duration interval;
  final Duration limit;
  final Duration lateSendLimit;

  int get rounds =>
      math.max(1, (limit.inMicroseconds / interval.inMicroseconds).ceil());
}

/// The waiting of [BuddyChatPolling]; tests make it short.
final buddyChatPollingProvider = Provider<BuddyChatPolling>(
  (_) => const BuddyChatPolling(),
);

/// A turn whose stream the app lost: its user message as [started] (none
/// when the stream broke before `start`, or for a 409 `busy`), the ids
/// of the messages on show before it, the [text] the user sent, and the
/// ids of the memories it brought ([memoryIds]; core rolls them back when
/// the turn fails).
class _LostTurn {
  const _LostTurn({
    required this.started,
    required this.knownIds,
    required this.text,
    required this.memoryIds,
    this.photo,
  });

  final ChatMessage? started;

  /// The photo the turn sent.
  final ChatPhoto? photo;
  final Set<String> knownIds;
  final String text;
  final Set<String> memoryIds;

  /// Whether [messages] hold the turn's user message: by its id, or
  /// without one, a user message with its text that was not on show before.
  bool isIn(List<ChatMessage> messages) => messages.any(_isMine);

  bool _isMine(ChatMessage m) => switch (started) {
    final started? => m.id == started.id,
    null =>
      m.role == ChatRole.user &&
          !knownIds.contains(m.id) &&
          m.text.trim() == text,
  };

  /// The Buddy's reply to the turn in [messages]: the message right after
  /// its user message, when the Buddy wrote it.
  ChatMessage? replyIn(List<ChatMessage> messages) {
    final i = messages.indexWhere(_isMine);
    if (i < 0 || i + 1 >= messages.length) return null;
    final next = messages[i + 1];
    return next.role == ChatRole.buddy ? next : null;
  }

  /// [turns] with the turn's [photo] kept for its user message in
  /// [messages] and given to its [reply]'s meal cards.
  List<ChatPhotoTurn> photoIn(
    List<ChatPhotoTurn> turns,
    List<ChatMessage> messages,
    ChatMessage reply,
  ) {
    final photo = this.photo;
    final mine = messages.where(_isMine).firstOrNull;
    if (photo == null || mine == null) return turns;
    final kept = turns.any((t) => t.userMessageId == mine.id)
        ? turns
        : turns.withTurn(ChatPhotoTurn(userMessageId: mine.id, photo: photo));
    return kept.withReply(mine.id, reply);
  }
}

/// A fact the Belly Buddy remembered in this session and the reply it came
/// with ([replyId]; null while that reply runs, or its fate is unknown).
typedef RememberedFact = ({BuddyMemory memory, String? replyId});

/// The Buddy chat as the screen shows it.
@immutable
class BuddyChatState {
  const BuddyChatState({
    this.messages = const [],
    this.hasMore = false,
    this.chips = const [],
    this.quota = ChatQuota.open,
    this.enabled = true,
    this.needsConsent = false,
    this.sending = false,
    this.streamingText = '',
    this.streamingCards = const [],
    this.mood = BuddyMood.happy,
    this.action,
    this.failure,
    this.unsentText,
    this.unsentPhoto,
    this.photoTurns = const [],
    this.remembered = const [],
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

  /// The photo of the failed turn, restored with [unsentText].
  final ChatPhoto? unsentPhoto;

  /// The last [ChatPhotoTurns.kept] turns of this session
  /// that sent a photo, oldest first; memory only.
  final List<ChatPhotoTurn> photoTurns;

  /// What the Buddy remembered in this session („Gemerkt: …“, undo with
  /// [BuddyChatNotifier.undoMemory]), each with its reply. Session only.
  final List<RememberedFact> remembered;

  /// The facts of [remembered].
  List<BuddyMemory> get justRemembered => [
    for (final r in remembered) r.memory,
  ];

  /// The „Gemerkt“ lines of the reply [messageId]; null: those of no stored
  /// reply (the running one).
  List<BuddyMemory> rememberedFor(String? messageId) => [
    for (final r in remembered)
      if (r.replyId == messageId) r.memory,
  ];

  /// The chat cannot be used: switched off, or the consent is missing.
  bool get closed => !enabled || needsConsent;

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
    Object? unsentPhoto = _keep,
    List<ChatPhotoTurn>? photoTurns,
    List<RememberedFact>? remembered,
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
    unsentPhoto: identical(unsentPhoto, _keep)
        ? this.unsentPhoto
        : unsentPhoto as ChatPhoto?,
    photoTurns: photoTurns ?? this.photoTurns,
    remembered: remembered ?? this.remembered,
  );

  /// Only the „Gemerkt“ lines [keep] says stay.
  BuddyChatState _rememberedOnly(bool Function(RememberedFact r) keep) {
    final kept = [
      for (final r in remembered)
        if (keep(r)) r,
    ];
    if (kept.length == remembered.length) return this;
    return copyWith(remembered: kept);
  }

  /// The unbound „Gemerkt“ lines [ids] bound to the reply [replyId].
  BuddyChatState _bindRemembered(Set<String> ids, String replyId) {
    if (ids.isEmpty) return this;
    return copyWith(
      remembered: [
        for (final r in remembered)
          ids.contains(r.memory.id) ? (memory: r.memory, replyId: replyId) : r,
      ],
    );
  }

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

  /// [refreshIfStale] asks again once the last load is this old.
  static const staleAfter = Duration(minutes: 5);

  /// When `GET /state` (the newest page) last answered.
  DateTime? _loadedAt;

  /// Counts the turns begun (the app's own and server turns it waits for):
  /// a `GET /state` answer asked for before a turn began is outdated.
  int _turns = 0;

  /// The pause of the running wait for a server turn.
  Timer? _pollTimer;
  Completer<void>? _pollPause;

  BuddyChatService get _service => ref.read(buddyChatServiceProvider);
  ChatCardResults get _results => ref.read(chatCardResultsProvider);

  /// `GET /state`, its cards showing the results that still wait to be
  /// reported ([ChatCardResults.shownAs]).
  Future<ChatStateDto> _state({String? before, String? reminderId}) async {
    final dto = await _service.state(before: before, reminderId: reminderId);
    if (before == null) _loadedAt = ref.read(buddyClockProvider)();
    if (!dto.enabled) return dto;
    return ChatStateDto(
      enabled: true,
      messages: [
        for (final m in dto.messages)
          m.cards.isEmpty ? m : m.copyWith(cards: _results.shownAs(m.cards)),
      ],
      hasMore: dto.hasMore,
      chips: dto.chips,
      quota: dto.quota,
      busy: dto.busy,
    );
  }

  @override
  Future<BuddyChatState> build() async {
    ref.watch(currentUserIdProvider);
    _session = Object();
    _opened = false;
    _loadingOlder = false;
    _loadedAt = null;
    _turnPhoto = null;
    ref.onDispose(() {
      // Ends every running call's session and the wait for a server turn;
      // the running turn's photo is not kept.
      _session = Object();
      _turnPhoto = null;
      _stopPolling();
    });
    return const BuddyChatState();
  }

  bool _live(Object session) => identical(session, _session) && ref.mounted;

  BuddyChatState? get _current => state.value;

  /// The photo of the turn that runs: when the turn ends without being
  /// stored, the very state that carries its unsent text carries the photo
  /// back and the photo turns without its message ([_set]).
  ChatPhoto? _turnPhoto;

  /// Whether the running turn's photo is held in memory (tests).
  @visibleForTesting
  bool get holdsTurnPhoto => _turnPhoto != null;

  void _set(BuddyChatState value) {
    final photo = _turnPhoto;
    if (photo != null && !value.sending && value.unsentText != null) {
      _turnPhoto = null;
      value = value.copyWith(
        unsentPhoto: photo,
        photoTurns: value.photoTurns.onlyIn(value.messages),
      );
    }
    state = AsyncData(value);
  }

  /// Loads the conversation (`GET /state`; [reminderId]: the user came from
  /// that reminder), after reporting the card results that wait
  /// ([ChatCardResults.flush]). Loading until the first answer; a first
  /// failure is the error, a later one keeps what is on show. Does nothing
  /// while a turn runs; an answer that lands after a turn began is dropped.
  /// A turn still running on the server shows as [sending] until it ends
  /// (see [BuddyChatPolling]).
  Future<void> open({String? reminderId}) async {
    // A card's entry may have been saved meanwhile: looked for again.
    ref.read(chatEntryLookupsProvider).clear();
    if (ref.read(currentUserIdProvider) == null) return;
    if (_current?.sending ?? false) return;
    final session = _session;
    final turns = _turns;
    if (!_opened) state = const AsyncLoading<BuddyChatState>();
    try {
      await _results.flush();
      if (!_live(session) || turns != _turns) return;
      final dto = await _state(reminderId: reminderId);
      if (!_live(session) || turns != _turns) return;
      _opened = true;
      _set(_withState(_current ?? const BuddyChatState(), dto));
      // The reminders are loaded and scheduled again with the chat.
      if (dto.enabled) ref.read(chatOpensProvider.notifier).opened();
      _waitIfBusy(dto, session);
    } on ChatException catch (e, st) {
      if (!_live(session) || turns != _turns) return;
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

  /// Loads the page of messages before the oldest on show. Dropped when
  /// the list was replaced meanwhile.
  Future<void> loadOlder() async {
    final current = _current;
    if (current == null || !current.hasMore || current.messages.isEmpty) {
      return;
    }
    if (_loadingOlder) return;
    _loadingOlder = true;
    final session = _session;
    final before = current.messages.first.id;
    try {
      final dto = await _state(before: before);
      if (!_live(session)) return;
      final now = _current!;
      // A reload replaced the list meanwhile: the page no longer fits.
      if (now.messages.firstOrNull?.id != before) return;
      if (!dto.enabled) {
        _set(_withState(now, dto));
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

  /// Hands over the text and photo of a turn that did not go through and
  /// forgets them here: from now on they live in the input that took them.
  /// Both null when there is nothing.
  ({String? text, ChatPhoto? photo}) takeUnsent() {
    final now = _current;
    final taken = (text: now?.unsentText, photo: now?.unsentPhoto);
    if (now != null && (taken.text != null || taken.photo != null)) {
      _set(now.copyWith(unsentText: null, unsentPhoto: null));
    }
    return taken;
  }

  /// Sends [text] (and [photo]) and follows the turn: the turn, which
  /// completes when it ended; null when it did not begin (the caller keeps
  /// what it would have sent). Not begun while a turn runs, while a gate
  /// is closed, and for an empty message. A failed turn takes back the
  /// memories it brought.
  ///
  /// The photo stays in memory for the last [ChatPhotoTurns.kept] photo turns
  /// ([BuddyChatState.photoTurns]); a failed turn hands it back with the
  /// text ([BuddyChatState.unsentPhoto]).
  Future<void>? send(String text, {ChatPhoto? photo}) {
    final start = _current;
    if (start == null || start.sending || start.closed) return null;
    if (text.trim().isEmpty && photo == null) return null;
    return _sendBegun(start, text, photo);
  }

  Future<void> _sendBegun(
    BuddyChatState start,
    String text,
    ChatPhoto? photo,
  ) async {
    try {
      await _send(start, text, photo);
    } finally {
      // A turn that ended well hands nothing back.
      if (photo != null && identical(_turnPhoto, photo)) _turnPhoto = null;
    }
  }

  Future<void> _send(
    BuddyChatState start,
    String text,
    ChatPhoto? photo,
  ) async {
    final trimmed = text.trim();
    final session = _session;
    final knownIds = {for (final m in start.messages) m.id};
    final memoryIds = <String>{};
    _turns++;
    _turnPhoto = photo;
    _set(
      start.copyWith(
        sending: true,
        streamingText: '',
        streamingCards: const [],
        action: null,
        failure: null,
        unsentText: null,
        unsentPhoto: null,
      ),
    );
    ChatMessage? started;
    try {
      await for (final event in _service.send(
        text: trimmed,
        image: photo?.bytes,
        imageMime: photo?.mime,
      )) {
        if (!_live(session)) return;
        final now = _current!;
        switch (event) {
          case ChatStarted(:final userMessage):
            started = userMessage;
            _set(
              now.copyWith(
                messages: [...now.messages, userMessage],
                photoTurns: photo == null
                    ? null
                    : now.photoTurns.withTurn(
                        ChatPhotoTurn(
                          userMessageId: userMessage.id,
                          photo: photo,
                        ),
                      ),
              ),
            );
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
            memoryIds.add(memory.id);
            _set(
              now.copyWith(
                remembered: [
                  ...now.remembered,
                  (memory: memory, replyId: null),
                ],
              ),
            );
          case ChatMemoryRemoved(:final id):
            memoryIds.remove(id);
            _set(now._rememberedOnly((r) => r.memory.id != id));
          case ChatDone(:final message, :final quota):
            _set(
              now
                  ._turnEnded()
                  .copyWith(
                    messages: [...now.messages, message],
                    photoTurns: now.photoTurns.withReply(started?.id, message),
                    chips: const [],
                    quota: quota,
                    mood: message.mood,
                    action: message.action,
                  )
                  ._bindRemembered(memoryIds, message.id),
            );
            return;
          case ChatFailed(:final message):
            _set(
              _forgetting(
                _withoutMessage(now._turnEnded(), started),
                memoryIds,
              ).copyWith(failure: message, unsentText: trimmed),
            );
            return;
        }
      }
      // The service ends every turn with done, failed or an exception.
      throw ChatException.connectionLostError;
    } on ChatException catch (e) {
      if (!_live(session)) return;
      await _afterFailedTurn(
        e,
        _LostTurn(
          started: started,
          knownIds: knownIds,
          text: trimmed,
          memoryIds: memoryIds,
          photo: photo,
        ),
        session,
      );
    } catch (e) {
      // Not the service's: never leave the turn running.
      _log.warn('send failed (${e.runtimeType})');
      if (!_live(session)) return;
      _set(
        _forgetting(
          _withoutMessage(_current!._turnEnded(), started),
          memoryIds,
        ).copyWith(failure: chatFailedFallbackText, unsentText: trimmed),
      );
    }
  }

  Future<void> _afterFailedTurn(
    ChatException e,
    _LostTurn turn,
    Object session,
  ) async {
    final text = turn.text;
    _log.warn('turn failed (${e.code})');
    // Ended here: without its message and the memories it brought.
    BuddyChatState endTurn() => _forgetting(
      _withoutMessage(_current!._turnEnded(), turn.started),
      turn.memoryIds,
    );
    switch (e.code) {
      case ChatException.connectionLost ||
          ChatException.invalidResponse ||
          'busy':
        // The turn may run on, or have finished, on the server: look, and
        // wait while it runs. Still sending meanwhile.
        _set(_current!.copyWith(streamingText: '', streamingCards: const []));
        // Timed out before its response: its request may still be under
        // way. Looked for only once it ended (or the wait ran out); it did
        // not reach the server: failed, the text and photo come back.
        if (e is ChatSendTimedOut) {
          final limit = ref.read(buddyChatPollingProvider).lateSendLimit;
          final reached = await e.reached.timeout(limit, onTimeout: () => true);
          if (!_live(session)) return;
          if (!reached) {
            _set(
              endTurn().copyWith(
                failure: BuddyChatCopy.connectionLost,
                unsentText: text,
              ),
            );
            return;
          }
        }
        await _settleLostTurn(
          turn,
          session,
          failure: e.code == ChatException.connectionLost
              ? BuddyChatCopy.connectionLost
              : chatFailedFallbackText,
        );
      case 'plus_required':
        final ended = endTurn();
        _set(
          ended.copyWith(
            quota: ended.quota.copyWith(plus: false, tasterLeft: 0),
            unsentText: text,
          ),
        );
      case 'daily_limit':
        final ended = endTurn();
        _set(
          ended.copyWith(
            quota: ended.quota.copyWith(dayLeft: 0),
            unsentText: text,
          ),
        );
      default:
        final ended = endTurn();
        _set(
          _gated(ended, e)?.copyWith(unsentText: text) ??
              ended.copyWith(failure: _failureFor(e), unsentText: text),
        );
    }
  }

  /// Finds out what became of the lost [turn]: reloads, waits while the
  /// server still runs a turn, then shows the outcome. Not found: the turn
  /// failed, [failure] shows, the text comes back and its memories go. Its
  /// fate unknown (no answer, the wait ran out): the memories stay.
  Future<void> _settleLostTurn(
    _LostTurn turn,
    Object session, {
    required String failure,
  }) async {
    var line = failure;
    var dto = await _fetch(session);
    if (!_live(session)) return;
    if (dto != null && dto.busy) {
      _set(_whileBusy(_current!, dto, turn.started));
      dto = await _pollUntilFree(session);
      if (!_live(session)) return;
      if (dto == null) {
        _endWait(turn);
        return;
      }
      // The wait saw the turn end: without its message it failed there.
      line = chatFailedFallbackText;
    }
    final now = _current!;
    if (dto == null) {
      // No answer: the turn's fate is unknown; the text comes back.
      final ended = _withoutMessage(now._turnEnded(), turn.started);
      _set(
        ended.closed
            ? ended.copyWith(unsentText: turn.text)
            : ended.copyWith(failure: line, unsentText: turn.text),
      );
      return;
    }
    final shown = _withState(now, dto)._turnEnded();
    if (turn.isIn(dto.messages)) {
      final reply = turn.replyIn(dto.messages);
      _set(
        _withLastMood(
          reply == null
              ? shown
              : shown
                    ._bindRemembered(turn.memoryIds, reply.id)
                    .copyWith(
                      photoTurns: turn.photoIn(
                        shown.photoTurns,
                        dto.messages,
                        reply,
                      ),
                    ),
        ),
      );
    } else if (shown.closed) {
      // Switched off meanwhile: no failure line, as for the other gates.
      _set(shown.copyWith(unsentText: turn.text));
    } else {
      _set(
        _forgetting(
          shown,
          turn.memoryIds,
        ).copyWith(failure: line, unsentText: turn.text),
      );
    }
  }

  /// [dto] says a turn runs on the server and no turn of this app is
  /// followed: shows it as [BuddyChatState.sending] until it ends.
  void _waitIfBusy(ChatStateDto dto, Object session) {
    final now = _current;
    if (!dto.busy || now == null || now.sending) return;
    _turns++;
    _set(now.copyWith(sending: true));
    unawaited(_waitForServerTurn(session));
  }

  Future<void> _waitForServerTurn(Object session) async {
    final dto = await _pollUntilFree(session);
    if (!_live(session)) return;
    if (dto == null) {
      _endWait(null);
      return;
    }
    _set(_withLastMood(_withState(_current!, dto)._turnEnded()));
  }

  /// The wait for a server turn ended without an answer: a gate, or it ran
  /// out of time (the reply may still come: the text does not come back,
  /// a later [open] or [refresh] shows it).
  void _endWait(_LostTurn? turn) {
    final ended = _current!._turnEnded();
    if (ended.closed) {
      _set(
        _withoutMessage(
          ended,
          turn?.started,
        ).copyWith(unsentText: turn?.text ?? ended.unsentText),
      );
      return;
    }
    _set(ended.copyWith(failure: BuddyChatCopy.slow));
  }

  /// Asks `GET /state` every [BuddyChatPolling.interval] until it is no
  /// longer `busy`: that answer; null when the time ran out, a gate came,
  /// or the session ended. A failed ask is asked again.
  Future<ChatStateDto?> _pollUntilFree(Object session) async {
    final polling = ref.read(buddyChatPollingProvider);
    for (var round = 0; round < polling.rounds; round++) {
      await _pause(polling.interval);
      if (!_live(session)) return null;
      final dto = await _fetch(session);
      if (!_live(session)) return null;
      if (dto == null) {
        if (_current!.closed) return null;
        continue;
      }
      if (!dto.busy) return dto;
    }
    _log.warn('server turn still running after ${polling.limit.inSeconds}s');
    return null;
  }

  Future<void> _pause(Duration duration) {
    _stopPolling();
    final pause = _pollPause = Completer<void>();
    _pollTimer = Timer(duration, pause.complete);
    return pause.future;
  }

  /// Cancels a running pause; its wait then sees its session ended.
  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    final pause = _pollPause;
    _pollPause = null;
    if (pause != null && !pause.isCompleted) pause.complete();
  }

  /// Reloads the conversation (`GET /state`) and replaces the messages.
  /// A failure shows as [BuddyChatState.failure]. Does nothing while a
  /// turn runs (its messages are not stored yet), and an answer that lands
  /// after a turn began is dropped. A turn still running on the server
  /// shows as [sending] until it ends.
  Future<void> refresh() async {
    if (_current?.sending ?? true) return;
    final session = _session;
    final turns = _turns;
    final dto = await _fetch(session, turns: turns);
    if (!_live(session) || turns != _turns) return;
    final now = _current!;
    if (dto == null) {
      if (!now.closed) {
        _set(now.copyWith(failure: BuddyChatCopy.reloadFailed));
      }
      return;
    }
    _set(_withState(now, dto));
    _waitIfBusy(dto, session);
  }

  /// Back in the app: reloads the conversation, as [refresh] does, when
  /// the last load is [staleAfter] old or older. Silent: a failure shows
  /// nothing, a failure line on show stays. Nothing while a turn runs or
  /// before [open].
  Future<void> refreshIfStale() async {
    final now = _current;
    if (!_opened || now == null || now.sending) return;
    final at = _loadedAt;
    if (at != null &&
        ref.read(buddyClockProvider)().difference(at) < staleAfter) {
      return;
    }
    final session = _session;
    final turns = _turns;
    final dto = await _fetch(session, turns: turns);
    if (dto == null || !_live(session) || turns != _turns) return;
    final shown = _current!;
    _set(_withState(shown, dto).copyWith(failure: shown.failure));
    _waitIfBusy(dto, session);
  }

  /// `GET /state`; null when it failed (a gate is applied) or the session
  /// ended. With [turns], asked for outside a turn: also null, nothing
  /// applied, when a turn began meanwhile.
  Future<ChatStateDto?> _fetch(Object session, {int? turns}) async {
    bool current() =>
        _live(session) &&
        _current != null &&
        (turns == null || turns == _turns);
    try {
      final dto = await _state();
      return current() ? dto : null;
    } on ChatException catch (e) {
      _log.warn('refresh failed (${e.code})');
      if (current()) {
        if (_gated(_current!, e) case final gated?) _set(gated);
      }
      return null;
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
    final now = _current!._rememberedOnly((r) => r.replyId != id);
    _set(
      now.copyWith(
        messages: [
          for (final m in now.messages)
            if (m.id != id) m,
        ],
        // The photo goes with its message (and with the reply it made).
        photoTurns: now.photoTurns.withoutMessages([
          for (final m in now.messages)
            if (m.id == id) m,
        ]),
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
        remembered: const [],
        photoTurns: const [],
        // Nothing is left to retry or to put back into the input.
        failure: null,
        unsentText: null,
        unsentPhoto: null,
      ),
    );
  }

  /// Makes the Buddy forget the fact [id] he just remembered. Throws like
  /// [deleteMessage].
  Future<void> undoMemory(String id) async {
    if (!await _guarded(() => _service.deleteMemory(id))) return;
    _set(_current!._rememberedOnly((r) => r.memory.id != id));
  }

  /// Takes the facts [ids] (all when null) off the „Gemerkt“ lines: they
  /// were deleted on the memory page.
  void dropRemembered(Set<String>? ids) {
    final now = _current;
    if (now == null || now.remembered.isEmpty) return;
    _set(now._rememberedOnly((r) => ids != null && !ids.contains(r.memory.id)));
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
    // The „Gemerkt“ lines of the messages still there; unbound ones only
    // while a turn runs (they are its).
    final present = {for (final m in dto.messages) m.id};
    return base
        ._rememberedOnly(
          (r) => switch (r.replyId) {
            null => base.sending,
            final reply => present.contains(reply),
          },
        )
        .copyWith(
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

  /// [base] without the memories [ids] (of a failed turn).
  static BuddyChatState _forgetting(BuddyChatState base, Set<String> ids) =>
      ids.isEmpty
      ? base
      : base._rememberedOnly((r) => !ids.contains(r.memory.id));

  /// [base] with the answer [dto] of a server still running a turn: the
  /// lost turn's user message [started] stays on show (it is stored only
  /// when the turn ends).
  static BuddyChatState _whileBusy(
    BuddyChatState base,
    ChatStateDto dto,
    ChatMessage? started,
  ) {
    final shown = _withState(base, dto);
    if (started == null || shown.messages.any((m) => m.id == started.id)) {
      return shown;
    }
    return shown.copyWith(messages: [...shown.messages, started]);
  }

  /// [base] with the mood and action of its newest message when the Buddy
  /// wrote it.
  static BuddyChatState _withLastMood(BuddyChatState base) {
    final last = base.messages.lastOrNull;
    if (last == null || last.role == ChatRole.user || last.mood == null) {
      return base;
    }
    return base.copyWith(mood: last.mood, action: last.action);
  }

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
