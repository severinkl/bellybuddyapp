import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/alternative_choice.dart';
import 'package:belly_buddy/models/replacement_ingredient.dart';
import 'package:belly_buddy/providers/alternative_choices_provider.dart';
import 'package:belly_buddy/services/alternative_choice_service.dart';

import '../helpers/fixtures.dart';
import '../helpers/riverpod_helpers.dart';

Map<String, dynamic> row(
  String id, {
  String ing = 'i1',
  String rep = 'r1',
  String choice = 'try',
  String at = '2026-11-27T10:00:00+00:00',
  String? chosenAt,
}) => {
  'id': id,
  'ingredient_id': ing,
  'replacement_ingredient_id': rep,
  'choice': choice,
  'created_at': at,
  'chosen_at': chosenAt ?? at,
  'ingredient': {'name': 'Zwiebel'},
  'replacement': {'name': 'Lauch'},
};

class FakeService implements AlternativeChoiceService {
  Future<List<Map<String, dynamic>>> Function(String userId) onFetch =
      (_) async => [];
  Future<Map<String, dynamic>> Function() onUpsert = () async => row('srv');
  Future<void> Function(String id) onDelete = (_) async {};
  int fetches = 0;
  final deleted = <String>[];

  @override
  Future<List<Map<String, dynamic>>> fetch(String userId) {
    fetches++;
    return onFetch(userId);
  }

  @override
  Future<Map<String, dynamic>> upsert({
    required String userId,
    required String ingredientId,
    required String replacementId,
    required AlternativeChoiceKind kind,
  }) => onUpsert();

  @override
  Future<void> delete(String id) {
    deleted.add(id);
    return onDelete(id);
  }
}

