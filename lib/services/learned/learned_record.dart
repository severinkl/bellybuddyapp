import 'package:flutter/foundation.dart';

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

  /// Equal for the same tests (subject, outcome, end day), avoid entries
  /// (id, subject) and intolerance groups, so a refetch with the same
  /// content notifies nobody.
  @override
  bool operator ==(Object other) =>
      other is LearnedRecord &&
      other._tested.length == _tested.length &&
      other._avoided.length == _avoided.length &&
      _tested.entries.every((e) {
        final o = other._tested[e.key];
        return o != null &&
            o.outcome == e.value.outcome &&
            o.endedOn == e.value.endedOn;
      }) &&
      _avoided.entries.every((e) {
        final o = other._avoided[e.key];
        return o != null && o.id == e.value.id && o.subject == e.value.subject;
      }) &&
      setEquals(other._intoleranceGroups, _intoleranceGroups);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(_tested.keys),
    Object.hashAllUnordered(_avoided.keys),
    Object.hashAllUnordered(_intoleranceGroups),
  );

  /// The latest finished test of [s] (whatever its age or outcome); null
  /// when there is none.
  TestedItem? testOf(TestSubject s) => _tested[s.id];

  /// The avoid list („Meide ich gerade"), one entry per subject.
  Iterable<AvoidedFood> get avoidList => _avoided.values;

  static bool _tolerated(TestOutcome o) =>
      o == TestOutcome.better || o == TestOutcome.noDifference;

  bool _toleratedRecently(TestedItem? t, DateTime today) {
    if (t == null || !_tolerated(t.outcome)) return false;
    return toleratedWithin(t.endedOn, today);
  }

  /// Whether the ingredient stays quiet: a tolerated test of it, or of its
  /// only high FODMAP group ([highGroups], FODMAP keys), ended
  /// [toleratedWithin] [today] (a test ending in the future is not quiet).
  /// With two or more high groups a group test alone does not quiet it, nor
  /// when the ingredient's own test that was not tolerated ended on or
  /// after the group's (its own, newer result wins).
  bool quiet(
    String ingredientKey, {
    required Set<String> highGroups,
    required DateTime today,
  }) {
    final own = _tested[('ingredient', ingredientKey)];
    if (_toleratedRecently(own, today)) return true;
    if (highGroups.length != 1) return false;
    final group = _tested[('group', highGroups.single)];
    if (!_toleratedRecently(group, today)) return false;
    return own == null ||
        _tolerated(own.outcome) ||
        own.endedOn.isBefore(group!.endedOn);
  }

  /// Whether the avoid list („Meide ich gerade") has the ingredient or one
  /// of its [highGroups]; the profile's intolerances aside ([avoided]
  /// counts them too).
  bool onAvoidList(String ingredientKey, {required Set<String> highGroups}) =>
      _avoided.containsKey(('ingredient', ingredientKey)) ||
      highGroups.any((g) => _avoided.containsKey(('group', g)));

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

/// Whether a test that ended on [endedOn] is within the quiet days as of
/// [today]: ages 0 to [AppConstants.toleratedQuietDays] − 1 (the end day
/// is day 0), core's bound for „recently tested" (`NO_RETEST_DAYS`).
bool toleratedWithin(DateTime endedOn, DateTime today) {
  final age = daysBetween(startOfDay(endedOn), startOfDay(today));
  return age >= 0 && age < AppConstants.toleratedQuietDays;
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
    final id = t.subject.id;
    final old = latest[id];
    if (old == null || t.endedOn.isAfter(old.endedOn)) latest[id] = t;
  }
  return LearnedRecord._(latest, {
    for (final a in avoided) a.subject.id: a,
  }, intoleranceGroups);
}
