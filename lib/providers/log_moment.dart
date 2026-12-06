import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../services/buddy/buddy_mood_logic.dart';
import '../services/buddy/log_moment.dart';
import '../utils/gut_feeling_rating.dart';
import '../utils/settled_value.dart';
import 'buddy_provider.dart';
import 'insights_provider.dart';
import 'care_log_provider.dart';

/// The [LogMoment] of an entry of [kind] at [trackedAt] (a Bauchgefühl
/// felt [gutFeeling]; a meal whose analysis said [buddyLine]), as Home
/// shows the needs now ([careNowProvider]).
/// Trackers call it right before they write the entry.
LogMoment captureLogMoment(
  WidgetRef ref, {
  required EntryKind kind,
  required DateTime trackedAt,
  LogSentiment sentiment = LogSentiment.good,
  GutFeelingRatingLevel? gutFeeling,
  String? buddyLine,
}) => captureLogMomentFrom(
  ref.read,
  kind: kind,
  trackedAt: trackedAt,
  sentiment: sentiment,
  gutFeeling: gutFeeling,
  buddyLine: buddyLine,
);

/// [captureLogMoment] for a caller with a provider [Ref] (no widget):
/// pass its `read`.
LogMoment captureLogMomentFrom(
  T Function<T>(ProviderListenable<T>) read, {
  required EntryKind kind,
  required DateTime trackedAt,
  LogSentiment sentiment = LogSentiment.good,
  GutFeelingRatingLevel? gutFeeling,
  String? buddyLine,
}) {
  final care = read(careNowProvider);
  return logMomentFor(
    kind: kind,
    trackedAt: trackedAt,
    care: care.log,
    now: care.at,
    // Settled values only: a reload or an error keeps the previous value,
    // which may be another user's.
    buddy: read(buddyProvider).settledValue,
    insights: read(insightsProvider).settledValue,
    sentiment: sentiment,
    gutFeeling: gutFeeling,
    buddyLine: buddyLine,
  );
}
