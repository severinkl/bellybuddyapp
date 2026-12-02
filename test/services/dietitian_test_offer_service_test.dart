import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/services/dietitian_test_offer_service.dart';
import 'package:belly_buddy/services/edge_function_service.dart';

class _MockEdge extends Mock implements EdgeFunctionService {}

void main() {
  late _MockEdge edge;
  late DietitianTestOfferService service;

  setUp(() {
    edge = _MockEdge();
    service = DietitianTestOfferService(edge);
  });

  test('fetch lists via the action and parses the offers', () async {
    when(
      () => edge.invoke('tolerance-test-offers', body: {'action': 'list'}),
    ).thenAnswer(
      (_) async => {
        'offers': [
          {
            'id': 'o1',
            'subject_name': 'Zwiebel',
            'subject_key': 'zwiebel',
            'starts_on': '2026-12-05',
            'dietitian_name': 'Julia Berger',
          },
          {'subject_name': 'kaputt'},
        ],
      },
    );
    final offers = await service.fetch();
    expect(offers.map((o) => o.id), ['o1']);
  });

  test('fetch with no offers key is empty', () async {
    when(
      () => edge.invoke('tolerance-test-offers', body: {'action': 'list'}),
    ).thenAnswer((_) async => {});
    expect(await service.fetch(), isEmpty);
  });

  test('answer sends the action, id and answer', () async {
    when(
      () => edge.invoke('tolerance-test-offers', body: any(named: 'body')),
    ).thenAnswer((_) async => {});
    await service.answer('o1', accept: true);
    await service.answer('o1', accept: false);
    verify(
      () => edge.invoke(
        'tolerance-test-offers',
        body: {'action': 'answer', 'id': 'o1', 'answer': 'accept'},
      ),
    ).called(1);
    verify(
      () => edge.invoke(
        'tolerance-test-offers',
        body: {'action': 'answer', 'id': 'o1', 'answer': 'decline'},
      ),
    ).called(1);
  });

  test('a refusal is rethrown', () async {
    when(
      () => edge.invoke('tolerance-test-offers', body: any(named: 'body')),
    ).thenThrow(const FunctionException(status: 409, details: {'error': 'x'}));
    expect(
      () => service.answer('o1', accept: true),
      throwsA(isA<FunctionException>()),
    );
  });
}
