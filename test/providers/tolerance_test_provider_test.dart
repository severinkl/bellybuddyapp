import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/providers/patterns_access_provider.dart';
import 'package:belly_buddy/providers/today_provider.dart';
import 'package:belly_buddy/providers/tolerance_test_provider.dart';
import 'package:belly_buddy/repositories/tolerance_test_repository.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

import '../helpers/logs.dart';
import '../helpers/riverpod_helpers.dart';

const _zwiebel = TestSubject('ingredient', 'zwiebel', 'Zwiebel');

ToleranceTestView _view({
  String id = 't1',
  String status = 'active',
  TestPhase phase = TestPhase.leaveOut,
}) => ToleranceTestView(
  id: id,
  subject: _zwiebel,
  origin: 'picked',
  status: status,
  phase: phase,
  // As of today (30 Nov): starting tomorrow, on day 7, or over.
  startsOn: switch (phase) {
    TestPhase.leaveOut => DateTime(2026, 12, 1),
    TestPhase.reintro => DateTime(2026, 11, 24),
    TestPhase.done => DateTime(2026, 11, 20),
  },
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: 0,
  days: const [],
);

PatternStats _stats({ToleranceTestView? test, bool restrictive = false}) =>
    PatternStats(
      windowDays: 90,
      ratedDays: 41,
      hardDays: 9,
      ready: true,
      test: test,
      restrictive: restrictive,
    );

class _FakeService implements PatternStatsService {
  int calls = 0;
  PatternStats Function(int call) answer = (_) => _stats();
  Future<void>? gate;

  @override
  Future<PatternStats> fetch() async {
    final call = ++calls;
    if (gate != null) await gate;
    return answer(call);
  }
}

class _FakeRepo implements ToleranceTestRepository {
  final starts = <({TestSubject subject, String origin, DateTime startsOn})>[];
  final stops = <String>[];
  final completes = <String>[];
  Object? startError;
  Object? completeError;
  int completeCalls = 0;

  @override
  Future<void> start(
    TestSubject s, {
    required String origin,
    required DateTime startsOn,
  }) async {
    if (startError != null) throw startError!;
    starts.add((subject: s, origin: origin, startsOn: startsOn));
  }

  @override
  Future<void> stop(String id) async => stops.add(id);

  /// The user's own rows (read while the Muster are locked).
  List<Map<String, dynamic>> own = const [];

  @override
  Future<List<Map<String, dynamic>>> fetchOwn({
    int days = 180,
    int limit = 20,
  }) async => own;

  @override
  Future<void> complete(String id) async {
    completeCalls++;
    if (completeError != null) throw completeError!;
    completes.add(id);
  }
}

class _Today extends TodayNotifier {
  _Today(this._day);
  final DateTime _day;

  @override
  DateTime build() => _day;
}

