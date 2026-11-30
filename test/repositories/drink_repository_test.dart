import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/services/drink_service.dart' show RecentDrinks;

import '../helpers/mocks.dart';
import '../helpers/fixtures.dart';

void main() {
  late MockDrinkService drinkService;
  late DrinkRepository repo;

  setUp(() {
    drinkService = MockDrinkService();
    repo = DrinkRepository(drinkService);
  });

  group('fetchAll', () {
    test('delegates to drinkService.fetchAll and returns list', () async {
      final drinks = [testDrink(), testDrink(id: 'juice-id', name: 'Saft')];
      when(() => drinkService.fetchAll()).thenAnswer((_) async => drinks);

      final result = await repo.fetchAll();

      expect(result, equals(drinks));
      verify(() => drinkService.fetchAll()).called(1);
    });
  });

  group('fetchDayAmounts', () {
    test('delegates to drinkService.fetchDayAmounts', () async {
      final day = DateTime(2026, 11, 22);
      when(
        () => drinkService.fetchDayAmounts(any(), any()),
      ).thenAnswer((_) async => {'d1': 750});

      final result = await repo.fetchDayAmounts('user-123', day);

      expect(result, equals({'d1': 750}));
      verify(() => drinkService.fetchDayAmounts('user-123', day)).called(1);
    });
  });

  group('fetchLastEntry', () {
    test('delegates to drinkService.fetchLastEntry', () async {
      final entry = testDrinkEntry();
      when(
        () => drinkService.fetchLastEntry(any()),
      ).thenAnswer((_) async => entry);

      final result = await repo.fetchLastEntry('user-123');

      expect(result, equals(entry));
      verify(() => drinkService.fetchLastEntry('user-123')).called(1);
    });
  });

  group('fetchLastAmountFor', () {
    test('delegates to drinkService.fetchLastAmountFor', () async {
      when(
        () => drinkService.fetchLastAmountFor(any(), any()),
      ).thenAnswer((_) async => 330);

      expect(await repo.fetchLastAmountFor('user-123', 'tee-id'), 330);
      verify(
        () => drinkService.fetchLastAmountFor('user-123', 'tee-id'),
      ).called(1);
    });
  });

  group('insertDrink', () {
    test('delegates to drinkService.insertDrink with userId', () async {
      final drink = testDrink(name: 'Tee', addedByUserId: 'user-123');
      when(
        () => drinkService.insertDrink(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async => drink);

      final result = await repo.insertDrink('Tee', userId: 'user-123');

      expect(result, equals(drink));
      verify(
        () => drinkService.insertDrink('Tee', userId: 'user-123'),
      ).called(1);
    });
  });

  group('archiveDrink / restoreDrink', () {
    test('archiveDrink delegates to the service', () async {
      when(() => drinkService.archiveDrink(any())).thenAnswer((_) async {});

      await repo.archiveDrink('water-id');

      verify(() => drinkService.archiveDrink('water-id')).called(1);
    });

    test('restoreDrink delegates to the service', () async {
      when(() => drinkService.restoreDrink(any())).thenAnswer((_) async {});

      await repo.restoreDrink('water-id');

      verify(() => drinkService.restoreDrink('water-id')).called(1);
    });
  });

  group('fetchRecentDrinks', () {
    test('delegates to drinkService.fetchRecentDrinks', () async {
      final RecentDrinks recent = (
        ids: ['water-id', 'juice-id'],
        lastAmounts: {'water-id': 250, 'juice-id': 200},
      );
      when(
        () => drinkService.fetchRecentDrinks(any()),
      ).thenAnswer((_) async => recent);

      final result = await repo.fetchRecentDrinks('user-123');

      expect(result, equals(recent));
      verify(() => drinkService.fetchRecentDrinks('user-123')).called(1);
    });
  });
}
