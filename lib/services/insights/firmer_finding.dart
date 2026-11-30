import '../../models/insight_rules.dart';
import '../../models/insights.dart';
import '../../models/pattern_stats.dart';
import '../../models/tolerance_test.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/ingredient_key.dart';
import 'stats_copy.dart';

/// A finding that firmed up (spec §9 „Firmer finding"): a „Fällt mir auf"
/// item that went from „noch unsicher" (on [InsightRules.uncertainHard]
/// hard days) to at least [InsightRules.minNoticedHard], or a 90-day row
/// that newly reads „auffällig" ([StatLevel.noticed] or
/// [StatLevel.strong]).
class FirmerFinding {
  const FirmerFinding({
    required this.subject,
    required this.hard,
    required this.hardDays,
  });

  /// What firmed up, as a test would name it.
  final TestSubject subject;

  /// The hard days it was there on.
  final int hard;

  /// All hard days of its window (30 or 90 days).
  final int hardDays;

  /// One key per subject, whichever window it firmed up in:
  /// `<kind>_<key>`.
  String get subjectKey => firmerSubjectKey(subject.kind, subject.key);

  @override
  bool operator ==(Object other) =>
      other is FirmerFinding &&
      other.subject == subject &&
      other.hard == hard &&
      other.hardDays == hardDays;

  @override
  int get hashCode => Object.hash(subject, hard, hardDays);

  @override
  String toString() => 'FirmerFinding($subjectKey, $hard of $hardDays)';
}

/// The Buddy's words for a [FirmerFinding] (spec §9): calm, an
/// observation, not a win.
abstract final class FirmerFindingCopy {
  /// „Bei Zwiebel bin ich mir jetzt sicherer: Es war an 3 von 5 schweren
  /// Tagen dabei." A group reads in the dative („Bei Fruktanen").
  static String line(FirmerFinding f) =>
      'Bei ${StatsCopy.nameAfterMit(f.subject.kind, f.subject.key, f.subject.name)} '
      'bin ich mir jetzt sicherer: Es war an ${f.hard} von ${f.hardDays} '
      'schweren Tagen dabei.';

  static const open = 'Ansehen';
  static const test = 'Testen';
}

/// At most one cue per subject in this many days.
const firmerFindingQuietDays = 30;

/// `<kind>_<key>`: one subject, whichever window.
String firmerSubjectKey(String kind, String key) => '${kind}_$key';

/// The snapshot entry of a „Fällt mir auf" item (30 days): its hard days.
String firmerSnapshotKey30(String subjectKey) => '30:$subjectKey';

/// The snapshot entry of a 90-day row: 1 while „auffällig", else 0.
String firmerSnapshotKey90(String subjectKey) => '90:$subjectKey';

const _prefix90 = '90:';

/// The flag suffix of the cue for [f]: its subject and the day it was
/// last shown (`new` before the first), so it stays the same while it
/// waits and is new again once 30 days have passed.
String firmerFindingSuffix(FirmerFinding f, Map<String, DateTime> shown) =>
    '${f.subjectKey}_${switch (shown[f.subjectKey]) {
      final d? => formatIsoDate(d),
      null => 'new',
    }}';

/// The subject key of a flag suffix ([firmerFindingSuffix]).
String firmerSubjectOfSuffix(String suffix) {
  final at = suffix.lastIndexOf('_');
  return at < 0 ? suffix : suffix.substring(0, at);
}

typedef _Current = ({FirmerFinding finding, String entry, int value});

/// The subjects of [now] and [stats] with their snapshot entries now:
/// every „Fällt mir auf" item (its hard days), then every 90-day row
/// (1 while „auffällig"), groups first.
List<_Current> _current(Insights now, PatternStats? stats) => [
  for (final n in now.noticed)
    (
      finding: FirmerFinding(
        subject: TestSubject('ingredient', ingredientKey(n.name), n.name),
        hard: n.hard,
        hardDays: n.hardDays,
      ),
      entry: firmerSnapshotKey30(
        firmerSubjectKey('ingredient', ingredientKey(n.name)),
      ),
      value: n.hard,
    ),
  if (stats != null)
    for (final i in [...stats.groups, ...stats.ingredients, ...stats.calm])
      (
        finding: FirmerFinding(
          subject: TestSubject(i.kind, i.key, i.name),
          hard: i.exposedHard,
          hardDays: stats.hardDays,
        ),
        entry: firmerSnapshotKey90(firmerSubjectKey(i.kind, i.key)),
        value: _noticeable(i.level) ? 1 : 0,
      ),
];

