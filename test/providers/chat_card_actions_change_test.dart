import 'dart:async';
import 'dart:io';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/drink_entry.dart';
import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/note_entry.dart';
import 'package:belly_buddy/models/toilet_entry.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/chat_card_results.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/utils/date_format_utils.dart'
    show futureTimeMessage;
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/buddy_chat_fakes.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/logs.dart';
import '../helpers/outbox_fakes.dart';

class _Insights extends InsightsNotifier {
  @override
  Future<Insights> build() async => lockedInsights();
}

const _coffee = 'd0000000-0000-4000-8000-000000000001';
const _tea = 'd0000000-0000-4000-8000-000000000002';
const _entryId = 'e0000000-0000-4000-8000-000000000001';

String _wire(DateTime at) => wallClockToWire(at);

final _monday = DateTime(2026, 11, 30, 8);
final _sunday = DateTime(2026, 11, 29, 8);

/// A change card of [kind] for entry [_entryId].
ChatCard _change(
  String kind,
  Map<String, dynamic> before,
  Map<String, dynamic> after, {
  String id = 'c0000000-0000-4000-8000-000000000091',
}) => testChatCard(id, ChatCardKind.change, {
  'entry_kind': kind,
  'entry_id': _entryId,
  'before': before,
  'after': after,
});

ChatCard _delete(String kind, Map<String, dynamic> before) => testChatCard(
  'c0000000-0000-4000-8000-000000000092',
  ChatCardKind.delete,
  {'entry_kind': kind, 'entry_id': _entryId, 'before': before},
);

Map<String, dynamic> _toiletPayload({
  int stoolType = 3,
  String? notes = 'alt',
  DateTime? at,
}) => {
  'stool_type': stoolType,
  'notes': notes,
  'tracked_at': _wire(at ?? _monday),
};

Map<String, dynamic> _gutPayload({int bloating = 4, DateTime? at}) => {
  'bloating': bloating,
  'gas': 2,
  'cramps': 1,
  'fullness': 1,
  'stress': null,
  'happiness': null,
  'energy': null,
  'focus': null,
  'body_feel': null,
  'notes': null,
  'tracked_at': _wire(at ?? _monday),
};

Map<String, dynamic> _mealPayload({
  String title = 'Pasta',
  List<String> ingredients = const ['Nudeln', 'Knoblauch'],
  DateTime? at,
}) => {
  'title': title,
  'ingredients': [
    for (final i in ingredients)
      {
        'name': i,
        'fodmaps': i == 'Knoblauch' ? ['Fruktane'] : <String>[],
      },
  ],
  'tracked_at': _wire(at ?? _monday),
  'has_photo': false,
};

Map<String, dynamic> _drinkPayload({
  String drinkId = _coffee,
  String name = 'Kaffee',
  int amount = 250,
}) => {
  'drink_id': drinkId,
  'drink_name': name,
  'amount_ml': amount,
  'tracked_at': _wire(_monday),
};

Map<String, dynamic> _notePayload({String text = 'Schlecht geschlafen'}) => {
  'text': text,
  'tracked_at': _wire(_monday),
};

final _toilet = ToiletEntry(
  id: _entryId,
  trackedAt: _monday,
  stoolType: 3,
  // Edited by the user since the proposal.
  notes: 'vom Nutzer geändert',
);

final _gut = GutFeelingEntry(
  id: _entryId,
  trackedAt: _monday,
  bloating: 4,
  // Edited since: 3, not the proposal's 2.
  gas: 3,
  cramps: 1,
  fullness: 1,
  stress: 2,
  notes: 'eigene Notiz',
);

final _meal = MealEntry(
  id: _entryId,
  trackedAt: _monday,
  title: 'Pasta vom Nutzer',
  ingredients: const ['Nudeln', 'Knoblauch'],
  imageUrl: 'https://example.test/pasta.jpg',
  notes: 'lecker',
);

final _drink = DrinkEntry(
  id: _entryId,
  trackedAt: _monday,
  drinkId: _coffee,
  drinkName: 'Kaffee',
  amountMl: 250,
  notes: 'im Büro',
);

