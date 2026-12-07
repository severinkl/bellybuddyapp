import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/buddy/buddy_mood_logic.dart';
import '../services/buddy/log_moment.dart';
import '../services/buddy/streak_celebration.dart';
import '../utils/date_format_utils.dart';
import '../utils/gut_feeling_rating.dart';
import 'buddy_events_provider.dart';
import 'buddy_provider.dart';
import 'log_moment.dart';
import 'outbox_provider.dart' show WriteResult;
import 'streak_celebration_provider.dart';

/// A saved entry's effects: the Buddy event it emitted, the streak
/// celebration it offered (null when it offered none) and how the write
/// ended.
class LoggedEntry {
  const LoggedEntry({
    required this.event,
    required this.celebration,
    required this.result,
  });

  final BuddyLogEvent event;
  final StreakCelebration? celebration;
  final WriteResult result;
}

/// What follows saving a new entry, without a tracker screen: telling the
/// Buddy, offering the streak celebration and taking both back on undo.
/// The trackers ([EntryLogger]) and the Buddy chat's proposal cards share it.
class EntryLogEffects {
  EntryLogEffects(this.ref);

  final Ref ref;

  /// Null when [trackedAt] is fine, else the German refusal the trackers show.
  String? refusal(DateTime trackedAt) =>
      futureTimeError(trackedAt, DateTime.now());

  /// Runs [save]; on success the entry is logged ([afterSave]). Throws
  /// what [save] throws, with no effect. [moment] is what the entry does,
  /// when the caller captured it already ([captureLogMomentFrom]); [buddyLine]
  /// (a meal's analysis') is for the capture otherwise.
  Future<LoggedEntry> log({
    required EntryKind kind,
    required DateTime trackedAt,
    LogSentiment sentiment = LogSentiment.good,
    GutFeelingRatingLevel? gutFeeling,
    String? buddyLine,
    LogMoment? moment,
    required Future<WriteResult> Function() save,
  }) async {
    final logMoment =
        moment ??
        captureLogMomentFrom(
          ref.read,
          kind: kind,
          trackedAt: trackedAt,
          sentiment: sentiment,
          gutFeeling: gutFeeling,
          buddyLine: buddyLine,
        );
    final result = await save();
    return afterSave(
      kind: kind,
      trackedAt: trackedAt,
      sentiment: sentiment,
      moment: logMoment,
      result: result,
    );
  }

  /// The effects of an entry that is already saved with [result]: tells the
  /// Buddy ([BuddyLogEvent], at the app's clock) and offers the streak
  /// celebration (today's first counting entry, [moment]'s
  /// [LogMoment.ignitesDay]; also one that waits in the outbox). [moment] is
  /// what the entry does, captured right before its write.
  LoggedEntry afterSave({
    required EntryKind kind,
    required DateTime trackedAt,
    LogSentiment sentiment = LogSentiment.good,
    required LogMoment moment,
    required WriteResult result,
  }) {
    final now = ref.read(buddyClockProvider)();
    final event = BuddyLogEvent(kind, sentiment, at: now, trackedAt: trackedAt);
    ref.read(buddyEventsProvider.notifier).emit(event);
    return LoggedEntry(
      event: event,
      celebration: _offerCelebration(moment, now, sentiment),
      result: result,
    );
  }

  /// Today's first counting entry ([LogMoment.ignitesDay]) queues the
  /// streak celebration; the app's gate shows it once the tracker has
  /// closed.
  StreakCelebration? _offerCelebration(
    LogMoment moment,
    DateTime now,
    LogSentiment sentiment,
  ) {
    final day = moment.ignitesDay;
    if (day == null) return null;
    final today = startOfDay(now);
    final week = ref.read(buddyProvider).value?.weekDays ?? const {};
    final celebration = StreakCelebration(
      day: day,
      today: today,
      weekBefore: {
        for (final d in week)
          if (startOfDay(d) != today) startOfDay(d),
      },
      calm: sentiment == LogSentiment.bad,
    );
    unawaited(ref.read(streakCelebrationProvider.notifier).offer(celebration));
    return celebration;
  }

  /// Takes a logged entry back: withdraws its Buddy event (Home does not
  /// thank for it), revokes its celebration (also while it shows; the day's
  /// next first entry celebrates), then runs [delete], whose failure is
  /// the caller's to show. Without [entry] (nothing was logged, e.g. a
  /// note) only [delete] runs.
  Future<void> undo(
    LoggedEntry? entry, {
    required Future<void> Function() delete,
  }) {
    if (entry != null) {
      ref.read(buddyEventsProvider.notifier).withdraw(entry.event);
      final celebration = entry.celebration;
      if (celebration != null) {
        ref.read(streakCelebrationProvider.notifier).revoke(celebration);
      }
    }
    return delete();
  }
}

final entryLogEffectsProvider = Provider<EntryLogEffects>(
  (ref) => EntryLogEffects(ref),
);
