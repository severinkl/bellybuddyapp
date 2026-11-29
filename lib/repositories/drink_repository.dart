import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/drink.dart';
import '../models/drink_entry.dart';
import '../services/drink_service.dart';

class DrinkRepository {
  final DrinkService _drinkService;
  DrinkRepository(this._drinkService);

  Future<List<Drink>> fetchAll() => _drinkService.fetchAll();

  Future<Map<String, int>> fetchDayAmounts(String userId, DateTime day) =>
      _drinkService.fetchDayAmounts(userId, day);

  Future<List<String>> fetchRecentDrinkIds(String userId) =>
      _drinkService.fetchRecentDrinkIds(userId);

  Future<DrinkEntry?> fetchLastEntry(String userId) =>
      _drinkService.fetchLastEntry(userId);

  Future<int?> fetchLastAmountFor(String userId, String drinkId) =>
      _drinkService.fetchLastAmountFor(userId, drinkId);

  Future<Drink> insertDrink(String name, {required String userId}) =>
      _drinkService.insertDrink(name, userId: userId);

  Future<List<Drink>> fetchArchivedOwn(String userId) =>
      _drinkService.fetchArchivedOwn(userId);

  Future<void> archiveDrink(String drinkId) =>
      _drinkService.archiveDrink(drinkId);

  Future<void> restoreDrink(String drinkId) =>
      _drinkService.restoreDrink(drinkId);
}

final drinkRepositoryProvider = Provider<DrinkRepository>(
  (ref) => DrinkRepository(ref.watch(drinkServiceProvider)),
);
