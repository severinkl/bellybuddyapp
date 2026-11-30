import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';

import '../helpers/mocks.dart';

void main() {
  late MockEdgeFunctionService edge;
  late PatternStatsService service;

  setUp(() {
    edge = MockEdgeFunctionService();
    service = PatternStatsService(edge);
  });

  test('fetchTests posts tolerance-tests and parses test and tested', () async {
    when(() => edge.invoke('tolerance-tests')).thenAnswer(
      (_) async => {
        'test': {
          'id': 't1',
          'kind': 'ingredient',
          'key': 'zwiebel',
          'name': 'Zwiebel',
          'origin': 'picked',
          'status': 'completed',
          'phase': 'done',
          'starts_on': '2026-11-10',
          'leave_out_days': 5,
          'reintro_days': 3,
          'day_index': 8,
          'days': <Object>[],
          'result': {
            'without': {'good': 4, 'counted': 5},
            'with': {'good': 1, 'counted': 3},
            'outcome': 'worse',
            'not_kept': 0,
            'not_eaten': 0,
          },
        },
        'tested': [
          {
            'kind': 'ingredient',
            'key': 'zwiebel',
            'name': 'Zwiebel',
            'outcome': 'worse',
            'ended_on': '2026-11-18',
          },
        ],
      },
    );

    final tests = await service.fetchTests();

    expect(tests, isNotNull);
    expect(tests!.test?.id, 't1');
    expect(tests.test?.result?.outcome, TestOutcome.worse);
    expect(tests.hasUnreadableTest, isFalse);
    expect(tests.tested.single.outcome, TestOutcome.worse);
    expect(tests.tested.single.endedOn, DateTime(2026, 11, 18));
  });

  test('fetchTests: no test is null, an unreadable one is marked', () async {
    when(
      () => edge.invoke('tolerance-tests'),
    ).thenAnswer((_) async => {'test': null, 'tested': <Object>[]});
    final none = await service.fetchTests();
    expect(none!.test, isNull);
    expect(none.hasUnreadableTest, isFalse);
    expect(none.tested, isEmpty);

    when(() => edge.invoke('tolerance-tests')).thenAnswer(
      (_) async => {
        'test': {'id': 't1', 'phase': 'later'},
        'tested': <Object>[],
      },
    );
    final odd = await service.fetchTests();
    expect(odd!.test, isNull);
    expect(odd.hasUnreadableTest, isTrue);
  });

  test('fetchTests: 403 (no health consent) is null, not a failure', () async {
    when(() => edge.invoke('tolerance-tests')).thenThrow(
      const FunctionException(
        status: 403,
        details: {'error': 'Keine Einwilligung.'},
      ),
    );
    expect(await service.fetchTests(), isNull);
  });

  test('fetchTests rethrows other failures', () async {
    when(() => edge.invoke('tolerance-tests')).thenThrow(
      const FunctionException(status: 500, details: {'error': 'kaputt'}),
    );
    expect(service.fetchTests(), throwsA(isA<FunctionException>()));
  });
}
