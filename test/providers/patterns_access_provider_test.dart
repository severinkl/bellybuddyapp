import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/providers/patterns_access_provider.dart';
import 'package:belly_buddy/providers/recipe_collection_provider.dart';
import 'package:belly_buddy/providers/today_provider.dart';
import 'package:belly_buddy/services/journey_days_service.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

import '../helpers/app_lifecycle.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/purchases_fakes.dart';
import '../helpers/riverpod_helpers.dart';

/// Insights that never load.
class _LoadingInsights extends InsightsNotifier {
  @override
  Future<Insights> build() => Completer<Insights>().future;
}

/// Lets a test raise the entries' revision, as a write does.
class _Revision extends EntriesRevision {
  void bump() => state++;
}

/// Lets a test move on to the next day.
class _Today extends TodayNotifier {
  @override
  DateTime build() => DateTime(2026, 11, 29);

  void next() => state = addDays(state, 1);
}

final _zwiebel = noticedItem('Zwiebel');
final _knoblauch = noticedItem('Knoblauch');
final _lauch = noticedItem('Lauch');

/// Three „Fällt mir auf" items (Review Focus 4).
final _three = unlockedInsights(noticed: [_zwiebel, _knoblauch, _lauch]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeJourneyDaysService server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = FakeJourneyDaysService();
  });

  ProviderContainer make({
    String? userId = testUserId,
    Insights? insights,
    int? serverDays,
    List<Override> plus = const [],
    List<Override> extra = const [],
  }) {
    server.days = serverDays;
    final c = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue(userId),
        journeyDaysServiceProvider.overrideWithValue(server),
        insightsProviderSeededWith(insights ?? lockedInsights(activeDays: 5)),
        learnedFoodsProvider.overrideWithValue(LearnedFoods.none),
        buddyClockProvider.overrideWithValue(() => DateTime(2026, 11, 29, 10)),
        ...plus,
        ...extra,
      ],
    );
    return c;
  }

  Future<void> settle(ProviderContainer c) async {
    c.listen(journeyDaysProvider, (_, _) {});
    await pumpEventQueue();
  }

  group('journeyDaysProvider', () {
    test('the larger of server and local', () async {
      var c = make(serverDays: 20, insights: lockedInsights(activeDays: 5));
      await settle(c);
      expect(c.read(journeyDaysProvider), 20);

      // Today's entry not synced yet: local is higher.
      c = make(serverDays: 13, insights: unlockedInsights());
      await settle(c);
      expect(c.read(journeyDaysProvider), 13);
      c = make(serverDays: 6, insights: lockedInsights(activeDays: 7));
      await settle(c);
      expect(c.read(journeyDaysProvider), 7);
    });

    test('server unknown (not deployed, offline): local', () async {
      final c = make(insights: lockedInsights(activeDays: 4));
      await settle(c);
      expect(c.read(journeyDaysProvider), 4);
    });

    test('signed out: null, no call', () async {
      final c = make(userId: null, serverDays: 30);
      await settle(c);
      expect(c.read(journeyDaysProvider), isNull);
      expect(server.calls, 0);
    });

    test('fetched again on a new day and on the day\'s first write; known '
        'at 14 or more, not after later writes, a return to the foreground '
        'or rebuilds of its readers', () async {
      final revision = _Revision();
      final today = _Today();
      final c = make(
        serverDays: 20,
        plus: plusLockedOverrides,
        extra: [
          entriesRevisionProvider.overrideWith(() => revision),
          todayProvider.overrideWith(() => today),
        ],
      );
      await settle(c);
      expect(server.calls, 1);

      c.invalidate(journeyDaysProvider);
      c.read(journeyDaysProvider);
      await pumpEventQueue();
      expect(server.calls, 1, reason: 'a reader rebuilt');

      c.read(entriesRevisionProvider);
      revision.bump();
      await pumpEventQueue();
      expect(server.calls, 2, reason: 'the day\'s first write');

      revision.bump();
      returnFromBackground();
      await pumpEventQueue();
      expect(server.calls, 2, reason: 'a later write, the foreground');

      server.days = 21;
      today.next();
      await pumpEventQueue();
      expect(server.calls, 3);
      expect(c.read(journeyDaysProvider), 21);
    });

    test('Plus locked and unknown (offline at start) or below 14: tried again '
        'on the foreground and after writes, so a returning user is not '
        'left unlocked for the day', () async {
      final revision = _Revision();
      final c = make(
        plus: plusLockedOverrides,
        extra: [entriesRevisionProvider.overrideWith(() => revision)],
      );
      c.listen(patternsLockedProvider, (_, _) {});
      await settle(c);
      expect(server.calls, 1);
      expect(c.read(patternsLockedProvider), isFalse);

      returnFromBackground();
      await pumpEventQueue();
      expect(server.calls, 2);

      server.days = 40;
      c.read(entriesRevisionProvider);
      revision.bump();
      await pumpEventQueue();
      expect(server.calls, 3);
      expect(c.read(journeyDaysProvider), 40);
      expect(c.read(patternsLockedProvider), isTrue);

      // Known at 14 or more: no more refetches within the day.
      revision.bump();
      returnFromBackground();
      await pumpEventQueue();
      expect(server.calls, 3);
    });

    test('not Plus-locked: an unknown value is not tried again on the '
        'foreground', () async {
      final c = make(plus: plusOpenOverrides);
      await settle(c);
      returnFromBackground();
      await pumpEventQueue();
      expect(server.calls, 1);
    });
  });

  group('patternsLockedProvider', () {
    Future<bool> locked({
      required List<Override> plus,
      int? serverDays,
      Insights? insights,
    }) async {
      final c = make(plus: plus, serverDays: serverDays, insights: insights);
      c.listen(patternsLockedProvider, (_, _) {});
      await pumpEventQueue();
      return c.read(patternsLockedProvider);
    }

    test('paywall off: never', () async {
      expect(await locked(plus: plusSwitchOffOverrides, serverDays: 40), false);
    });

    test('Plus locked before journey day 14: free', () async {
      expect(await locked(plus: plusLockedOverrides, serverDays: 13), false);
    });

    test('Plus locked from journey day 14: locked', () async {
      expect(await locked(plus: plusLockedOverrides, serverDays: 14), true);
      expect(await locked(plus: plusLockedOverrides, serverDays: 90), true);
    });

    test('with Plus: never', () async {
      expect(await locked(plus: plusOpenOverrides, serverDays: 40), false);
    });

    test('journey day unknown (no server value, insights not loaded): '
        'free', () async {
      final c = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue(testUserId),
          journeyDaysServiceProvider.overrideWithValue(server),
          insightsProvider.overrideWith(_LoadingInsights.new),
          ...plusLockedOverrides,
        ],
      );
      c.listen(patternsLockedProvider, (_, _) {});
      await pumpEventQueue();
      expect(c.read(patternsLockedProvider), isFalse);
    });

    test('the local count alone can lock (an unsynced entry)', () async {
      expect(
        await locked(
          plus: plusLockedOverrides,
          serverDays: 13,
          insights: lockedInsights(activeDays: 14),
        ),
        isTrue,
      );
    });
  });

  group('Review Focus 4: Plus on, locked, three „Fällt mir auf" items', () {
    Future<ProviderContainer> lockedWithThree() async {
      final c = make(insights: _three, plus: patternsLockedOverrides);
      c
        ..listen(shownInsightsProvider, (_, _) {})
        ..listen(patternsMoreProvider, (_, _) {})
        ..listen(rankingSignalsProvider, (_, _) {});
      await pumpEventQueue();
      return c;
    }

    test('the taste is the first item, two more behind Plus', () async {
      final c = await lockedWithThree();
      expect(c.read(learnedInsightPickProvider), NoticedPick(_zwiebel));
      expect(c.read(patternsMoreProvider), 2);
    });

    test('recipe ranking uses only that item', () async {
      final c = await lockedWithThree();
      expect(c.read(shownInsightsProvider)?.noticed, [_zwiebel]);
      expect(c.read(rankingSignalsProvider).noticed, {'zwiebel'});
      expect(c.read(rankingSignalsProvider).good, isEmpty);
    });

    test('open: all three rank, nothing hidden', () async {
      final c = make(insights: _three, plus: plusOpenOverrides);
      c
        ..listen(patternsMoreProvider, (_, _) {})
        ..listen(rankingSignalsProvider, (_, _) {});
      await pumpEventQueue();
      expect(c.read(patternsMoreProvider), isNull);
      expect(c.read(rankingSignalsProvider).noticed, {
        'zwiebel',
        'knoblauch',
        'lauch',
      });
    });

    test('before journey day 14: all three rank', () async {
      final c = make(insights: _three, plus: plusLockedAtDay(13));
      c.listen(rankingSignalsProvider, (_, _) {});
      await pumpEventQueue();
      expect(c.read(rankingSignalsProvider).noticed, hasLength(3));
    });
  });

  group('patternsLockedSinceProvider', () {
    const key = '${AppConstants.keyPatternsLockedSincePrefix}$testUserId';

    test('records the first day the lock shows, keeps it after', () async {
      final c = make(insights: _three, plus: patternsLockedOverrides);
      c.listen(patternsLockedSinceProvider, (_, _) {});
      await pumpEventQueue();
      expect(
        await c.read(patternsLockedSinceProvider.future),
        DateTime(2026, 11, 29),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(key), '2026-11-29');
    });

    test('nothing while the Muster are open', () async {
      final c = make(insights: _three, plus: plusLockedAtDay(13));
      expect(await c.read(patternsLockedSinceProvider.future), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(key), isNull);
    });

    test('hadFreeMuster: the Muster unlocked before the lock showed', () {
      final lock = DateTime(2026, 11, 20);
      expect(hadFreeMuster(DateTime.utc(2026, 11, 12, 9), lock), isTrue);
      // Unlocked only once locked (journey day 14 or later): never free.
      expect(hadFreeMuster(DateTime.utc(2026, 11, 20, 9), lock), isFalse);
      expect(hadFreeMuster(null, lock), isFalse);
    });

    test('lockIsNew: within a week of the first day', () {
      final day = DateTime(2026, 11, 20);
      expect(lockIsNew(null, day), isTrue);
      expect(lockIsNew(day, DateTime(2026, 11, 26)), isTrue);
      expect(lockIsNew(day, DateTime(2026, 11, 27)), isFalse);
    });
  });

  test('moreFindings counts the items beside the taste', () {
    expect(moreFindings(_three, NoticedPick(_zwiebel)), 2);
    expect(moreFindings(_three, const NothingYetPick()), 3);
    expect(moreFindings(unlockedInsights(), const NothingYetPick()), 0);
  });
}