void main() {
  late FakeService service;
  late SwitchableUserId user;

  ProviderContainer make({String? userId = testUserId}) {
    user = SwitchableUserId(userId);
    return createContainer(
      overrides: [
        alternativeChoiceServiceProvider.overrideWithValue(service),
        user.override,
      ],
    );
  }

  const rep = ReplacementIngredient(id: 'r1', name: 'Lauch');

  setUp(() => service = FakeService());

  test('signed out: empty list, no fetch', () async {
    final c = make(userId: null);
    expect(await c.read(alternativeChoicesProvider.future), isEmpty);
    expect(service.fetches, 0);
  });

  test('choose tryIt: in state at once; server row replaces it', () async {
    final c = make();
    await c.read(alternativeChoicesProvider.future);
    final held = Completer<Map<String, dynamic>>();
    service.onUpsert = () => held.future;

    final result = c
        .read(alternativeChoicesProvider.notifier)
        .choose(
          ingredientId: 'i1',
          ingredientName: 'Zwiebel',
          replacement: rep,
          kind: AlternativeChoiceKind.tryIt,
        );
    final during = c.read(alternativeChoicesProvider).value!;
    expect(during, hasLength(1));
    expect(during.single.replacementName, 'Lauch');
    expect(c.read(chosenAlternativesProvider), {('i1', 'r1')});

    held.complete(row('srv'));
    expect(await result, isTrue);
    final after = c.read(alternativeChoicesProvider).value!;
    expect(after.map((e) => e.id), ['srv']);
    expect(c.read(chosenAlternativesProvider), {('i1', 'r1')});
  });

  test('choose replaces an existing row for the same pair', () async {
    service.onFetch = (_) async => [row('old', choice: 'skip')];
    final c = make();
    await c.read(alternativeChoicesProvider.future);
    service.onUpsert = () async => row('old');

    await c
        .read(alternativeChoicesProvider.notifier)
        .choose(
          ingredientId: 'i1',
          ingredientName: 'Zwiebel',
          replacement: rep,
          kind: AlternativeChoiceKind.tryIt,
        );
    final list = c.read(alternativeChoicesProvider).value!;
    expect(list, hasLength(1));
    expect(list.single.kind, AlternativeChoiceKind.tryIt);
  });

  test('choose: a changed verdict is chosen now at once, the same one '
      'again keeps its time; the row keeps its created_at', () async {
    const at = '2026-11-01T10:00:00+00:00';
    service.onFetch = (_) async => [row('old', choice: 'skip', at: at)];
    final c = make();
    await c.read(alternativeChoicesProvider.future);
    final held = Completer<Map<String, dynamic>>();
    service.onUpsert = () => held.future;
    final notifier = c.read(alternativeChoicesProvider.notifier);

    final before = DateTime.now().toUtc();
    final result = notifier.choose(
      ingredientId: 'i1',
      ingredientName: 'Zwiebel',
      replacement: rep,
      kind: AlternativeChoiceKind.tryIt,
    );
    final during = c.read(alternativeChoicesProvider).value!.single;
    expect(during.createdAt, DateTime.parse(at));
    expect(during.chosenAt.isBefore(before), isFalse);
    held.complete(row('old', at: at, chosenAt: '2026-11-30T10:00:00+00:00'));
    await result;

    service.onUpsert = () => Completer<Map<String, dynamic>>().future;
    unawaited(
      notifier.choose(
        ingredientId: 'i1',
        ingredientName: 'Zwiebel',
        replacement: rep,
        kind: AlternativeChoiceKind.tryIt,
      ),
    );
    expect(
      c.read(alternativeChoicesProvider).value!.single.chosenAt,
      DateTime.utc(2026, 11, 30, 10),
    );
  });

  test('choose fails: state as before, returns false', () async {
    service.onFetch = (_) async => [row('old', ing: 'i9', rep: 'r9')];
    final c = make();
    await c.read(alternativeChoicesProvider.future);
    service.onUpsert = () async => throw Exception('boom');

    final ok = await c
        .read(alternativeChoicesProvider.notifier)
        .choose(
          ingredientId: 'i1',
          ingredientName: 'Zwiebel',
          replacement: rep,
          kind: AlternativeChoiceKind.tryIt,
        );
    expect(ok, isFalse);
    expect(c.read(alternativeChoicesProvider).value!.map((e) => e.id), ['old']);
  });

  test('retryIfFailed after a failed first load: fetches again and '
      'loads; once loaded it fetches nothing more', () async {
    var fail = true;
    service.onFetch = (_) async {
      if (fail) throw Exception('offline');
      return [row('old')];
    };
    final c = make();
    c.listen(alternativeChoicesProvider, (_, _) {});
    await expectLater(
      c.read(alternativeChoicesProvider.future),
      throwsA(anything),
    );
    expect(service.fetches, 1);

    fail = false;
    c.read(alternativeChoicesProvider.notifier).retryIfFailed();
    final list = await c.read(alternativeChoicesProvider.future);
    expect(list.map((e) => e.id), ['old']);
    expect(service.fetches, 2);

    c.read(alternativeChoicesProvider.notifier).retryIfFailed();
    await Future<void>.delayed(Duration.zero);
    expect(service.fetches, 2);
  });

  test('choose on a failed first load: retries the load once, then stores '
      'next to the loaded rows', () async {
    var fail = true;
    service.onFetch = (_) async {
      if (fail) throw Exception('offline');
      return [row('old', ing: 'i9', rep: 'r9')];
    };
    final c = make();
    c.listen(alternativeChoicesProvider, (_, _) {});
    await expectLater(
      c.read(alternativeChoicesProvider.future),
      throwsA(anything),
    );

    fail = false;
    final ok = await c
        .read(alternativeChoicesProvider.notifier)
        .choose(
          ingredientId: 'i1',
          ingredientName: 'Zwiebel',
          replacement: rep,
          kind: AlternativeChoiceKind.tryIt,
        );
    expect(ok, isTrue);
    expect(service.fetches, 2);
    expect(c.read(alternativeChoicesProvider).value!.map((e) => e.id), [
      'srv',
      'old',
    ]);
  });

  test('choose on a failed first load whose retry fails too: false, one '
      'retry only, nothing stored', () async {
    service.onFetch = (_) async => throw Exception('offline');
    var upserts = 0;
    service.onUpsert = () async {
      upserts++;
      return row('srv');
    };
    final c = make();
    c.listen(alternativeChoicesProvider, (_, _) {});
    await expectLater(
      c.read(alternativeChoicesProvider.future),
      throwsA(anything),
    );

    final ok = await c
        .read(alternativeChoicesProvider.notifier)
        .choose(
          ingredientId: 'i1',
          ingredientName: 'Zwiebel',
          replacement: rep,
          kind: AlternativeChoiceKind.tryIt,
        );
    expect(ok, isFalse);
    expect(service.fetches, 2);
    expect(upserts, 0);
  });

  test('choose fails over an existing row: the old row is restored', () async {
    service.onFetch = (_) async => [row('old', choice: 'skip')];
    final c = make();
    await c.read(alternativeChoicesProvider.future);
    service.onUpsert = () async => throw Exception('boom');

    final ok = await c
        .read(alternativeChoicesProvider.notifier)
        .choose(
          ingredientId: 'i1',
          ingredientName: 'Zwiebel',
          replacement: rep,
          kind: AlternativeChoiceKind.tryIt,
        );
    expect(ok, isFalse);
    final list = c.read(alternativeChoicesProvider).value!;
    expect(list.single.id, 'old');
    expect(list.single.kind, AlternativeChoiceKind.skip);
  });

  test(
    'remove deletes the row; failure restores it and returns false',
    () async {
      service.onFetch = (_) async => [row('a'), row('b', ing: 'i2')];
      final c = make();
      await c.read(alternativeChoicesProvider.future);
      final n = c.read(alternativeChoicesProvider.notifier);

      expect(await n.remove('a'), isTrue);
      expect(service.deleted, ['a']);
      expect(c.read(alternativeChoicesProvider).value!.map((e) => e.id), ['b']);

      service.onDelete = (_) async => throw Exception('boom');
      expect(await n.remove('b'), isFalse);
      expect(c.read(alternativeChoicesProvider).value!.map((e) => e.id), ['b']);
    },
  );

  test(
    'a fetch finishing after a switch to user B does not show A\'s choices',
    () async {
      final heldA = Completer<List<Map<String, dynamic>>>();
      service.onFetch = (id) =>
          id == 'user-a' ? heldA.future : Future.value([row('b1', ing: 'i2')]);
      final c = make(userId: 'user-a');
      final sub = c.listen(alternativeChoicesProvider, (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(Duration.zero);

      user.set(c, 'user-b');
      heldA.complete([row('a1')]);
      final list = await c.read(alternativeChoicesProvider.future);
      expect(list.map((e) => e.id), ['b1']);
    },
  );

  test('sign-out clears the choices', () async {
    service.onFetch = (_) async => [row('a1')];
    final c = make(userId: 'user-a');
    final sub = c.listen(alternativeChoicesProvider, (_, _) {});
    addTearDown(sub.close);
    expect(await c.read(alternativeChoicesProvider.future), hasLength(1));
    expect(c.read(chosenAlternativesProvider), hasLength(1));

    user.set(c, null);
    expect(await c.read(alternativeChoicesProvider.future), isEmpty);
    expect(c.read(chosenAlternativesProvider), isEmpty);
    expect(c.read(triedAlternativesProvider), isEmpty);
  });

  test(
    'a choose result arriving after a switch to user B is dropped',
    () async {
      final upsert = Completer<Map<String, dynamic>>();
      service.onUpsert = () => upsert.future;
      service.onFetch = (id) async =>
          id == 'user-a' ? [] : [row('b1', ing: 'i2')];
      final c = make(userId: 'user-a');
      final sub = c.listen(alternativeChoicesProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(alternativeChoicesProvider.future);

      final result = c
          .read(alternativeChoicesProvider.notifier)
          .choose(
            ingredientId: 'i1',
            ingredientName: 'Zwiebel',
            replacement: rep,
            kind: AlternativeChoiceKind.tryIt,
          );
      user.set(c, 'user-b');
      expect(
        (await c.read(alternativeChoicesProvider.future)).map((e) => e.id),
        ['b1'],
      );

      upsert.complete(row('a-stored'));
      expect(await result, isFalse);
      expect(c.read(alternativeChoicesProvider).value!.map((e) => e.id), [
        'b1',
      ]);
    },
  );

  test('a failed remove arriving after a switch to user B restores nothing '
      'into B\'s list', () async {
    final delete = Completer<void>();
    service.onDelete = (_) => delete.future;
    service.onFetch = (id) async =>
        id == 'user-a' ? [row('a1')] : [row('b1', ing: 'i2')];
    final c = make(userId: 'user-a');
    final sub = c.listen(alternativeChoicesProvider, (_, _) {});
    addTearDown(sub.close);
    await c.read(alternativeChoicesProvider.future);

    final result = c.read(alternativeChoicesProvider.notifier).remove('a1');
    user.set(c, 'user-b');
    await c.read(alternativeChoicesProvider.future);

    delete.completeError(Exception('offline'));
    expect(await result, isFalse);
    expect(c.read(alternativeChoicesProvider).value!.map((e) => e.id), ['b1']);
  });

  test(
    'triedAlternatives lists only tryIt rows, newest verdict first',
    () async {
      service.onFetch = (_) async => [
        row('new', ing: 'i1', at: '2026-11-27T12:00:00+00:00'),
        row('skip', ing: 'i2', choice: 'skip'),
        row('old', ing: 'i3', at: '2026-11-26T12:00:00+00:00'),
        // Created first, „Probiere ich" given last.
        row(
          'changed',
          ing: 'i4',
          at: '2026-11-20T12:00:00+00:00',
          chosenAt: '2026-11-28T12:00:00+00:00',
        ),
      ];
      final c = make();
      await c.read(alternativeChoicesProvider.future);
      expect(c.read(triedAlternativesProvider).map((e) => e.id), [
        'changed',
        'new',
        'old',
      ]);
      expect(c.read(chosenAlternativesProvider), hasLength(4));
    },
  );

  test('a „Passt für mich" is chosen (the review offers it no more) but not '
      '„Probiere ich"', () async {
    service.onFetch = (_) async => [
      row('fits', ing: 'i1', choice: 'fits'),
      row('try', ing: 'i2'),
    ];
    final c = make();
    await c.read(alternativeChoicesProvider.future);
    expect(c.read(triedAlternativesProvider).map((e) => e.id), ['try']);
    expect(c.read(chosenAlternativesProvider), {('i1', 'r1'), ('i2', 'r1')});
    expect(
      c.read(alternativeChoiceForPairProvider(('i1', 'r1')))?.kind,
      AlternativeChoiceKind.fits,
    );
    expect(c.read(alternativeChoiceForPairProvider(('i1', 'r9'))), isNull);
  });
}