final _note = NoteEntry(
  id: _entryId,
  text: 'Schlecht geschlafen',
  trackedAt: _monday,
);

EntriesState _loaded({
  List<MealEntry> meals = const [],
  List<ToiletEntry> toilets = const [],
  List<GutFeelingEntry> gutFeelings = const [],
  List<DrinkEntry> drinks = const [],
  List<NoteEntry> notes = const [],
}) => EntriesState(
  meals: meals,
  toiletEntries: toilets,
  gutFeelings: gutFeelings,
  drinks: drinks,
  notes: notes,
);

/// The note [_entryId] as a queued insert.
OutboxItem _queuedNote() => OutboxItem(
  id: _entryId,
  type: DiaryEntryType.note,
  op: OutboxOp.upsert,
  row: {'id': _entryId, ..._notePayload()},
  queuedAt: DateTime.utc(2026, 12, 1),
);

/// A queue read from the device only when the test says so ([load]), as
/// at a cold start: empty until then.
class _LateOutbox extends PendingOutboxNotifier {
  _LateOutbox(this._items);

  final List<OutboxItem> _items;
  final _loaded = Completer<void>();

  @override
  Future<void> get ready => _loaded.future;

  @override
  List<OutboxItem> build() => const [];

  @override
  Future<void> refresh() async {}

  void load() {
    state = _items;
    _loaded.complete();
  }
}

/// A queue whose reading from the device failed: the lookup throws.
class _BrokenOutbox extends FakePendingOutbox {
  @override
  Future<void> get ready => Future.error(StateError('unreadable'));
}

