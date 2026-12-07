import '../../models/diary_entry.dart';
import '../../models/drink_entry.dart';
import '../../models/gut_feeling_entry.dart';
import '../../models/meal_entry.dart';
import '../../models/note_entry.dart';
import '../../models/toilet_entry.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/wall_clock.dart';
import '../entry_query_service.dart';
import 'outbox_item.dart';

/// [server]'s entries of the local [day] as the [pending] outbox items
/// change them, so a write waiting on the phone shows at once (Home, the
/// diary):
/// - a queued insert of the day shows as an entry built from its row; it
///   replaces a server copy with its id (one of another day hides it);
/// - a queued update applies its fields over the server entry with its id
///   (moved to another day by its `tracked_at`, the entry is hidden); one
///   whose entry is not on the day's server list (moved into the day)
///   builds it from the item's display snapshot ([OutboxItem.display]),
///   and without one is ignored, as its row holds only the changed fields;
/// - a queued delete hides its id.
///
/// The day of a row is its `tracked_at` wall clock ([wallClockFromWire]).
/// A row that cannot be read leaves the server copy alone. A drink built
/// from a row takes its name from [drinkNames] (drink id → name), else
/// from the item's display data, else from the server copy, else the
/// model's default. Lists come newest first.
EntryQueryResult mergePending(
  EntryQueryResult server,
  List<OutboxItem> pending,
  DateTime day, {
  Map<String, String> drinkNames = const {},
}) {
  if (pending.isEmpty) return server;
  final target = startOfDay(day);
  Iterable<OutboxItem> of(DiaryEntryType type) =>
      pending.where((i) => i.type == type);

  DrinkEntry drinkFromRow(Map<String, dynamic> row, DrinkEntry? old) {
    final drink = DrinkEntry.fromDbRow(row);
    final joined = row['drinks'];
    final name =
        drinkNames[drink.drinkId] ??
        (joined is Map ? joined['name'] as String? : null) ??
        (old?.drinkId == drink.drinkId ? old?.drinkName : null);
    return name == null ? drink : drink.copyWith(drinkName: name);
  }

  return EntryQueryResult(
    meals: _merge(
      server.meals,
      of(DiaryEntryType.meal),
      target,
      id: (e) => e.id,
      at: (e) => e.trackedAt,
      toRow: (e) => e.toJson(),
      fromRow: (row, _) => MealEntry.fromJson(row),
    ),
    toiletEntries: _merge(
      server.toiletEntries,
      of(DiaryEntryType.toilet),
      target,
      id: (e) => e.id,
      at: (e) => e.trackedAt,
      toRow: (e) => e.toJson(),
      fromRow: (row, _) => ToiletEntry.fromJson(row),
    ),
    gutFeelings: _merge(
      server.gutFeelings,
      of(DiaryEntryType.gutFeeling),
      target,
      id: (e) => e.id,
      at: (e) => e.trackedAt,
      toRow: (e) => e.toJson(),
      fromRow: (row, _) => GutFeelingEntry.fromJson(row),
    ),
    drinks: _merge(
      server.drinks,
      of(DiaryEntryType.drink),
      target,
      id: (e) => e.id,
      at: (e) => e.trackedAt,
      toRow: (e) => {'id': e.id, 'user_id': e.userId, ...e.toInsertJson()},
      fromRow: drinkFromRow,
    ),
    notes: _merge(
      server.notes,
      of(DiaryEntryType.note),
      target,
      id: (e) => e.id,
      at: (e) => e.trackedAt,
      toRow: (e) => e.toJson(),
      fromRow: (row, _) => NoteEntry.fromJson(row),
    ),
  );
}

List<E> _merge<E>(
  List<E> server,
  Iterable<OutboxItem> items,
  DateTime day, {
  required String Function(E) id,
  required DateTime Function(E) at,
  required Map<String, dynamic> Function(E) toRow,
  required E Function(Map<String, dynamic> row, E? old) fromRow,
}) {
  if (items.isEmpty) return server;
  final byId = {for (final e in server) id(e): e};

  /// Null: no `tracked_at` that can be read.
  bool? onDay(Map<String, dynamic> row) {
    final trackedAt = row['tracked_at'];
    if (trackedAt is! String) return null;
    try {
      return startOfDay(wallClockFromWire(trackedAt)) == day;
    } on FormatException {
      return null;
    }
  }

  void put(String key, Map<String, dynamic> row) {
    final old = byId[key];
    switch (onDay(row)) {
      case null:
        return;
      case false:
        byId.remove(key);
      case true:
        try {
          byId[key] = fromRow(row, old);
        } catch (_) {
          // Unreadable row (a missing field): the server copy stays.
        }
    }
  }

  for (final item in items) {
    switch (item.op) {
      case OutboxOp.delete:
        byId.remove(item.id);
      // Display data only fills in: the server copy and the row win.
      case OutboxOp.upsert:
        put(item.id, {...item.display, ...item.row, 'id': item.id});
      case OutboxOp.update:
        final old = byId[item.id];
        if (old == null && item.display.isEmpty) continue;
        put(item.id, {
          ...item.display,
          if (old != null) ...toRow(old),
          ...item.row,
          'id': item.id,
        });
    }
  }
  return byId.values.toList()..sort((a, b) => at(b).compareTo(at(a)));
}
