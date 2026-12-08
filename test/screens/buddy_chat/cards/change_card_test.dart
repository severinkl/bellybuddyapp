import 'dart:io';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/note_entry.dart';
import 'package:belly_buddy/models/toilet_entry.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/providers/relief_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/change_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_group_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/relief_card.dart';
import 'package:belly_buddy/screens/diary/widgets/detail_sheets/detail_sheet_scaffold.dart'
    show deleteTooLateToUndo;
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/relief/relief_content.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/buddy_chat_fakes.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/logs.dart';
import '../../../helpers/outbox_fakes.dart';

class _Insights extends InsightsNotifier {
  @override
  Future<Insights> build() async => lockedInsights();
}

const _entryId = 'e0000000-0000-4000-8000-000000000001';
const _changeId = 'c0000000-0000-4000-8000-000000000091';
const _deleteId = 'c0000000-0000-4000-8000-000000000092';
const _reliefId = 'c0000000-0000-4000-8000-000000000093';

/// Yesterday 08:00 and the day before, as wall clock.
final _yesterday = () {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - 1, 8);
}();
final _dayBefore = _yesterday.subtract(const Duration(days: 1));

Map<String, dynamic> _toiletPayload({
  int stoolType = 3,
  String? notes = 'nach dem Kaffee',
  DateTime? at,
}) => {
  'stool_type': stoolType,
  'notes': notes,
  'tracked_at': wallClockToWire(at ?? _yesterday),
};

/// „das war vorgestern, nicht gestern", and weicher: stool type and time
/// change, the notes do not.
final _change = testChatCard(_changeId, ChatCardKind.change, {
  'entry_kind': 'toilet',
  'entry_id': _entryId,
  'before': _toiletPayload(),
  'after': _toiletPayload(stoolType: 4, at: _dayBefore),
});

final _deleteNote = testChatCard(_deleteId, ChatCardKind.delete, {
  'entry_kind': 'note',
  'entry_id': _entryId,
  'before': {
    'text': 'Schlecht geschlafen',
    'tracked_at': wallClockToWire(_yesterday),
  },
});

ChatCard _relief(String exerciseId) =>
    testChatCard(_reliefId, ChatCardKind.relief, {'exercise_id': exerciseId});

final _toilet = ToiletEntry(
  id: _entryId,
  trackedAt: _yesterday,
  stoolType: 3,
  notes: 'nach dem Kaffee',
);

final _note = NoteEntry(
  id: _entryId,
  text: 'Schlecht geschlafen',
  trackedAt: _yesterday,
);

/// The cards of the one message on show.
class _Host extends ConsumerWidget {
  const _Host({this.actionable = true});

  final bool actionable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref
        .watch(buddyChatProvider)
        .requireValue
        .messages
        .single
        .cards;
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          ChatReplyCards(cards: cards, onBuddy: (_) {}, actionable: actionable),
        ],
      ),
    );
  }
}

class _Harness {
  _Harness(this.container, this.service, this.entries, this.server);

  final ProviderContainer container;
  final FakeBuddyChatService service;
  final RecordingEntriesNotifier entries;
  final FakeEntryRepository server;

  ChatCard card(String id) => container
      .read(buddyChatProvider)
      .requireValue
      .messages
      .single
      .cards
      .firstWhere((c) => c.id == id);
}

