import 'package:belly_buddy/models/avoided_food.dart';
import 'package:belly_buddy/models/insight_progress.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';
import 'package:belly_buddy/services/learned/learned_record.dart';

const learnedFructans = TestSubject('group', 'fructans', 'Fruktane');
const learnedOnion = TestSubject('ingredient', 'zwiebel', 'Zwiebel');
const learnedGarlic = TestSubject('ingredient', 'knoblauch', 'Knoblauch');

/// Today of the learned fixtures (local, mid-afternoon).
final learnedToday = DateTime(2026, 12, 20, 15);

/// A finished test of [s] that ended [daysAgo] days before [learnedToday].
TestedItem learnedTest(TestSubject s, TestOutcome o, {int daysAgo = 5}) =>
    TestedItem(
      subject: s,
      outcome: o,
      endedOn: DateTime(
        learnedToday.year,
        learnedToday.month,
        learnedToday.day - daysAgo,
      ),
    );

AvoidedFood learnedAvoid(TestSubject s) => AvoidedFood(
  id: 'a-${s.kind}-${s.key}',
  subject: s,
  source: AvoidSource.manual,
  createdAt: DateTime.utc(2026, 12, 16),
);

/// Onion: fructans only; garlic: fructans and fructose.
const learnedGroups = {
  'zwiebel': {'fructans'},
  'knoblauch': {'fructans', 'fructose'},
};

LearnedFoods learnedFoods({
  List<TestedItem> tested = const [],
  List<AvoidedFood> avoided = const [],
  Set<String> intoleranceGroups = const {},
  Map<String, Set<String>> groups = learnedGroups,
  TestSubject? runningTest,
}) => LearnedFoods(
  record: buildLearnedRecord(
    tested: tested,
    avoided: avoided,
    intoleranceGroups: intoleranceGroups,
  ),
  today: learnedToday,
  groupsByKey: groups,
  runningTest: runningTest,
);

Noticed learnedNoticed(String name, {bool uncertain = false}) => Noticed(
  name: name,
  hard: uncertain ? 2 : 3,
  hardDays: 3,
  good: 0,
  goodDays: 3,
  uncertain: uncertain,
);

/// Unlocked insights with „Fällt mir auf" shown.
Insights learnedInsights({
  List<Noticed> noticed = const [],
  DayColumn goodDays = const DayColumn(days: 0),
}) => Insights(
  progress: const InsightProgress(activeDays: 7, gutFeelingEntries: 3),
  calendar: const [],
  goodDays: goodDays,
  hardDays: const DayColumn(days: 3),
  noticed: noticed,
  pick: noticed.isEmpty ? const NothingYetPick() : NoticedPick(noticed.first),
);
