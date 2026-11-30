import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/services/insights/firmer_finding.dart';

import '../../helpers/fixtures.dart';

final _today = DateTime(2026, 11, 30);

Noticed _noticed(String name, int hard) => Noticed(
  name: name,
  hard: hard,
  hardDays: 5,
  good: 0,
  goodDays: 6,
  uncertain: hard == 2,
);

Insights _with(List<Noticed> noticed) => unlockedInsights(noticed: noticed);

StatItem _row(
  String key,
  StatLevel level, {
  String kind = 'ingredient',
  String? name,
  int exposedHard = 7,
}) => StatItem(
  kind: kind,
  key: key,
  name: name ?? key,
  level: level,
  exposed: 10,
  exposedHard: exposedHard,
  unexposed: 31,
  unexposedHard: 2,
);

PatternStats _stats({
  List<StatItem> groups = const [],
  List<StatItem> ingredients = const [],
}) => PatternStats(
  windowDays: 90,
  ratedDays: 40,
  hardDays: 12,
  ready: true,
  groups: groups,
  ingredients: ingredients,
);

void main() {
  group('firmerFinding', () {
    test('an item that was there on 2 hard days and now on 3 fires', () {
      final f = firmerFinding(
        now: _with([_noticed('Zwiebel', 3)]),
        lastSeenHard: {firmerSnapshotKey30('ingredient_zwiebel'): 2},
        shown: const {},
        today: _today,
      );
      expect(f, isNotNull);
      expect(f!.subject, const TestSubject('ingredient', 'zwiebel', 'Zwiebel'));
      expect(f.subjectKey, 'ingredient_zwiebel');
      expect(f.hard, 3);
      expect(f.hardDays, 5);
      expect(
        FirmerFindingCopy.line(f),
        'Bei Zwiebel bin ich mir jetzt sicherer: Es war an 3 von 5 schweren '
        'Tagen dabei.',
      );
    });

    test('from 1 to 2 (still „noch unsicher") does not', () {
      expect(
        firmerFinding(
          now: _with([_noticed('Zwiebel', 2)]),
          lastSeenHard: {firmerSnapshotKey30('ingredient_zwiebel'): 1},
          shown: const {},
          today: _today,
        ),
        isNull,
      );
    });

    test('already 3 or more in the snapshot does not', () {
      expect(
        firmerFinding(
          now: _with([_noticed('Zwiebel', 4)]),
          lastSeenHard: {firmerSnapshotKey30('ingredient_zwiebel'): 3},
          shown: const {},
          today: _today,
        ),
        isNull,
      );
    });

    test('the first run (empty snapshot) only records, no cue', () {
      final now = _with([_noticed('Zwiebel', 3), _noticed('Lauch', 2)]);
      final stats = _stats(ingredients: [_row('reis', StatLevel.noticed)]);
      expect(
        firmerFinding(
          now: now,
          lastSeenHard: const {},
          stats: stats,
          shown: const {},
          today: _today,
        ),
        isNull,
      );
      expect(
        firmerSnapshot(
          now: now,
          lastSeenHard: const {},
          stats: stats,
          shown: const {},
          today: _today,
        ),
        {
          firmerSnapshotKey30('ingredient_zwiebel'): 3,
          firmerSnapshotKey30('ingredient_lauch'): 2,
          firmerSnapshotKey90('ingredient_reis'): 1,
        },
      );
    });

    test('a 90-day row newly „auffällig" fires, with its hard days', () {
      final f = firmerFinding(
        now: _with(const []),
        lastSeenHard: {firmerSnapshotKey90('group_fructans'): 0},
        stats: _stats(
          groups: [
            _row(
              'fructans',
              StatLevel.noticed,
              kind: 'group',
              name: 'Fruktane',
              exposedHard: 8,
            ),
          ],
        ),
        shown: const {},
        today: _today,
      );
      expect(f, isNotNull);
      expect(f!.subject, const TestSubject('group', 'fructans', 'Fruktane'));
      expect(f.hard, 8);
      expect(f.hardDays, 12);
    });

    test('„deutlich auffällig" counts as „auffällig"; one that already was '
        'does not fire again', () {
      final stats = _stats(ingredients: [_row('reis', StatLevel.strong)]);
      expect(
        firmerFinding(
          now: _with(const []),
          lastSeenHard: {firmerSnapshotKey90('ingredient_reis'): 0},
          stats: stats,
          shown: const {},
          today: _today,
        ),
        isNotNull,
      );
      expect(
        firmerFinding(
          now: _with(const []),
          lastSeenHard: {firmerSnapshotKey90('ingredient_reis'): 1},
          stats: stats,
          shown: const {},
          today: _today,
        ),
        isNull,
      );
    });

    test('a row still „noch unsicher" does not fire', () {
      expect(
        firmerFinding(
          now: _with(const []),
          lastSeenHard: {firmerSnapshotKey90('ingredient_reis'): 0},
          stats: _stats(ingredients: [_row('reis', StatLevel.unsure)]),
          shown: const {},
          today: _today,
        ),
        isNull,
      );
    });

    test('the same subject within 30 days is held back, after 30 days it may '
        'come again', () {
      FirmerFinding? at(DateTime shownOn) => firmerFinding(
        now: _with([_noticed('Zwiebel', 3)]),
        lastSeenHard: {firmerSnapshotKey30('ingredient_zwiebel'): 2},
        shown: {'ingredient_zwiebel': shownOn},
        today: _today,
      );
      expect(at(_today.subtract(const Duration(days: 29))), isNull);
      expect(at(_today), isNull);
      expect(at(DateTime(2026, 10, 31)), isNotNull); // 30 days ago
    });

    test('the 30-day rule is per subject, across both windows', () {
      final f = firmerFinding(
        now: _with(const []),
        lastSeenHard: {firmerSnapshotKey90('ingredient_zwiebel'): 0},
        stats: _stats(ingredients: [_row('zwiebel', StatLevel.noticed)]),
        shown: {'ingredient_zwiebel': DateTime(2026, 11, 20)},
        today: _today,
      );
      expect(f, isNull);
    });

    test('a quiet subject (tolerated in a test) does not fire', () {
      expect(
        firmerFinding(
          now: _with([_noticed('Zwiebel', 3)]),
          lastSeenHard: {firmerSnapshotKey30('ingredient_zwiebel'): 2},
          shown: const {},
          today: _today,
          quiet: (s) => s.key == 'zwiebel',
        ),
        isNull,
      );
    });

    test('the 30-day item first, by the list order', () {
      final f = firmerFinding(
        now: _with([_noticed('Knoblauch', 4), _noticed('Zwiebel', 3)]),
        lastSeenHard: {
          firmerSnapshotKey30('ingredient_knoblauch'): 2,
          firmerSnapshotKey30('ingredient_zwiebel'): 2,
          firmerSnapshotKey90('ingredient_reis'): 0,
        },
        stats: _stats(ingredients: [_row('reis', StatLevel.noticed)]),
        shown: const {},
        today: _today,
      );
      expect(f!.subject.name, 'Knoblauch');
      expect(f.hard, 4);
    });
  });

  group('firmerSnapshot', () {
    test('records the current counts; one that fires (not shown yet) keeps '
        'its old count, so it still fires next time', () {
      final snap = firmerSnapshot(
        now: _with([_noticed('Zwiebel', 3), _noticed('Lauch', 3)]),
        lastSeenHard: {
          firmerSnapshotKey30('ingredient_zwiebel'): 2,
          firmerSnapshotKey30('ingredient_lauch'): 2,
          firmerSnapshotKey30('ingredient_gone'): 2,
        },
        shown: {'ingredient_lauch': DateTime(2026, 11, 25)},
        today: _today,
      );
      expect(snap, {
        firmerSnapshotKey30('ingredient_zwiebel'): 2,
        // Held back by the 30 days: taken as seen.
        firmerSnapshotKey30('ingredient_lauch'): 3,
      });
    });

    test('without stats (loading, locked) the 90-day entries stay', () {
      final snap = firmerSnapshot(
        now: _with(const []),
        lastSeenHard: {firmerSnapshotKey90('ingredient_reis'): 0},
        shown: const {},
        today: _today,
      );
      expect(snap, {firmerSnapshotKey90('ingredient_reis'): 0});
    });
  });

  test('the flag suffix names the subject and when it was last shown', () {
    final f = firmerFinding(
      now: _with([_noticed('Zwiebel', 3)]),
      lastSeenHard: {firmerSnapshotKey30('ingredient_zwiebel'): 2},
      shown: const {},
      today: _today,
    )!;
    expect(firmerFindingSuffix(f, const {}), 'ingredient_zwiebel_new');
    expect(
      firmerFindingSuffix(f, {'ingredient_zwiebel': DateTime(2026, 9, 1)}),
      'ingredient_zwiebel_2026-09-01',
    );
    expect(
      firmerSubjectOfSuffix('ingredient_zwiebel_2026-09-01'),
      'ingredient_zwiebel',
    );
  });
}
