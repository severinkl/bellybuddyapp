import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/chat/buddy_memory.dart';
import '../../models/chat/chat_message.dart';
import '../../models/chat/chat_photo.dart';
import '../../providers/app_foreground_provider.dart';
import '../../providers/buddy_chat_provider.dart';
import '../../providers/dictation_provider.dart';
import '../../providers/outbox_triggers_provider.dart';
import '../../providers/profile_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../router/route_names.dart';
import '../../services/buddy_chat_service.dart';
import '../../services/photo_picker.dart';
import '../../utils/code_point_limit.dart';
import '../../utils/error_copy.dart';
import '../../utils/reduced_motion.dart';
import '../../utils/url_utils.dart';
import '../../widgets/buddy/animated_buddy.dart';
import '../../widgets/buddy/buddy_actions.dart';
import '../../widgets/buddy/buddy_controller.dart';
import '../../widgets/buddy/buddy_geometry.dart';
import '../../widgets/buddy/buddy_pose.dart';
import '../../widgets/common/bb_async_state.dart';
import '../../widgets/common/confirm_dialog.dart';
import 'widgets/cards/entry_group_card.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/chat_chips.dart';
import 'widgets/chat_header.dart';
import 'widgets/chat_input_bar.dart';
import 'widgets/chat_menu.dart';
import 'widgets/chat_mic_button.dart';
import 'widgets/chat_memory_line.dart';
import 'widgets/chat_notice.dart';
import 'widgets/chat_photo_picking.dart';
import 'widgets/chat_plus_card.dart';
import 'widgets/chat_states.dart';
import 'widgets/message_actions_sheet.dart';
import 'widgets/report_sheet.dart';

/// The chat with the Belly Buddy ([buddyChatProvider]): loads the
/// conversation when it appears ([reminderId]: the user came from that
/// reminder), keeps the newest message in view unless the user scrolled
/// up, and lets the Buddy in the header think while he answers and show
/// the mood of his reply. A pull at the top loads older messages.
class BuddyChatScreen extends ConsumerStatefulWidget {
  const BuddyChatScreen({
    super.key,
    this.reminderId,
    this.startDictation = false,
  });

  final String? reminderId;

  /// Starts dictation when the screen opens.
  final bool startDictation;

  @override
  ConsumerState<BuddyChatScreen> createState() => _BuddyChatScreenState();
}

class _BuddyChatScreenState extends ConsumerState<BuddyChatScreen> {
  /// The small Buddy in the header and the large one above the opener.
  late final BuddyController _buddy;
  late final BuddyController _hero;
  late final TextEditingController _input;
  final _scroll = ScrollController();

  /// The first [BuddyChatNotifier.open] of this screen runs.
  bool _opening = true;

  /// The list is at its newest message: new content scrolls into view.
  bool _followEnd = true;

  /// The user's drag (or its fling) runs.
  bool _userScrolling = false;

  /// A reply runs: the header Buddy keeps thinking.
  bool _thinking = false;

  /// The photo that goes with the next message, and why a pick gave none.
  ChatPhoto? _photo;
  String? _photoNotice;

  /// A pick runs (its sheet is open).
  bool _picking = false;

  /// Dictation: the field's text when listening began, the text this
  /// screen last put there (a different text is the user's edit), the
  /// line about a failed start, and whether [BuddyChatScreen.startDictation]
  /// has started it.
  late final DictationNotifier _dictation;
  String _dictationBase = '';
  String _dictationShown = '';
  bool _applyingDictation = false;
  String? _dictationNotice;
  bool _autoDictated = false;

  /// The text of the failed turn behind the failure line on show: what
  /// „Nochmal“ sends. The notifier no longer holds it once the input took it.
  String? _retryText;

  /// „Danke, das schauen wir uns an.“ after a report, until the next send.
  String? _reportNotice;

  BuddyChatNotifier get _chat => ref.read(buddyChatProvider.notifier);

