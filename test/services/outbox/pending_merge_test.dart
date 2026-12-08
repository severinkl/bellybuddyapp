import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/services/outbox/pending_merge.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fixtures.dart';

void main() {
  final day = DateTime(2026, 3, 25);
  final queuedAt = DateTime.utc(2026, 3, 25, 12);

  OutboxItem item(
    DiaryEntryType type,
    OutboxOp op,
    String id,
    Map<String, dynamic> row,
  ) => OutboxItem(id: id, type: type, op: op, row: row, queuedAt: queuedAt);

  EntryQueryResult empty() => const EntryQueryResult(
    meals: [],
    toiletEntries: [],
    gutFeelings: [],
    drinks: [],
  );

  test('nothing pending: the server entries as they are', () {
    final server = testEntryQueryResult();

    final merged = mergePending(server, const [], day);

    expect(merged.meals.single, server.meals.single);
    expect(merged.toiletEntries.single, server.toiletEntries.single);
    expect(merged.gutFeelings.single, server.gutFeelings.single);
    expect(merged.drinks.single, server.drinks.single);
  });

  test('a queued insert of the day shows, built from its row', () {
    final toilet = testToiletEntry(
      id: 't-new',
      trackedAt: DateTime(2026, 3, 25, 23, 30),
      stoolType: 5,
    );
    final merged = mergePending(empty(), [
      item(DiaryEntryType.toilet, OutboxOp.upsert, 't-new', toilet.toJson()),
    ], day);

    final shown = merged.toiletEntries.single;
    expect(shown.id, 't-new');
    expect(shown.stoolType, 5);
    // Wall clock as entered, not shifted.
    expect(shown.trackedAt, DateTime(2026, 3, 25, 23, 30));
  });

  test('every kind of queued insert shows', () {
    final meal = testMealEntry(id: 'm', title: 'Pasta');
    final gut = testGutFeelingEntry(id: 'g', bloating: 4);
    final drink = testDrinkEntry(id: 'd', drinkId: 'tea-id', amountMl: 300);

    final merged = mergePending(
      empty(),
      [
        item(DiaryEntryType.meal, OutboxOp.upsert, 'm', meal.toJson()),
        item(DiaryEntryType.gutFeeling, OutboxOp.upsert, 'g', gut.toJson()),
        item(DiaryEntryType.drink, OutboxOp.upsert, 'd', {
          'id': 'd',
          ...drink.toInsertJson(),
        }),
      ],
      day,
      drinkNames: const {'tea-id': 'Tee'},
    );

    expect(merged.meals.single.title, 'Pasta');
    expect(merged.gutFeelings.single.bloating, 4);
    final shownDrink = merged.drinks.single;
    expect(shownDrink.amountMl, 300);
    expect(shownDrink.drinkName, 'Tee');
  });

  test('a queued note of the day shows; an edit applies over it', () {
    final note = testNoteEntry(
      id: 'n',
      trackedAt: DateTime(2026, 3, 25, 23, 30),
      text: 'Kopfweh',
    );
    final server = testEntryQueryResult(
      notes: [testNoteEntry(id: 'old', text: 'Schon da')],
    );

    final merged = mergePending(server, [
      item(DiaryEntryType.note, OutboxOp.upsert, 'n', note.toJson()),
      item(DiaryEntryType.note, OutboxOp.update, 'old', {'text': 'Geändert'}),
    ], day);

    expect(merged.notes.map((n) => n.id), ['n', 'old']);
    expect(merged.notes.first.text, 'Kopfweh');
    expect(merged.notes.first.trackedAt, DateTime(2026, 3, 25, 23, 30));
    expect(merged.notes.last.text, 'Geändert');
    // The other kinds are untouched.
    expect(merged.meals.single, server.meals.single);
  });

  test('a queued note delete hides it', () {
    final merged = mergePending(
      testEntryQueryResult(notes: [testNoteEntry(id: 'n')]),
      [item(DiaryEntryType.note, OutboxOp.delete, 'n', const {})],
      day,
    );
    expect(merged.notes, isEmpty);
  });

  test('a queued drink of an unknown drink keeps the default name', () {
    final drink = testDrinkEntry(id: 'd', drinkId: 'x');
    final merged = mergePending(empty(), [
      item(DiaryEntryType.drink, OutboxOp.upsert, 'd', {
        'id': 'd',
        ...drink.toInsertJson(),
      }),
    ], day);

    expect(merged.drinks.single.drinkName, 'Unbekanntes Getränk');
  });

  test('a queued insert replaces the server copy with its id', () {
    final server = testEntryQueryResult(
      toiletEntries: [testToiletEntry(id: 't1', stoolType: 3)],
    );
    final row = testToiletEntry(id: 't1', stoolType: 6).toJson();

    final merged = mergePending(server, [
      item(DiaryEntryType.toilet, OutboxOp.upsert, 't1', row),
    ], day);

    expect(merged.toiletEntries.single.stoolType, 6);
  });

  test('a queued insert of another day does not show', () {
    final row = testToiletEntry(
      id: 't-other',
      trackedAt: DateTime(2026, 3, 26, 0, 10),
    ).toJson();

    final merged = mergePending(empty(), [
      item(DiaryEntryType.toilet, OutboxOp.upsert, 't-other', row),
    ], day);

    expect(merged.toiletEntries, isEmpty);
  });

  test('a queued insert moved to another day hides the server copy', () {
    final server = testEntryQueryResult(
      toiletEntries: [testToiletEntry(id: 't1')],
    );
    final row = testToiletEntry(
      id: 't1',
      trackedAt: DateTime(2026, 3, 24, 9),
    ).toJson();

    final merged = mergePending(server, [
      item(DiaryEntryType.toilet, OutboxOp.upsert, 't1', row),
    ], day);

    expect(merged.toiletEntries, isEmpty);
  });

  test('a queued update applies its fields over the server entry', () {
    final server = testEntryQueryResult(
      gutFeelings: [testGutFeelingEntry(id: 'g1', bloating: 1, gas: 2)],
      drinks: [testDrinkEntry(id: 'd1', drinkName: 'Wasser', amountMl: 250)],
    );

    final merged = mergePending(server, [
      item(DiaryEntryType.gutFeeling, OutboxOp.update, 'g1', {'bloating': 4}),
      item(DiaryEntryType.drink, OutboxOp.update, 'd1', {'amount_ml': 500}),
    ], day);

    final gut = merged.gutFeelings.single;
    expect(gut.bloating, 4);
    expect(gut.gas, 2);
    final drink = merged.drinks.single;
    expect(drink.amountMl, 500);
    expect(drink.drinkName, 'Wasser');
  });

  test('a queued update moving the entry to another day hides it', () {
    final server = testEntryQueryResult(
      toiletEntries: [testToiletEntry(id: 't1')],
    );

    final merged = mergePending(server, [
      item(DiaryEntryType.toilet, OutboxOp.update, 't1', {
        'tracked_at': wallClockToWire(DateTime(2026, 3, 20, 8)),
      }),
    ], day);

    expect(merged.toiletEntries, isEmpty);
  });

  test('a queued update moving an entry into the day shows it from its '
      'display snapshot', () {
    final toilet = testToiletEntry(
      id: 't9',
      trackedAt: DateTime(2026, 3, 24, 8),
      stoolType: 3,
    );
    final merged = mergePending(empty(), [
      OutboxItem(
        id: 't9',
        type: DiaryEntryType.toilet,
        op: OutboxOp.update,
        row: {
          'stool_type': 2,
          'tracked_at': wallClockToWire(DateTime(2026, 3, 25, 8)),
        },
        display: toilet.toJson(),
        queuedAt: queuedAt,
      ),
    ], day);

    final shown = merged.toiletEntries.single;
    expect(shown.id, 't9');
    expect(shown.stoolType, 2);
    expect(shown.trackedAt, DateTime(2026, 3, 25, 8));
  });

  test('a queued or just-sent drink takes its name from its display data', () {
    final drink = testDrinkEntry(id: 'd', drinkId: 'x');
    final merged = mergePending(empty(), [
      OutboxItem(
        id: 'd',
        type: DiaryEntryType.drink,
        op: OutboxOp.upsert,
        row: {'id': 'd', ...drink.toInsertJson()},
        display: const {
          'drinks': {'name': 'Kombucha'},
        },
        queuedAt: queuedAt,
      ),
    ], day);

    expect(merged.drinks.single.drinkName, 'Kombucha');
  });

  test('a queued update of an entry not on the day is ignored', () {
    // Without a display snapshot, even one moving into the day: its row
    // holds only the changed fields.
    final merged = mergePending(empty(), [
      item(DiaryEntryType.toilet, OutboxOp.update, 't9', {
        'stool_type': 2,
        'tracked_at': wallClockToWire(DateTime(2026, 3, 25, 8)),
      }),
    ], day);

    expect(merged.toiletEntries, isEmpty);
  });

  test('a queued delete hides the entry', () {
    final server = testEntryQueryResult(
      meals: [
        testMealEntry(id: 'm1'),
        testMealEntry(id: 'm2'),
      ],
    );

    final merged = mergePending(server, [
      item(DiaryEntryType.meal, OutboxOp.delete, 'm1', const {}),
    ], day);

    expect(merged.meals.map((m) => m.id), ['m2']);
  });

  test('an item of one kind leaves another kind with that id alone', () {
    final server = testEntryQueryResult(
      toiletEntries: [testToiletEntry(id: 'x')],
    );

    final merged = mergePending(server, [
      item(DiaryEntryType.meal, OutboxOp.delete, 'x', const {}),
    ], day);

    expect(merged.toiletEntries.single.id, 'x');
  });

  test('an unreadable row is left out, the server copy kept', () {
    final server = testEntryQueryResult(
      toiletEntries: [testToiletEntry(id: 't1', stoolType: 3)],
    );

    final merged = mergePending(server, [
      item(DiaryEntryType.toilet, OutboxOp.upsert, 't1', {
        'id': 't1',
        'tracked_at': wallClockToWire(DateTime(2026, 3, 25, 9)),
        // stool_type missing
      }),
      item(DiaryEntryType.toilet, OutboxOp.upsert, 't2', {'id': 't2'}),
    ], day);

    expect(merged.toiletEntries.single.stoolType, 3);
  });

  test('the merged lists are newest first', () {
    final server = testEntryQueryResult(
      toiletEntries: [
        testToiletEntry(id: 'late', trackedAt: DateTime(2026, 3, 25, 18)),
        testToiletEntry(id: 'early', trackedAt: DateTime(2026, 3, 25, 6)),
      ],
    );
    final row = testToiletEntry(
      id: 'mid',
      trackedAt: DateTime(2026, 3, 25, 12),
    ).toJson();

    final merged = mergePending(server, [
      item(DiaryEntryType.toilet, OutboxOp.upsert, 'mid', row),
    ], day);

    expect(merged.toiletEntries.map((t) => t.id), ['late', 'mid', 'early']);
  });
}
