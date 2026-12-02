import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/models/dietitian_test_offer.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/dietitian_test_offer_provider.dart';
import 'package:belly_buddy/providers/tolerance_test_provider.dart';
import 'package:belly_buddy/services/dietitian_test_offer_service.dart';
import 'package:belly_buddy/utils/error_copy.dart';

import '../helpers/fake_dietitian_test_offer_service.dart';
import '../helpers/riverpod_helpers.dart';

final _offer = DietitianTestOffer(
  id: 'o1',
  dietitianName: 'Julia Berger',
  subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
  startsOn: DateTime(2026, 12, 5),
);

final class _Actions extends ToleranceTestActions {
  _Actions(super.ref);
  int refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;
}

ProviderContainer _container(
  FakeDietitianTestOfferService service, {
  String? userId = 'u1',
}) {
  final c = createContainer(
    overrides: [
      currentUserIdProvider.overrideWithValue(userId),
      dietitianTestOfferServiceProvider.overrideWithValue(service),
      toleranceTestActionsProvider.overrideWith(_Actions.new),
    ],
  );
  return c;
}

void main() {
  test('the first open offer is shown', () async {
    final c = _container(FakeDietitianTestOfferService(offers: [_offer]));
    expect(await c.read(dietitianTestOfferProvider.future), _offer);
  });

  test('no offer, signed out or a failed fetch show none', () async {
    expect(
      await _container(
        FakeDietitianTestOfferService(),
      ).read(dietitianTestOfferProvider.future),
      isNull,
    );
    final out = FakeDietitianTestOfferService(offers: [_offer]);
    expect(
      await _container(
        out,
        userId: null,
      ).read(dietitianTestOfferProvider.future),
      isNull,
    );
    expect(out.fetches, 0);
    final failing = FakeDietitianTestOfferService()
      ..fetchError = Exception('offline');
    final c = _container(failing);
    await expectLater(
      c.read(dietitianTestOfferProvider.future),
      throwsException,
    );
    expect(c.read(dietitianTestOfferProvider).value, isNull);
  });

  test('accepting posts, drops the offer and refreshes the test', () async {
    final service = FakeDietitianTestOfferService(offers: [_offer]);
    final c = _container(service);
    await c.read(dietitianTestOfferProvider.future);
    final error = await c
        .read(dietitianTestOfferProvider.notifier)
        .answer(accept: true);
    expect(error, isNull);
    expect(service.answers, [('o1', true)]);
    expect(c.read(dietitianTestOfferProvider).value, isNull);
    expect((c.read(toleranceTestActionsProvider) as _Actions).refreshes, 1);
  });

  test('declining posts and drops the offer without a refresh', () async {
    final service = FakeDietitianTestOfferService(offers: [_offer]);
    final c = _container(service);
    await c.read(dietitianTestOfferProvider.future);
    await c.read(dietitianTestOfferProvider.notifier).answer(accept: false);
    expect(service.answers, [('o1', false)]);
    expect(c.read(dietitianTestOfferProvider).value, isNull);
    expect((c.read(toleranceTestActionsProvider) as _Actions).refreshes, 0);
  });

  test(
    'a refusal returns core\'s message, keeps the offer and reloads',
    () async {
      final service = FakeDietitianTestOfferService(offers: [_offer]);
      final c = _container(service);
      await c.read(dietitianTestOfferProvider.future);
      service.answerError = const FunctionException(
        status: 409,
        details: {'error': 'Es läuft schon ein Test.'},
      );
      final error = await c
          .read(dietitianTestOfferProvider.notifier)
          .answer(accept: true);
      expect(error, 'Es läuft schon ein Test.');
      await Future<void>.delayed(Duration.zero);
      expect((c.read(toleranceTestActionsProvider) as _Actions).refreshes, 0);
      await c.read(dietitianTestOfferProvider.future);
      expect(service.fetches, 2);
    },
  );

  test(
    'another failure gets the generic message and keeps the offer',
    () async {
      final service = FakeDietitianTestOfferService(offers: [_offer])
        ..answerError = Exception('offline');
      final c = _container(service);
      await c.read(dietitianTestOfferProvider.future);
      final error = await c
          .read(dietitianTestOfferProvider.notifier)
          .answer(accept: true);
      expect(error, ErrorCopy.generic);
      expect(c.read(dietitianTestOfferProvider).value, _offer);
    },
  );
}
