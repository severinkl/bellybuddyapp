import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/current_test_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/patterns_access_provider.dart';
import 'package:belly_buddy/providers/today_provider.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';

import '../helpers/fakes.dart';
import '../helpers/riverpod_helpers.dart';

const _zwiebel = TestSubject('ingredient', 'zwiebel', 'Zwiebel');

const _result = TestResult(
  goodWithout: 4,
  countedWithout: 5,
  goodWith: 1,
  countedWith: 3,
  outcome: TestOutcome.worse,
);

ToleranceTestView _test({
  String id = 't1',
  String status = 'completed',
  TestResult? result = _result,
}) => ToleranceTestView(
  id: id,
  subject: _zwiebel,
  origin: 'picked',
  status: status,
  phase: status == 'active' ? TestPhase.reintro : TestPhase.done,
  startsOn: DateTime(2026, 11, 19),
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: status == 'active' ? 6 : 8,
  days: [
    TestDayView(
      day: DateTime(2026, 11, 19),
      phase: TestPhase.leaveOut,
      dayClass: DayClass.good,
      exposed: false,
    ),
  ],
  result: status == 'active' ? null : result,
);

final _tested = TestedItem(
  subject: _zwiebel,
  outcome: TestOutcome.worse,
  endedOn: DateTime(2026, 11, 27),
);

class _Today extends TodayNotifier {
  @override
  DateTime build() => DateTime(2026, 11, 30);
}

class _Revision extends EntriesRevision {
  void bump() => state++;
}

void main() {
  late FakePatternStatsService service;

  setUp(() {
    service = FakePatternStatsService(
      stats: PatternStats(
        windowDays: 90,
        ratedDays: 41,
        hardDays: 9,
        ready: true,
        test: _test(id: 'stats'),
        tested: [_tested],
      ),
    );
  });

  ProviderContainer make({required bool locked, SwitchableUserId? user}) =>
      ProviderContainer.test(
        overrides: [
          patternStatsServiceProvider.overrideWithValue(service),
          patternsLockedProvider.overrideWithValue(locked),
          todayProvider.overrideWith(_Today.new),
          entriesRevisionProvider.overrideWith(_Revision.new),
          (user ?? SwitchableUserId('u1')).override,
        ],
      );

  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('locked: the finished test with its result and days, and the '
      'history with outcomes, from tolerance-tests', () async {
    service.tests = ToleranceTests(
      test: _test(id: 'own'),
      tested: [_tested],
    );
    final c = make(locked: true);
    c
      ..listen(currentTestProvider, (_, _) {})
      ..listen(testHistoryProvider, (_, _) {});
    await settle();

    final test = c.read(currentTestProvider);
    expect(test?.id, 'own');
    expect(test?.result?.outcome, TestOutcome.worse);
    expect(test?.days, hasLength(1));
    expect(c.read(testHistoryProvider)?.single.outcome, TestOutcome.worse);
    expect(service.calls, 0);
    expect(service.testsCalls, 1);
  });

  test('open: the pattern stats are the source, tolerance-tests is not '
      'read', () async {
    final c = make(locked: false);
    c.listen(currentTestProvider, (_, _) {});
    await settle();

    expect(c.read(currentTestProvider)?.id, 'stats');
    expect(service.testsCalls, 0);
  });

  test('locked: a running test follows today and stays shown while an '
      'entry write fetches it again', () async {
    service.tests = ToleranceTests(
      test: _test(id: 'run', status: 'active'),
    );
    final c = make(locked: true);
    c.listen(currentTestProvider, (_, _) {});
    await settle();
    // 19 Nov + 5 + 3 days: over on 30 Nov.
    expect(c.read(currentTestProvider)?.phase, TestPhase.done);

    final seen = <String?>[];
    c.listen(currentTestProvider, (_, t) => seen.add(t?.id));
    (c.read(entriesRevisionProvider.notifier) as _Revision).bump();
    await settle();

    expect(service.testsCalls, 2);
    expect(seen, isNot(contains(null)));
    expect(c.read(currentTestProvider)?.id, 'run');
  });

  test('locked without a health consent (null): no test, no history', () async {
    service.noConsent = true;
    final c = make(locked: true);
    c
      ..listen(currentTestProvider, (_, _) {})
      ..listen(testHistoryProvider, (_, _) {});
    await settle();

    expect(c.read(currentTestProvider), isNull);
    expect(c.read(testHistoryProvider), isNull);
  });

  test('locked, failed: no test', () async {
    service.testsError = StateError('offline');
    final c = make(locked: true);
    c.listen(currentTestProvider, (_, _) {});
    await settle();
    expect(c.read(currentTestProvider), isNull);
  });

  test('locked, signed out: nothing fetched', () async {
    final c = make(locked: true, user: SwitchableUserId(null));
    c.listen(currentTestProvider, (_, _) {});
    await settle();
    expect(c.read(currentTestProvider), isNull);
    expect(service.testsCalls, 0);
  });
}
