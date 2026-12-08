import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/entry_tables.dart';
import '../models/diary_entry.dart';
import '../models/meal_entry.dart';
import '../models/toilet_entry.dart';
import '../models/gut_feeling_entry.dart';
import '../models/drink_entry.dart';
import '../models/note_entry.dart';
import '../models/insight_source.dart';
import '../models/progress.dart';
import '../providers/core_providers.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import '../utils/wall_clock.dart';

class EntryQueryResult {
  final List<MealEntry> meals;
  final List<ToiletEntry> toiletEntries;
  final List<GutFeelingEntry> gutFeelings;
  final List<DrinkEntry> drinks;
  final List<NoteEntry> notes;

  const EntryQueryResult({
    required this.meals,
    required this.toiletEntries,
    required this.gutFeelings,
    required this.drinks,
    this.notes = const [],
  });

  /// No entries.
  static const empty = EntryQueryResult(
    meals: [],
    toiletEntries: [],
    gutFeelings: [],
    drinks: [],
  );

  /// Whether one of these entries has its id in [ids].
  bool containsAny(Set<String> ids) {
    bool hit(Iterable<String> entryIds) => entryIds.any(ids.contains);
    return ids.isNotEmpty &&
        (hit(meals.map((e) => e.id)) ||
            hit(toiletEntries.map((e) => e.id)) ||
            hit(gutFeelings.map((e) => e.id)) ||
            hit(drinks.map((e) => e.id)) ||
            hit(notes.map((e) => e.id)));
  }

  /// These entries without the ones whose id is in [ids].
  /// Itself when none of them is here.
  EntryQueryResult without(Set<String> ids) {
    if (!containsAny(ids)) return this;
    List<T> drop<T>(List<T> entries, String Function(T) idOf) => [
      for (final e in entries)
        if (!ids.contains(idOf(e))) e,
    ];
    return EntryQueryResult(
      meals: drop(meals, (e) => e.id),
      toiletEntries: drop(toiletEntries, (e) => e.id),
      gutFeelings: drop(gutFeelings, (e) => e.id),
      drinks: drop(drinks, (e) => e.id),
      notes: drop(notes, (e) => e.id),
    );
  }
}

/// When the user last logged a meal, a drink, a Bauchgefühl (and, when
/// asked for, a Klo entry) before some moment; null for a kind never logged
/// then, or not asked for.
class LatestEntries {
  const LatestEntries({this.meal, this.drink, this.gutFeeling, this.toilet});

  final DateTime? meal;
  final DateTime? drink;
  final DateTime? gutFeeling;
  final DateTime? toilet;

  /// The latest of them; null without any.
  DateTime? get latest => [
    ?meal,
    ?drink,
    ?gutFeeling,
    ?toilet,
  ].fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);

  @override
  bool operator ==(Object other) =>
      other is LatestEntries &&
      other.meal == meal &&
      other.drink == drink &&
      other.gutFeeling == gutFeeling &&
      other.toilet == toilet;

  @override
  int get hashCode => Object.hash(meal, drink, gutFeeling, toilet);
}

class EntryQueryService {
  static const _log = AppLogger('EntryQueryService');

  /// Matches PostgREST's PGRST_DB_MAX_ROWS on the backend.
  static const trackedAtPageSize = 1000;

  final SupabaseClient _client;
  EntryQueryService(this._client);

  /// [userId]'s meals, newest first: at most [limit], none before [since]
  /// (wall clock), with only [columns] (all by default; a [MealEntry] needs
  /// at least `id`, `tracked_at` and `title`).
  Future<List<MealEntry>> fetchRecentMeals({
    required String userId,
    int? limit,
    DateTime? since,
    String columns = '*',
  }) async {
    try {
      var filter = _client
          .from('meal_entries')
          .select(columns)
          .eq('user_id', userId);
      if (since != null) {
        filter = filter.gte('tracked_at', wallClockToWire(since));
      }
      final query = filter.order('tracked_at', ascending: false);
      final data = limit != null ? await query.limit(limit) : await query;
      return data.map((e) => MealEntry.fromJson(e)).toList();
    } catch (e, st) {
      _log.error('fetchRecentMeals failed', e, st);
      rethrow;
    }
  }

