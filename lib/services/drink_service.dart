import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/drink.dart';
import '../models/drink_entry.dart';
import '../providers/core_providers.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import '../utils/wall_clock.dart';

/// A user's recently drunk drinks ([DrinkService.fetchRecentDrinks]): their
/// ids, most recent first, and drink id → the amount (ml) entered last.
typedef RecentDrinks = ({List<String> ids, Map<String, int?> lastAmounts});

class DrinkService {
  final SupabaseClient _client;

  DrinkService(this._client);

  static const _log = AppLogger('DrinkService');

  /// A drink with its synonyms and category icon, as [Drink.fromDbRow] reads it.
  static const _columns =
      '*, drink_synonyms(name), '
      'drink_categories(catalog_categories(drink_icon, position))';

  Future<List<Drink>> fetchAll() async {
    try {
      final data = await _client
          .from('drinks')
          .select(_columns)
          .isFilter('archived_at', null)
          .order('name');
      return data.map((e) => Drink.fromDbRow(e)).toList();
    } catch (e, st) {
      _log.error('fetchAll failed', e, st);
      rethrow;
    }
  }

  /// The user's drinks of [day]'s local day: entry id → ml.
  Future<Map<String, int>> fetchDayAmounts(String userId, DateTime day) async {
    try {
      final data = await _client
          .from('drink_entries')
          .select('id, amount_ml')
          .eq('user_id', userId)
          .gte('tracked_at', wallClockToWire(startOfDay(day)))
          .lt('tracked_at', wallClockToWire(endOfDay(day)));
      return {for (final e in data) e['id'] as String: e['amount_ml'] as int};
    } catch (e, st) {
      _log.error('fetchDayAmounts failed', e, st);
      rethrow;
    }
  }

  /// The user's recently drunk drinks from their latest 20 entries (latest
  /// `tracked_at`, ties by latest `created_at`): up to 10 drink ids,
  /// deduplicated, most recent first, and the amount (ml) each drink in
  /// those entries was entered with last, as [fetchLastAmountFor] would
  /// give it.
  Future<RecentDrinks> fetchRecentDrinks(String userId) async {
    try {
      final data = await _client
          .from('drink_entries')
          .select('drink_id, amount_ml')
          .eq('user_id', userId)
          .order('tracked_at', ascending: false)
          .order('created_at', ascending: false)
          .limit(20);
      final lastAmounts = <String, int?>{};
      for (final e in data) {
        lastAmounts.putIfAbsent(
          e['drink_id'] as String,
          () => (e['amount_ml'] as num?)?.toInt(),
        );
      }
      return (
        ids: lastAmounts.keys.take(10).toList(),
        lastAmounts: lastAmounts,
      );
    } catch (e, st) {
      _log.error('fetchRecentDrinks failed', e, st);
      rethrow;
    }
  }

  /// The user's newest entry (latest `tracked_at`, ties by latest
  /// `created_at`) with its drink name, or null without entries.
  Future<DrinkEntry?> fetchLastEntry(String userId) async {
    try {
      final data = await _lastEntryRow(userId, columns: '*, drinks(name)');
      return data == null ? null : DrinkEntry.fromDbRow(data);
    } catch (e, st) {
      _log.error('fetchLastEntry failed', e, st);
      rethrow;
    }
  }

  /// The amount (ml) [userId] entered [drinkId] with last (latest `tracked_at`,
  /// ties by latest `created_at`); null when the drink was never entered.
  Future<int?> fetchLastAmountFor(String userId, String drinkId) async {
    try {
      final data = await _lastEntryRow(
        userId,
        columns: 'amount_ml',
        drinkId: drinkId,
      );
      return (data?['amount_ml'] as num?)?.toInt();
    } catch (e, st) {
      _log.error('fetchLastAmountFor failed', e, st);
      rethrow;
    }
  }

  /// [columns] of [userId]'s newest entry (of [drinkId] when given; latest
  /// `tracked_at`, ties by latest `created_at`); null without one.
  Future<Map<String, dynamic>?> _lastEntryRow(
    String userId, {
    required String columns,
    String? drinkId,
  }) {
    var query = _client
        .from('drink_entries')
        .select(columns)
        .eq('user_id', userId);
    if (drinkId != null) query = query.eq('drink_id', drinkId);
    return query
        .order('tracked_at', ascending: false)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
  }

  /// Inserts a new user-owned drink and returns the created record.
  Future<Drink> insertDrink(String name, {required String userId}) async {
    try {
      final data = await _client
          .from('drinks')
          .insert({
            'name': name,
            'added_via': 'user',
            'added_by_user_id': userId,
          })
          .select()
          .single();
      return Drink.fromDbRow(data);
    } catch (e, st) {
      _log.error('insertDrink failed', e, st);
      rethrow;
    }
  }

  /// The user's own drinks they removed from their list.
  Future<List<Drink>> fetchArchivedOwn(String userId) async {
    try {
      final data = await _client
          .from('drinks')
          .select(_columns)
          .eq('added_by_user_id', userId)
          .not('archived_at', 'is', null);
      return data.map((e) => Drink.fromDbRow(e)).toList();
    } catch (e, st) {
      _log.error('fetchArchivedOwn failed', e, st);
      rethrow;
    }
  }

  /// Takes an own drink off the list; its entries stay. Sends only
  /// `archived_at`: the server rejects an owner update of any other column.
  Future<void> archiveDrink(String drinkId) async {
    try {
      await _client
          .from('drinks')
          .update({'archived_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', drinkId);
    } catch (e, st) {
      _log.error('archiveDrink failed', e, st);
      rethrow;
    }
  }

  /// Puts an archived own drink back on the list.
  Future<void> restoreDrink(String drinkId) async {
    try {
      await _client
          .from('drinks')
          .update({'archived_at': null})
          .eq('id', drinkId);
    } catch (e, st) {
      _log.error('restoreDrink failed', e, st);
      rethrow;
    }
  }
}

final drinkServiceProvider = Provider<DrinkService>(
  (ref) => DrinkService(ref.watch(supabaseClientProvider)),
);