bool _noticeable(StatLevel l) =>
    l == StatLevel.noticed || l == StatLevel.strong;

/// Whether [c] firmed up since [lastSeenHard]: a known item from exactly
/// „noch unsicher" to shown, or a known row from not „auffällig" to
/// „auffällig". Unknown ones (first run, new items) never do.
bool _firmed(_Current c, Map<String, int> lastSeenHard) {
  final before = lastSeenHard[c.entry];
  if (before == null) return false;
  return c.entry.startsWith(_prefix90)
      ? before == 0 && c.value == 1
      : before == InsightRules.uncertainHard &&
            c.value >= InsightRules.minNoticedHard;
}

/// Whether [subjectKey]'s cue was shown fewer than
/// [firmerFindingQuietDays] days before [today].
bool _heldBack(String subjectKey, Map<String, DateTime> shown, DateTime today) {
  final on = shown[subjectKey];
  if (on == null) return false;
  return daysBetween(startOfDay(on), startOfDay(today)) <
      firmerFindingQuietDays;
}

List<_Current> _firing({
  required Insights now,
  required Map<String, int> lastSeenHard,
  required PatternStats? stats,
  required Map<String, DateTime> shown,
  required DateTime today,
  required bool Function(TestSubject)? quiet,
}) => [
  for (final c in _current(now, stats))
    if (_firmed(c, lastSeenHard) &&
        !_heldBack(c.finding.subjectKey, shown, today) &&
        !(quiet?.call(c.finding.subject) ?? false))
      c,
];

/// The finding that firmed up since [lastSeenHard] (the snapshot stored
/// last time, [firmerSnapshot]): the first „Fällt mir auf" item of [now]
/// whose hard days went from 2 to 3 or more, else the first 90-day row of
/// [stats] newly „auffällig". A subject shown fewer than
/// [firmerFindingQuietDays] days before [today] ([shown], by
/// [FirmerFinding.subjectKey]) or [quiet] (e.g. tolerated in a recent
/// test) is left out. Null without one; never on the first run (an empty
/// snapshot).
FirmerFinding? firmerFinding({
  required Insights now,
  required Map<String, int> lastSeenHard,
  PatternStats? stats,
  required Map<String, DateTime> shown,
  required DateTime today,
  bool Function(TestSubject)? quiet,
}) => _firing(
  now: now,
  lastSeenHard: lastSeenHard,
  stats: stats,
  shown: shown,
  today: today,
  quiet: quiet,
).firstOrNull?.finding;

/// The snapshot to store after reading [now] and [stats]: every current
/// entry, except that one that fires ([firmerFinding]) keeps its old value
/// until its cue was shown (so it still fires next time). Without [stats]
/// (loading, locked) the stored 90-day entries stay.
Map<String, int> firmerSnapshot({
  required Insights now,
  required Map<String, int> lastSeenHard,
  PatternStats? stats,
  required Map<String, DateTime> shown,
  required DateTime today,
  bool Function(TestSubject)? quiet,
}) {
  final firing = {
    for (final c in _firing(
      now: now,
      lastSeenHard: lastSeenHard,
      stats: stats,
      shown: shown,
      today: today,
      quiet: quiet,
    ))
      c.entry,
  };
  return {
    if (stats == null)
      for (final e in lastSeenHard.entries)
        if (e.key.startsWith(_prefix90)) e.key: e.value,
    for (final c in _current(now, stats))
      c.entry: firing.contains(c.entry) ? lastSeenHard[c.entry]! : c.value,
  };
}
