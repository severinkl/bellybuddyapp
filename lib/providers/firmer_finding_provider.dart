import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/constants.dart';
import '../models/pattern_stats.dart';
import '../models/tolerance_test.dart';
import '../services/insights/firmer_finding.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import '../utils/settled_value.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'learned_record_provider.dart';
import 'pattern_stats_provider.dart';
import 'patterns_access_provider.dart';
import 'today_provider.dart';

const _log = AppLogger('FirmerFinding');

/// A finding that firmed up, with the flag suffix of its cue
/// ([firmerFindingSuffix]).
typedef DueFirmerFinding = ({FirmerFinding finding, String suffix});

/// The finding the Buddy notes calmly on Home (spec §9 „Firmer finding",
/// [firmerFinding]), or null. Reads the snapshot stored last time
/// (`firmer_snapshot_<userId>`) and when each subject's cue was last shown
/// (`firmer_shown_<userId>`), and stores the new snapshot
/// ([firmerSnapshot]; a finding not shown yet keeps its old count).
///
/// Only from the findings the user may see: while the Muster are locked
/// ([patternsLockedProvider]) just the taste ([shownInsightsProvider]) and
/// no 90-day rows. Never while signed out, before the insights are settled
/// and unlocked. A finding the user tolerated in a recent test
/// ([LearnedFoods.quiet]) is left out.
///
/// Read again once a played cue left the Buddy's pending ones: its flag
/// now set ([BuddyNotifier.announcementShown]), today is stored as its
/// subject's last cue, so it rests for [firmerFindingQuietDays] days.
/// Preferences that can't be read or written: logged, none.
final firmerFindingDueProvider = FutureProvider<DueFirmerFinding?>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final insights = ref.watch(shownInsightsProvider);
  if (insights == null || !insights.unlocked) return null;
  PatternStats? stats;
  if (!ref.watch(patternsLockedProvider)) {
    final async = ref.watch(patternStatsProvider);
    stats = async.isLocked ? null : async.settledValue;
  }
  final learned = ref.watch(learnedFoodsProvider);
  bool quiet(TestSubject s) =>
      s.kind == 'group' ? learned.groupQuiet(s.key) : learned.quiet(s.name);
  final today = startOfDay(ref.watch(todayProvider));
  ref.watch(
    buddyProvider.select(
      (s) =>
          s.value?.announcements.contains(BuddyAnnouncement.findingFirmed) ??
          false,
    ),
  );
  final buddy = ref.read(buddyProvider.notifier);
  try {
    final prefs = await SharedPreferences.getInstance();
    final snapshotKey = '${AppConstants.keyFirmerSnapshotPrefix}$userId';
    final shownKey = '${AppConstants.keyFirmerShownPrefix}$userId';
    final rawSnapshot = prefs.getString(snapshotKey);
    final lastSeen = _readCounts(rawSnapshot);
    final shown = _readDays(prefs.getString(shownKey));

    FirmerFinding? find() => firmerFinding(
      now: insights,
      lastSeenHard: lastSeen,
      stats: stats,
      shown: shown,
      today: today,
      quiet: quiet,
    );

    var finding = find();
    var shownChanged = false;
    // A cue already played (its flag set): it rests from today.
    while (finding != null &&
        await buddy.announcementShown(
          BuddyAnnouncement.findingFirmed,
          firmerFindingSuffix(finding, shown),
        )) {
      shown[finding.subjectKey] = today;
      shownChanged = true;
      finding = find();
    }
    if (shownChanged) {
      await prefs.setString(
        shownKey,
        jsonEncode({
          for (final e in shown.entries) e.key: formatIsoDate(e.value),
        }),
      );
    }
    final next = firmerSnapshot(
      now: insights,
      lastSeenHard: lastSeen,
      stats: stats,
      shown: shown,
      today: today,
      quiet: quiet,
    );
    // Unchanged (most rebuilds): no write.
    final encoded = jsonEncode(next);
    if (encoded != rawSnapshot) await prefs.setString(snapshotKey, encoded);
    if (finding == null) return null;
    return (finding: finding, suffix: firmerFindingSuffix(finding, shown));
  } catch (e, st) {
    _log.error('reading the findings as last seen failed', e, st);
    return null;
  }
}, retry: noRetry);

Map<String, int> _readCounts(String? raw) {
  if (raw == null) return {};
  try {
    final map = jsonDecode(raw);
    if (map is! Map<String, dynamic>) return {};
    return {
      for (final e in map.entries)
        if (e.value is int) e.key: e.value as int,
    };
  } on FormatException {
    return {};
  }
}

Map<String, DateTime> _readDays(String? raw) {
  if (raw == null) return {};
  try {
    final map = jsonDecode(raw);
    if (map is! Map<String, dynamic>) return {};
    return {
      for (final e in map.entries)
        if (e.value is String)
          if (DateTime.tryParse(e.value as String) case final d?)
            e.key: startOfDay(d),
    };
  } on FormatException {
    return {};
  }
}

/// Whether a pending firmer-finding cue with flag suffix [suffix] still
/// applies as it plays: it is still the due one
/// ([firmerFindingDueProvider]; e.g. the Muster locked meanwhile and it is
/// not the taste: withdrawn). While that is read again, or none pending,
/// it applies.
bool firmerFindingStillApplies(Ref ref, {required String? suffix}) {
  if (suffix == null) return true;
  final due = ref.watch(firmerFindingDueProvider);
  if (due.isLoading) return true;
  return due.value?.suffix == suffix;
}
