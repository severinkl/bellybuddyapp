import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/services/journey_days_service.dart';

import '../helpers/mocks.dart';

/// An RPC call that resolves with [_future] (a scalar, unlike a row list).
class _Scalar extends Mock implements PostgrestFilterBuilder<dynamic> {
  _Scalar(this._future);

  final Future<dynamic> _future;

  @override
  Future<R> then<R>(
    FutureOr<R> Function(dynamic value) onValue, {
    Function? onError,
  }) => _future.then(onValue, onError: onError);
}

void main() {
  late MockSupabaseClient client;
  late JourneyDaysService service;

  setUp(() {
    client = MockSupabaseClient();
    service = JourneyDaysService(client);
  });

  void answer(Future<dynamic> Function() f) => when(
    () => client.rpc<dynamic>('journey_days', params: any(named: 'params')),
  ).thenAnswer((_) => _Scalar(f()));

  test('POSTs journey_days with {} and reads the count', () async {
    answer(() async => 14);

    expect(await service.fetch(), 14);
    verify(
      () => client.rpc<dynamic>('journey_days', params: const {}),
    ).called(1);
  });

  test('not deployed yet (PGRST202 / 404): unknown, quietly', () async {
    answer(
      () async => throw const PostgrestException(
        message: 'Could not find the function',
        code: 'PGRST202',
      ),
    );
    expect(await service.fetch(), isNull);

    answer(
      () async => throw const PostgrestException(message: 'nf', code: '404'),
    );
    expect(await service.fetch(), isNull);
  });

  test('offline or any other failure: unknown, never throws', () async {
    answer(() async => throw Exception('SocketException'));
    expect(await service.fetch(), isNull);

    answer(() async => 'not a number');
    expect(await service.fetch(), isNull);
  });
}