class _Revision extends EntriesRevision {
  void bump() => state++;
}

Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _FakeService service;
  late _FakeRepo repo;

  setUp(() {
    service = _FakeService();
    repo = _FakeRepo();
  });

  ProviderContainer make({
    bool plusLocked = false,
    DateTime? today,
    SwitchableUserId? user,
  }) => ProviderContainer.test(
    overrides: [
      patternStatsServiceProvider.overrideWithValue(service),
      toleranceTestRepositoryProvider.overrideWithValue(repo),
      entriesRevisionProvider.overrideWith(_Revision.new),
      patternsLockedProvider.overrideWithValue(plusLocked),
      todayProvider.overrideWith(() => _Today(today ?? DateTime(2026, 11, 30))),
      (user ?? SwitchableUserId('u1')).override,
    ],
  );

  Future<ProviderContainer> loaded({bool plusLocked = false}) async {
    final c = make(plusLocked: plusLocked);
    c.listen(patternStatsProvider, (_, _) {});
    await c.read(patternStatsProvider.future);
    return c;
  }

  test('phase dates use the wall-clock today', () async {
    // The wall-clock date as todayProvider says it, whatever the zone: the
    // last day of a month rolls over to the next month's first day.
    final c = make(today: DateTime(2026, 11, 30));
    c.listen(patternStatsProvider, (_, _) {});
    await c.read(patternStatsProvider.future);

    await c
        .read(toleranceTestActionsProvider)
        .start(_zwiebel, origin: 'picked');

    final startsOn = repo.starts.single.startsOn;
    expect(startsOn, DateTime(2026, 12, 1));
    expect(startsOn.isUtc, isFalse);
    expect(formatIsoDate(startsOn), '2026-12-01');
  });

  test(
    'start inserts subject, origin, starts_on and refreshes the stats',
    () async {
      final c = await loaded();
      service.answer = (_) => _stats(test: _view());

      final outcome = await c
          .read(toleranceTestActionsProvider)
          .start(_zwiebel, origin: 'proposed');

      expect(outcome, StartOutcome.started);
      expect(repo.starts.single.subject, _zwiebel);
      expect(repo.starts.single.origin, 'proposed');
      expect(repo.starts.single.startsOn, DateTime(2026, 12, 1));
      expect(service.calls, 2);
      expect(c.read(patternStatsProvider).value?.test?.id, 't1');
    },
  );

  test('start conflict reloads and shows the running test', () async {
    final c = await loaded();
    repo.startError = const TestConflict();
    service.answer = (_) => _stats(test: _view(id: 'other'));

    final outcome = await c
        .read(toleranceTestActionsProvider)
        .start(_zwiebel, origin: 'picked');

    expect(outcome, StartOutcome.conflict);
    expect(service.calls, 2);
    expect(c.read(patternStatsProvider).value?.test?.id, 'other');
  });

  test('start failure is failed and logged', () async {
    final logs = captureLogs();
    final c = await loaded();
    repo.startError = StateError('offline');

    final outcome = await c
        .read(toleranceTestActionsProvider)
        .start(_zwiebel, origin: 'picked');

    expect(outcome, StartOutcome.failed);
    expect(logs.where((l) => l.contains('ToleranceTest [ERROR]')), isNotEmpty);
  });

  test('start completes an active test past its end first', () async {
    service.answer = (_) => _stats(
      test: _view(id: 'old', phase: TestPhase.done),
    );
    final c = await loaded();

    final outcome = await c
        .read(toleranceTestActionsProvider)
        .start(_zwiebel, origin: 'picked');

    expect(outcome, StartOutcome.started);
    expect(repo.completes, ['old']);
    expect(repo.starts, hasLength(1));
  });

  test('start does nothing while Plus is locked or restrictive', () async {
    final locked = await loaded(plusLocked: true);
    expect(
      await locked
          .read(toleranceTestActionsProvider)
          .start(_zwiebel, origin: 'picked'),
      StartOutcome.failed,
    );

    service.answer = (_) => _stats(restrictive: true);
    final restrictive = await loaded();
    expect(
      await restrictive
          .read(toleranceTestActionsProvider)
          .start(_zwiebel, origin: 'picked'),
      StartOutcome.failed,
    );
    expect(repo.starts, isEmpty);
  });

  test('stop sets stopped and refreshes the stats', () async {
    final c = await loaded();

    await c.read(toleranceTestActionsProvider).stop('t1');

    expect(repo.stops, ['t1']);
    expect(service.calls, 2);
  });

  test('stop works while Plus is locked (a test from the free days may '
      'finish), without a stats load', () async {
    final c = make(plusLocked: true);
    await c.read(toleranceTestActionsProvider).stop('t1');
    expect(repo.stops, ['t1']);
    expect(service.calls, 0);
  });

  test(
    'a done test is completed once, not again on the next refresh',
    () async {
      // The server still says active/done on the reload (e.g. a lagging
      // replica): the completer must not write again.
      service.answer = (_) => _stats(test: _view(phase: TestPhase.done));
      final c = make();
      c.listen(toleranceTestCompleterProvider, (_, _) {});
      await settle();

      expect(repo.completes, ['t1']);

      (c.read(entriesRevisionProvider.notifier) as _Revision).bump();
      await settle();

      expect(service.calls, greaterThanOrEqualTo(3));
      expect(repo.completes, ['t1']);
    },
  );

  test('the completer leaves running and finished tests alone', () async {
    service.answer = (c) => c == 1
        ? _stats(test: _view(phase: TestPhase.reintro))
        : _stats(
            test: _view(status: 'completed', phase: TestPhase.done),
          );
    final c = make();
    c.listen(toleranceTestCompleterProvider, (_, _) {});
    await settle();
    (c.read(entriesRevisionProvider.notifier) as _Revision).bump();
    await settle();

    expect(repo.completes, isEmpty);
  });

  test('while Plus is locked the completer completes a test from the free '
      'days past its end, from the user\'s own rows (no stats load)', () async {
    service.answer = (_) => _stats(
      test: _view(id: 'x', phase: TestPhase.done),
    );
    repo.own = [
      {
        'id': 'own',
        'subject_kind': 'ingredient',
        'subject_key': 'zwiebel',
        'subject_name': 'Zwiebel',
        'origin': 'picked',
        'status': 'active',
        'starts_on': '2026-11-20',
        'leave_out_days': 5,
        'reintro_days': 3,
      },
    ];
    final c = make(plusLocked: true);
    c.listen(toleranceTestCompleterProvider, (_, _) {});
    await settle();

    expect(repo.completes, ['own']);
    expect(service.calls, 0);
  });

  test('the completer completes a test the stale stats still show running '
      'once today is past its end', () async {
    // Fetched on its last day; today is after it.
    service.answer = (_) => _stats(
      test: ToleranceTestView(
        id: 'stale',
        subject: _zwiebel,
        origin: 'picked',
        status: 'active',
        phase: TestPhase.reintro,
        startsOn: DateTime(2026, 11, 22),
        leaveOutDays: 5,
        reintroDays: 3,
        dayIndex: 8,
        days: const [],
      ),
    );
    final c = make();
    c.listen(toleranceTestCompleterProvider, (_, _) {});
    await settle();

    expect(repo.completes, ['stale']);
  });

  test('the completer does nothing while the stats are locked', () async {
    service.answer = (_) => throw const PatternStatsLockedException();
    final c = make();
    c.listen(toleranceTestCompleterProvider, (_, _) {});
    await settle();

    expect(c.read(patternStatsProvider).isLocked, isTrue);
    expect(repo.completes, isEmpty);
  });

  test(
    'the completer ignores loading stats (the previous user\'s value)',
    () async {
      final logs = captureLogs();
      final user = SwitchableUserId('u1');
      service.answer = (call) => call == 1
          ? _stats(
              test: _view(id: 'a', phase: TestPhase.done),
            )
          : _stats();
      // u1's completion fails, so 'a' would be tried again on a later arrival.
      repo.completeError = StateError('offline');
      final c = make(user: user);
      c.listen(toleranceTestCompleterProvider, (_, _) {});
      await settle();
      expect(repo.completeCalls, 1);
      expect(logs, isNotEmpty);

      // Another user signs in; while their stats load, the state still holds
      // u1's done test.
      final release = Completer<void>();
      service.gate = release.future;
      user.set(c, 'u2');
      await settle();
      expect(c.read(patternStatsProvider).isLoading, isTrue);
      expect(c.read(patternStatsProvider).value?.test?.id, 'a');
      expect(repo.completeCalls, 1);

      release.complete();
      await settle();
      expect(repo.completeCalls, 1);
    },
  );

  test('a completion that ended no row is a failure, tried again', () async {
    service.answer = (_) => _stats(test: _view(phase: TestPhase.done));
    final c = await loaded();
    final actions = c.read(toleranceTestActionsProvider);
    final done = _view(phase: TestPhase.done);
    repo.completeError = const TestNotEnded();

    expect(await actions.completeIfDone(done), isFalse);

    repo.completeError = null;
    expect(await actions.completeIfDone(done), isTrue);
    expect(repo.completeCalls, 2);
  });
}
