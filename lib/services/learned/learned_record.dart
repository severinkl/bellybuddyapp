import '../../config/constants.dart';
import '../../models/avoided_food.dart';
import '../../models/tolerance_test.dart';
import '../../utils/date_format_utils.dart';

/// One pure record of what the user learned: finished tests, the avoid list
/// („Meide ich gerade") and the profile's intolerances. Consumers (Home pick,
/// „Fällt mir auf", review card, ranking) ask it instead of each reading the
/// three sources. Build it with [buildLearnedRecord].
class LearnedRecord {
  const LearnedRecord._(this._tested, this._avoided, this._intoleranceGroups);

  /// Nothing learned yet.
  static const empty = LearnedRecord._({}, {}, {});

  final Map<(String, String), TestedItem> _tested;
  final Map<(String, String), AvoidedFood> _avoided;
  final Set<String> _intoleranceGroups;

  static (String, String) _id(TestSubject s) => (s.kind, s.key);

  /// The latest finished test of [s] (whatever its age or outcome); null
  /// when there is none.
  TestedItem? testOf(TestSubject s) => _tested[_id(s)];

  /// The avoid-list entry of [s]; null when it is not avoided.
  AvoidedFood? avoidOf(TestSubject s) => _avoided[_id(s)];

  /// The avoid list („Meide ich gerade"), one entry per subject.
  Iterable<AvoidedFood> get avoidList => _avoided.values;

  bool _toleratedRecently(String kind, String key, DateTime today) {
    final t = _tested[(kind, key)];
    if (t == null) return false;
    if (t.outcome != TestOutcome.better &&
        t.outcome != TestOutcome.noDifference) {
      return false;
    }
    final age = daysBetween(t.endedOn, startOfDay(today));
    return age >= 0 && age <= AppConstants.toleratedQuietDays;
  }

  /// Whether the ingredient stays quiet: a tolerated test of it, or of its
  /// only high FODMAP group ([highGroups], FODMAP keys), ended at most
  /// [AppConstants.toleratedQuietDays] days before [today] (the end day
  /// counts as day 0; a test ending in the future is not quiet). With two or more high groups a group test alone does
  /// not quiet it.
  bool quiet(
    String ingredientKey, {
    required Set<String> highGroups,
    required DateTime today,
  }) {
    if (_toleratedRecently('ingredient', ingredientKey, today)) return true;
    return highGroups.length == 1 &&
        _toleratedRecently('group', highGroups.single, today);
  }

  /// Whether the user avoids it: the avoid list has the ingredient or any of
  /// its [highGroups], or one of its [highGroups] is a FODMAP group of the
  /// user's intolerances.
  bool avoided(String ingredientKey, {required Set<String> highGroups}) =>
      _avoided.containsKey(('ingredient', ingredientKey)) ||
      highGroups.any(
        (g) =>
            _avoided.containsKey(('group', g)) ||
            _intoleranceGroups.contains(g),
      );
}

/// Builds the record. [intoleranceGroups] are the FODMAP keys the user's
/// profile intolerances cover (via `IntoleranceRules`; empty while the rules
/// are unknown). A test ending in the future is never quiet. [tested] with several tests of one subject keeps the
/// one that ended last.
LearnedRecord buildLearnedRecord({
  required List<TestedItem> tested,
  required List<AvoidedFood> avoided,
  required Set<String> intoleranceGroups,
}) {
  final latest = <(String, String), TestedItem>{};
  for (final t in tested) {
    final id = (t.subject.kind, t.subject.key);
    final old = latest[id];
    if (old == null || t.endedOn.isAfter(old.endedOn)) latest[id] = t;
  }
  return LearnedRecord._(latest, {
    for (final a in avoided) (a.subject.kind, a.subject.key): a,
  }, intoleranceGroups);
}