  /// [userId]'s entry [id] of [type] as the server keeps it: a result
  /// holding it, or none when there is no such row.
  Future<EntryQueryResult> fetchEntry({
    required String userId,
    required DiaryEntryType type,
    required String id,
  }) async {
    try {
      final rows = await _client
          .from(entryTableFor[type.name]!)
          .select(type == DiaryEntryType.drink ? '*, drinks(name)' : '*')
          .eq('user_id', userId)
          .eq('id', id);
      final row = rows.firstOrNull;
      if (row == null) return EntryQueryResult.empty;
      const none = EntryQueryResult.empty;
      return switch (type) {
        DiaryEntryType.meal => EntryQueryResult(
          meals: [MealEntry.fromJson(row)],
          toiletEntries: none.toiletEntries,
          gutFeelings: none.gutFeelings,
          drinks: none.drinks,
        ),
        DiaryEntryType.toilet => EntryQueryResult(
          meals: none.meals,
          toiletEntries: [ToiletEntry.fromJson(row)],
          gutFeelings: none.gutFeelings,
          drinks: none.drinks,
        ),
        DiaryEntryType.gutFeeling => EntryQueryResult(
          meals: none.meals,
          toiletEntries: none.toiletEntries,
          gutFeelings: [GutFeelingEntry.fromJson(row)],
          drinks: none.drinks,
        ),
        DiaryEntryType.drink => EntryQueryResult(
          meals: none.meals,
          toiletEntries: none.toiletEntries,
          gutFeelings: none.gutFeelings,
          drinks: [DrinkEntry.fromDbRow(row)],
        ),
        DiaryEntryType.note => EntryQueryResult(
          meals: none.meals,
          toiletEntries: none.toiletEntries,
          gutFeelings: none.gutFeelings,
          drinks: none.drinks,
          notes: [NoteEntry.fromJson(row)],
        ),
      };
    } catch (e, st) {
      _log.error('fetchEntry failed for a ${type.name}', e, st);
      rethrow;
    }
  }

  Future<EntryQueryResult> fetchEntriesForDateRange({
    required String userId,
    required DateTime date,
    bool ordered = false,
  }) async {
    try {
      final start = wallClockToWire(startOfDay(date));
      final end = wallClockToWire(endOfDay(date));

      PostgrestFilterBuilder<PostgrestList> baseQuery(
        String table, [
        String columns = '*',
      ]) {
        return _client
            .from(table)
            .select(columns)
            .eq('user_id', userId)
            .gte('tracked_at', start)
            .lt('tracked_at', end);
      }

      final List<Future<List<dynamic>>> futures;
      if (ordered) {
        futures = [
          baseQuery('meal_entries').order('tracked_at', ascending: false),
          baseQuery('toilet_entries').order('tracked_at', ascending: false),
          baseQuery(
            'gut_feeling_entries',
          ).order('tracked_at', ascending: false),
          baseQuery(
            'drink_entries',
            '*, drinks(name)',
          ).order('tracked_at', ascending: false),
          baseQuery('note_entries').order('tracked_at', ascending: false),
        ];
      } else {
        futures = [
          baseQuery('meal_entries'),
          baseQuery('toilet_entries'),
          baseQuery('gut_feeling_entries'),
          baseQuery('drink_entries', '*, drinks(name)'),
          baseQuery('note_entries'),
        ];
      }

      final results = await Future.wait(futures);

      return EntryQueryResult(
        meals: results[0].map((e) => MealEntry.fromJson(e)).toList(),
        toiletEntries: results[1].map((e) => ToiletEntry.fromJson(e)).toList(),
        gutFeelings: results[2]
            .map((e) => GutFeelingEntry.fromJson(e))
            .toList(),
        drinks: results[3].map((e) => DrinkEntry.fromDbRow(e)).toList(),
        notes: results[4].map((e) => NoteEntry.fromJson(e)).toList(),
      );
    } catch (e, st) {
      _log.error('fetchEntriesForDateRange failed for $date', e, st);
      rethrow;
    }
  }

  /// The `tracked_at` of the latest meal, drink and Bauchgefühl before
  /// [before], with [withToilet] also the latest Klo entry's. Its string is
  /// the one [fetchEntriesForDateRange] starts a day at, so a day and the
  /// latest entries before it meet without a gap.
  Future<LatestEntries> fetchLatestBefore({
    required String userId,
    required DateTime before,
    bool withToilet = false,
  }) async {
    try {
      final beforeIso = wallClockToWire(before);
      Future<DateTime?> latest(String table) async {
        final rows = await _client
            .from(table)
            .select('tracked_at')
            .eq('user_id', userId)
            .lt('tracked_at', beforeIso)
            .order('tracked_at', ascending: false)
            .limit(1);
        return rows.isEmpty
            ? null
            : wallClockFromWire(rows.first['tracked_at'] as String);
      }

      final results = await Future.wait([
        latest('meal_entries'),
        latest('drink_entries'),
        latest('gut_feeling_entries'),
        if (withToilet) latest('toilet_entries'),
      ]);
      return LatestEntries(
        meal: results[0],
        drink: results[1],
        gutFeeling: results[2],
        toilet: withToilet ? results[3] : null,
      );
    } catch (e, st) {
      _log.error('fetchLatestBefore failed before $before', e, st);
      rethrow;
    }
  }

  /// Fetches `tracked_at` of every entry in [tables] (default: the care
  /// logs' tables, [careEntryTables]; no notes) since [since] and, with
  /// [until], before [until], as local wall-clock times.
  Future<List<DateTime>> fetchTrackedAtSince({
    required String userId,
    required DateTime since,
    DateTime? until,
    Iterable<String>? tables,
  }) async {
    try {
      final sinceIso = wallClockToWire(since);
      final untilIso = until == null ? null : wallClockToWire(until);
      final results = await Future.wait(
        (tables ?? careEntryTables).map(
          (t) => _fetchPaged(
            t,
            'tracked_at',
            userId,
            sinceIso,
            untilIso: untilIso,
          ),
        ),
      );
      return [
        for (final rows in results)
          for (final row in rows)
            wallClockFromWire(row['tracked_at'] as String),
      ];
    } catch (e, st) {
      _log.error('fetchTrackedAtSince failed', e, st);
      rethrow;
    }
  }

