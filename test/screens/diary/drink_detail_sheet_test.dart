import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/drink.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/diary/widgets/detail_sheets/drink_detail.dart';
import 'package:belly_buddy/screens/diary/widgets/diary_detail_sheets.dart';
import 'package:belly_buddy/screens/trackers/drink/widgets/drink_search.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/services/outbox/pending_merge.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/mocks.dart';
import '../../helpers/riverpod_helpers.dart';

/// Keeps every edit in the outbox, as offline, and remembers its row and
/// display snapshot.
class _OfflineWriter implements EntryWriter {
  Map<String, dynamic>? row;
  Map<String, dynamic>? display;

  @override
  Future<WriteResult> update(
    DiaryEntryType type,
    String id,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
    Map<String, dynamic> display = const {},
  }) async {
    this.row = row;
    this.display = display;
    return WriteResult.queued;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockEntryRepository repo;
  final water = testDrink();
  final tea = testDrink(id: 'tea-id', name: 'Pfefferminztee');
  final entry = () {
    final drink = testDrinkEntry();
    return DiaryEntry(
      id: drink.id,
      type: DiaryEntryType.drink,
      trackedAt: drink.trackedAt,
      title: drink.drinkName,
      subtitle: '',
      data: DrinkDiaryData(drink),
    );
  }();

  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
  });

  setUp(() {
    repo = MockEntryRepository();
    when(() => repo.updateEntry(any(), any(), any())).thenAnswer((_) async {});
  });

  Future<void> open(WidgetTester tester, {EntryWriter? writer}) async {
    await tester.pumpWithProviders(
      Scaffold(
        body: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => showDiaryDetailSheet(context, ref, entry),
            child: const Text('öffnen'),
          ),
        ),
      ),
      overrides: [
        entryRepositoryProvider.overrideWithValue(repo),
        drinkRepositoryProvider.overrideWithValue(
          FakeDrinkRepository()..seedDrinks([water, tea]),
        ),
        currentUserIdProvider.overrideWithValue(testUserId),
        if (writer != null) entryWriterProvider.overrideWithValue(writer),
      ],
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
  }

  Future<void> pickTea(WidgetTester tester) async {
    await tester.tap(find.byKey(DrinkDetail.drinkRowKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(DrinkSearch.searchFieldKey), 'Pfeff');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pfefferminztee').last);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
  }

  testWidgets('the sheet has a labelled „Bearbeiten" button', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWithProviders(
      Scaffold(
        body: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => showDiaryDetailSheet(context, ref, entry),
            child: const Text('öffnen'),
          ),
        ),
      ),
      overrides: [
        entryRepositoryProvider.overrideWithValue(repo),
        currentUserIdProvider.overrideWithValue(testUserId),
      ],
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();

    expect(find.text('Bearbeiten'), findsOneWidget);
    final size = tester.getSize(find.widgetWithText(TextButton, 'Bearbeiten'));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(find.text('Bearbeiten')).label,
      contains('Bearbeiten'),
    );
    semantics.dispose();
  });

  testWidgets('changing the drink saves its drink_id', (tester) async {
    await open(tester);
    expect(find.text('Wasser'), findsWidgets);

    await pickTea(tester);
    // The row now shows the pick.
    expect(
      find.descendant(
        of: find.byKey(DrinkDetail.drinkRowKey),
        matching: find.text('Pfefferminztee'),
      ),
      findsOneWidget,
    );
    await save(tester);

    final data =
        verify(
              () => repo.updateEntry(any(), entry.id, captureAny()),
            ).captured.single
            as Map<String, dynamic>;
    expect(data['drink_id'], 'tea-id');
    expect(data['amount_ml'], 250);
  });

  testWidgets('a new drink and amount are both sent', (tester) async {
    await open(tester);
    await pickTea(tester);
    await tester.enterText(find.byType(TextField).first, '400');
    await tester.pump();
    await save(tester);

    final data =
        verify(
              () => repo.updateEntry(any(), entry.id, captureAny()),
            ).captured.single
            as Map<String, dynamic>;
    expect(data['drink_id'], 'tea-id');
    expect(data['amount_ml'], 400);
  });

  testWidgets('a search typed before the drinks are in shows them once '
      'they arrive', (tester) async {
    final drinks = Completer<List<Drink>>();
    await tester.pumpWithProviders(
      Scaffold(
        body: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => showDiaryDetailSheet(context, ref, entry),
            child: const Text('öffnen'),
          ),
        ),
      ),
      overrides: [
        entryRepositoryProvider.overrideWithValue(repo),
        drinkRepositoryProvider.overrideWithValue(
          _SlowDrinkRepository(drinks.future),
        ),
        currentUserIdProvider.overrideWithValue(testUserId),
      ],
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bearbeiten'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(DrinkDetail.drinkRowKey));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byKey(DrinkSearch.searchFieldKey), 'Pfeff');
    await tester.pump();

    // Still loading: it says so, and offers no new drink of that name.
    expect(find.text(DrinkSearch.loadingLabel), findsOneWidget);
    expect(find.textContaining('hinzufügen'), findsNothing);

    drinks.complete([water, tea]);
    await tester.pumpAndSettle();

    expect(find.text(DrinkSearch.loadingLabel), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(DrinkSearch.suggestionsKey),
        matching: find.text('Pfefferminztee'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the drink search reopened shows no old suggestions', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(DrinkDetail.drinkRowKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(DrinkSearch.searchFieldKey), 'Pfeff');
    await tester.pumpAndSettle();
    expect(find.byKey(DrinkSearch.suggestionsKey), findsOneWidget);

    // Closed and opened again: an empty field, no list.
    await tester.tap(find.byKey(DrinkDetail.drinkRowKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(DrinkDetail.drinkRowKey));
    await tester.pumpAndSettle();
    expect(find.byKey(DrinkSearch.suggestionsKey), findsNothing);
  });

  testWidgets('without a change the drink is left alone', (tester) async {
    await open(tester);

    await save(tester);

    final data =
        verify(
              () => repo.updateEntry(any(), entry.id, captureAny()),
            ).captured.single
            as Map<String, dynamic>;
    expect(data.containsKey('drink_id'), isFalse);
  });

  testWidgets('a queued change of drink shows the new drink name', (
    tester,
  ) async {
    final writer = _OfflineWriter();
    await open(tester, writer: writer);

    await pickTea(tester);
    await tester.enterText(find.byType(TextField).first, '400');
    await tester.pump();
    await save(tester);

    expect(writer.row?['drink_id'], 'tea-id');
    // The merged diary entry, as the outbox shows it, names the new drink.
    final item = OutboxItem(
      id: entry.id,
      type: DiaryEntryType.drink,
      op: OutboxOp.update,
      row: writer.row!,
      display: writer.display!,
      queuedAt: DateTime.utc(2026, 3, 25, 12),
    );
    final merged = mergePending(EntryQueryResult.empty, [
      item,
    ], DateTime(2026, 3, 25));
    expect(merged.drinks.single.drinkName, 'Pfefferminztee');
    expect(merged.drinks.single.drinkId, 'tea-id');
    expect(merged.drinks.single.amountMl, 400);
  });
}

/// Answers [fetchAll] with [drinks] (when it completes).
class _SlowDrinkRepository extends FakeDrinkRepository {
  _SlowDrinkRepository(this.drinks);
  final Future<List<Drink>> drinks;

  @override
  Future<List<Drink>> fetchAll() => drinks;
}
