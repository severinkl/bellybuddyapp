import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/utils/date_format_utils.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/diary/widgets/diary_detail_sheets.dart';
import 'package:belly_buddy/screens/trackers/note/note_text_field.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/utils/diary_helpers.dart';
import 'package:belly_buddy/widgets/common/bb_button.dart';
import 'package:belly_buddy/widgets/common/date_time_chips.dart';

import '../../../../helpers/fixtures.dart';
import '../../../../helpers/mocks.dart';
import '../../../../helpers/riverpod_helpers.dart';

/// One diary entry per kind (gut values within the 1-5 sliders).
DiaryEntry _entryOf(DiaryEntryType type) => DiaryHelpers.buildEntries(
  testEntryQueryResult(
    gutFeelings: [testGutFeelingEntry(cramps: 1)],
    notes: [testNoteEntry()],
  ),
).firstWhere((e) => e.type == type);

/// The kinds whose sheet is edited in place (a meal's opens its tracker).
final _editable = DiaryEntryType.values.where((t) => t != DiaryEntryType.meal);

/// Puts every edit and delete into the outbox, as offline.
class _OfflineWriter implements EntryWriter {
  /// The display snapshot of the last edit.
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
    this.display = display;
    return WriteResult.queued;
  }

  @override
  Future<WriteResult> delete(DiaryEntryType type, String id) async =>
      WriteResult.queued;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late MockEntryRepository repo;

  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
  });

  setUp(() {
    repo = MockEntryRepository();
    when(() => repo.deleteByType(any(), any())).thenAnswer((_) async {});
    when(() => repo.updateEntry(any(), any(), any())).thenAnswer((_) async {});
  });

  Future<void> openSheet(
    WidgetTester tester,
    DiaryEntry entry, {
    List<Override> overrides = const [],
  }) async {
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
        ...overrides,
      ],
    );
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
  }

  Future<void> tapDelete(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Eintrag löschen'));
    await tester.tap(find.text('Eintrag löschen'));
    await tester.pumpAndSettle();
  }

  /// Waits out the undo SnackBar's five seconds and its exit.
  Future<void> waitOut(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  group('VoiceOver', () {
    for (final type in _editable) {
      testWidgets('${type.name}: the button is labelled „Bearbeiten"', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await openSheet(tester, _entryOf(type));

        // A text button: seen and read as its label.
        expect(find.text('Bearbeiten'), findsOneWidget);
        expect(
          tester.getSemantics(find.text('Bearbeiten')).label,
          contains('Bearbeiten'),
        );
        semantics.dispose();
      });
    }
  });

  group('Eintrag löschen', () {
    for (final type in DiaryEntryType.values) {
      testWidgets('${type.name}: no question; deleted after „Rückgängig" '
          'had its time', (tester) async {
        final entry = _entryOf(type);
        await openSheet(tester, entry);

        await tapDelete(tester);
        expect(find.text('Eintrag löschen'), findsNothing);
        expect(find.text('Eintrag gelöscht.'), findsOneWidget);
        verifyNever(() => repo.deleteByType(any(), any()));

        await waitOut(tester);
        verify(() => repo.deleteByType(type.name, entry.id)).called(1);
      });
    }

    testWidgets('a failed delete says so', (tester) async {
      when(
        () => repo.deleteByType(any(), any()),
      ).thenThrow(Exception('offline'));
      await openSheet(tester, _entryOf(DiaryEntryType.drink));

      await tapDelete(tester);
      await waitOut(tester);

      expect(
        find.text('Löschen hat nicht geklappt. Versuch es bitte nochmal.'),
        findsOneWidget,
      );
    });
  });

  group('Änderung speichern', () {
    for (final type in _editable) {
      testWidgets('${type.name}: the sheet closes and the page says '
          '„Änderung gespeichert."', (tester) async {
        await openSheet(tester, _entryOf(type));
        await tester.tap(find.byIcon(Icons.edit));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Speichern'));
        await tester.tap(find.text('Speichern'));
        await tester.pumpAndSettle();

        expect(find.text('Speichern'), findsNothing);
        expect(find.text('Änderung gespeichert.'), findsOneWidget);
        expect(find.text(ErrorCopy.savedOnPhone), findsNothing);
      });
    }
  });

  group('offline', () {
    final offline = [entryWriterProvider.overrideWithValue(_OfflineWriter())];

    testWidgets('a queued delete says it waits', (tester) async {
      await openSheet(
        tester,
        _entryOf(DiaryEntryType.toilet),
        overrides: offline,
      );

      await tapDelete(tester);
      await waitOut(tester);

      expect(find.text('Eintrag löschen'), findsNothing);
      // A plain note, not the offline error: it may be online and only
      // follow a write still queued.
      expect(find.text(ErrorCopy.savedOnPhone), findsOneWidget);
      expect(find.text(ErrorCopy.offline), findsNothing);
    });

    testWidgets('a queued edit closes the sheet and says it waits', (
      tester,
    ) async {
      final writer = _OfflineWriter();
      final entry = _entryOf(DiaryEntryType.toilet);
      await openSheet(
        tester,
        entry,
        overrides: [entryWriterProvider.overrideWithValue(writer)],
      );
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.text('Speichern'), findsNothing);
      expect(find.text(ErrorCopy.savedOnPhone), findsOneWidget);
      expect(find.text('Änderung gespeichert.'), findsNothing);
      expect(find.text(ErrorCopy.offline), findsNothing);
      // The whole entry goes along to show it (a move to another day).
      expect(writer.display?['id'], entry.id);
      expect(writer.display?['tracked_at'], isA<String>());
    });

    testWidgets('a delete that was sent shows nothing', (tester) async {
      await openSheet(tester, _entryOf(DiaryEntryType.toilet));

      await tapDelete(tester);
      await waitOut(tester);

      expect(find.text(ErrorCopy.offline), findsNothing);
      expect(find.text(ErrorCopy.savedOnPhone), findsNothing);
    });
  });

  group('Bearbeiten', () {
    Future<void> startEditing(WidgetTester tester, DiaryEntryType type) async {
      await openSheet(tester, _entryOf(type));
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
    }

    for (final type in [
      DiaryEntryType.toilet,
      DiaryEntryType.drink,
      DiaryEntryType.gutFeeling,
      DiaryEntryType.note,
    ]) {
      testWidgets('${type.name}: date and time can be changed', (tester) async {
        await startEditing(tester, type);
        final moved = DateTime(2026, 3, 22, 8, 15);

        tester
            .widget<DateTimeChips>(find.byType(DateTimeChips))
            .onChanged(moved);
        await tester.pump();
        expect(
          find.text(formatDiaryDayLabel(moved, DateTime.now())),
          findsOneWidget,
        );
        expect(find.text('08:15'), findsOneWidget);

        await tester.ensureVisible(find.text('Speichern'));
        await tester.tap(find.text('Speichern'));
        await tester.pumpAndSettle();

        final data =
            verify(
                  () =>
                      repo.updateEntry(any(), _entryOf(type).id, captureAny()),
                ).captured.single
                as Map<String, dynamic>;
        // The wall clock in the UTC slot (see utils/wall_clock.dart).
        expect(data['tracked_at'], '2026-03-22T08:15:00.000Z');
        expect(find.text('Speichern'), findsNothing);
      });
    }

    testWidgets('a note: its text shows, and editing saves the trimmed text', (
      tester,
    ) async {
      final entry = _entryOf(DiaryEntryType.note);
      await openSheet(tester, entry);
      expect(find.text('Notiz'), findsOneWidget);
      expect(find.text('Viel Stress heute'), findsOneWidget);
      expect(find.text('Eintrag löschen'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(NoteTextField.fieldKey),
        ' Schlecht geschlafen ',
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      final data =
          verify(
                () => repo.updateEntry('note_entries', entry.id, captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      expect(data['text'], 'Schlecht geschlafen');
      expect(find.text('Änderung gespeichert.'), findsOneWidget);
    });

    testWidgets('a note emptied cannot be saved', (tester) async {
      await startEditing(tester, DiaryEntryType.note);
      await tester.enterText(find.byKey(NoteTextField.fieldKey), '   ');
      await tester.pump();

      final save = tester.widget<BbButton>(
        find.ancestor(
          of: find.text('Speichern'),
          matching: find.byType(BbButton),
        ),
      );
      expect(save.onPressed, isNull);
    });

    testWidgets('a note: „Abbrechen" drops the edit', (tester) async {
      await startEditing(tester, DiaryEntryType.note);
      await tester.enterText(find.byKey(NoteTextField.fieldKey), 'Anders');
      await tester.pump();
      await tester.ensureVisible(find.text('Abbrechen'));
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      expect(find.text('Viel Stress heute'), findsOneWidget);
      expect(find.byKey(NoteTextField.fieldKey), findsNothing);
      verifyNever(() => repo.updateEntry(any(), any(), any()));
    });

    testWidgets('the date chips show only while editing', (tester) async {
      await openSheet(tester, _entryOf(DiaryEntryType.toilet));
      expect(find.byType(DateTimeChips), findsNothing);

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      expect(find.byType(DateTimeChips), findsOneWidget);
    });

    testWidgets('Speichern is the standard primary button', (tester) async {
      await startEditing(tester, DiaryEntryType.toilet);

      final button = find.ancestor(
        of: find.text('Speichern'),
        matching: find.byType(BbButton),
      );
      expect(button, findsOneWidget);
    });

    testWidgets('a failed save says so and keeps editing', (tester) async {
      when(
        () => repo.updateEntry(any(), any(), any()),
      ).thenThrow(Exception('offline'));
      await startEditing(tester, DiaryEntryType.toilet);

      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(
        find.text('Speichern hat nicht geklappt. Versuch es bitte nochmal.'),
        findsOneWidget,
      );
      expect(find.text('Speichern'), findsOneWidget);
    });

    testWidgets('a drink keeps its note when edited', (tester) async {
      final drink = testDrinkEntry().copyWith(notes: 'mit Zitrone');
      final entry = DiaryEntry(
        id: drink.id,
        type: DiaryEntryType.drink,
        trackedAt: drink.trackedAt,
        title: drink.drinkName,
        subtitle: '',
        data: DrinkDiaryData(drink),
      );
      await openSheet(tester, entry);
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      final data =
          verify(
                () => repo.updateEntry(any(), drink.id, captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      expect(data['notes'], 'mit Zitrone');
    });

    testWidgets('the drink amount field is „Menge in ml" with „250" entered', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await startEditing(tester, DiaryEntryType.drink);

      final node = tester
          .getSemantics(find.byType(TextField))
          .getSemanticsData();
      expect(node.label, contains('Menge in ml'));
      expect(node.value, '250');
      semantics.dispose();
    });

    testWidgets('a drink amount over 3000 ml cannot be saved', (tester) async {
      await startEditing(tester, DiaryEntryType.drink);

      await tester.enterText(find.byType(TextField), '99999');
      await tester.pump();

      expect(find.text('Bitte gib 1 bis 3000 ml ein.'), findsOneWidget);
      final save = tester.widget<BbButton>(
        find.ancestor(
          of: find.text('Speichern'),
          matching: find.byType(BbButton),
        ),
      );
      expect(save.onPressed, isNull);

      await tester.enterText(find.byType(TextField), '750');
      await tester.pump();
      await tester.ensureVisible(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      final data =
          verify(
                () => repo.updateEntry(any(), any(), captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      expect(data['amount_ml'], 750);
    });
  });
}
