import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/insight_progress.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/services/insights/muster_blocks.dart';

Noticed _noticed(String name, {bool uncertain = false}) => Noticed(
  name: name,
  hard: uncertain ? 2 : 9,
  hardDays: 12,
  good: 3,
  goodDays: 18,
  uncertain: uncertain,
);

Insights _insights({
  List<IngredientCount> good = const [],
  List<IngredientCount> hard = const [],
  int hardDays = 12,
  List<Noticed> noticed = const [],
}) => Insights(
  progress: const InsightProgress(activeDays: 30, gutFeelingEntries: 30),
  calendar: const [],
  goodDays: DayColumn(days: 18, often: good),
  hardDays: DayColumn(days: hardDays, often: hard),
  noticed: noticed,
  pick: const NothingYetPick(),
  journey: const [],
  calmDayIngredients: const {},
);

StatItem _stat(String kind, String name) => StatItem(
  kind: kind,
  key: name.trim().toLowerCase(),
  name: name,
  level: kind == 'calm' ? StatLevel.calm : StatLevel.strong,
  exposed: 12,
  exposedHard: 9,
  unexposed: 18,
  unexposedHard: 3,
);

void main() {
  // The walk's day 30: Zwiebel and Rindfleisch are in „Fällt mir auf", the
  // hard column and the 90-day comparison; Karotte in the good column and
  // „Bei dir unauffällig".
  final insights = _insights(
    good: const [
      IngredientCount('Karotte', 13, of: 18),
      IngredientCount('Nudeln', 9, of: 18),
    ],
    hard: const [
      IngredientCount('Zwiebel', 9, of: 12),
      IngredientCount('Rindfleisch', 8, of: 12),
      IngredientCount('Zucchini', 6, of: 12),
    ],
    noticed: [_noticed('Zwiebel'), _noticed('rindfleisch ')],
  );
  final blocks = MusterBlocks.of(insights);

  test('a column leaves out what „Fällt mir auf" holds and names it', () {
    final hard = blocks.column(insights.hardDays);
    expect(hard.rows, const [IngredientCount('Zucchini', 6, of: 12)]);
    expect(hard.inNoticed, ['Zwiebel', 'Rindfleisch']);

    final good = blocks.column(insights.goodDays);
    expect(good.rows, insights.goodDays.often);
    expect(good.inNoticed, isEmpty);
  });

  test('an uncertain „Fällt mir auf" item is its home too', () {
    final i = _insights(
      hard: const [IngredientCount('Apfel', 2, of: 4)],
      hardDays: 4,
      noticed: [_noticed('Apfel', uncertain: true)],
    );
    final hard = MusterBlocks.of(i).column(i.hardDays);
    expect(hard.rows, isEmpty);
    expect(hard.inNoticed, ['Apfel']);
  });

  test('while „Fällt mir auf" is not shown, the columns keep everything', () {
    final i = _insights(
      hard: const [IngredientCount('Zwiebel', 2, of: 2)],
      hardDays: 2,
    );
    final hard = MusterBlocks.of(i).column(i.hardDays);
    expect(hard.rows, i.hardDays.often);
    expect(hard.inNoticed, isEmpty);
  });

  test('the 90-day comparison shows a food listed above in short form', () {
    expect(blocks.statsShort(_stat('ingredient', 'Zwiebel')), isTrue);
    // A column-only food too, by its key.
    expect(blocks.statsShort(_stat('ingredient', 'Zucchini')), isTrue);
    expect(blocks.statsShort(_stat('ingredient', 'Karotte')), isTrue);
    expect(blocks.statsShort(_stat('ingredient', 'Paprika')), isFalse);
    // A FODMAP group is not a food of the 30-day blocks.
    expect(blocks.statsShort(_stat('group', 'Zwiebel')), isFalse);
  });

  test('„Bei dir unauffällig" leaves out only a „Fällt mir auf" food', () {
    expect(blocks.calmShown(_stat('calm', 'Zwiebel')), isFalse);
    // In the good column only: it stays.
    expect(blocks.calmShown(_stat('calm', 'Karotte')), isTrue);
    expect(blocks.calmShown(_stat('calm', 'Petersilie')), isTrue);
  });

  test('none: nothing is above, so every row keeps its numbers', () {
    expect(MusterBlocks.none.statsShort(_stat('ingredient', 'X')), isFalse);
    expect(MusterBlocks.none.calmShown(_stat('calm', 'X')), isTrue);
  });
}