Future<_Harness> _pump(
  WidgetTester tester,
  List<ChatCard> cards, {
  EntriesState loaded = const EntriesState(),
  EntryQueryResult onServer = EntryQueryResult.empty,
  bool offline = false,
  bool reliefOn = true,
  bool actionable = true,
  List<ReliefExercise>? reliefContent,
}) async {
  captureLogs();
  SharedPreferences.setMockInitialValues({});
  final now = DateTime.now();
  final service = FakeBuddyChatService()..cards.addAll(cards);
  final entries = RecordingEntriesNotifier(loaded: loaded);
  final server = FakeEntryRepository()..seedResult(onServer);
  if (offline) {
    server.fetchEntryError = const SocketException('Failed host lookup');
  }
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => _Host(actionable: actionable),
      ),
      GoRoute(
        path: '/relief/:id',
        builder: (_, state) =>
            Scaffold(body: Text('Übung ${state.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      currentUserIdProvider.overrideWithValue(testUserId),
      buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
      entryRepositoryProvider.overrideWithValue(server),
      insightsProvider.overrideWith(_Insights.new),
      buddyProvider.overrideWith(
        () => FakeBuddyNotifier(() => buddyStatus(streak: 4)),
      ),
      buddyClockProvider.overrideWithValue(() => now),
      careNowProvider.overrideWithValue(CareNow.at(const CareLog(), now)),
      buddyChatServiceProvider.overrideWithValue(service),
      buddyChatProvider.overrideWith(
        () => FakeBuddyChatNotifier(
          BuddyChatState(messages: [testChatMessage('b1', cards: cards)]),
        ),
      ),
      entriesProvider.overrideWith(() => entries),
      pendingOutboxProvider.overrideWith(FakePendingOutbox.new),
      drinkRepositoryProvider.overrideWithValue(FakeDrinkRepository()),
      reliefEnabledProvider.overrideWithValue(reliefOn),
      if (reliefContent != null)
        reliefContentProvider.overrideWithValue(reliefContent),
    ],
  );
  addTearDown(container.dispose);
  await container.read(buddyChatProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  return _Harness(container, service, entries, server);
}

Finder _button(String label) => find.bySemanticsLabel(label);

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  test('a new drink is „(neu)" only on an open change', () {
    final p = DrinkProposal.tryParse({
      'drink_id': null,
      'drink_name': 'Mate',
      'amount_ml': 250,
      'tracked_at': '2026-12-06T09:00:00+00:00',
    })!;
    final now = DateTime(2026, 12, 6, 12);
    expect(
      ChangeCardCopy.value(EntryField.drink, p, now, proposed: true),
      'Mate (neu)',
    );
    expect(
      ChangeCardCopy.value(EntryField.drink, p, now, proposed: false),
      'Mate',
    );
    expect(ChangeCardCopy.value(EntryField.drink, p, now), 'Mate');
  });

  group('change card', () {
    testWidgets('shows only the fields that differ, vorher → nachher', (
      tester,
    ) async {
      await _pump(tester, [
        _change,
      ], loaded: EntriesState(toiletEntries: [_toilet]));
      final now = DateTime.now();

      expect(find.text('Klo ändern · gestern 08:00'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Konsistenz: vorher Normal, nachher Weich'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Zeit: vorher ${EntryCardCopy.time(_yesterday, now)}, '
          'nachher ${EntryCardCopy.time(_dayBefore, now)}',
        ),
        findsOneWidget,
      );
      // The notes did not change: no row.
      expect(find.textContaining('Notiz'), findsNothing);
      expect(find.textContaining('nach dem Kaffee'), findsNothing);
      expect(_button('Übernehmen: Klo ändern'), findsOneWidget);
      expect(find.byTooltip(ChangeCardCopy.dismissChange), findsOneWidget);
    });

    testWidgets('„Übernehmen" applies it and the card says „Geändert"', (
      tester,
    ) async {
      final h = await _pump(tester, [
        _change,
      ], loaded: EntriesState(toiletEntries: [_toilet]));

      await tester.tap(_button('Übernehmen: Klo ändern'));
      await tester.pumpAndSettle();

      final (_, fields as Map) = h.entries.updated.single;
      expect(fields['stool_type'], 4);
      expect(fields['tracked_at'], _dayBefore);
      expect(h.card(_changeId).state, ChatCardState.saved);
      expect(find.text(ChangeCardCopy.changed), findsOneWidget);
      expect(_button('Übernehmen: Klo ändern'), findsNothing);
      // No undo for a change in the chat.
      expect(find.text(EntryCardCopy.undo), findsNothing);
    });

    testWidgets('the entry gone as it shows: the line, reported dismissed', (
      tester,
    ) async {
      final h = await _pump(tester, [_change]);

      expect(find.text('Klo ändern · ${ChangeCardCopy.gone}'), findsOneWidget);
      expect(h.service.resolved.single, (
        id: _changeId,
        state: ChatCardState.dismissed,
        entryId: null,
      ));
      expect(_button('Übernehmen: Klo ändern'), findsNothing);
    });

    testWidgets('offline and not loaded: the buttons stay', (tester) async {
      final h = await _pump(tester, [_change], offline: true);

      expect(_button('Übernehmen: Klo ändern'), findsOneWidget);
      expect(h.service.resolved, isEmpty);

      await tester.tap(_button('Übernehmen: Klo ändern'));
      await tester.pumpAndSettle();

      expect(find.text(ChatCardCopy.changeFailed), findsOneWidget);
      expect(h.card(_changeId).state, ChatCardState.proposed);
    });

    testWidgets('dismissed with the close control', (tester) async {
      final h = await _pump(tester, [
        _change,
      ], loaded: EntriesState(toiletEntries: [_toilet]));

      await tester.tap(find.byTooltip(ChangeCardCopy.dismissChange));
      await tester.pumpAndSettle();

      expect(h.service.resolved.single.state, ChatCardState.dismissed);
      expect(
        find.text('Klo ändern · ${ChangeCardCopy.notApplied}'),
        findsOneWidget,
      );
      expect(h.entries.updated, isEmpty);
    });

    testWidgets('an old stool type 7 before shows as a step', (tester) async {
      final card = testChatCard(_changeId, ChatCardKind.change, {
        'entry_kind': 'toilet',
        'entry_id': _entryId,
        'before': _toiletPayload(stoolType: 7),
        'after': _toiletPayload(stoolType: 5),
      });
      await _pump(tester, [
        card,
      ], loaded: EntriesState(toiletEntries: [_toilet]));

      expect(
        find.bySemanticsLabel('Konsistenz: vorher Stufe 7, nachher Flüssig'),
        findsOneWidget,
      );
    });

    testWidgets('a change with nothing to change: not shown at all', (
      tester,
    ) async {
      final card = testChatCard(_changeId, ChatCardKind.change, {
        'entry_kind': 'toilet',
        'entry_id': _entryId,
        'before': _toiletPayload(),
        'after': _toiletPayload(notes: ' nach dem Kaffee '),
      });
      final h = await _pump(tester, [
        card,
      ], loaded: EntriesState(toiletEntries: [_toilet]));

      expect(find.byType(ChangeCard), findsNothing);
      expect(h.server.fetchedEntries, isEmpty);
    });

    testWidgets('an after out of range: not shown at all', (tester) async {
      final card = testChatCard(_changeId, ChatCardKind.change, {
        'entry_kind': 'toilet',
        'entry_id': _entryId,
        'before': _toiletPayload(),
        'after': _toiletPayload(stoolType: 7),
      });
      await _pump(tester, [
        card,
      ], loaded: EntriesState(toiletEntries: [_toilet]));

      expect(find.byType(ChangeCard), findsNothing);
    });

    testWidgets('never part of an entry group of its group id', (tester) async {
      final entryCards = [
        for (final c in fixtureEntryCards().take(2))
          c.copyWith(groupId: 'shared'),
      ];
      await _pump(tester, [
        ...entryCards,
        _change.copyWith(groupId: 'shared'),
      ], loaded: EntriesState(toiletEntries: [_toilet]));

      expect(find.byType(EntryGroupCard), findsOneWidget);
      expect(find.text(EntryGroupCard.saveAllLabel(2, 2)), findsOneWidget);
      expect(find.byType(ChangeCard), findsOneWidget);
    });

    testWidgets('of a reply still running: content only, nothing looked up', (
      tester,
    ) async {
      final h = await _pump(tester, [_change], actionable: false);

      expect(find.text('Klo ändern · gestern 08:00'), findsOneWidget);
      expect(_button('Übernehmen: Klo ändern'), findsNothing);
      expect(find.byTooltip(ChangeCardCopy.dismissChange), findsNothing);
      expect(h.server.fetchedEntries, isEmpty);
      expect(h.service.resolved, isEmpty);
    });
  });

  group('delete card', () {
    testWidgets('shows the entry and „Löschen"; deleted, „Gelöscht"', (
      tester,
    ) async {
      final h = await _pump(tester, [
        _deleteNote,
      ], loaded: EntriesState(notes: [_note]));

      expect(find.text('Notiz löschen · gestern 08:00'), findsOneWidget);
      expect(find.text('Schlecht geschlafen'), findsOneWidget);
      expect(find.byTooltip(ChangeCardCopy.dismissDelete), findsOneWidget);

      await tester.tap(_button('Löschen: Notiz'));
      await tester.pumpAndSettle();

      // Hidden, „Rückgängig" on the card and in the SnackBar; not deleted.
      expect(h.entries.hidden.keys, [_entryId]);
      expect(h.entries.deleted, isEmpty);
      expect(h.service.resolved, isEmpty);
      expect(find.text(ChangeCardCopy.deleted), findsOneWidget);
      expect(find.text('Eintrag gelöscht.'), findsOneWidget);
      expect(_button('Rückgängig: Notiz löschen'), findsOneWidget);
      expect(_button('Löschen: Notiz'), findsNothing);

      // The SnackBar goes without „Rückgängig": deleted, reported.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(h.entries.deleted, [('note', _entryId)]);
      expect(h.service.resolved.single, (
        id: _deleteId,
        state: ChatCardState.saved,
        entryId: _entryId,
      ));
      expect(find.text(ChangeCardCopy.deleted), findsOneWidget);
      expect(_button('Rückgängig: Notiz löschen'), findsNothing);
    });

    testWidgets('„Rückgängig" on the card brings the entry back; the card '
        'is proposed again, nothing reported', (tester) async {
      final h = await _pump(tester, [
        _deleteNote,
      ], loaded: EntriesState(notes: [_note]));
      await tester.tap(_button('Löschen: Notiz'));
      await tester.pumpAndSettle();

      await tester.tap(_button('Rückgängig: Notiz löschen'));
      await tester.pumpAndSettle();

      expect(h.entries.restored, [_entryId]);
      expect(find.text('Eintrag gelöscht.'), findsNothing);
      expect(_button('Löschen: Notiz'), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(h.entries.deleted, isEmpty);
      expect(h.service.resolved, isEmpty);
      expect(h.card(_deleteId).state, ChatCardState.proposed);
    });

    testWidgets('a second delete keeps its own undo when the first '
        'SnackBar closes after it', (tester) async {
      final h = await _pump(tester, [
        _deleteNote,
      ], loaded: EntriesState(notes: [_note]));
      await tester.tap(_button('Löschen: Notiz'));
      await tester.pumpAndSettle();
      // Undone on the card: the first SnackBar starts to go …
      await tester.tap(_button('Rückgängig: Notiz löschen'));
      await tester.pump();
      // … and the card deletes again before it has gone.
      await tester.tap(_button('Löschen: Notiz'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(h.entries.deleted, isEmpty, reason: 'the first did not commit');

      await tester.tap(_button('Rückgängig: Notiz löschen'));
      await tester.pumpAndSettle();

      expect(h.entries.restored, [_entryId, _entryId]);
      expect(find.text(deleteTooLateToUndo), findsNothing);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(h.entries.deleted, isEmpty);
      expect(h.service.resolved, isEmpty);
      expect(h.card(_deleteId).state, ChatCardState.proposed);
    });

    testWidgets('„Rückgängig" in the SnackBar does the same', (tester) async {
      final h = await _pump(tester, [
        _deleteNote,
      ], loaded: EntriesState(notes: [_note]));
      await tester.tap(_button('Löschen: Notiz'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Rückgängig'),
        ),
      );
      await tester.pumpAndSettle();

      expect(h.entries.restored, [_entryId]);
      expect(h.entries.deleted, isEmpty);
      expect(h.service.resolved, isEmpty);
      expect(_button('Löschen: Notiz'), findsOneWidget);
    });

    testWidgets('the entry gone as it shows: the line', (tester) async {
      await _pump(tester, [_deleteNote]);

      expect(
        find.text('Notiz löschen · ${ChangeCardCopy.gone}'),
        findsOneWidget,
      );
    });

    testWidgets('found on the server, not loaded: the button stays', (
      tester,
    ) async {
      final h = await _pump(
        tester,
        [_deleteNote],
        onServer: EntryQueryResult(
          meals: const [],
          toiletEntries: const [],
          gutFeelings: const [],
          drinks: const [],
          notes: [_note],
        ),
      );

      expect(_button('Löschen: Notiz'), findsOneWidget);
      expect(h.server.fetchedEntries, [_entryId]);
      expect(h.service.resolved, isEmpty);
    });
  });

  group('cards of older entries', () {
    Map<String, dynamic> bareMeal(DateTime at) => {
      'title': 'Suppe',
      'ingredients': <Object>[],
      'tracked_at': wallClockToWire(at),
      'has_photo': false,
    };

    testWidgets('a time-only change of a meal without ingredients', (
      tester,
    ) async {
      final card = testChatCard(_changeId, ChatCardKind.change, {
        'entry_kind': 'meal',
        'entry_id': _entryId,
        'before': bareMeal(_yesterday),
        'after': bareMeal(_dayBefore),
      });
      final meal = MealEntry(
        id: _entryId,
        trackedAt: _yesterday,
        title: 'Suppe',
      );
      final h = await _pump(tester, [
        card,
      ], loaded: EntriesState(meals: [meal]));

      expect(find.text('Mahlzeit ändern · gestern 08:00'), findsOneWidget);
      expect(find.textContaining('Zutaten'), findsNothing);

      await tester.tap(_button('Übernehmen: Mahlzeit ändern'));
      await tester.pumpAndSettle();

      final (_, written as MealEntry) = h.entries.updated.single;
      expect(written, meal.copyWith(trackedAt: _dayBefore));
    });

    testWidgets('a note-only change of a toilet entry of stool type 7', (
      tester,
    ) async {
      final card = testChatCard(_changeId, ChatCardKind.change, {
        'entry_kind': 'toilet',
        'entry_id': _entryId,
        'before': _toiletPayload(stoolType: 7),
        'after': _toiletPayload(stoolType: 7, notes: 'neu'),
      });
      final h = await _pump(tester, [
        card,
      ], loaded: EntriesState(toiletEntries: [_toilet.copyWith(stoolType: 7)]));

      expect(
        find.bySemanticsLabel('Notiz: vorher nach dem Kaffee, nachher neu'),
        findsOneWidget,
      );
      expect(find.textContaining('Konsistenz'), findsNothing);

      await tester.tap(_button('Übernehmen: Klo ändern'));
      await tester.pumpAndSettle();

      final (_, fields as Map) = h.entries.updated.single;
      expect(fields['stool_type'], 7);
      expect(fields['notes'], 'neu');
    });

    testWidgets('a change emptying ingredients or setting stool type 7: '
        'not shown', (tester) async {
      await _pump(tester, [
        testChatCard(_changeId, ChatCardKind.change, {
          'entry_kind': 'meal',
          'entry_id': _entryId,
          'before': {
            ...bareMeal(_yesterday),
            'ingredients': [
              {'name': 'Nudeln', 'fodmaps': <String>[]},
            ],
          },
          'after': bareMeal(_yesterday),
        }),
        testChatCard(_deleteId, ChatCardKind.change, {
          'entry_kind': 'toilet',
          'entry_id': _entryId,
          'before': _toiletPayload(),
          'after': _toiletPayload(stoolType: 7),
        }),
      ]);

      expect(find.byType(ChangeCard), findsNothing);
    });

    testWidgets('a delete of a meal without ingredients: title, time, '
        'deleted', (tester) async {
      final card = testChatCard(_deleteId, ChatCardKind.delete, {
        'entry_kind': 'meal',
        'entry_id': _entryId,
        'before': bareMeal(_yesterday),
      });
      final h = await _pump(
        tester,
        [card],
        loaded: EntriesState(
          meals: [
            MealEntry(id: _entryId, trackedAt: _yesterday, title: 'Suppe'),
          ],
        ),
      );

      expect(find.text('Mahlzeit löschen · gestern 08:00'), findsOneWidget);
      expect(find.text('Suppe'), findsOneWidget);

      await tester.tap(_button('Löschen: Mahlzeit'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(h.entries.deleted, [('meal', _entryId)]);
      expect(find.text(ChangeCardCopy.deleted), findsOneWidget);
    });
  });

  group('relief card', () {
    testWidgets('title and duration; „Starten" opens the exercise', (
      tester,
    ) async {
      final h = await _pump(tester, [_relief('bauchatmung')]);
      final exercise = reliefExerciseById('bauchatmung')!;

      expect(find.text(ReliefCardCopy.heading), findsOneWidget);
      expect(
        find.text('${exercise.title} · ${exercise.minutes} Min.'),
        findsOneWidget,
      );
      // A link, not a proposal: nothing to dismiss.
      expect(find.byType(IconButton), findsNothing);

      await tester.tap(_button('Starten: ${exercise.title}'));
      await tester.pumpAndSettle();

      expect(find.text('Übung bauchatmung'), findsOneWidget);
      expect(
        RoutePaths.reliefExerciseFor('bauchatmung'),
        '/relief/bauchatmung',
      );
      // Never reported.
      expect(h.service.resolved, isEmpty);
    });

    testWidgets('absent when relief is off', (tester) async {
      await _pump(tester, [_relief('bauchatmung')], reliefOn: false);

      expect(find.byType(ReliefCard), findsNothing);
      expect(find.text(ReliefCardCopy.heading), findsNothing);
    });

    testWidgets('absent for an exercise the app does not have', (tester) async {
      await _pump(
        tester,
        [_relief('bauchatmung')],
        reliefContent: [reliefExerciseById('box_atmung')!],
      );

      expect(find.text(ReliefCardCopy.heading), findsNothing);
    });

    testWidgets('of a reply still running: no button', (tester) async {
      await _pump(tester, [_relief('bauchatmung')], actionable: false);

      expect(find.text(ReliefCardCopy.heading), findsOneWidget);
      expect(find.textContaining('Starten'), findsNothing);
    });
  });
}
