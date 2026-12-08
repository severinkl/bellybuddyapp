import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/drink.dart';
import '../models/drink_entry.dart';
import '../services/drink_service.dart';
import '../utils/logger.dart';

const _log = AppLogger('DrinkRepository');

class DrinkRepository {
  final DrinkService _drinkService;
  DrinkRepository(this._drinkService);

  Future<List<Drink>> fetchAll() => _drinkService.fetchAll();

  Future<Map<String, int>> fetchDayAmounts(String userId, DateTime day) =>
      _drinkService.fetchDayAmounts(userId, day);

  Future<RecentDrinks> fetchRecentDrinks(String userId) =>
      _drinkService.fetchRecentDrinks(userId);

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

/// Adding an own drink, the same way wherever it happens (the drink
/// tracker's search, a Belly Buddy chat card).
extension OwnDrinks on DrinkRepository {
  /// Adds [name] to [userId]'s own drinks and returns it. A name equal
  /// (trimmed, ignoring case) to an own archived drink restores that drink
  /// instead: the server allows one own drink per name. A failed write
  /// throws; a failed lookup of the archived ones counts as none.
  Future<Drink> addOwnDrink(String name, {required String userId}) async {
    final wanted = name.trim().toLowerCase();
    Drink? archived;
    try {
      archived = (await fetchArchivedOwn(
        userId,
      )).where((d) => d.name.trim().toLowerCase() == wanted).firstOrNull;
    } catch (e, st) {
      // Without the lookup, nothing counts as archived: the drink is added.
      _log.error('archived drink lookup failed', e, st);
    }
    if (archived == null) return insertDrink(name, userId: userId);
    await restoreDrink(archived.id);
    return archived.copyWith(archivedAt: null);
  }
}

final drinkRepositoryProvider = Provider<DrinkRepository>(
  (ref) => DrinkRepository(ref.watch(drinkServiceProvider)),
);
