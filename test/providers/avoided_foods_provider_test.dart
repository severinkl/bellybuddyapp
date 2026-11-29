import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/models/avoided_food.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/avoided_foods_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/services/avoided_food_service.dart';

import '../helpers/fixtures.dart';
import '../helpers/riverpod_helpers.dart';

class _Profile extends ProfileNotifier {
  _Profile(this._profile);
  final UserProfile? _profile;

  @override
  AsyncValue<UserProfile?> build() => AsyncData(_profile);
}

Map<String, dynamic> row(
  String id, {
  String kind = 'ingredient',
  String key = 'zwiebel',
  String name = 'Zwiebel',
  String source = 'manual',
}) => {
  'id': id,
  'subject_kind': kind,
  'subject_key': key,
  'subject_name': name,
  'source': source,
  'test_id': source == 'test' ? 't1' : null,
  'created_at': '2026-12-16T10:00:00+00:00',
};

class FakeService implements AvoidedFoodService {
  List<Map<String, dynamic>> stored = [];
  Map<String, dynamic>? Function() onAdd = () => row('srv');
  Future<void> Function(String id) onDelete = (_) async {};
  int fetches = 0;
  int adds = 0;
  final deleted = <String>[];

  @override
  Future<List<Map<String, dynamic>>> fetch(String userId) async {
    fetches++;
    return stored;
  }

  @override
  Future<Map<String, dynamic>?> add({
    required String userId,
    required TestSubject subject,
    required AvoidSource source,
    String? testId,
  }) async {
    adds++;
    return onAdd();
  }

  @override
  Future<void> delete(String id) {
    deleted.add(id);
    return onDelete(id);
  }
}

