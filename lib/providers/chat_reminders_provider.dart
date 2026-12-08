import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat/chat_reminder.dart';
import '../repositories/notification_repository.dart';
import '../services/buddy_chat_service.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import '../utils/serial_queue.dart';
import 'auth_provider.dart';
import 'buddy_chat_enabled_provider.dart';

/// The open reminders the user set through the Belly Buddy's cards,
/// soonest first, as the server lists them (`GET /reminders`), and the
/// device's local notifications for them: every load, save
/// ([add]) and cancel is followed by
/// [NotificationRepository.syncChatReminders]. A load that fails leaves
/// the scheduled ones alone. Lives for the signed-in user (a new user
/// starts empty; the sign-out's `cancelAll` cleared the last one's).
///
/// Cancelling is optimistic, as on the memory page: the page shows the
/// server's list minus the reminders being cancelled, so a failure puts
/// one back in its place; the notification goes once the server took it.
class ChatRemindersNotifier extends AsyncNotifier<List<ChatReminder>> {
  static const _log = AppLogger('ChatReminders');

  BuddyChatService get _service => ref.read(buddyChatServiceProvider);

  /// What the server holds as far as the app knows, soonest first.
  List<ChatReminder> _server = const [];

  /// The reminders whose cancel is in flight.
  final _removing = <String>{};

  /// The reminders the server cancelled in this session: a load that
  /// started before never brings one back.
  final _cancelled = <String>{};

  /// The reminders saved here ([add]), numbered: a load that started
  /// before one keeps it.
  final _added = <({int seq, ChatReminder reminder})>[];
  int _seq = 0;

  /// The load in flight, shared by every caller meanwhile.
  Future<List<ChatReminder>>? _inFlight;

  /// The user this notifier loads for; a call of an earlier one changes
  /// nothing.
  Object _session = Object();

  /// The user this notifier was built for.
  String? _user;

  /// The schedulings, one after the other.
  final _scheduling = SerialQueue();

  List<ChatReminder> get _visible => [
    for (final r in _server)
      if (!_removing.contains(r.id)) r,
  ];

  void _publish() {
    if (ref.mounted) state = AsyncData(_visible);
  }

  @override
  Future<List<ChatReminder>> build() {
    final userId = ref.watch(currentUserIdProvider);
    _user = userId;
    _session = Object();
    _server = const [];
    _removing.clear();
    _cancelled.clear();
    _added.clear();
    _inFlight = null;
    // Off, the server would refuse: the sync loads once it comes on.
    if (userId == null || !ref.read(buddyChatEnabledProvider)) {
      return Future.value(const []);
    }
    return _fetch();
  }

  /// Loads the list again and schedules it (app start, sign-in, the chat
  /// or the page opening, the error state's „Nochmal“). While a load runs,
  /// waits for that one. The list on show stays while it loads; never
  /// throws (a failure is the state's error). Nothing while signed out.
  Future<void> load() async {
    if (_user == null) return;
    if (_inFlight case final running?) {
      try {
        await running;
      } catch (_) {
        // The state carries it.
      }
      return;
    }
    final session = _session;
    if (!state.hasValue) state = const AsyncLoading<List<ChatReminder>>();
    final next = await AsyncValue.guard(_fetch);
    if (identical(session, _session) && ref.mounted) state = next;
  }

  Future<List<ChatReminder>> _fetch() {
    if (_inFlight case final running?) return running;
    final session = _session;
    final fetch = _load(session);
    _inFlight = fetch;
    void done() {
      if (identical(_inFlight, fetch)) _inFlight = null;
    }

    fetch.then((_) => done(), onError: (_) => done());
    return fetch;
  }

  Future<List<ChatReminder>> _load(Object session) async {
    final seq = _seq;
    final List<ChatReminder> loaded;
    try {
      loaded = await _service.reminders();
    } catch (e) {
      _log.warn('load failed (${e.runtimeType})');
      rethrow;
    }
    if (!identical(session, _session) || !ref.mounted) return _visible;
    final ids = {for (final r in loaded) r.id};
    _server = _sorted([
      for (final r in loaded)
        if (!_cancelled.contains(r.id)) r,
      for (final a in _added)
        if (a.seq > seq && !ids.contains(a.reminder.id)) a.reminder,
    ]);
    // The list shows now; the platform calls follow.
    unawaited(_schedule());
    return _visible;
  }

