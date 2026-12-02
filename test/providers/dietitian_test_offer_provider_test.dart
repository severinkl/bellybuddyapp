import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/models/dietitian_test_offer.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/current_test_provider.dart';
import 'package:belly_buddy/providers/dietitian_test_offer_provider.dart';
import 'package:belly_buddy/providers/tolerance_test_provider.dart';
import 'package:belly_buddy/services/dietitian_test_offer_service.dart';
import 'package:belly_buddy/utils/error_copy.dart';

import '../helpers/fake_dietitian_test_offer_service.dart';
import '../helpers/riverpod_helpers.dart';

DietitianTestOffer _offer([String id = 'o1']) => DietitianTestOffer(
  id: id,
  dietitianName: 'Julia Berger',
  subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
  startsOn: DateTime(2026, 12, 5),
);

ToleranceTestView _test(TestPhase phase, {String status = 'active'}) =>
    ToleranceTestView(
      id: 't1',
      subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
      origin: 'picked',
      status: status,
      phase: phase,
      startsOn: DateTime(2026, 11, 20),
      leaveOutDays: 5,
      reintroDays: 3,
      dayIndex: 0,
      days: const [],
    );

final class _Actions extends ToleranceTestActions {
  _Actions(super.ref);
  int refreshes = 0;
  final completed = <ToleranceTestView?>[];

  @override
  Future<void> refresh() async => refreshes++;

  @override
  Future<bool> completeIfDone(ToleranceTestView? test) async {
    completed.add(test);
    return true;
  }
}

ProviderContainer _container(
  FakeDietitianTestOfferService service, {
  String? userId = 'u1',
  ToleranceTestView? test,
}) => createContainer(
  overrides: [
    currentUserIdProvider.overrideWithValue(userId),
    dietitianTestOfferServiceProvider.overrideWithValue(service),
    toleranceTestActionsProvider.overrideWith(_Actions.new),
    currentTestProvider.overrideWithValue(test),
  ],
);

_Actions _actions(ProviderContainer c) =>
    c.read(toleranceTestActionsProvider) as _Actions;

Future<void> _load(ProviderContainer c) =>
    c.read(dietitianTestOfferProvider.future);

DietitianTestOffer? _shown(ProviderContainer c) =>
    c.read(shownDietitianTestOfferProvider);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('the first open offer is shown', () async {
    final c = _container(
      FakeDietitianTestOfferService(offers: [_offer(), _offer('o2')]),
    );
    await _load(c);
    expect(_shown(c)?.id, 'o1');
  });

  test('no offer, signed out or a failed fetch show none', () async {
    final none = _container(FakeDietitianTestOfferService());
    await _load(none);
    expect(_shown(none), isNull);

    final out = FakeDietitianTestOfferService(offers: [_offer()]);
    final signedOut = _container(out, userId: null);
    await _load(signedOut);
    expect(_shown(signedOut), isNull);
    expect(out.fetches, 0);

    final failing = FakeDietitianTestOfferService()
      ..fetchError = Exception('offline');
    final c = _container(failing);
    await expectLater(_load(c), throwsException);
    expect(_shown(c), isNull);
  });

  test(
    'accepting posts, shows the next offer and refreshes the test',
    () async {
      final service = FakeDietitianTestOfferService(
        offers: [_offer(), _offer('o2')],
      );
      final c = _container(service);
      await _load(c);
      expect(
        await c.read(dietitianTestOfferProvider.notifier).answer(accept: true),
        isNull,
      );
      expect(service.answers, [('o1', true)]);
      expect(_shown(c)?.id, 'o2');
      await _settle();
      expect(_actions(c).refreshes, 1);
    },
  );

  test('declining posts and drops the offer without a test refresh', () async {
    final service = FakeDietitianTestOfferService(offers: [_offer()]);
    final c = _container(service);
    await _load(c);
    await c.read(dietitianTestOfferProvider.notifier).answer(accept: false);
    expect(service.answers, [('o1', false)]);
    expect(_shown(c), isNull);
    await _settle();
    expect(_actions(c).refreshes, 0);
  });

  test('accepting completes an active test that is over first', () async {
    final done = _test(TestPhase.done);
    final c = _container(
      FakeDietitianTestOfferService(offers: [_offer()]),
      test: done,
    );
    await _load(c);
    await c.read(dietitianTestOfferProvider.notifier).answer(accept: true);
    expect(_actions(c).completed, [done]);
  });

  test('declining does not touch the current test', () async {
    final c = _container(
      FakeDietitianTestOfferService(offers: [_offer()]),
      test: _test(TestPhase.done),
    );
    await _load(c);
    await c.read(dietitianTestOfferProvider.notifier).answer(accept: false);
    expect(_actions(c).completed, isEmpty);
  });

  test(
    'a refusal returns core\'s message, keeps the offer and reloads',
    () async {
      final service = FakeDietitianTestOfferService(offers: [_offer()]);
      final c = _container(service);
      await _load(c);
      service.answerError = const FunctionException(
        status: 409,
        details: {'error': 'Es läuft schon ein Test.'},
      );
      final error = await c
          .read(dietitianTestOfferProvider.notifier)
          .answer(accept: true);
      expect(error, 'Es läuft schon ein Test.');
      await _settle();
      expect(_actions(c).refreshes, 0);
      expect(service.fetches, 2);
    },
  );

  test('only core\'s error text is shown, never its message field', () async {
    final service = FakeDietitianTestOfferService(offers: [_offer()])
      ..answerError = const FunctionException(
        status: 500,
        details: {'message': 'internal detail'},
      );
    final c = _container(service);
    await _load(c);
    final error = await c
        .read(dietitianTestOfferProvider.notifier)
        .answer(accept: true);
    expect(error, ErrorCopy.generic);
  });

  test(
    'another failure gets the generic message and keeps the offer',
    () async {
      final service = FakeDietitianTestOfferService(offers: [_offer()])
        ..answerError = Exception('offline');
      final c = _container(service);
      await _load(c);
      final error = await c
          .read(dietitianTestOfferProvider.notifier)
          .answer(accept: true);
      expect(error, ErrorCopy.generic);
      expect(_shown(c)?.id, 'o1');
    },
  );

  test(
    'a refresh that was under way when the answer landed is dropped',
    () async {
      final service = FakeDietitianTestOfferService(offers: [_offer()]);
      final c = _container(service);
      await _load(c);
      final gate = Completer<void>();
      service.gate = gate.future;
      final stale = c.read(dietitianTestOfferProvider.notifier).refresh();
      await _settle();
      service.gate = null;
      await c.read(dietitianTestOfferProvider.notifier).answer(accept: false);
      expect(_shown(c), isNull);
      gate.complete();
      await stale;
      expect(_shown(c), isNull);
    },
  );

  test('the tapped answer is in flight, then none', () async {
    final service = FakeDietitianTestOfferService(offers: [_offer()]);
    final c = _container(service);
    await _load(c);
    final gate = Completer<void>();
    service.answerGate = gate.future;
    final future = c
        .read(dietitianTestOfferProvider.notifier)
        .answer(accept: false);
    await _settle();
    expect(c.read(dietitianTestOfferAnsweringProvider), false);
    gate.complete();
    await future;
    expect(c.read(dietitianTestOfferAnsweringProvider), isNull);
  });
}