  /// The insight window's data in one select per table: meals (with their
  /// ingredients) since [mealsSince], gut feelings, Klo and drink entries
  /// since [since]. Meals before [since] only serve as lookback and are not
  /// activity.
  Future<InsightSource> fetchInsightSource({
    required String userId,
    required DateTime since,
    required DateTime mealsSince,
  }) async {
    try {
      final sinceIso = wallClockToWire(since);
      final mealsSinceIso = wallClockToWire(mealsSince);
      final results = await Future.wait([
        _fetchPaged(
          'meal_entries',
          'tracked_at, ingredients',
          userId,
          mealsSinceIso,
        ),
        _fetchPaged('gut_feeling_entries', '*', userId, sinceIso),
        _fetchPaged('toilet_entries', 'tracked_at', userId, sinceIso),
        _fetchPaged('drink_entries', 'tracked_at', userId, sinceIso),
      ]);
      DateTime trackedAt(Map<String, dynamic> row) =>
          wallClockFromWire(row['tracked_at'] as String);
      final meals = [
        for (final row in results[0])
          InsightMeal(
            trackedAt: trackedAt(row),
            ingredients: [
              for (final i
                  in (row['ingredients'] as List<dynamic>?) ?? const [])
                i as String,
            ],
          ),
      ];
      final gutFeelings = [
        for (final row in results[1]) GutFeelingEntry.fromJson(row),
      ];
      return InsightSource(
        meals: meals,
        gutFeelings: gutFeelings,
        activityTimes: [
          for (final m in meals)
            if (!m.trackedAt.isBefore(since)) m.trackedAt,
          for (final g in results[1]) trackedAt(g),
          for (final rows in results.skip(2))
            for (final row in rows) trackedAt(row),
        ],
      );
    } catch (e, st) {
      _log.error('fetchInsightSource failed', e, st);
      rethrow;
    }
  }

  /// „Dein Verlauf"'s data since [since], one select per table: whole
  /// gut-feeling entries, Klo entries' times and stool types, and the times
  /// of meals and drinks.
  Future<ProgressSource> fetchProgressSource({
    required String userId,
    required DateTime since,
  }) async {
    try {
      final sinceIso = wallClockToWire(since);
      final [gutFeelings, toilets, meals, drinks] = await Future.wait([
        _fetchPaged('gut_feeling_entries', '*', userId, sinceIso),
        _fetchPaged(
          'toilet_entries',
          'tracked_at, stool_type',
          userId,
          sinceIso,
        ),
        _fetchPaged('meal_entries', 'tracked_at', userId, sinceIso),
        _fetchPaged('drink_entries', 'tracked_at', userId, sinceIso),
      ]);
      DateTime trackedAt(Map<String, dynamic> row) =>
          wallClockFromWire(row['tracked_at'] as String);
      return ProgressSource(
        gutFeelings: [
          for (final row in gutFeelings) GutFeelingEntry.fromJson(row),
        ],
        toilets: [
          for (final row in toilets)
            (trackedAt: trackedAt(row), stoolType: row['stool_type'] as int),
        ],
        otherTimes: [
          for (final row in [...meals, ...drinks]) trackedAt(row),
        ],
      );
    } catch (e, st) {
      _log.error('fetchProgressSource failed', e, st);
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> _fetchPaged(
    String table,
    String columns,
    String userId,
    String sinceIso, {
    String? untilIso,
  }) => fetchPagedSince(
    _client,
    table,
    columns,
    userId,
    sinceIso,
    untilIso: untilIso,
  );
}

/// Every row of [table] for [userId] with `tracked_at` since [sinceIso]
/// (and before [untilIso]), page by page
/// ([EntryQueryService.trackedAtPageSize] rows). The pages follow a total
/// order (`tracked_at`, then the unique `id`), so rows sharing a
/// `tracked_at` across a page boundary are neither repeated nor skipped.
Future<List<Map<String, dynamic>>> fetchPagedSince(
  SupabaseClient client,
  String table,
  String columns,
  String userId,
  String sinceIso, {
  String? untilIso,
}) async {
  const pageSize = EntryQueryService.trackedAtPageSize;
  final all = <Map<String, dynamic>>[];
  var from = 0;
  while (true) {
    var query = client
        .from(table)
        .select(columns)
        .eq('user_id', userId)
        .gte('tracked_at', sinceIso);
    if (untilIso != null) query = query.lt('tracked_at', untilIso);
    final page = await query
        .order('tracked_at', ascending: false)
        .order('id', ascending: false)
        .range(from, from + pageSize - 1);
    all.addAll(page.cast<Map<String, dynamic>>());
    if (page.length < pageSize) return all;
    from += pageSize;
  }
}

final entryQueryServiceProvider = Provider<EntryQueryService>(
  (ref) => EntryQueryService(ref.watch(supabaseClientProvider)),
);
