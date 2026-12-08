import 'dart:async';
import 'dart:typed_data';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_photo.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/chat_card_results.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart' show WriteResult;
import 'package:belly_buddy/providers/streak_celebration_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/utils/date_format_utils.dart'
    show futureTimeMessage;
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../helpers/buddy_chat_fakes.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/logs.dart';

class _Insights extends InsightsNotifier {
  @override
  Future<Insights> build() async => lockedInsights();
}

const _drinkId = 'd0000000-0000-4000-8000-000000000001';

/// Entry rows as the server keeps them: an insert under an id that is
/// there already changes nothing (as `EntryCrudService.insert` with
/// `ignoreDuplicates`). The first insert lands but answers with an error.
class _LandsOnce extends FakeEntryRepository {
  final rows = <Map<String, dynamic>>[];
  var _answered = false;

  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    if (!rows.any((r) => r['id'] == data['id'])) rows.add(Map.of(data));
    if (!_answered) {
      _answered = true;
      throw StateError('the answer was lost');
    }
  }
}

void main() {
  final now = DateTime.now();
  final cards = fixtureEntryCards();
  final meal = cards[0];
  final drink = cards[1];
  final toilet = cards[2];
  final gut = cards[3];
  final note = cards[4];

  late ProviderContainer container;
  late FakeBuddyChatService service;
  late RecordingEntriesNotifier entries;
  late FakeDrinkRepository drinks;
  late FakeBuddyChatNotifier chat;
  late FixedAlternativesGeneration alternatives;
  late List<String> logs;

  setUp(() => logs = captureLogs());

  Future<ChatCardActions> build({
    List<ChatCard>? shown,
    Map<String, Object> prefs = const {},
    bool realEntries = false,
    List<ChatPhotoTurn> photoTurns = const [],
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    service = FakeBuddyChatService();
    alternatives = FixedAlternativesGeneration(AlternativesGeneration.done);
    entries = RecordingEntriesNotifier();
    drinks = FakeDrinkRepository()
      ..seedDrinks([testDrink(id: _drinkId, name: 'Kaffee')]);
    chat = FakeBuddyChatNotifier(
      BuddyChatState(
        messages: [testChatMessage('b1', cards: shown ?? cards)],
        photoTurns: photoTurns,
      ),
    );
    container = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue(testUserId),
        buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
        entryRepositoryProvider.overrideWithValue(
          realEntries ? _LandsOnce() : FakeEntryRepository(),
        ),
        insightsProvider.overrideWith(_Insights.new),
        buddyProvider.overrideWith(
          () => FakeBuddyNotifier(
            () => buddyStatus(streak: 4, todayCounted: false),
          ),
        ),
        buddyClockProvider.overrideWithValue(() => now),
        careNowProvider.overrideWithValue(CareNow.at(const CareLog(), now)),
        buddyChatServiceProvider.overrideWithValue(service),
        buddyChatProvider.overrideWith(() => chat),
        if (!realEntries) entriesProvider.overrideWith(() => entries),
        drinkRepositoryProvider.overrideWithValue(drinks),
        alternativesGenerationProvider.overrideWith(() => alternatives),
      ],
    );
    container.listen(buddyChatProvider, (_, _) {});
    await container.read(buddyChatProvider.future);
    await container.read(insightsProvider.future);
    await container.read(buddyProvider.future);
    return container.read(chatCardActionsProvider);
  }

  ChatCard shownCard(String id) => container
      .read(buddyChatProvider)
      .requireValue
      .messages
      .expand((m) => m.cards)
      .firstWhere((c) => c.id == id);

  Future<List<PendingCardResult>> waiting() =>
      container.read(chatCardResultsProvider).pending();

  group('builds the entry from the contract fixture', () {
    test('meal: title, ingredient names, the wall-clock time', () async {
      final actions = await build();
      expect(await actions.save(meal), EntrySaveResult.saved);

      final saved = entries.meals.single;
      expect(saved.title, 'Porridge mit Banane');
      expect(saved.ingredients, ['Haferflocken', 'Banane']);
      expect(saved.trackedAt, DateTime(2026, 12, 6, 7, 30));
      // The payload's wall clock as is, never converted.
      expect(saved.trackedAt.isUtc, isFalse);
      expect(saved.imageUrl, isNull);
      expect(saved.notes, isNull);
      expect(entries.mealPhotos.single, (null, null));
      // Sent: the server looks at the meals, as after a tracker's meal.
      expect(alternatives.runs, 1);
    });

    test('drink: drink id, the catalogue name, amount, time', () async {
      final actions = await build();
      expect(await actions.save(drink), EntrySaveResult.saved);

      final saved = entries.drinks.single;
      expect(saved.drinkId, _drinkId);
      expect(saved.drinkName, 'Kaffee');
      expect(saved.amountMl, 250);
      expect(saved.notes, isNull);
      expect(saved.trackedAt, DateTime(2026, 12, 6, 9));
    });

    test('toilet: stool type, notes, time', () async {
      final actions = await build();
      expect(await actions.save(toilet), EntrySaveResult.saved);

      final saved = entries.toilets.single;
      expect(saved.stoolType, 2);
      expect(saved.notes, 'nach dem Kaffee');
      expect(saved.trackedAt, DateTime(2026, 12, 6, 10, 15));
    });

    test('gut feeling: all nine values, open ones null, notes, time', () async {
      final actions = await build();
      expect(await actions.save(gut), EntrySaveResult.saved);

      final saved = entries.gutFeelings.single;
      expect(
        [saved.bloating, saved.gas, saved.cramps, saved.fullness],
        [4, 2, 5, 1],
      );
      expect(
        [
          saved.stress,
          saved.happiness,
          saved.energy,
          saved.focus,
          saved.bodyFeel,
        ],
        [3, null, 2, null, 4],
      );
      expect(saved.notes, 'Krämpfe am Nachmittag');
      expect(saved.trackedAt, DateTime(2026, 12, 6, 15));
    });

    test('note: text and time', () async {
      final actions = await build();
      expect(await actions.save(note), EntrySaveResult.saved);

      final saved = entries.notes.single;
      expect(saved.text, 'Schlecht geschlafen');
      expect(saved.trackedAt, DateTime(2026, 12, 6, 6, 45));
    });

    test('every entry gets the id derived from its card', () async {
      final actions = await build();
      await actions.saveAll(cards);
      final ids = [
        entries.meals.single.id,
        entries.drinks.single.id,
        entries.toilets.single.id,
        entries.gutFeelings.single.id,
        entries.notes.single.id,
      ];
      expect(ids, [for (final c in cards) ChatCardActions.entryIdFor(c.id)]);
      expect(ids.toSet(), hasLength(5));
      expect(Uuid.isValidUUID(fromString: ids.first), isTrue);
    });
  });

  group('one card, one entry', () {
    test('a retry after a failed write writes under the same id', () async {
      final actions = await build();
      entries.addError = StateError('answer lost');
      expect(await actions.save(drink), EntryRefused(ChatCardCopy.saveFailed));
      entries.addError = null;

      expect(await actions.save(drink), EntrySaveResult.saved);

      expect(entries.attempted, [
        ChatCardActions.entryIdFor(drink.id),
        ChatCardActions.entryIdFor(drink.id),
      ]);
      expect(service.resolved.single.entryId, entries.drinks.single.id);
    });

    test('after a restart the card writes the same id again', () async {
      await (await build()).save(note);
      final first = entries.notes.single.id;

      // A new session: nothing in memory.
      await (await build()).save(note);

      expect(entries.notes.single.id, first);
    });

    test(
      'a write whose row is already there ends as saved and reported',
      () async {
        final actions = await build(realEntries: true);
        final repo = container.read(entryRepositoryProvider) as _LandsOnce;

        // The first write lands, its answer is an error.
        expect(await actions.save(note), EntryRefused(ChatCardCopy.saveFailed));
        expect(repo.rows, hasLength(1));
        // Again: the row with the card's id is there, the insert is a no-op.
        expect(await actions.save(note), EntrySaveResult.saved);

        expect(repo.rows, hasLength(1));
        expect(repo.rows.single['id'], ChatCardActions.entryIdFor(note.id));
        expect(service.resolved.single, (
          id: note.id,
          state: ChatCardState.saved,
          entryId: ChatCardActions.entryIdFor(note.id),
        ));
        expect(shownCard(note.id).state, ChatCardState.saved);
      },
    );

    test('the result waits on the device while it is reported', () async {
      final actions = await build();
      final hold = service.hold = Completer<void>();

      final saving = actions.save(toilet);
      await pumpEventQueue();

      expect(await waiting(), [
        PendingCardResult(
          id: toilet.id,
          state: ChatCardState.saved,
          entryId: ChatCardActions.entryIdFor(toilet.id),
        ),
      ]);
      hold.complete();
      await saving;
      expect(await waiting(), isEmpty);
    });

    test('save tells a save that saved from one that did nothing', () async {
      final actions = await build();

      expect(await actions.save(meal), EntrySaveResult.saved);
      // Again: nothing done (already saved here).
      expect(await actions.save(meal), EntrySaveResult.none);
      expect(entries.meals, hasLength(1));
    });
  });

  group('save', () {
    test(
      'writes once, reports saved with the entry id, replaces the card',
      () async {
        final actions = await build();
        expect(await actions.save(meal), EntrySaveResult.saved);

        expect(entries.adds, 1);
        final id = entries.meals.single.id;
        expect(service.resolved.single, (
          id: meal.id,
          state: ChatCardState.saved,
          entryId: id,
        ));
        expect(shownCard(meal.id).state, ChatCardState.saved);
        expect(shownCard(meal.id).entryId, id);
        expect(actions.canUndo(shownCard(meal.id)), isTrue);
      },
    );

    test('tells the Buddy like the tracker would', () async {
      final actions = await build();
      await actions.save(gut);

      final event = container.read(buddyEventsProvider)!;
      expect(event.kind, EntryKind.gutFeeling);
      expect(
        event.sentiment,
        sentimentForGutFeeling(entries.gutFeelings.single),
      );
      expect(event.trackedAt, DateTime(2026, 12, 6, 15));
    });

    test('a note tells the Buddy nothing', () async {
      final actions = await build();
      await actions.save(note);

      expect(container.read(buddyEventsProvider), isNull);
      expect(entries.notes, hasLength(1));
    });

    test('a double tap saves once', () async {
      final actions = await build();
      final first = actions.save(drink);
      final second = actions.save(drink);
      await Future.wait([first, second]);
      // The card object of the first tap again, after it is saved.
      await actions.save(drink);

      expect(entries.drinks, hasLength(1));
      expect(service.resolved, hasLength(1));
    });

    test(
      'a time now in the future is refused; the card stays proposed',
      () async {
        final later = drink.copyWith(
          payload: {
            ...drink.payload,
            'tracked_at': wallClockToWire(now.add(const Duration(hours: 2))),
          },
        );
        final actions = await build(shown: [later]);

        expect(
          await actions.save(later),
          const EntryRefused(futureTimeMessage),
        );
        expect(entries.adds, 0);
        expect(service.resolved, isEmpty);
        expect(shownCard(later.id).state, ChatCardState.proposed);
      },
    );

    group('a new drink', () {
      ChatCard fresh(String name) => drink.copyWith(
        payload: {...drink.payload, 'drink_id': null, 'drink_name': name},
      );

      test('is added to the user\'s drinks, then entered under it', () async {
        final card = fresh('Alkoholfreier Glühwein');
        final actions = await build(shown: [card]);

        expect(await actions.save(card), EntrySaveResult.saved);

        final added = (await drinks.fetchAll()).singleWhere(
          (d) => d.name == 'Alkoholfreier Glühwein',
        );
        expect(added.addedByUserId, testUserId);
        final saved = entries.drinks.single;
        expect((saved.drinkId, saved.drinkName), (added.id, added.name));
        expect(saved.amountMl, (drink.proposal as DrinkProposal).amountMl);
        expect(shownCard(card.id).state, ChatCardState.saved);
      });

      test('one on the list by now is taken, whatever its case', () async {
        final card = fresh(' chai latte ');
        final actions = await build(shown: [card]);
        drinks.seedDrinks([testDrink(id: 'own', name: 'Chai Latte')]);

        expect(await actions.save(card), EntrySaveResult.saved);

        expect(await drinks.fetchAll(), hasLength(1));
        expect(entries.drinks.single.drinkId, 'own');
        expect(entries.drinks.single.drinkName, 'Chai Latte');
      });

      test('an own archived drink of the name comes back', () async {
        final card = fresh('punsch');
        final actions = await build(shown: [card]);
        drinks
          ..seedDrinks([])
          ..archivedDrinks = [testDrink(id: 'old', name: 'Punsch')];

        expect(await actions.save(card), EntrySaveResult.saved);

        expect(drinks.restoreCalls, ['old']);
        expect((await drinks.fetchAll()).single.id, 'old');
        expect(entries.drinks.single.drinkId, 'old');
      });

      test(
        'added at the same moment by another save: that one is taken',
        () async {
          final card = fresh('Punsch');
          final actions = await build(shown: [card]);
          drinks
            ..seedDrinks([])
            ..addedMeanwhile = testDrink(id: 'raced', name: 'punsch');

          expect(await actions.save(card), EntrySaveResult.saved);

          expect(await drinks.fetchAll(), hasLength(1));
          expect(entries.drinks.single.drinkId, 'raced');
          expect(shownCard(card.id).state, ChatCardState.saved);
        },
      );

      test('that cannot be added is refused and nothing is entered', () async {
        final card = fresh('Punsch');
        final actions = await build(shown: [card]);
        drinks.insertError = StateError('offline');

        expect(await actions.save(card), EntryRefused(ChatCardCopy.saveFailed));

        expect(entries.adds, 0);
        expect(shownCard(card.id).state, ChatCardState.proposed);
      });
    });

    test('a drink no longer in the catalogue is refused', () async {
      final actions = await build();
      drinks.seedDrinks([testDrink(id: 'other', name: 'Tee')]);

      expect(
        await actions.save(drink),
        const EntryRefused(ChatCardCopy.drinkNotFound),
      );
      expect(entries.adds, 0);
      expect(shownCard(drink.id).state, ChatCardState.proposed);
    });

    test('a failed write is refused and nothing is reported', () async {
      final actions = await build();
      entries.addError = StateError('boom');

      expect(await actions.save(toilet), EntryRefused(ChatCardCopy.saveFailed));
      expect(service.resolved, isEmpty);
      expect(container.read(buddyEventsProvider), isNull);
      expect(shownCard(toilet.id).state, ChatCardState.proposed);
    });

    test('a meal photo goes with the meal', () async {
      final actions = await build();
      final photo = Uint8List.fromList([1, 2, 3]);
      await actions.save(meal, photo: photo, photoExt: 'jpg');

      expect(entries.mealPhotos.single, (photo, 'jpg'));
    });

    group('a meal card from the chat photo', () {
      final withPhoto = meal.copyWith(
        payload: {...meal.payload, 'has_photo': true},
      );
      final bytes = Uint8List.fromList([9, 8, 7]);

      test('saves with the photo of its turn', () async {
        final actions = await build(
          shown: [withPhoto],
          photoTurns: [
            ChatPhotoTurn(
              userMessageId: 'u1',
              photo: ChatPhoto(bytes: bytes, mime: 'image/png'),
              cardIds: {withPhoto.id},
            ),
          ],
        );
        expect(await actions.save(withPhoto), EntrySaveResult.saved);

        expect(entries.mealPhotos.single, (bytes, 'png'));
      });

      test('two photo turns each save their own photo', () async {
        final second = withPhoto.copyWith(id: 'c2-second');
        final bytes2 = Uint8List.fromList([4, 5]);
        final actions = await build(
          shown: [withPhoto, second],
          photoTurns: [
            ChatPhotoTurn(
              userMessageId: 'u1',
              photo: ChatPhoto(bytes: bytes, mime: 'image/png'),
              cardIds: {withPhoto.id},
            ),
            ChatPhotoTurn(
              userMessageId: 'u2',
              photo: ChatPhoto(bytes: bytes2, mime: 'image/webp'),
              cardIds: {second.id},
            ),
          ],
        );
        await actions.save(second);
        await actions.save(withPhoto);

        expect(entries.mealPhotos, [(bytes2, 'webp'), (bytes, 'png')]);
      });

      test('saves without when the photo is no longer in memory', () async {
        final actions = await build(shown: [withPhoto]);
        expect(await actions.save(withPhoto), EntrySaveResult.saved);

        expect(entries.meals, hasLength(1));
        expect(entries.mealPhotos.single, (null, null));
      });

      test('a card without has_photo never takes a photo', () async {
        final actions = await build(
          shown: [meal],
          photoTurns: [
            ChatPhotoTurn(
              userMessageId: 'u1',
              photo: ChatPhoto(bytes: bytes, mime: 'image/jpeg'),
              cardIds: {meal.id},
            ),
          ],
        );
        await actions.save(meal);

        expect(entries.mealPhotos.single, (null, null));
      });
    });

    test('a card of another kind is not saved', () async {
      const relief = ChatCard(
        id: 'r1',
        messageId: 'b1',
        groupId: 'g2',
        kind: ChatCardKind.relief,
        state: ChatCardState.proposed,
        payload: {'exercise_id': 'bauchatmung'},
      );
      final actions = await build(shown: [relief]);

      expect(await actions.save(relief), EntrySaveResult.none);
      expect(entries.adds, 0);
      expect(service.resolved, isEmpty);
    });
  });

  group('offline', () {
    test('a queued write with a failed report shows saved and waits', () async {
      final actions = await build();
      entries.result = WriteResult.queued;
      service.resolveErrors.add(chatOffline);

      expect(await actions.save(meal), EntrySaveResult.saved);

      final id = entries.meals.single.id;
      expect(shownCard(meal.id).state, ChatCardState.saved);
      expect(shownCard(meal.id).entryId, id);
      expect(await waiting(), [
        PendingCardResult(id: meal.id, state: ChatCardState.saved, entryId: id),
      ]);
      // Still the Buddy's and the streak's, as a tracker's queued entry.
      expect(container.read(buddyEventsProvider), isNotNull);
      // Not on the server yet: nothing to look at.
      expect(alternatives.runs, 0);
    });

    test('the waiting result holds no entry content', () async {
      final actions = await build();
      service.resolveErrors.add(chatOffline);
      await actions.save(note);

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(
        '${AppConstants.keyChatCardResultsPrefix}$testUserId',
      )!;
      expect(raw, isNot(contains('Schlecht geschlafen')));
      expect(raw, contains(note.id));
      expect(logs, isNotEmpty);
      expect(logs.join('\n'), isNot(contains('Schlecht')));
    });

    test('the next open reports it and drops it', () async {
      final actions = await build();
      service.resolveErrors.add(chatOffline);
      await actions.save(toilet);
      final id = entries.toilets.single.id;
      service.resolved.clear();

      await container.read(chatCardResultsProvider).flush();

      expect(service.resolved.single, (
        id: toilet.id,
        state: ChatCardState.saved,
        entryId: id,
      ));
      expect(await waiting(), isEmpty);
    });

    test('a flush that fails again keeps it', () async {
      final actions = await build();
      service.resolveErrors.addAll([chatOffline, chatOffline]);
      await actions.save(toilet);

      await container.read(chatCardResultsProvider).flush();

      expect(await waiting(), hasLength(1));
    });

    test('not_found and already_resolved settle it', () async {
      await build(
        prefs: {
          '${AppConstants.keyChatCardResultsPrefix}$testUserId':
              '[{"id":"a","state":"saved","entry_id":"e1"},'
              '{"id":"b","state":"dismissed","entry_id":null}]',
        },
      );
      service.resolveErrors.addAll([
        const ChatException(status: 404, code: 'not_found', message: 'x'),
        const ChatException(
          status: 409,
          code: 'already_resolved',
          message: 'x',
        ),
      ]);

      await container.read(chatCardResultsProvider).flush();

      expect(service.resolved.map((r) => r.id), ['a', 'b']);
      expect(await waiting(), isEmpty);
    });

    test(
      'a flush drops a result core refuses with 400; a 500 waits on',
      () async {
        await build(
          prefs: {
            '${AppConstants.keyChatCardResultsPrefix}$testUserId':
                '[{"id":"a","state":"saved","entry_id":"e1"},'
                '{"id":"b","state":"dismissed","entry_id":null}]',
          },
        );
        service.resolveErrors.addAll([
          const ChatException(
            status: 400,
            code: 'invalid_request',
            message: 'x',
          ),
          const ChatException(status: 500, code: 'internal', message: 'x'),
        ]);

        await container.read(chatCardResultsProvider).flush();

        expect(service.resolved.map((r) => r.id), ['a', 'b']);
        expect((await waiting()).map((r) => r.id), ['b']);
      },
    );

    test('the waiting results are the user\'s own', () async {
      await build(
        prefs: {
          '${AppConstants.keyChatCardResultsPrefix}someone-else':
              '[{"id":"a","state":"saved","entry_id":"e1"}]',
        },
      );

      await container.read(chatCardResultsProvider).flush();

      expect(service.resolved, isEmpty);
    });

    test('a reload shows a waiting result over the proposed card', () async {
      final actions = await build();
      service.resolveErrors.add(chatOffline);
      await actions.save(note);
      final results = container.read(chatCardResultsProvider);

      final shown = results.shownAs([note, meal]);

      expect(shown[0].state, ChatCardState.saved);
      expect(shown[0].entryId, entries.notes.single.id);
      expect(shown[1], meal);
    });
  });

  group('saveAll', () {
    test('saves in time order and skips what is not given', () async {
      final actions = await build();
      // Unticked: the drink.
      final ticked = [meal, toilet, gut, note];
      final result = await actions.saveAll(ticked);

      expect(result, (anySaved: true, refusal: null));
      expect(service.resolved.map((r) => r.id), [
        note.id, // 06:45
        meal.id, // 07:30
        toilet.id, // 10:15
        gut.id, // 15:00
      ]);
      expect(entries.drinks, isEmpty);
      expect(shownCard(drink.id).state, ChatCardState.proposed);
    });

    test('a refusal is returned in the place of its card', () async {
      final actions = await build();
      drinks.seedDrinks(const []);

      final result = await actions.saveAll([meal, drink]);

      expect(result, (anySaved: true, refusal: ChatCardCopy.drinkNotFound));
    });
  });

  group('markChanged', () {
    test('reports changed with the tracker\'s entry id', () async {
      final actions = await build();
      await actions.markChanged(meal, 'entry-from-tracker');

      expect(service.resolved.single, (
        id: meal.id,
        state: ChatCardState.changed,
        entryId: 'entry-from-tracker',
      ));
      expect(shownCard(meal.id).state, ChatCardState.changed);
      expect(entries.adds, 0);
      expect(actions.canUndo(shownCard(meal.id)), isFalse);
    });
  });

  group('markUndone', () {
    test('the tracker took its entry back: reports dismissed', () async {
      final actions = await build();
      await actions.markChanged(note, 'e1');

      await actions.markUndone(note);

      expect(service.resolved.last, (
        id: note.id,
        state: ChatCardState.dismissed,
        entryId: null,
      ));
      expect(shownCard(note.id).state, ChatCardState.dismissed);
      expect(await waiting(), isEmpty);
    });

    test('while changed is still reported, dismissed wins', () async {
      final actions = await build();
      final hold = service.hold = Completer<void>();
      final changing = actions.markChanged(note, 'e1');
      await pumpEventQueue();

      service.hold = null;
      await actions.markUndone(note);
      hold.complete();
      await changing;

      expect(shownCard(note.id).state, ChatCardState.dismissed);
      expect(await waiting(), isEmpty);
    });

    test('offline it waits like any result', () async {
      final actions = await build();
      await actions.markChanged(note, 'e1');
      service.resolveErrors.add(chatOffline);

      await actions.markUndone(note);

      expect(await waiting(), [
        PendingCardResult(
          id: note.id,
          state: ChatCardState.dismissed,
          entryId: null,
        ),
      ]);
      expect(shownCard(note.id).state, ChatCardState.dismissed);
    });
  });

  group('waiting results over core\'s cards', () {
    PendingCardResult result(ChatCardState state) =>
        PendingCardResult(id: note.id, state: state, entryId: 'e1');

    Future<List<ChatCard>> shownWith(
      PendingCardResult waiting,
      ChatCardState server,
    ) async {
      final results = container.read(chatCardResultsProvider);
      await results.put(waiting);
      return results.shownAs([note.copyWith(state: server)]);
    }

    test('a proposed card shows what waits', () async {
      await build();
      final shown = await shownWith(
        result(ChatCardState.saved),
        ChatCardState.proposed,
      );
      expect(shown.single.state, ChatCardState.saved);
    });

    test('a saved or changed card shows a waiting dismissed only', () async {
      await build();
      expect(
        (await shownWith(
          result(ChatCardState.dismissed),
          ChatCardState.changed,
        )).single.state,
        ChatCardState.dismissed,
      );
      expect(
        (await shownWith(
          result(ChatCardState.changed),
          ChatCardState.saved,
        )).single.state,
        ChatCardState.saved,
      );
    });

    test('a dismissed card stays dismissed', () async {
      await build();
      final shown = await shownWith(
        result(ChatCardState.saved),
        ChatCardState.dismissed,
      );
      expect(shown.single.state, ChatCardState.dismissed);
    });

    test('flush stops at the first network failure', () async {
      await build(
        prefs: {
          '${AppConstants.keyChatCardResultsPrefix}$testUserId':
              '[{"id":"a","state":"saved","entry_id":"e1"},'
              '{"id":"b","state":"dismissed","entry_id":null}]',
        },
      );
      service.resolveErrors.add(chatOffline);

      await container.read(chatCardResultsProvider).flush();

      expect(service.resolved.map((r) => r.id), ['a']);
      expect(await waiting(), hasLength(2));
    });
  });

  group('dismiss', () {
    test('reports dismissed without an entry', () async {
      final actions = await build();
      await actions.dismiss(note);

      expect(service.resolved.single, (
        id: note.id,
        state: ChatCardState.dismissed,
        entryId: null,
      ));
      expect(shownCard(note.id).state, ChatCardState.dismissed);
      expect(entries.adds, 0);
    });
  });

  group('undo', () {
    test('deletes the entry, withdraws the Buddy event and the celebration, '
        'reports dismissed', () async {
      // Today's first entry: it offers the streak celebration.
      final today = meal.copyWith(
        payload: {...meal.payload, 'tracked_at': wallClockToWire(now)},
      );
      final actions = await build(shown: [today]);
      await actions.save(today);
      await pumpEventQueue();
      final id = entries.meals.single.id;
      final event = container.read(buddyEventsProvider)!;
      expect(container.read(streakCelebrationProvider), isNotNull);

      await actions.undo(shownCard(today.id));

      expect(entries.deleted.single, ('meal', id));
      expect(
        container.read(buddyEventsProvider.notifier).isWithdrawn(event),
        isTrue,
      );
      expect(container.read(streakCelebrationProvider), isNull);
      expect(service.resolved.last, (
        id: today.id,
        state: ChatCardState.dismissed,
        entryId: null,
      ));
      expect(shownCard(today.id).state, ChatCardState.dismissed);
      expect(actions.canUndo(shownCard(today.id)), isFalse);
    });

    test('a note is deleted plainly', () async {
      final actions = await build();
      await actions.save(note);

      await actions.undo(shownCard(note.id));

      expect(entries.deleted.single, ('note', entries.notes.single.id));
      expect(shownCard(note.id).state, ChatCardState.dismissed);
    });

    test(
      'offline, only dismissed waits, in place of the saved result',
      () async {
        final actions = await build();
        service.resolveErrors.addAll([chatOffline, chatOffline]);
        await actions.save(drink);
        expect((await waiting()).single.state, ChatCardState.saved);

        await actions.undo(shownCard(drink.id));

        expect(await waiting(), [
          PendingCardResult(
            id: drink.id,
            state: ChatCardState.dismissed,
            entryId: null,
          ),
        ]);
        expect(shownCard(drink.id).state, ChatCardState.dismissed);
      },
    );

    test('reported at once, it drops a saved result still waiting', () async {
      final actions = await build();
      service.resolveErrors.add(chatOffline);
      await actions.save(drink);

      await actions.undo(shownCard(drink.id));

      expect(await waiting(), isEmpty);
      expect(service.resolved.last.state, ChatCardState.dismissed);
    });

    test('nothing to undo for a card not saved here', () async {
      final actions = await build();
      final elsewhere = meal.copyWith(
        state: ChatCardState.saved,
        entryId: 'e9',
      );

      await actions.undo(elsewhere);

      expect(entries.deleted, isEmpty);
      expect(service.resolved, isEmpty);
    });
  });
}
