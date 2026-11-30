import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_offers_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/firmer_finding_provider.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/providers/today_provider.dart';
import 'package:belly_buddy/services/insights/firmer_finding.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/purchases_fakes.dart';
import '../helpers/riverpod_helpers.dart';

final _today = DateTime(2026, 11, 30);

class _Today extends TodayNotifier {
  @override
  DateTime build() => _today;
}

class _SeededStats extends PatternStatsNotifier {
  _SeededStats(this._value);
  final PatternStats _value;

  @override
  Future<PatternStats?> build() async => _value;
}

Noticed _noticed(String name, int hard) => Noticed(
  name: name,
  hard: hard,
  hardDays: 5,
  good: 0,
  goodDays: 6,
  uncertain: hard == 2,
);

const _snapshotKey = '${AppConstants.keyFirmerSnapshotPrefix}$testUserId';
const _shownKey = '${AppConstants.keyFirmerShownPrefix}$testUserId';

String _flag(String suffix) =>
    '${AppConstants.keyBuddyAnnouncedPrefix}${testUserId}_findingFirmed_'
    '$suffix';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer make(
    Insights insights, {
    List<Override> plus = const [],
    PatternStats? stats,
    BuddyStatus Function()? buddy,
  }) => ProviderContainer.test(
    overrides: [
      ...(plus.isEmpty ? plusOpenOverrides : plus),
      currentUserIdProvider.overrideWithValue(testUserId),
      insightsProviderSeededWith(insights),
      learnedFoodsProvider.overrideWithValue(LearnedFoods.none),
      todayProvider.overrideWith(_Today.new),
      patternStatsProvider.overrideWith(
        () => _SeededStats(
          stats ??
              const PatternStats(
                windowDays: 90,
                ratedDays: 0,
                hardDays: 0,
                ready: false,
              ),
        ),
      ),
      buddyProvider.overrideWith(
        () => FakeBuddyNotifier(buddy ?? () => buddyStatus()),
      ),
    ],
  );

  Future<DueFirmerFinding?> due(ProviderContainer c) async {
    await c.read(buddyProvider.future);
    await c.read(patternStatsProvider.future);
    c.listen(firmerFindingDueProvider, (_, _) {});
    await pumpEventQueue();
    return c.read(firmerFindingDueProvider.future);
  }

  Future<Map<String, dynamic>> stored(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return jsonDecode(prefs.getString(key) ?? '{}') as Map<String, dynamic>;
  }

  test('the first run only records what it sees', () async {
    SharedPreferences.setMockInitialValues({});
    final c = make(unlockedInsights(noticed: [_noticed('Zwiebel', 3)]));
    expect(await due(c), isNull);
    expect(await stored(_snapshotKey), {'30:ingredient_zwiebel': 3});
  });

  test('from 2 to 3 hard days: due, offered after „testDone", and stays due '
      'until shown', () async {
    SharedPreferences.setMockInitialValues({
      _snapshotKey: jsonEncode({'30:ingredient_zwiebel': 2}),
    });
    final c = make(unlockedInsights(noticed: [_noticed('Zwiebel', 3)]));
    final d = await due(c);
    expect(d?.finding.subject.name, 'Zwiebel');
    expect(d?.suffix, 'ingredient_zwiebel_new');
    // Not shown yet: the old count stays.
    expect(await stored(_snapshotKey), {'30:ingredient_zwiebel': 2});
    expect(
      c.read(buddyOffersProvider)[BuddyAnnouncement.findingFirmed],
      'ingredient_zwiebel_new',
    );
    const order = BuddyAnnouncement.values;
    expect(
      order.indexOf(BuddyAnnouncement.findingFirmed),
      order.indexOf(BuddyAnnouncement.testDone) + 1,
    );
  });

  test('once its flag is set: rests from today for 30 days, the snapshot '
      'moves on', () async {
    SharedPreferences.setMockInitialValues({
      _snapshotKey: jsonEncode({'30:ingredient_zwiebel': 2}),
      _flag('ingredient_zwiebel_new'): true,
    });
    final c = make(unlockedInsights(noticed: [_noticed('Zwiebel', 3)]));
    expect(await due(c), isNull);
    expect(await stored(_shownKey), {'ingredient_zwiebel': '2026-11-30'});
    expect(await stored(_snapshotKey), {'30:ingredient_zwiebel': 3});
  });

  test('a 90-day row newly „auffällig"', () async {
    SharedPreferences.setMockInitialValues({
      _snapshotKey: jsonEncode({'90:group_fructans': 0}),
    });
    final c = make(
      unlockedInsights(),
      stats: const PatternStats(
        windowDays: 90,
        ratedDays: 40,
        hardDays: 12,
        ready: true,
        groups: [
          StatItem(
            kind: 'group',
            key: 'fructans',
            name: 'Fruktane',
            level: StatLevel.noticed,
            exposed: 10,
            exposedHard: 8,
            unexposed: 30,
            unexposedHard: 3,
          ),
        ],
      ),
    );
    final d = await due(c);
    expect(d?.finding.subject.key, 'fructans');
    expect(d?.finding.hard, 8);
    expect(d?.finding.hardDays, 12);
  });

  group('Plus locked (variant B)', () {
    test('only the taste may surface: another item that firmed up does '
        'not', () async {
      SharedPreferences.setMockInitialValues({
        _snapshotKey: jsonEncode({
          '30:ingredient_knoblauch': 4,
          '30:ingredient_zwiebel': 2,
          '90:group_fructans': 0,
        }),
      });
      final c = make(
        unlockedInsights(
          noticed: [_noticed('Knoblauch', 4), _noticed('Zwiebel', 3)],
        ),
        plus: patternsLockedOverrides,
      );
      expect(await due(c), isNull);
    });

    test('the taste itself firming up may', () async {
      SharedPreferences.setMockInitialValues({
        _snapshotKey: jsonEncode({'30:ingredient_zwiebel': 2}),
      });
      final c = make(
        unlockedInsights(noticed: [_noticed('Zwiebel', 3)]),
        plus: patternsLockedOverrides,
      );
      expect((await due(c))?.finding.subject.name, 'Zwiebel');
    });
  });

  group('as the cue plays', () {
    BuddyStatus pending() => buddyStatus(
      announcements: const [BuddyAnnouncement.findingFirmed],
      announcementKeys: {
        BuddyAnnouncement.findingFirmed: _flag('ingredient_zwiebel_new'),
      },
    );

    test('still the due one: applies, and names its finding', () async {
      SharedPreferences.setMockInitialValues({
        _snapshotKey: jsonEncode({'30:ingredient_zwiebel': 2}),
      });
      final c = make(
        unlockedInsights(noticed: [_noticed('Zwiebel', 3)]),
        buddy: pending,
      );
      await due(c);
      expect(
        c.read(offerStillAppliesProvider(BuddyAnnouncement.findingFirmed)),
        isTrue,
      );
      expect(
        c.read(pendingFirmerFindingProvider),
        isA<FirmerFinding>().having((f) => f.hard, 'hard', 3),
      );
    });

    test('no longer due (back to 2): withdrawn', () async {
      SharedPreferences.setMockInitialValues({
        _snapshotKey: jsonEncode({'30:ingredient_zwiebel': 2}),
      });
      final c = make(
        unlockedInsights(noticed: [_noticed('Zwiebel', 2)]),
        buddy: pending,
      );
      await due(c);
      expect(
        c.read(offerStillAppliesProvider(BuddyAnnouncement.findingFirmed)),
        isFalse,
      );
      expect(c.read(pendingFirmerFindingProvider), isNull);
    });
  });
}
