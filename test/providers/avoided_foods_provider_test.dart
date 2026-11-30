import 'dart:async';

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

  /// What fetchProfile does: plain loading (no previous value), then data.
  void startFetch() => state = const AsyncLoading();
  void finishFetch() => state = AsyncData(_profile);
  void set(UserProfile p) => state = AsyncData(p);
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
  bool failFetch = false;
  final deleted = <String>[];

  @override
  Future<List<Map<String, dynamic>>> fetch(String userId) async {
    fetches++;
    if (failFetch) throw Exception('offline');
    return stored;
  }

  Future<void>? addGate;

  @override
  Future<Map<String, dynamic>?> add({
    required String userId,
    required TestSubject subject,
    required AvoidSource source,
    String? testId,
  }) async {
    adds++;
    if (addGate != null) await addGate;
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

    test('duplicate already in the list: the server ignores it, the list '
        'keeps one row', () async {
      service
        ..stored = [row('a')]
        ..onAdd = () => null;
      final c = make();
      await c.read(avoidedFoodsProvider.future);
      expect(await c.read(avoidedFoodsProvider.notifier).avoid(onion), isTrue);
      expect(service.adds, 1);
      expect(c.read(avoidedFoodsProvider).value!.single.id, 'a');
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

  test(
    'a profile reload keeps the list: still available, no refetch',
    () async {
      service.stored = [row('a')];
      final c = make();
      c.listen(avoidedFoodsProvider, (_, _) {});
      await c.read(avoidedFoodsProvider.future);
      final profile = c.read(profileProvider.notifier) as _Profile;
      profile.startFetch();
      await Future<void>.delayed(Duration.zero);
      expect(c.read(avoidListAvailableProvider), isTrue);
      expect(c.read(avoidedFoodsProvider).value, hasLength(1));
      profile.finishFetch();
      await Future<void>.delayed(Duration.zero);
      expect(c.read(avoidedFoodsProvider).value, hasLength(1));
      expect(service.fetches, 1);
    },
  );

  test('a failed load is an error, never an empty list; avoid loads it '
      'again first', () async {
    service
      ..stored = [row('a')]
      ..failFetch = true;
    final c = make();
    c.listen(avoidedFoodsProvider, (_, _) {});
    await expectLater(c.read(avoidedFoodsProvider.future), throwsException);
    expect(c.read(avoidedFoodsProvider).hasError, isTrue);
    expect(avoidListLoaded(c.read(avoidedFoodsProvider)), isFalse);

    service
      ..failFetch = false
      ..onAdd = () => row('srv', key: 'laktose', name: 'Laktose');
    expect(
      await c
          .read(avoidedFoodsProvider.notifier)
          .avoid(const TestSubject('ingredient', 'laktose', 'Laktose')),
      isTrue,
    );
    expect(
      c.read(avoidedFoodsProvider).value!.map((f) => f.subject.name),
      unorderedEquals(['Zwiebel', 'Laktose']),
    );
  });

  test('a failed load after the list opened (consent given) is an error, '
      'not the earlier placeholder []; avoid loads it again', () async {
    service
      ..stored = [row('a')]
      ..failFetch = true;
    final c = make(consent: false);
    c.listen(avoidedFoodsProvider, (_, _) {});
    expect(await c.read(avoidedFoodsProvider.future), isEmpty);
    (c.read(profileProvider.notifier) as _Profile).set(
      testUserProfile(
        hasHealthConsent: true,
        privacyPolicyVersion: '2026-12-16',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    final failed = c.read(avoidedFoodsProvider);
    expect(failed.hasError, isTrue);
    expect(avoidListLoaded(failed), isFalse);

    service
      ..failFetch = false
      ..onAdd = () => row('srv', key: 'laktose', name: 'Laktose');
    await c
        .read(avoidedFoodsProvider.notifier)
        .avoid(const TestSubject('ingredient', 'laktose', 'Laktose'));
    expect(
      c.read(avoidedFoodsProvider).value!.map((f) => f.subject.name),
      unorderedEquals(['Zwiebel', 'Laktose']),
    );
  });

  test('avoid relies on the server\'s ignore-duplicates upsert, not on a '
      'stale list', () async {
    service.stored = [row('a')];
    final c = make();
    await c.read(avoidedFoodsProvider.future);
    // Removed on another device; the list here is stale.
    service
      ..stored = []
      ..onAdd = () => row('new');
    expect(await c.read(avoidedFoodsProvider.notifier).avoid(onion), isTrue);
    expect(service.adds, 1);
    expect(c.read(avoidedFoodsProvider).value!.single.id, 'new');
  });

  test('a pending row (not stored yet) can\'t be removed: no non-uuid '
      'delete', () async {
    final gate = Completer<void>();
    service.onAdd = () => row('srv');
    final c = make();
    await c.read(avoidedFoodsProvider.future);
    service.addGate = gate.future;
    final adding = c.read(avoidedFoodsProvider.notifier).avoid(onion);
    await Future<void>.delayed(Duration.zero);
    final pending = c.read(avoidedFoodsProvider).value!.single;
    expect(pending.isPending, isTrue);
    expect(
      await c.read(avoidedFoodsProvider.notifier).stopAvoiding(pending.id),
      isFalse,
    );
    expect(service.deleted, isEmpty);
    gate.complete();
    await adding;
    expect(c.read(avoidedFoodsProvider).value!.single.isPending, isFalse);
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