void main() {
  late FakeService service;
  const onion = TestSubject('ingredient', 'zwiebel', 'Zwiebel');

  ProviderContainer make({
    String? userId = testUserId,
    String? policy = '2026-12-16',
    bool consent = true,
  }) {
    final profile = userId == null
        ? null
        : testUserProfile(
            hasHealthConsent: consent,
            privacyPolicyVersion: policy,
          );
    return createContainer(
      overrides: [
        avoidedFoodServiceProvider.overrideWithValue(service),
        SwitchableUserId(userId).override,
        profileProvider.overrideWith(() => _Profile(profile)),
      ],
    );
  }

  setUp(() => service = FakeService());

  group('avoidListAvailableProvider', () {
    test('newer policy with consent: available', () {
      expect(make().read(avoidListAvailableProvider), isTrue);
    });
    test('policy equal to the threshold: unavailable', () {
      expect(
        make(policy: '2026-12-15').read(avoidListAvailableProvider),
        isFalse,
      );
    });
    test('older policy, no consent, signed out: unavailable', () {
      expect(
        make(policy: '2026-01-01').read(avoidListAvailableProvider),
        isFalse,
      );
      expect(make(consent: false).read(avoidListAvailableProvider), isFalse);
      expect(make(userId: null).read(avoidListAvailableProvider), isFalse);
    });
  });

  group('available', () {
    test('loads the list', () async {
      service.stored = [row('a')];
      final c = make();
      final list = await c.read(avoidedFoodsProvider.future);
      expect(list.single.subject, onion);
      expect(list.single.source, AvoidSource.manual);
    });

    test('avoid adds; the stored row replaces the local one', () async {
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      expect(await c.read(avoidedFoodsProvider.notifier).avoid(onion), isTrue);
      expect(c.read(avoidedFoodsProvider).value!.single.id, 'srv');
    });

    test('avoid with source test keeps the test id', () async {
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      service.onAdd = () => row('srv', source: 'test');
      await c
          .read(avoidedFoodsProvider.notifier)
          .avoid(onion, source: AvoidSource.test, testId: 't1');
      final f = c.read(avoidedFoodsProvider).value!.single;
      expect(f.source, AvoidSource.test);
      expect(f.testId, 't1');
    });

    test('duplicate already in the list: no server call', () async {
      service.stored = [row('a')];
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      expect(await c.read(avoidedFoodsProvider.notifier).avoid(onion), isTrue);
      expect(service.adds, 0);
      expect(c.read(avoidedFoodsProvider).value, hasLength(1));
    });

    test('duplicate on the server only: list reloaded, not doubled', () async {
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      service.stored = [row('other-device')];
      service.onAdd = () => null;
      await c.read(avoidedFoodsProvider.notifier).avoid(onion);
      expect(c.read(avoidedFoodsProvider).value!.single.id, 'other-device');
    });

    test('failed add: list as before, false', () async {
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      service.onAdd = () =>
          throw const PostgrestException(message: 'denied', code: '42501');
      expect(await c.read(avoidedFoodsProvider.notifier).avoid(onion), isFalse);
      expect(c.read(avoidedFoodsProvider).value, isEmpty);
    });

    test('stopAvoiding removes; failure brings it back', () async {
      service.stored = [row('a'), row('b', key: 'k', name: 'K')];
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      final n = c.read(avoidedFoodsProvider.notifier);
      expect(await n.stopAvoiding('a'), isTrue);
      expect(service.deleted, ['a']);
      expect(c.read(avoidedFoodsProvider).value!.single.id, 'b');

      service.onDelete = (_) async => throw Exception('x');
      expect(await n.stopAvoiding('b'), isFalse);
      expect(c.read(avoidedFoodsProvider).value!.single.id, 'b');
    });
  });

  group('unavailable', () {
    Future<void> expectNoOps(ProviderContainer c) async {
      service.stored = [row('a')];
      expect(await c.read(avoidedFoodsProvider.future), isEmpty);
      final n = c.read(avoidedFoodsProvider.notifier);
      expect(await n.avoid(onion), isFalse);
      expect(await n.stopAvoiding('a'), isFalse);
      expect(service.fetches + service.adds + service.deleted.length, 0);
      expect(c.read(avoidedFoodsProvider).value, isEmpty);
    }

    test('old policy: empty list, no server calls, no-ops', () async {
      await expectNoOps(make(policy: '2026-12-15'));
    });

    test('no consent: empty list, no server calls, no-ops', () async {
      await expectNoOps(make(consent: false));
    });

    test('profile still loading: empty list, no-ops', () async {
      final c = createContainer(
        overrides: [
          avoidedFoodServiceProvider.overrideWithValue(service),
          SwitchableUserId(testUserId).override,
          profileProvider.overrideWith(_LoadingProfile.new),
        ],
      );
      await expectNoOps(c);
    });

    test('signed out: empty list, no fetch', () async {
      final c = make(userId: null);
      expect(await c.read(avoidedFoodsProvider.future), isEmpty);
      expect(await c.read(avoidedFoodsProvider.notifier).avoid(onion), isFalse);
      expect(service.fetches + service.adds, 0);
    });
  });

  test('stopAvoiding with a stale id: false, no server call', () async {
    service.stored = [row('a')];
    final c = make();
    await c.read(avoidedFoodsProvider.future);
    expect(
      await c.read(avoidedFoodsProvider.notifier).stopAvoiding('x'),
      isFalse,
    );
    expect(service.deleted, isEmpty);
    expect(c.read(avoidedFoodsProvider).value, hasLength(1));
  });

  test('stopAvoiding before the list is loaded loads it first', () async {
    service.stored = [row('a')];
    final c = make();
    expect(
      await c.read(avoidedFoodsProvider.notifier).stopAvoiding('a'),
      isTrue,
    );
    expect(service.deleted, ['a']);
  });

  test('unknown source reads as manual, list still loads', () async {
    service.stored = [row('a', source: 'future'), row('b', source: 'test')];
    final c = make();
    final list = await c.read(avoidedFoodsProvider.future);
    expect(list.map((f) => f.source), [AvoidSource.manual, AvoidSource.test]);
  });
}

class _LoadingProfile extends ProfileNotifier {
  @override
  AsyncValue<UserProfile?> build() => const AsyncLoading();
}