  /// A reminder the server just set (a saved reminder card): on the list
  /// at once, and scheduled.
  Future<void> add(ChatReminder reminder) async {
    _added.add((seq: ++_seq, reminder: reminder));
    _server = _sorted([
      for (final r in _server)
        if (r.id != reminder.id) r,
      reminder,
    ]);
    _publish();
    await _schedule();
  }

  /// Cancels the reminder [id] on the server, then its notification.
  /// Throws when the call fails (the reminder is back on the list then).
  Future<void> cancel(String id) async {
    if (_removing.contains(id) || !_server.any((r) => r.id == id)) return;
    final session = _session;
    _removing.add(id);
    _publish();
    try {
      await _service.cancelReminder(id);
    } on ChatException catch (e) {
      // Already gone on the server: what the user wanted.
      if (e.code != 'not_found') {
        _log.warn('cancel failed (${e.code})');
        if (!identical(session, _session)) return;
        _removing.remove(id);
        _publish();
        rethrow;
      }
    }
    if (!identical(session, _session) || !ref.mounted) return;
    _cancelled.add(id);
    _server = [
      for (final r in _server)
        if (r.id != id) r,
    ];
    _removing.remove(id);
    _publish();
    await _schedule();
  }

  /// Schedules what the server holds (a reminder being cancelled keeps
  /// its notification until the server took the cancel), after the
  /// scheduling before.
  ///
  /// Nothing is scheduled once the user changed (signed out): sign-out's
  /// `cancelAll` runs after a run already handed over
  /// ([NotificationRepository.cancelAll]), and a later run finds the user
  /// gone here.
  Future<void> _schedule() {
    final session = _session;
    final user = _user;
    final notifications = ref.read(notificationRepositoryProvider);
    return _scheduling.run(() async {
      if (!identical(session, _session) ||
          !ref.mounted ||
          ref.read(currentUserIdProvider) != user) {
        return;
      }
      await notifications.syncChatReminders(_server);
    });
  }

  static List<ChatReminder> _sorted(List<ChatReminder> reminders) =>
      reminders..sort((a, b) => a.remindAt.compareTo(b.remindAt));
}

final chatRemindersProvider =
    AsyncNotifierProvider<ChatRemindersNotifier, List<ChatReminder>>(
      ChatRemindersNotifier.new,
      // A failed load is the page's error with its own „Nochmal“.
      retry: noRetry,
    );

/// Counts the chat's loads ([ChatOpens.opened]): each one loads and
/// schedules the reminders again ([chatReminderSyncProvider]).
class ChatOpens extends Notifier<int> {
  @override
  int build() => 0;

  void opened() => state++;
}

final chatOpensProvider = NotifierProvider<ChatOpens, int>(ChatOpens.new);

/// Keeps the chat reminders scheduled on this device: loads them
/// ([ChatRemindersNotifier.load]) on app start with a signed-in user and
/// the chat switched on, after a sign-in, when the chat comes on, and each
/// time the chat loads ([chatOpensProvider]). Watched by the app root.
///
/// Switching the chat off cancels nothing: the user asked for those
/// reminders, and cancelling them here while the server still lists them
/// as open would make the device and the server disagree.
final chatReminderSyncProvider = Provider<void>((ref) {
  // The user loaded for while the chat is on; null while none.
  String? synced;
  void check({bool again = false}) {
    final userId = ref.read(currentUserIdProvider);
    final key = ref.read(buddyChatEnabledProvider) ? userId : null;
    if (key != null && (again || key != synced)) {
      unawaited(ref.read(chatRemindersProvider.notifier).load());
    }
    synced = key;
  }

  ref.listen(currentUserIdProvider, (_, _) => check());
  ref.listen(buddyChatEnabledProvider, (_, _) => check());
  ref.listen(chatOpensProvider, (_, _) => check(again: true));
  check();
});