  @override
  void initState() {
    super.initState();
    final state = ref.read(buddyChatProvider).value;
    final mood = state?.mood ?? BuddyMood.happy;
    _buddy = BuddyController(mood: mood)..addListener(_keepThinking);
    _hero = BuddyController(mood: mood);
    // A refused or failed turn's text (and photo) waits in the notifier: back
    // in the input, never sent by itself, and the notifier forgets it (below)
    // so a deleted draft does not come back.
    _photo = state?.unsentPhoto;
    if (state?.failure != null) _retryText = state?.unsentText;
    _input = TextEditingController(text: state?.unsentText)
      ..addListener(_onInputChanged);
    _dictation = ref.read(dictationProvider.notifier);
    _thinking = state?.sending ?? false;
    // Opened while a reply runs: he thinks from the start.
    if (_thinking) _buddy.play(BuddyAction.think);
    // Not while the tree builds: these change the provider at once.
    scheduleMicrotask(() async {
      if (mounted) _chat.takeUnsent();
      await _open();
    });
  }

  @override
  void dispose() {
    _dictation.stop();
    _buddy
      ..removeListener(_keepThinking)
      ..dispose();
    _hero.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(BuddyChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another reminder tapped while the chat shows: core hears of it.
    if (widget.reminderId != oldWidget.reminderId &&
        widget.reminderId != null) {
      unawaited(_open());
    }
  }

  Future<void> _open() async {
    if (!mounted) return;
    if (!_opening) setState(() => _opening = true);
    await _chat.open(reminderId: widget.reminderId);
    if (!mounted) return;
    setState(() => _opening = false);
    _followEnd = true;
    _scrollToEnd(animate: false);
    _startDictationFromRoute();
  }

  /// [BuddyChatScreen.startDictation]: once the chat is loaded and the input usable, listening
  /// starts once, as if the user had tapped the mic.
  void _startDictationFromRoute() {
    if (!widget.startDictation || _autoDictated) return;
    final state = ref.read(buddyChatProvider).value;
    if (state == null ||
        state.closed ||
        state.quota.inputReplaced ||
        ref.read(deviceOfflineProvider)) {
      return;
    }
    _autoDictated = true;
    unawaited(_toggleDictation());
  }

  /// Dictation exists on the phones; a device that cannot do it loses the
  /// button on its first tap.
  bool get _canDictate =>
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      ref.watch(dictationProvider) != DictationState.unavailable;

  Future<void> _toggleDictation() async {
    if (ref.read(dictationProvider) == DictationState.listening) {
      _dictation.stop(finalResult: true);
      return;
    }
    setState(() => _dictationNotice = null);
    _dictationBase = _input.text;
    _dictationShown = _input.text;
    await _dictation.start(_showTranscript);
  }

  /// The session's transcript replaces what it produced before; the text
  /// from before it stays in front.
  /// At the message's limit the rest is dropped and listening stops.
  void _showTranscript(String transcript) {
    final full = dictationText(_dictationBase, transcript);
    final text = capCodePoints(full, AppConstants.chatMessageMaxLength);
    _dictationShown = text;
    _applyingDictation = true;
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _applyingDictation = false;
    if (!identical(text, full)) _dictation.stop();
  }

  /// The user edits the field by hand while listening: listening stops and
  /// the field keeps what it shows.
  void _onInputChanged() {
    if (_applyingDictation ||
        _input.text == _dictationShown ||
        !_dictation.active) {
      return;
    }
    // Also while a final result is awaited: the edit wins.
    _dictation.stop();
  }

  void _onDictationChanged(DictationState? _, DictationState now) {
    switch (now) {
      case DictationState.denied:
        setState(() => _dictationNotice = ChatDictationCopy.denied);
      case DictationState.unavailable:
        setState(() => _dictationNotice = ChatDictationCopy.unavailable);
      case DictationState.idle || DictationState.listening:
        break;
    }
  }

  /// `think` is a one-shot: played again while the reply runs.
  void _keepThinking() {
    if (_thinking && _buddy.currentAction == null) {
      _buddy.play(BuddyAction.think);
    }
  }

  void _onChatChanged(BuddyChatState? before, BuddyChatState now) {
    // The input goes (Plus card, day limit): listening stops; the typed
    // text stays in the controller for when the input is back.
    if (now.quota.inputReplaced && !(before?.quota.inputReplaced ?? false)) {
      _dictation.stop();
    }
    for (final c in [_buddy, _hero]) {
      c.mood = now.mood;
    }
    _thinking = now.sending;
    final action = now.action;
    if (action != null && action != before?.action) {
      _buddy.play(action);
    } else if (now.sending && !(before?.sending ?? false)) {
      _buddy.play(BuddyAction.think);
    }
    // What the failed turn left comes back into the input and the notifier
    // forgets it, whatever the input holds: a field with other text keeps
    // it (the failed text is then only what „Nochmal“ sends), a photo
    // slot in use keeps its photo.
    final unsent = now.unsentText;
    final unsentPhoto = now.unsentPhoto;
    if (unsent != null && unsent.isNotEmpty && _input.text.trim().isEmpty) {
      _input.text = unsent;
    }
    if (unsentPhoto != null && _photo == null) {
      setState(() => _photo = unsentPhoto);
    }
    if (now.failure == null) {
      _retryText = null;
    } else if (unsent != null) {
      _retryText = unsent;
    } else if (now.failure != before?.failure) {
      _retryText = null;
    }
    if (unsent != null || unsentPhoto != null) {
      scheduleMicrotask(() {
        if (mounted) _chat.takeUnsent();
      });
    }
    if (!_followEnd) return;
    if (before == null ||
        !identical(before.messages, now.messages) ||
        before.sending != now.sending ||
        !identical(before.remembered, now.remembered)) {
      _scrollToEnd(animate: true);
    } else if (before.streamingText != now.streamingText) {
      // Only the reply grows: kept at the end, once a frame.
      _jumpToEndOnce();
    }
  }

  /// A jump to the end waits for the next frame ([_jumpToEndOnce]).
  bool _jumpPending = false;

  /// After the next layout, to the newest message, unless the user left it
  /// meanwhile; one jump however often it is asked for before the frame.
  void _jumpToEndOnce() {
    if (_jumpPending) return;
    _jumpPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpPending = false;
      if (!mounted || !_followEnd || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  /// After the next layout, to the newest message, unless the user left it
  /// meanwhile.
  void _scrollToEnd({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_followEnd || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (animate && !ReducedMotion.of(context)) {
        _scroll.animateTo(
          end,
          duration: AppConstants.animMedium,
          curve: Curves.easeOut,
        );
      } else {
        _scroll.jumpTo(end);
      }
    });
  }

  /// Whether the list follows new content: not while the user scrolls it,
  /// and after their scrolling only when it ended near the newest message.
  /// The app's own scrolling and the list growing decide nothing.
  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _userScrolling = true;
      _followEnd = false;
    } else if (n is ScrollEndNotification && _userScrolling) {
      _userScrolling = false;
      final m = n.metrics;
      _followEnd =
          m.maxScrollExtent - m.pixels <= AppConstants.chatFollowThreshold;
    }
    return false;
  }

