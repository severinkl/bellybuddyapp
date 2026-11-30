import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/buddy/buddy_mood_logic.dart';
import '../utils/logger.dart';
import 'buddy_provider.dart';

/// Something the user just logged in a tracker; the Buddy reacts to it.
class BuddyLogEvent {
  const BuddyLogEvent(
    this.kind,
    this.sentiment, {
    required this.at,
    required this.trackedAt,
  });

  final EntryKind kind;
  final LogSentiment sentiment;

  /// When it was saved (the dashboard skips the follow-up to an old one).
  final DateTime at;

  /// The entry's own time, which the tracker may have set to another day.
  final DateTime trackedAt;
}

/// Holds the latest unconsumed [BuddyLogEvent].
class BuddyEventsNotifier extends Notifier<BuddyLogEvent?> {
  static const _log = AppLogger('BuddyEvents');

  @override
  BuddyLogEvent? build() => null;

  /// The Buddy refresh started by the latest [emit]; completes (never with
  /// an error) once the Buddy reflects the log or the refresh failed. The
  /// dashboard waits for it before thanking for the log.
  Future<void>? get lastRefresh => _lastRefresh;
  Future<void>? _lastRefresh;

  /// Stores [e] and refreshes the Buddy's streak in the background (see
  /// [lastRefresh]).
  void emit(BuddyLogEvent e) {
    state = e;
    _lastRefresh = _refreshBuddy();
  }

  /// Returns the pending event and clears it.
  BuddyLogEvent? consume() {
    final e = state;
    state = null;
    return e;
  }

  /// The latest event taken back by [withdraw].
  BuddyLogEvent? _withdrawn;

  /// Takes [e] back: its entry was undone. Still pending, it is dropped; one
  /// the dashboard took already reads as withdrawn ([isWithdrawn]), so its
  /// follow-up thanks for nothing.
  void withdraw(BuddyLogEvent e) {
    if (identical(state, e)) state = null;
    _withdrawn = e;
  }

  /// Whether [e] was taken back ([withdraw]).
  bool isWithdrawn(BuddyLogEvent? e) => e != null && identical(e, _withdrawn);

  Future<void> _refreshBuddy() async {
    try {
      await ref.read(buddyProvider.notifier).refresh();
    } catch (e, st) {
      _log.error('Refreshing the Buddy after a log failed', e, st);
    }
  }
}

final buddyEventsProvider =
    NotifierProvider<BuddyEventsNotifier, BuddyLogEvent?>(
      BuddyEventsNotifier.new,
    );