void main() {
  final now = DateTime.now();

  late ProviderContainer container;
  late FakeBuddyChatService service;
  late RecordingEntriesNotifier entries;
  late FakeEntryRepository server;
  late FixedAlternativesGeneration alternatives;

  setUp(captureLogs);

  /// The actions with [card] on show, [loaded] entries on show and
  /// [onServer] on the server; [offline]: the server cannot be asked.
  Future<ChatCardActions> build(
    ChatCard card, {
    EntriesState loaded = const EntriesState(),
    EntryQueryResult onServer = EntryQueryResult.empty,
    bool offline = false,
    List<OutboxItem> pending = const [],
    PendingOutboxNotifier Function()? outbox,
  }) async {
    SharedPreferences.setMockInitialValues({});
    service = FakeBuddyChatService()..cards.add(card);
    entries = RecordingEntriesNotifier(loaded: loaded);
    server = FakeEntryRepository()..seedResult(onServer);
    if (offline) {
      server.fetchEntryError = const SocketException('Failed host lookup');
    }
    alternatives = FixedAlternativesGeneration(AlternativesGeneration.done);
    final drinks = FakeDrinkRepository()
      ..seedDrinks([
        testDrink(id: _coffee, name: 'Kaffee'),
        testDrink(id: 'd0000000-0000-4000-8000-000000000003', name: 'Wasser'),
      ]);
    container = ProviderContainer.test(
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
            BuddyChatState(
              messages: [
                testChatMessage('b1', cards: [card]),
              ],
            ),
          ),
        ),
        entriesProvider.overrideWith(() => entries),
        pendingOutboxProvider.overrideWith(
          outbox ?? () => FakePendingOutbox(pending),
        ),
        drinkRepositoryProvider.overrideWithValue(drinks),
        alternativesGenerationProvider.overrideWith(() => alternatives),
      ],
    );
    container.listen(buddyChatProvider, (_, _) {});
    container.listen(entriesProvider, (_, _) {});
    container.listen(pendingOutboxProvider, (_, _) {});
    await container.read(buddyChatProvider.future);
    return container.read(chatCardActionsProvider);
  }

  ChatCard shown(ChatCard card) => container
      .read(buddyChatProvider)
      .requireValue
      .messages
      .single
      .cards
      .single;

  group('applyChange writes exactly the fields that differ', () {
    test(
      'a moved toilet entry: the time only, the rest as it is now',
      () async {
        final card = _change(
          'toilet',
          _toiletPayload(),
          _toiletPayload(at: _sunday),
        );
        final actions = await build(card, loaded: _loaded(toilets: [_toilet]));

        expect(await actions.applyChange(card), isNull);

        final (kind, fields as Map) = entries.updated.single;
        expect(kind, 'toilet');
        expect(fields['id'], _entryId);
        expect(fields['stool_type'], 3);
        // The user's own edit since the proposal stays.
        expect(fields['notes'], 'vom Nutzer geändert');
        expect(fields['tracked_at'], _sunday);
        expect(fields['current'], _toilet);
      },
    );

    test(
      'a gut feeling: the changed scale, the others as they are now',
      () async {
        final card = _change(
          'gut_feeling',
          _gutPayload(),
          _gutPayload(bloating: 2),
        );
        final actions = await build(card, loaded: _loaded(gutFeelings: [_gut]));

        expect(await actions.applyChange(card), isNull);

        final (_, fields as Map) = entries.updated.single;
        expect(fields['bloating'], 2);
        expect(fields['gas'], 3);
        expect(fields['stress'], 2);
        expect(fields['notes'], 'eigene Notiz');
        // Not moved: no time, as the Verlauf passes none.
        expect(fields['tracked_at'], isNull);
      },
    );

    test(
      'a meal: the new ingredient names; title, photo, notes stay',
      () async {
        final card = _change(
          'meal',
          _mealPayload(),
          _mealPayload(ingredients: ['Nudeln', 'Zucchini']),
        );
        final actions = await build(card, loaded: _loaded(meals: [_meal]));

        expect(await actions.applyChange(card), isNull);

        final (kind, meal as MealEntry) = entries.updated.single;
        expect(kind, 'meal');
        expect(meal, _meal.copyWith(ingredients: ['Nudeln', 'Zucchini']));
        // Sent: the server looks at the meals, as after the tracker's edit.
        expect(alternatives.runs, 1);
      },
    );

    test('a drink: another drink of the user, by its catalogue name', () async {
      final card = _change(
        'drink',
        _drinkPayload(),
        _drinkPayload(
          drinkId: 'd0000000-0000-4000-8000-000000000003',
          name: 'Wasser (Buddy)',
          amount: 500,
        ),
      );
      final actions = await build(card, loaded: _loaded(drinks: [_drink]));

      expect(await actions.applyChange(card), isNull);

      final (_, fields as Map) = entries.updated.single;
      expect(fields['drink_id'], 'd0000000-0000-4000-8000-000000000003');
      expect(fields['drink_name'], 'Wasser');
      expect(fields['amount_ml'], 500);
      expect(fields['notes'], 'im Büro');
      expect(fields['current'], _drink);
    });

    test(
      'a drink no longer in the catalogue: refused, card proposed',
      () async {
        final card = _change(
          'drink',
          _drinkPayload(),
          _drinkPayload(drinkId: _tea, name: 'Tee'),
        );
        final actions = await build(card, loaded: _loaded(drinks: [_drink]));

        expect(await actions.applyChange(card), ChatCardCopy.drinkNotFound);

        expect(entries.updated, isEmpty);
        expect(service.resolved, isEmpty);
        expect(shown(card).state, ChatCardState.proposed);
      },
    );

    test('a note: the new text', () async {
      final card = _change(
        'note',
        _notePayload(),
        _notePayload(text: 'Sehr schlecht geschlafen'),
      );
      final actions = await build(card, loaded: _loaded(notes: [_note]));

      expect(await actions.applyChange(card), isNull);

      final (_, note as NoteEntry) = entries.updated.single;
      expect(note, _note.copyWith(text: 'Sehr schlecht geschlafen'));
    });
  });

  group('a change of an older entry', () {
    test('a meal without ingredients: the time only', () async {
      final bare = _meal.copyWith(ingredients: const []);
      final card = _change(
        'meal',
        _mealPayload(ingredients: const []),
        _mealPayload(ingredients: const [], at: _sunday),
      );
      expect(ChatCard.tryParse(card.toJson()), isNotNull);
      final actions = await build(card, loaded: _loaded(meals: [bare]));

      expect(await actions.applyChange(card), isNull);

      final (_, meal as MealEntry) = entries.updated.single;
      expect(meal, bare.copyWith(trackedAt: _sunday));
    });

    test('a toilet entry of stool type 7: the notes only', () async {
      final old = _toilet.copyWith(stoolType: 7);
      final card = _change(
        'toilet',
        _toiletPayload(stoolType: 7),
        _toiletPayload(stoolType: 7, notes: 'neu'),
      );
      expect(ChatCard.tryParse(card.toJson()), isNotNull);
      final actions = await build(card, loaded: _loaded(toilets: [old]));

      expect(await actions.applyChange(card), isNull);

      final (_, fields as Map) = entries.updated.single;
      expect(fields['stool_type'], 7);
      expect(fields['notes'], 'neu');
      expect(fields['tracked_at'], isNull);
    });

    test('a delete of a meal without ingredients deletes', () async {
      final card = _delete('meal', _mealPayload(ingredients: const []));
      expect(ChatCard.tryParse(card.toJson()), isNotNull);
      final actions = await build(
        card,
        loaded: _loaded(meals: [_meal.copyWith(ingredients: const [])]),
      );

      expect(await actions.applyDelete(card), isNull);
      await actions.finishDelete(card);
      expect(entries.deleted, [('meal', _entryId)]);
    });
  });

  group('applyChange', () {
    test('reports saved with the entry id and shows the card saved', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(card, loaded: _loaded(notes: [_note]));

      await actions.applyChange(card);

      expect(service.resolved.single, (
        id: card.id,
        state: ChatCardState.saved,
        entryId: _entryId,
      ));
      expect(shown(card).state, ChatCardState.saved);
      expect(await container.read(chatCardResultsProvider).pending(), isEmpty);
    });

    test('a report that fails waits on the device', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(card, loaded: _loaded(notes: [_note]));
      service.resolveErrors.add(chatOffline);

      await actions.applyChange(card);

      expect(await container.read(chatCardResultsProvider).pending(), [
        PendingCardResult(
          id: card.id,
          state: ChatCardState.saved,
          entryId: _entryId,
        ),
      ]);
      expect(shown(card).state, ChatCardState.saved);
    });

    test('a second tap while it runs is ignored', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(card, loaded: _loaded(notes: [_note]));

      await Future.wait([actions.applyChange(card), actions.applyChange(card)]);

      expect(entries.updated, hasLength(1));
      expect(service.resolved, hasLength(1));
    });

    test('applied twice (a retry), it writes the same', () async {
      final card = _change(
        'toilet',
        _toiletPayload(),
        _toiletPayload(stoolType: 5, at: _sunday),
      );
      final actions = await build(card, loaded: _loaded(toilets: [_toilet]));
      service.resolveErrors.add(chatOffline);
      await actions.applyChange(card);
      final first = entries.updated;
      // A new session with the card still proposed.
      final again = await build(card, loaded: _loaded(toilets: [_toilet]));
      await again.applyChange(card);

      final (_, a as Map) = first.single;
      final (_, b as Map) = entries.updated.single;
      expect(b, a);
    });

    test('a time in the future is refused like a new entry', () async {
      final later = DateTime.now().add(const Duration(hours: 3));
      final card = _change('note', _notePayload(), {
        ..._notePayload(),
        'tracked_at': _wire(later),
      });
      final actions = await build(card, loaded: _loaded(notes: [_note]));

      final refusal = await actions.applyChange(card);

      expect(refusal, futureTimeMessage);
      expect(entries.updated, isEmpty);
      expect(service.resolved, isEmpty);
    });

    test('an entry not loaded is taken from the server', () async {
      final card = _change(
        'toilet',
        _toiletPayload(),
        _toiletPayload(stoolType: 4),
      );
      final actions = await build(
        card,
        onServer: EntryQueryResult(
          meals: const [],
          toiletEntries: [_toilet],
          gutFeelings: const [],
          drinks: const [],
        ),
      );

      expect(await actions.applyChange(card), isNull);

      final (_, fields as Map) = entries.updated.single;
      expect(fields['stool_type'], 4);
      expect(fields['notes'], 'vom Nutzer geändert');
      expect(server.fetchedEntries, [_entryId]);
    });

    test('an entry only queued on the phone is there', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(
        card,
        pending: [
          OutboxItem(
            id: _entryId,
            type: DiaryEntryType.note,
            op: OutboxOp.upsert,
            row: {'id': _entryId, ..._notePayload()},
            queuedAt: DateTime.utc(2026, 12, 1),
          ),
        ],
      );

      expect(await actions.applyChange(card), isNull);

      final (_, note as NoteEntry) = entries.updated.single;
      expect(note.text, 'Neu');
    });

    test('the entry gone: dismissed, nothing written', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(card);

      expect(await actions.applyChange(card), isNull);

      expect(entries.updated, isEmpty);
      expect(service.resolved.single, (
        id: card.id,
        state: ChatCardState.dismissed,
        entryId: null,
      ));
      expect(actions.isGone(shown(card)), isTrue);
    });

    test('a queued delete of the entry: not gone, not to be told', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(
        card,
        onServer: EntryQueryResult(
          meals: const [],
          toiletEntries: const [],
          gutFeelings: const [],
          drinks: const [],
          notes: [_note],
        ),
        pending: [
          OutboxItem(
            id: _entryId,
            type: DiaryEntryType.note,
            op: OutboxOp.delete,
            row: const {},
            queuedAt: DateTime.utc(2026, 12, 1),
          ),
        ],
      );

      expect(await actions.applyChange(card), ChatCardCopy.changeFailed);

      expect(entries.updated, isEmpty);
      expect(service.resolved, isEmpty);
      expect(actions.isGone(shown(card)), isFalse);
    });

    test('an outbox read from the device late: its insert is seen', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final late = _LateOutbox([_queuedNote()]);
      final actions = await build(card, outbox: () => late);

      final applying = actions.applyChange(card);
      await pumpEventQueue();
      // Not decided while the queue is not read yet.
      expect(service.resolved, isEmpty);
      late.load();

      expect(await applying, isNull);
      final (_, note as NoteEntry) = entries.updated.single;
      expect(note.text, 'Neu');
      expect(actions.isGone(shown(card)), isFalse);
    });

    test('an insert sent while the server is asked is not gone', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final outbox = FakePendingOutbox([_queuedNote()]);
      final actions = await build(card, outbox: () => outbox);
      final hold = server.fetchHold = Completer<void>();

      final applying = actions.applyChange(card);
      await pumpEventQueue();
      // The outbox sends it meanwhile: announced, then out of the queue.
      // The server answers as it was asked: without it.
      container.read(outboxSentProvider.notifier).announce([_queuedNote()]);
      outbox.push(const []);
      hold.complete();

      expect(await applying, isNull);
      expect(entries.updated, hasLength(1));
      expect(service.resolved.single.state, ChatCardState.saved);
    });

    test(
      'an insert just sent, not on the server answer yet, is there',
      () async {
        final card = _delete('note', _notePayload());
        final actions = await build(card);
        container.read(outboxSentProvider.notifier).announce([_queuedNote()]);

        await actions.checkEntry(card);

        expect(service.resolved, isEmpty);
        expect(actions.isGone(shown(card)), isFalse);
      },
    );

    test('an id only in another kind\'s list is gone for this kind', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(
        card,
        loaded: _loaded(toilets: [_toilet]),
        onServer: EntryQueryResult(
          meals: const [],
          toiletEntries: [_toilet],
          gutFeelings: const [],
          drinks: const [],
        ),
      );

      await actions.applyChange(card);

      expect(entries.updated, isEmpty);
      expect(actions.isGone(shown(card)), isTrue);
    });

    test('notes are written trimmed, blank as none', () async {
      final card = _change(
        'toilet',
        _toiletPayload(),
        _toiletPayload(notes: '   '),
      );
      final actions = await build(card, loaded: _loaded(toilets: [_toilet]));

      await actions.applyChange(card);

      final (_, fields as Map) = entries.updated.single;
      expect(fields['notes'], isNull);
      expect(fields.containsKey('notes'), isTrue);
    });

    test(
      'deleted in the Verlauf, „Rückgängig" open: the failure line',
      () async {
        final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
        final actions = await build(card, loaded: _loaded(notes: [_note]));
        entries.deletesPending.add(_entryId);

        expect(await actions.applyChange(card), ChatCardCopy.changeFailed);
        expect(entries.updated, isEmpty);
        expect(service.resolved, isEmpty);
      },
    );

    test('offline and not loaded: not gone, the failure line', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(card, offline: true);

      expect(await actions.applyChange(card), ChatCardCopy.changeFailed);

      expect(entries.updated, isEmpty);
      expect(service.resolved, isEmpty);
      expect(actions.isGone(shown(card)), isFalse);
      expect(shown(card).state, ChatCardState.proposed);
    });

    test('a lookup that throws: the failure line, the card released', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(card, outbox: _BrokenOutbox.new);

      expect(await actions.applyChange(card), ChatCardCopy.changeFailed);

      expect(entries.updated, isEmpty);
      expect(service.resolved, isEmpty);
      expect(shown(card).state, ChatCardState.proposed);
      // Released: the next tap runs (and fails the same way).
      expect(await actions.applyChange(card), ChatCardCopy.changeFailed);
    });

    test('a write that fails: the failure line, card proposed', () async {
      final card = _change('note', _notePayload(), _notePayload(text: 'Neu'));
      final actions = await build(card, loaded: _loaded(notes: [_note]));
      entries.updateError = StateError('no');

      expect(await actions.applyChange(card), ChatCardCopy.changeFailed);

      expect(service.resolved, isEmpty);
      expect(shown(card).state, ChatCardState.proposed);
    });
  });

  group('applyDelete', () {
    test('a lookup that throws: the failure line, the card released', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card, outbox: _BrokenOutbox.new);

      expect(await actions.applyDelete(card), ChatCardCopy.deleteFailed);

      expect(entries.hidden, isEmpty);
      expect(service.resolved, isEmpty);
      expect(actions.isDeletePending(card), isFalse);
      expect(shown(card).state, ChatCardState.proposed);
      expect(await actions.applyDelete(card), ChatCardCopy.deleteFailed);
    });

    test('deleted in the Verlauf, „Rückgängig" open: refused', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card, loaded: _loaded(notes: [_note]));
      entries.deletesPending.add(_entryId);

      expect(await actions.applyDelete(card), ChatCardCopy.deleteFailed);

      expect(entries.deleted, isEmpty);
      expect(service.resolved, isEmpty);
      expect(shown(card).state, ChatCardState.proposed);
    });

    test('hides the entry for the Verlauf\'s delete; the card shows it '
        'deleted, nothing is reported yet', () async {
      final card = _delete('toilet', _toiletPayload());
      final actions = await build(card, loaded: _loaded(toilets: [_toilet]));

      expect(await actions.applyDelete(card), isNull);

      expect(entries.hidden.keys, [_entryId]);
      expect(entries.hidden[_entryId]!.type, DiaryEntryType.toilet);
      expect(entries.deleted, isEmpty);
      expect(service.resolved, isEmpty);
      expect(shown(card).state, ChatCardState.saved);
      expect(actions.isDeletePending(shown(card)), isTrue);
    });

    test('the undo window closes: deleted through the kind\'s delete, '
        'reported saved', () async {
      final card = _delete('toilet', _toiletPayload());
      final actions = await build(card, loaded: _loaded(toilets: [_toilet]));
      await actions.applyDelete(card);

      await actions.finishDelete(card);

      expect(entries.deleted, [('toilet', _entryId)]);
      expect(service.resolved.single, (
        id: card.id,
        state: ChatCardState.saved,
        entryId: _entryId,
      ));
      expect(shown(card).state, ChatCardState.saved);
      expect(actions.isDeletePending(shown(card)), isFalse);
      // Once only.
      await actions.finishDelete(card);
      expect(entries.deleted, hasLength(1));
      expect(service.resolved, hasLength(1));
    });

    test('„Rückgängig": the entry comes back, the card is proposed again, '
        'nothing reported', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card, loaded: _loaded(notes: [_note]));
      await actions.applyDelete(card);

      expect(actions.undoDelete(card), isTrue);

      expect(entries.restored, [_entryId]);
      expect(shown(card).state, ChatCardState.proposed);
      expect(actions.isDeletePending(shown(card)), isFalse);
      // The window closing afterwards changes nothing.
      await actions.finishDelete(card);
      expect(entries.deleted, isEmpty);
      expect(service.resolved, isEmpty);
      // The snack's own „Rückgängig" after the card's: nothing to say.
      expect(actions.undoDelete(card), isTrue);
    });

    test('the app left meanwhile: the delete is final and reported', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card, loaded: _loaded(notes: [_note]));
      await actions.applyDelete(card);

      entries.queuePendingDeletes();
      await pumpEventQueue();

      expect(entries.deleted, [('note', _entryId)]);
      expect(service.resolved.single.state, ChatCardState.saved);
      // Too late for „Rückgängig".
      expect(actions.undoDelete(card), isFalse);
    });

    test('offline and not loaded: deleted all the same (outbox)', () async {
      final card = _delete('meal', _mealPayload());
      final actions = await build(card, offline: true);

      expect(await actions.applyDelete(card), isNull);
      await actions.finishDelete(card);

      expect(entries.deleted, [('meal', _entryId)]);
      expect(actions.isGone(shown(card)), isFalse);
    });

    test('a second tap while it runs is ignored', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card, loaded: _loaded(notes: [_note]));

      await Future.wait([actions.applyDelete(card), actions.applyDelete(card)]);
      await actions.finishDelete(card);

      expect(entries.deleted, hasLength(1));
    });

    test('a before with an old stool type 7 is read and deleted', () async {
      final card = _delete('toilet', _toiletPayload(stoolType: 7));
      expect(ChatCard.tryParse(card.toJson()), isNotNull);
      final actions = await build(card, loaded: _loaded(toilets: [_toilet]));

      expect(await actions.applyDelete(card), isNull);
      await actions.finishDelete(card);
      expect(entries.deleted, [('toilet', _entryId)]);
    });
  });

  group('checkEntry', () {
    test('a lookup that throws: could not tell, asked again', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card, outbox: _BrokenOutbox.new);

      await actions.checkEntry(card);
      await actions.checkEntry(card);

      expect(service.resolved, isEmpty);
      expect(actions.isGone(shown(card)), isFalse);
      expect(shown(card).state, ChatCardState.proposed);
    });

    test('the entry gone: dismissed with isGone', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card);

      await actions.checkEntry(card);

      expect(service.resolved.single.state, ChatCardState.dismissed);
      expect(actions.isGone(shown(card)), isTrue);
    });

    test('the entry there, or not to be told (offline): left alone', () async {
      final card = _delete('note', _notePayload());
      var actions = await build(card, loaded: _loaded(notes: [_note]));
      await actions.checkEntry(card);
      expect(service.resolved, isEmpty);

      actions = await build(card, offline: true);
      await actions.checkEntry(card);
      expect(service.resolved, isEmpty);
      expect(shown(card).state, ChatCardState.proposed);
    });

    test('an answer is kept: showing again asks the server no more', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(
        card,
        onServer: EntryQueryResult(
          meals: const [],
          toiletEntries: const [],
          gutFeelings: const [],
          drinks: const [],
          notes: [_note],
        ),
      );

      await actions.checkEntry(card);
      await actions.checkEntry(card);
      expect(server.fetchedEntries, [_entryId]);

      // An apply still looks it up fresh.
      await actions.applyDelete(card);
      expect(server.fetchedEntries, [_entryId, _entryId]);
    });

    test('offline: asked again as it shows again', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card, offline: true);

      await actions.checkEntry(card);
      await actions.checkEntry(card);

      expect(server.fetchedEntries, [_entryId, _entryId]);
    });

    test('a card not proposed any more is not checked', () async {
      final card = _delete('note', _notePayload());
      final actions = await build(card);

      await actions.checkEntry(card.copyWith(state: ChatCardState.saved));

      expect(server.fetchedEntries, isEmpty);
      expect(service.resolved, isEmpty);
    });
  });
}