  /// The pull at the top: the older page, staying where the user was; with
  /// no older messages a reload.
  Future<void> _loadOlder() async {
    final state = ref.read(buddyChatProvider).value;
    if (state == null) return;
    if (!state.hasMore) return _chat.refresh();
    final fromEnd = _scroll.hasClients
        ? _scroll.position.maxScrollExtent - _scroll.position.pixels
        : 0.0;
    await _chat.loadOlder();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      _scroll.jumpTo(math.max(0, position.maxScrollExtent - fromEnd));
    });
  }

  /// Sends [text] with the photo in the slot. Whether the turn began: only
  /// then the photo slot and the kept retry text are cleared (and the
  /// caller clears the field).
  bool _send(String text) {
    final photo = _photo;
    final followed = _followEnd;
    _followEnd = true;
    final turn = _chat.send(text, photo: photo);
    if (turn == null) {
      _followEnd = followed;
      return false;
    }
    unawaited(turn);
    _dictation.stop();
    _retryText = null;
    if (photo != null ||
        _photoNotice != null ||
        _dictationNotice != null ||
        _reportNotice != null) {
      setState(() {
        _photo = null;
        _photoNotice = null;
        _dictationNotice = null;
        _reportNotice = null;
      });
    }
    return true;
  }

  Future<void> _pickPhoto() async {
    if (_picking) return;
    _picking = true;
    final ChatPhotoPick? pick;
    try {
      pick = await pickChatPhoto(context, ref.read(photoPickerProvider));
    } finally {
      _picking = false;
    }
    // Cancelled: nothing changes.
    if (pick == null || !mounted) return;
    setState(() {
      _photoNotice = pick!.notice;
      if (pick.photo case final photo?) _photo = photo;
    });
  }

  void _removePhoto() => setState(() => _photo = null);

  /// „Nochmal“: what failed, again.
  void _retry(BuddyChatState state) {
    if (state.failure == BuddyChatCopy.olderFailed) {
      unawaited(_loadOlder());
    } else if (_retryText case final kept?) {
      // What the field holds wins (with the photo in the slot); empty, the
      // failed turn's text goes again (its photo is in the slot again).
      final typed = _input.text.trim();
      if (_send(typed.isEmpty ? kept : typed)) _input.clear();
    } else {
      unawaited(_chat.refresh());
    }
  }

  Future<void> _undoMemory(BuddyMemory memory) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _chat.undoMemory(memory.id);
    } on ChatException {
      if (mounted) {
        showErrorSnackOn(
          messenger,
          ErrorCopy.actionFailed('Rückgängig machen'),
        );
      }
    }
  }

  void _onMenu(ChatMenuAction action) {
    switch (action) {
      case ChatMenuAction.memory:
        unawaited(context.push(RoutePaths.buddyMemory));
      case ChatMenuAction.reminders:
        unawaited(context.push(RoutePaths.buddyReminders));
      case ChatMenuAction.deleteConversation:
        unawaited(_deleteConversation());
    }
  }

  /// „Gespräch löschen“ after the confirmation; then a fresh opener, if
  /// the backend has one due.
  Future<void> _deleteConversation() async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showConfirmDialog(
      context,
      title: ChatMenu.deleteConversation,
      body: ChatMenuCopy.deleteConversationBody,
      cancelLabel: 'Abbrechen',
      confirmLabel: 'Löschen',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await _chat.deleteConversation();
    } on ChatException {
      showErrorSnackOn(messenger, ErrorCopy.actionFailed('Löschen'));
      return;
    }
    if (!mounted) return;
    setState(() => _reportNotice = null);
    _followEnd = true;
    await _chat.open();
  }

  /// The long press on a stored message: the actions that apply.
  Future<void> _onMessageActions(ChatMessage message) async {
    final state = ref.read(buddyChatProvider).value;
    if (state == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final action = await showMessageActionsSheet(
      context,
      // The backend answers `busy` to a delete while a reply runs.
      canDelete: !state.sending,
      canReport: message.role != ChatRole.user,
      canCopy: message.text.isNotEmpty,
    );
    if (action == null || !mounted) return;
    switch (action) {
      case MessageAction.copy:
        await Clipboard.setData(ClipboardData(text: message.text));
        messenger.showSnackBar(
          const SnackBar(content: Text(MessageActionsCopy.copied)),
        );
      case MessageAction.delete:
        try {
          await _chat.deleteMessage(message.id);
        } on ChatException {
          showErrorSnackOn(messenger, ErrorCopy.actionFailed('Löschen'));
        }
      case MessageAction.report:
        final sent = await showReportSheet(context, message.id);
        if (sent == true && mounted) {
          setState(() => _reportNotice = ReportSheet.thanks);
        }
    }
  }

  /// „Plus ansehen": the paywall; back from it the state is loaded again, so
  /// a new Plus user gets the input without leaving. A return without a
  /// purchase changes nothing (a failed reload is silent after the first).
  Future<void> _openPlus() async {
    await context.openPlus();
    if (mounted) await _chat.open();
  }

  /// The consent screen: a fresh profile first, so the app's own consent
  /// gate sees the missing consent too.
  Future<void> _toConsent() async {
    await ref.read(profileProvider.notifier).fetchProfile();
    if (mounted) context.go(RoutePaths.healthConsent);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<BuddyChatState>>(buddyChatProvider, (before, now) {
      if (now.value case final value?) _onChatChanged(before?.value, value);
    });
    ref.listen(dictationProvider, _onDictationChanged);
    // Back in the app the day may have turned: a used-up day is asked again.
    // Else, while the chat shows and no reply runs, a stale one is reloaded
    // (silently; the input is left alone).
    ref.listen(appForegroundProvider, (_, _) {
      final state = ref.read(buddyChatProvider).value;
      if (state == null) return;
      if (state.quota.dayLimitReached) {
        unawaited(_chat.open());
      } else if (!state.sending &&
          (ModalRoute.of(context)?.isCurrent ?? true)) {
        unawaited(_chat.refreshIfStale());
      }
    });
    ref.listen(deviceOfflineProvider, (_, offline) {
      if (offline && _dictation.active) _dictation.stop(finalResult: true);
      // Back online after a first open that failed: open again.
      if (!offline && ref.read(buddyChatProvider).hasError) {
        unawaited(_open());
      }
    });
    // Not the running reply's text: that is its bubble's ([_StreamingBubble]).
    final chat = ref.watch(buddyChatProvider.select(_ChatFrame.new)).chat;
    return Scaffold(
      backgroundColor: AppTheme.screenBackground,
      resizeToAvoidBottomInset: true,
      appBar: ChatHeader(
        controller: _buddy,
        onBack: context.popOrGoDashboard,
        actions: [
          // Only while the chat is open for talking.
          if (chat.value case final state? when !state.closed)
            ChatMenu(
              onSelected: _onMenu,
              canDeleteConversation: !state.sending,
            ),
        ],
      ),
      body: SafeArea(top: false, child: _body(chat)),
    );
  }

  Widget _body(AsyncValue<BuddyChatState> chat) {
    final state = chat.value;
    if (chat.hasError && !chat.isLoading) {
      final offline =
          ref.watch(deviceOfflineProvider) ||
          (chat.error is ChatException &&
              (chat.error! as ChatException).code == ChatException.network);
      return BbErrorState(
        message: offline ? ChatNotice.offline : BuddyChatCopy.reloadFailed,
        onRetry: _open,
      );
    }
    if (state == null ||
        chat.isLoading ||
        (_opening && state.messages.isEmpty)) {
      return const ChatSkeleton();
    }
    if (!state.enabled) return const ChatClosed(text: ChatClosed.unavailable);
    if (state.needsConsent) return ChatClosed.consent(onConsent: _toConsent);
    final offline = ref.watch(deviceOfflineProvider);
    final failure = state.failure;
    return Column(
      children: [
        Expanded(child: _messages(state, offline: offline)),
        if (offline)
          const ChatNotice(text: ChatNotice.offline)
        else if (_dictationNotice case final notice?)
          ChatNotice(
            text: notice,
            onRetry: notice == ChatDictationCopy.denied
                ? () => openAppSettings(context)
                : null,
            actionLabel: ChatDictationCopy.settings,
            stacked: true,
          )
        else if (_photoNotice case final notice?)
          ChatNotice(text: notice)
        else if (_reportNotice case final notice?)
          ChatNotice(text: notice)
        else if (failure != null)
          ChatNotice(
            text: failure,
            onRetry: () => _retry(state),
            // Like the send button: nothing goes again while a reply runs.
            actionEnabled: !state.sending,
          ),
        if (state.quota.tasterUsedUp)
          ChatPlusCard(onOpenPlus: () => unawaited(_openPlus()))
        else if (state.quota.dayLimitReached)
          const ChatDayLimit()
        else
          ChatInputBar(
            controller: _input,
            enabled: !offline,
            canSend: !state.sending,
            tasterLeft: state.quota.tasterHint,
            onSend: _send,
            onMic: _canDictate ? _toggleDictation : null,
            dictating: ref.watch(dictationProvider) == DictationState.listening,
            onPhoto: _pickPhoto,
            photo: _photo?.bytes,
            onRemovePhoto: _removePhoto,
          ),
      ],
    );
  }

  Widget _messages(BuddyChatState state, {required bool offline}) {
    final items = _items(state, offline: offline);
    // A bubble or card keeps its element when messages come before it
    // (older ones) or one before it goes.
    final indexOf = {for (final (i, item) in items.indexed) ?item.key: i};
    return RefreshIndicator(
      onRefresh: _loadOlder,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ListView.separated(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(
            horizontal: AppConstants.spacing12,
            vertical: AppConstants.spacingSm,
          ),
          itemCount: items.length,
          itemBuilder: (_, i) => items[i],
          findItemIndexCallback: (key) => indexOf[key],
          separatorBuilder: (_, _) => AppConstants.gap8,
        ),
      ),
    );
  }

  /// [offline]: the input is disabled, and so are the chips.
  List<Widget> _items(BuddyChatState state, {required bool offline}) {
    final messages = state.messages;
    final last = messages.lastOrNull;
    return [
      // The start of the conversation, opened by the Buddy.
      if (!state.hasMore &&
          (messages.isEmpty || messages.first.role == ChatRole.opener))
        _heroBuddy(),
      for (final m in messages) ...[
        ChatBubble(
          key: ValueKey(m.id),
          text: m.text,
          fromUser: m.role == ChatRole.user,
          photo: state.photoTurns.photoOfMessage(m.id)?.bytes,
          hadPhoto: m.hadImage,
          onLongPress: () => unawaited(_onMessageActions(m)),
          moreKey: ValueKey('more-${m.id}'),
        ),
        if (shownCards(ref, m.cards).isNotEmpty)
          ChatReplyCards(
            key: ValueKey('cards-${m.id}'),
            cards: m.cards,
            onBuddy: _buddy.play,
          ),
        ..._memoryLines(state.rememberedFor(m.id)),
      ],
      // Not while the input is replaced: a tap would send.
      if (!state.sending &&
          !state.quota.inputReplaced &&
          last?.role == ChatRole.opener &&
          state.chips.isNotEmpty)
        ChatChips(
          key: const ValueKey('chat-chips'),
          chips: state.chips,
          onTap: offline ? null : _send,
        ),
      if (state.sending) ...[
        const _StreamingBubble(key: ValueKey('chat-streaming')),
        if (shownCards(ref, state.streamingCards).isNotEmpty)
          ChatReplyCards(
            key: const ValueKey('cards-streaming'),
            cards: state.streamingCards,
            onBuddy: _buddy.play,
            // Core stores them when the reply ends: nothing to act on yet.
            actionable: false,
          ),
      ],
      // The running reply's (or one whose fate is not known yet).
      ..._memoryLines(state.rememberedFor(null)),
    ];
  }

  Iterable<Widget> _memoryLines(List<BuddyMemory> memories) => [
    for (final memory in memories)
      ChatMemoryLine(
        key: ValueKey('memory-${memory.id}'),
        fact: memory.fact,
        onUndo: () => _undoMemory(memory),
      ),
  ];

  Widget _heroBuddy() => Center(
    key: const ValueKey('chat-hero'),
    child: SizedBox(
      height: AppConstants.chatHeroBuddyHeight,
      width: AppConstants.chatHeroBuddyHeight * kBuddyStageAspect,
      child: AnimatedBuddy(controller: _hero, name: ChatHeader.name),
    ),
  );
}

/// The chat as the screen around the running reply's text shows it: equal
/// while only that text grows, so a delta rebuilds [_StreamingBubble] and
/// not the screen. Every other field the screen shows counts.
@immutable
class _ChatFrame {
  const _ChatFrame(this.chat);

  final AsyncValue<BuddyChatState> chat;

  List<Object?> get _parts {
    final s = chat.value;
    return [
      chat.isLoading,
      chat.hasError,
      chat.error,
      s == null,
      if (s != null) ...[
        s.messages,
        s.hasMore,
        s.chips,
        s.quota,
        s.enabled,
        s.needsConsent,
        s.sending,
        s.failure,
        s.photoTurns,
        s.remembered,
        s.streamingCards,
      ],
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is _ChatFrame && listEquals(_parts, other._parts);

  @override
  int get hashCode => Object.hashAll(_parts);
}

/// The running reply: thinking dots until its first words, then its text
/// as it grows.
class _StreamingBubble extends ConsumerWidget {
  const _StreamingBubble({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(
      buddyChatProvider.select((chat) => chat.value?.streamingText ?? ''),
    );
    return text.isEmpty
        ? const ChatThinkingBubble()
        : ChatBubble(text: text, fromUser: false);
  }
}
