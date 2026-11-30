import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/models/drink_icon.dart';
import 'package:belly_buddy/services/drink_service.dart';

import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/supabase_mocks.dart';

/// Stubs [filter] so that `await filter` resolves with an empty list.
void _stubFilterFuture(MockPostgrestFilterBuilder filter) {
  when(
    () => filter.then<dynamic>(any(), onError: any(named: 'onError')),
  ).thenAnswer((inv) {
    final onValue = inv.positionalArguments[0] as Function;
    return Future<PostgrestList>.value([]).then((v) => onValue(v));
  });
}

Map<String, dynamic> _drinkRow({
  String id = 'water-id',
  String name = 'Wasser',
  String? addedByUserId,
}) => {'id': id, 'name': name, 'added_by_user_id': addedByUserId};

void main() {
  late MockSupabaseClient client;
  late DrinkService service;

  setUp(() {
    client = MockSupabaseClient();
    service = DrinkService(client);
  });

  group('DrinkService.fetchAll', () {
    test('hides archived drinks (archived_at is null)', () async {
      final fb = mockSelectRows(client, table: 'drinks', rows: []);
      when(() => fb.isFilter(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);

      await service.fetchAll();

      verify(() => fb.isFilter('archived_at', null)).called(1);
    });

    test('returns list of Drink from DB rows', () async {
      final fb = mockSelectRows(
        client,
        table: 'drinks',
        rows: [
          _drinkRow(),
          _drinkRow(id: 'juice-id', name: 'Saft'),
        ],
      );
      when(() => fb.isFilter(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);

      final result = await service.fetchAll();

      expect(result, hasLength(2));
      expect(result.first.id, 'water-id');
      expect(result.first.name, 'Wasser');
      expect(result[1].name, 'Saft');
    });

    test('returns empty list when no drinks exist', () async {
      final fb = mockSelectRows(client, table: 'drinks', rows: []);
      when(() => fb.isFilter(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);

      final result = await service.fetchAll();

      expect(result, isEmpty);
    });

    test('orders by name', () async {
      final fb = mockSelectRows(client, table: 'drinks', rows: []);
      when(() => fb.isFilter(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);

      await service.fetchAll();

      verify(
        () => fb.order('name', ascending: any(named: 'ascending')),
      ).called(1);
    });
  });

  group('DrinkService.fetchDayAmounts', () {
    test('the ml of each entry of the day', () async {
      final fb = mockSelectRows(
        client,
        table: 'drink_entries',
        rows: [
          {'id': 'd1', 'amount_ml': 250},
          {'id': 'd2', 'amount_ml': 500},
        ],
      );
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(() => fb.gte(any(), any())).thenAnswer((_) => fb);
      when(() => fb.lt(any(), any())).thenAnswer((_) => fb);

      final total = await service.fetchDayAmounts(
        testUserId,
        DateTime(2026, 11, 22, 15),
      );

      expect(total, {'d1': 250, 'd2': 500});
    });

    test('none for an empty day', () async {
      final fb = mockSelectRows(client, table: 'drink_entries', rows: []);
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(() => fb.gte(any(), any())).thenAnswer((_) => fb);
      when(() => fb.lt(any(), any())).thenAnswer((_) => fb);

      final total = await service.fetchDayAmounts(
        testUserId,
        DateTime(2026, 11, 22, 15),
      );

      expect(total, isEmpty);
    });

    test('filters by user_id', () async {
      final fb = mockSelectRows(client, table: 'drink_entries', rows: []);
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(() => fb.gte(any(), any())).thenAnswer((_) => fb);
      when(() => fb.lt(any(), any())).thenAnswer((_) => fb);

      await service.fetchDayAmounts(testUserId, DateTime(2026, 11, 22, 15));

      verify(() => fb.eq('user_id', testUserId)).called(1);
    });

    test('reads the given local day, not today', () async {
      final fb = mockSelectRows(client, table: 'drink_entries', rows: []);
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(() => fb.gte(any(), any())).thenAnswer((_) => fb);
      when(() => fb.lt(any(), any())).thenAnswer((_) => fb);

      await service.fetchDayAmounts(testUserId, DateTime(2026, 11, 22, 15));

      // Local midnights, sent as the wall clock in the UTC slot.
      verify(() => fb.gte('tracked_at', '2026-11-22T00:00:00.000Z')).called(1);
      verify(() => fb.lt('tracked_at', '2026-11-23T00:00:00.000Z')).called(1);
    });
  });

  group('DrinkService.fetchRecentDrinks', () {
    test('deduplicates drink_ids and limits to 10', () async {
      // Provide 12 rows: first 10 unique IDs + 2 duplicates of id-1 and id-2
      final rows = [
        for (var i = 1; i <= 10; i++) {'drink_id': 'id-$i'},
        {'drink_id': 'id-1'},
        {'drink_id': 'id-2'},
      ];
      final fb = mockSelectRows(client, table: 'drink_entries', rows: rows);
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);
      when(() => fb.limit(any())).thenAnswer((_) => fb);

      final result = (await service.fetchRecentDrinks(testUserId)).ids;

      expect(result, hasLength(10));
      // duplicates removed — still only 10 unique IDs
      expect(result.toSet().length, 10);
    });

    test(
      'deduplicates repeated drink IDs preserving first occurrence',
      () async {
        final fb = mockSelectRows(
          client,
          table: 'drink_entries',
          rows: [
            {'drink_id': 'water-id'},
            {'drink_id': 'juice-id'},
            {'drink_id': 'water-id'},
            {'drink_id': 'tea-id'},
          ],
        );
        when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
        when(
          () => fb.order(any(), ascending: any(named: 'ascending')),
        ).thenAnswer((_) => fb);
        when(() => fb.limit(any())).thenAnswer((_) => fb);

        final result = (await service.fetchRecentDrinks(testUserId)).ids;

        expect(result, ['water-id', 'juice-id', 'tea-id']);
      },
    );

    test('keeps each drink\'s newest amount', () async {
      final fb = mockSelectRows(
        client,
        table: 'drink_entries',
        rows: [
          {'drink_id': 'water-id', 'amount_ml': 500},
          {'drink_id': 'tea-id', 'amount_ml': 330},
          {'drink_id': 'water-id', 'amount_ml': 250},
        ],
      );
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);
      when(() => fb.limit(any())).thenAnswer((_) => fb);

      final result = await service.fetchRecentDrinks(testUserId);

      expect(result.lastAmounts, {'water-id': 500, 'tea-id': 330});
    });

    test('fetches with limit 20 before deduplication', () async {
      final fb = mockSelectRows(client, table: 'drink_entries', rows: []);
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);
      when(() => fb.limit(any())).thenAnswer((_) => fb);

      await service.fetchRecentDrinks(testUserId);

      verify(() => fb.limit(20)).called(1);
    });
  });

  group('DrinkService.fetchLastEntry', () {
    Map<String, dynamic> row() => {
      'id': 'e-1',
      'user_id': testUserId,
      'tracked_at': '2026-11-26T20:00:00+00:00',
      'drink_id': 'water-id',
      'amount_ml': 250,
      'drinks': {'name': 'Wasser'},
    };

    MockPostgrestFilterBuilder stub(Map<String, dynamic>? result) {
      final fb = mockSelect(client, table: 'drink_entries');
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);
      when(() => fb.limit(any())).thenAnswer((_) => fb);
      when(() => fb.maybeSingle()).thenAnswer((_) => settleMaybeSingle(result));
      return fb;
    }

    test('reads the newest entry by tracked_at, then created_at, for the user, '
        'with the drink name', () async {
      final fb = stub(row());

      await service.fetchLastEntry(testUserId);

      verifyInOrder([
        () => fb.eq('user_id', testUserId),
        () => fb.order('tracked_at', ascending: false),
        () => fb.order('created_at', ascending: false),
        () => fb.limit(1),
        () => fb.maybeSingle(),
      ]);
    });

    test(
      'returns the row as a DrinkEntry with its wall-clock tracked_at',
      () async {
        stub(row());

        final entry = await service.fetchLastEntry(testUserId);

        expect(entry!.drinkId, 'water-id');
        expect(entry.drinkName, 'Wasser');
        expect(entry.amountMl, 250);
        expect(entry.trackedAt, DateTime(2026, 11, 26, 20));
      },
    );

    test('returns null without entries', () async {
      stub(null);

      expect(await service.fetchLastEntry(testUserId), isNull);
    });
  });

  group('DrinkService.fetchLastAmountFor', () {
    MockPostgrestFilterBuilder stub(Map<String, dynamic>? result) {
      final fb = mockSelect(client, table: 'drink_entries');
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(
        () => fb.order(any(), ascending: any(named: 'ascending')),
      ).thenAnswer((_) => fb);
      when(() => fb.limit(any())).thenAnswer((_) => fb);
      when(() => fb.maybeSingle()).thenAnswer((_) => settleMaybeSingle(result));
      return fb;
    }

    test('reads the newest entry of the drink, by tracked_at then '
        'created_at', () async {
      final fb = stub({'amount_ml': 330});

      final ml = await service.fetchLastAmountFor(testUserId, 'tee-id');

      expect(ml, 330);
      verifyInOrder([
        () => fb.eq('user_id', testUserId),
        () => fb.eq('drink_id', 'tee-id'),
        () => fb.order('tracked_at', ascending: false),
        () => fb.order('created_at', ascending: false),
        () => fb.limit(1),
        () => fb.maybeSingle(),
      ]);
    });

    test('returns null for a drink never entered', () async {
      stub(null);

      expect(await service.fetchLastAmountFor(testUserId, 'tee-id'), isNull);
    });

    test('reads a numeric amount that arrives as a double', () async {
      stub({'amount_ml': 330.0});

      expect(await service.fetchLastAmountFor(testUserId, 'tee-id'), 330);
    });
  });

  group('DrinkService.insertDrink', () {
    test('inserts drink with name and userId, returns Drink', () async {
      final queryBuilder = MockSupabaseQueryBuilder();
      final filterBuilder = MockPostgrestFilterBuilder();
      final transformBuilder = MockPostgrestTransformBuilder();
      final row = _drinkRow(addedByUserId: testUserId);
      final settled = settleMap(row);

      when(() => client.from('drinks')).thenAnswer((_) => queryBuilder);
      when(() => queryBuilder.insert(any())).thenAnswer((_) => filterBuilder);
      when(
        () => filterBuilder.select(any()),
      ).thenAnswer((_) => transformBuilder);
      when(() => transformBuilder.single()).thenAnswer((_) => settled);

      final result = await service.insertDrink('Wasser', userId: testUserId);

      expect(result.name, 'Wasser');
      expect(result.addedByUserId, testUserId);
    });

    test('passes added_by_user_id in insert payload', () async {
      final queryBuilder = MockSupabaseQueryBuilder();
      final filterBuilder = MockPostgrestFilterBuilder();
      final transformBuilder = MockPostgrestTransformBuilder();
      final settled = settleMap(_drinkRow(addedByUserId: testUserId));

      when(() => client.from('drinks')).thenAnswer((_) => queryBuilder);
      when(() => queryBuilder.insert(any())).thenAnswer((_) => filterBuilder);
      when(
        () => filterBuilder.select(any()),
      ).thenAnswer((_) => transformBuilder);
      when(() => transformBuilder.single()).thenAnswer((_) => settled);

      await service.insertDrink('Wasser', userId: testUserId);

      final captured =
          verify(() => queryBuilder.insert(captureAny())).captured.single
              as Map<String, dynamic>;
      expect(captured['added_by_user_id'], testUserId);
      expect(captured['name'], 'Wasser');
      expect(captured['added_via'], 'user');
    });
  });

  group('DrinkService archive and restore', () {
    late MockSupabaseQueryBuilder qb;
    late MockPostgrestFilterBuilder filter;

    setUp(() {
      qb = MockSupabaseQueryBuilder();
      filter = MockPostgrestFilterBuilder();
      when(() => client.from('drinks')).thenAnswer((_) => qb);
      when(() => qb.update(any())).thenAnswer((_) => filter);
      when(() => filter.eq(any(), any())).thenAnswer((_) => filter);
      _stubFilterFuture(filter);
    });

    test('archiveDrink patches only archived_at on the drinks row', () async {
      await service.archiveDrink('water-id');

      final captured =
          verify(() => qb.update(captureAny())).captured.single as Map;
      expect(captured.keys, ['archived_at']);
      final at = DateTime.parse(captured['archived_at'] as String);
      expect(at.isUtc, isTrue);
      expect(
        DateTime.now().toUtc().difference(at).inSeconds.abs(),
        lessThan(5),
      );
      verify(() => filter.eq('id', 'water-id')).called(1);
    });

    test('restoreDrink patches archived_at to null', () async {
      await service.restoreDrink('water-id');

      final captured =
          verify(() => qb.update(captureAny())).captured.single as Map;
      expect(captured, {'archived_at': null});
      verify(() => filter.eq('id', 'water-id')).called(1);
    });

    test('fetchArchivedOwn lists the user own archived drinks', () async {
      final fb = mockSelectRows(
        client,
        table: 'drinks',
        rows: [_drinkRow(id: 'a', name: 'Mate', addedByUserId: testUserId)],
      );
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(() => fb.not(any(), any(), any())).thenAnswer((_) => fb);

      final result = await service.fetchArchivedOwn(testUserId);

      expect(result.single.name, 'Mate');
      verify(() => fb.eq('added_by_user_id', testUserId)).called(1);
      verify(() => fb.not('archived_at', 'is', null)).called(1);
    });

    test('fetchArchivedOwn selects the synonyms and category icon', () async {
      final fb = mockSelectRows(
        client,
        table: 'drinks',
        rows: [
          {
            ..._drinkRow(id: 'a', name: 'Mate', addedByUserId: testUserId),
            'drink_synonyms': [
              {'name': 'Yerba Mate'},
            ],
            'drink_categories': [
              {
                'catalog_categories': {'drink_icon': 'can', 'position': 1},
              },
            ],
          },
        ],
      );
      when(() => fb.eq(any(), any())).thenAnswer((_) => fb);
      when(() => fb.not(any(), any(), any())).thenAnswer((_) => fb);

      final qb = client.from('drinks');

      final result = await service.fetchArchivedOwn(testUserId);

      final columns =
          verify(() => qb.select(captureAny())).captured.single as String;
      expect(columns, contains('drink_synonyms(name)'));
      expect(
        columns,
        contains('drink_categories(catalog_categories(drink_icon, position))'),
      );
      expect(result.single.synonyms, ['Yerba Mate']);
      expect(result.single.categoryIcon, DrinkIcon.can);
    });
  });
}
