import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/diary/widgets/diary_detail_sheets.dart';
import 'package:belly_buddy/utils/diary_helpers.dart';
import 'package:belly_buddy/widgets/common/note_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../../../helpers/fixtures.dart';
import '../../../../helpers/mocks.dart';
import '../../../../helpers/riverpod_helpers.dart';

DiaryEntry _entryOf(DiaryEntryType type, {String? notes}) =>
    DiaryHelpers.buildEntries(
      testEntryQueryResult(
        meals: [testMealEntry(notes: notes)],
        toiletEntries: [testToiletEntry(notes: notes)],
        gutFeelings: [testGutFeelingEntry(cramps: 1, notes: notes)],
        drinks: [testDrinkEntry(notes: notes)],
      ),
    ).firstWhere((e) => e.type == type);

void main() {
  late MockEntryRepository repo;

  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
  });

  setUp(() {
    repo = MockEntryRepository();
    when(() => repo.updateEntry(any(), any(), any())).thenAnswer((_) async {});
  });

  Future<void> open(WidgetTester tester, DiaryEntry entry) async {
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
  }

  Future<Map<String, dynamic>> saveEdited(
    WidgetTester tester,
    DiaryEntry entry,
  ) async {
    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    return verify(
          () => repo.updateEntry(any(), entry.id, captureAny()),
        ).captured.single
        as Map<String, dynamic>;
  }

  // A note entry is itself the note: it has no notes field.
  for (final type in DiaryEntryType.values.where(
    (t) => t != DiaryEntryType.note,
  )) {
    testWidgets('${type.name}: the sheet shows the saved note', (tester) async {
      await open(tester, _entryOf(type, notes: 'Stress im Büro'));
      expect(find.text('Notiz'), findsOneWidget);
      expect(find.text('Stress im Büro'), findsOneWidget);
    });

    testWidgets('${type.name}: without a note the sheet shows none', (
      tester,
    ) async {
      await open(tester, _entryOf(type));
      expect(find.text('Notiz'), findsNothing);
    });
  }

  for (final type in [
    DiaryEntryType.toilet,
    DiaryEntryType.drink,
    DiaryEntryType.gutFeeling,
  ]) {
    testWidgets('${type.name}: editing changes the note', (tester) async {
      final entry = _entryOf(type, notes: 'alt');
      await open(tester, entry);
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      // It has a note: the row starts open.
      expect(find.byKey(NoteField.fieldKey), findsOneWidget);

      await tester.enterText(find.byKey(NoteField.fieldKey), ' neu ');
      expect((await saveEdited(tester, entry))['notes'], 'neu');
    });

    testWidgets('${type.name}: emptying the note clears it', (tester) async {
      final entry = _entryOf(type, notes: 'alt');
      await open(tester, entry);
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(NoteField.fieldKey), '  ');
      expect((await saveEdited(tester, entry))['notes'], isNull);
    });

    testWidgets('${type.name}: a note can be added', (tester) async {
      final entry = _entryOf(type);
      await open(tester, entry);
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      expect(find.byKey(NoteField.fieldKey), findsNothing);

      await tester.ensureVisible(find.text('Notiz (optional)'));
      await tester.tap(find.text('Notiz (optional)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(NoteField.fieldKey), 'Pizza');
      expect((await saveEdited(tester, entry))['notes'], 'Pizza');
    });
  }
}
