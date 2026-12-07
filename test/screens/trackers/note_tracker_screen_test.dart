// ignore_for_file: invalid_use_of_internal_member
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/note_entry.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/trackers/note/note_text_field.dart';
import 'package:belly_buddy/screens/trackers/note/note_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/tracker_proposal.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';
import 'package:belly_buddy/widgets/common/bb_button.dart';
import 'package:belly_buddy/widgets/common/date_time_chips.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/app_host.dart' show germanRouterApp;
import '../../helpers/fakes.dart';

/// Pushes [screen] over a home page; returns the container.
Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget screen, {
  required FakeEntryRepository entries,
}) async {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(path: '/t', builder: (_, _) => screen),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      entryRepositoryProvider.overrideWithValue(entries),
      buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
      currentUserIdProvider.overrideWithValue('test-user'),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  router.push('/t');
  await tester.pumpAndSettle();
  return container;
}

BbButton _saveButton(WidgetTester tester) => tester.widget<BbButton>(
  find.ancestor(of: find.text('Speichern'), matching: find.byType(BbButton)),
);

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(NoteTextField.fieldKey), text);
  await tester.pump();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.tap(find.text('Speichern'));
  await tester.pumpAndSettle();
}

final _earlier = DateTime(2026, 12, 1, 7, 30);

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('blank text keeps „Speichern" disabled, with a hint', (
    tester,
  ) async {
    await _pump(
      tester,
      const NoteTrackerScreen(),
      entries: FakeEntryRepository(),
    );
    expect(find.text('Notiz'), findsWidgets);
    expect(_saveButton(tester).onPressed, isNull);
    expect(find.text(NoteTrackerScreen.blankHint), findsOneWidget);

    await _type(tester, '   \n  ');
    expect(_saveButton(tester).onPressed, isNull);

    await _type(tester, 'Schlecht geschlafen');
    expect(_saveButton(tester).onPressed, isNotNull);
    expect(find.text(NoteTrackerScreen.blankHint), findsNothing);
  });

  testWidgets('saving writes the trimmed text at the chosen time, closes '
      'with „Notiz gespeichert" and tells the Buddy nothing', (tester) async {
    final entries = FakeEntryRepository();
    final container = await _pump(
      tester,
      const NoteTrackerScreen(),
      entries: entries,
    );
    await _type(tester, '  Schlecht geschlafen \n');
    tester
        .widget<DateTimeChips>(find.byType(DateTimeChips))
        .onChanged(_earlier);
    await tester.pump();

    await _tapSave(tester);

    final row = entries.inserted.single;
    expect(row['text'], 'Schlecht geschlafen');
    // The wall clock in the UTC slot (see utils/wall_clock.dart).
    expect(row['tracked_at'], '2026-12-01T07:30:00.000Z');
    expect(find.text('home-sentinel'), findsOneWidget);
    expect(find.text(NoteTrackerScreen.savedMessage), findsOneWidget);
    expect(find.text('Rückgängig'), findsOneWidget);
    // No success page, no Buddy event.
    expect(find.text('Eingetragen!'), findsNothing);
    expect(container.read(buddyEventsProvider), isNull);
  });

  testWidgets('„Rückgängig" after a new note deletes it again', (tester) async {
    final entries = FakeEntryRepository();
    await _pump(tester, const NoteTrackerScreen(), entries: entries);
    await _type(tester, 'Stress im Büro');
    await _tapSave(tester);
    final id = entries.inserted.single['id'] as String;

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();

    expect(entries.deleted, [('note', id)]);
  });

  testWidgets('a time in the future is refused and not saved', (tester) async {
    final entries = FakeEntryRepository();
    await _pump(
      tester,
      NoteTrackerScreen(at: DateTime.now().add(const Duration(days: 1))),
      entries: entries,
    );
    await _type(tester, 'Morgen');

    await tester.tap(find.text('Speichern'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(futureTimeMessage), findsOneWidget);
    expect(entries.inserted, isEmpty);
    expect(find.byType(NoteTrackerScreen), findsOneWidget);
  });

  testWidgets('a past day opens at its noon', (tester) async {
    await _pump(
      tester,
      NoteTrackerScreen(at: DateTime(2026, 11, 18)),
      entries: FakeEntryRepository(),
    );
    final chips = tester.widget<DateTimeChips>(find.byType(DateTimeChips));
    expect(chips.value, DateTime(2026, 11, 18, 12));
  });

  group('edit', () {
    final note = NoteEntry(
      id: 'note-7',
      text: 'Viel Stress heute',
      trackedAt: DateTime(2026, 11, 30, 18, 5),
    );

    testWidgets('pre-fills the text and time and updates the note', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await _pump(tester, NoteTrackerScreen(edit: note), entries: entries);
      expect(find.text('Notiz bearbeiten'), findsOneWidget);
      expect(find.text('Viel Stress heute'), findsOneWidget);
      expect(
        tester.widget<DateTimeChips>(find.byType(DateTimeChips)).value,
        note.trackedAt,
      );

      await _type(tester, 'Wenig Stress heute ');
      await _tapSave(tester);

      expect(entries.inserted, isEmpty);
      final (table, id, data) = entries.updates.single;
      expect(table, 'note_entries');
      expect(id, 'note-7');
      expect(data['text'], 'Wenig Stress heute');
      expect(data['tracked_at'], '2026-11-30T18:05:00.000Z');
      expect(find.text(NoteTrackerScreen.savedMessage), findsOneWidget);
    });

    testWidgets('„Rückgängig" puts the previous text and time back', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await _pump(tester, NoteTrackerScreen(edit: note), entries: entries);
      await _type(tester, 'Anders');
      tester
          .widget<DateTimeChips>(find.byType(DateTimeChips))
          .onChanged(_earlier);
      await tester.pump();
      await _tapSave(tester);

      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();

      expect(entries.deleted, isEmpty);
      final (_, id, data) = entries.updates.last;
      expect(id, 'note-7');
      expect(data['text'], 'Viel Stress heute');
      expect(data['tracked_at'], '2026-11-30T18:05:00.000Z');
    });

    testWidgets('unchanged, back leaves without asking', (tester) async {
      await _pump(
        tester,
        NoteTrackerScreen(edit: note),
        entries: FakeEntryRepository(),
      );
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });
  });

  testWidgets('a chat proposal fills a new note; its save and its '
      '„Rückgängig" are reported', (tester) async {
    final entries = FakeEntryRepository();
    final saved = <String>[];
    var undone = 0;
    await _pump(
      tester,
      NoteTrackerScreen(
        proposal: TrackerProposal(
          NoteProposal(text: 'Schlecht geschlafen', trackedAt: _earlier),
          entryId: 'c0000000-0000-4000-8000-0000000000e1',
          onSaved: saved.add,
          onUndone: () => undone++,
        ),
      ),
      entries: entries,
    );
    expect(find.text('Schlecht geschlafen'), findsOneWidget);
    await _tapSave(tester);
    final row = entries.inserted.single;
    expect(row['text'], 'Schlecht geschlafen');
    expect(row['id'], 'c0000000-0000-4000-8000-0000000000e1');
    expect(saved, [row['id']]);
    expect(undone, 0);

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();

    expect(entries.deleted.single.$2, row['id']);
    expect(undone, 1);
  });

  testWidgets('back after typing asks before throwing it away', (tester) async {
    await _pump(
      tester,
      const NoteTrackerScreen(),
      entries: FakeEntryRepository(),
    );
    await _type(tester, 'Etwas');
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
  });

  testWidgets('at most 2000 characters, the counter from 1800 on', (
    tester,
  ) async {
    await _pump(
      tester,
      const NoteTrackerScreen(),
      entries: FakeEntryRepository(),
    );
    await _type(tester, 'a' * (AppConstants.noteEntryCounterFrom - 1));
    expect(find.textContaining('/ 2000'), findsNothing);

    await _type(tester, 'a' * AppConstants.noteEntryCounterFrom);
    expect(find.text('1800 / 2000'), findsOneWidget);

    await _type(tester, 'a' * 2100);
    final field = tester.widget<TextField>(find.byKey(NoteTextField.fieldKey));
    expect(field.controller!.text.length, AppConstants.noteEntryMaxLength);
  });

  testWidgets('a failed save says so and stays', (tester) async {
    final entries = FakeEntryRepository()..insertFailures = 1;
    await _pump(tester, const NoteTrackerScreen(), entries: entries);
    await _type(tester, 'Notiz');
    await _tapSave(tester);

    expect(
      find.text('Speichern hat nicht geklappt. Versuch es bitte nochmal.'),
      findsOneWidget,
    );
    expect(find.byType(NoteTrackerScreen), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNotNull);
  });
}
