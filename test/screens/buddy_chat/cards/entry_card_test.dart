import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_group_card.dart';
import 'package:belly_buddy/screens/trackers/note/note_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/tracker_proposal.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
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

const _drinkId = 'd0000000-0000-4000-8000-000000000001';

/// The entry cards of the one message on show.
class _Host extends ConsumerWidget {
  const _Host(this.played);

  final List<BuddyAction> played;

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
        children: [ChatReplyCards(cards: cards, onBuddy: played.add)],
      ),
    );
  }
}

class _Harness {
  _Harness(
    this.container,
    this.service,
    this.entries,
    this.outbox,
    this.played,
  );

  final ProviderContainer container;
  final FakeBuddyChatService service;
  final RecordingEntriesNotifier entries;
  final FakePendingOutbox outbox;
  final List<BuddyAction> played;

  ChatCard card(String id) => container
      .read(buddyChatProvider)
      .requireValue
      .messages
      .single
      .cards
      .firstWhere((c) => c.id == id);
}

Future<_Harness> _pump(WidgetTester tester, List<ChatCard> cards) async {
  captureLogs();
  SharedPreferences.setMockInitialValues({});
  final now = DateTime.now();
  final service = FakeBuddyChatService();
  final entries = RecordingEntriesNotifier();
  final outbox = FakePendingOutbox();
  final played = <BuddyAction>[];
  final drinks = FakeDrinkRepository()
    ..seedDrinks([testDrink(id: _drinkId, name: 'Kaffee')]);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => _Host(played)),
      GoRoute(
        path: RoutePaths.noteTracker,
        builder: (_, state) {
          final extra = state.extra;
          return NoteTrackerScreen(
            proposal: extra is TrackerProposal<NoteProposal> ? extra : null,
          );
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  final container = ProviderContainer.test(
    overrides: [
      currentUserIdProvider.overrideWithValue(testUserId),
      buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
      entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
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
      pendingOutboxProvider.overrideWith(() => outbox),
      drinkRepositoryProvider.overrideWithValue(drinks),
      alternativesGenerationProvider.overrideWith(
        () => FixedAlternativesGeneration(AlternativesGeneration.done),
      ),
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
  return _Harness(container, service, entries, outbox, played);
}

Finder _button(String label) => find.bySemanticsLabel(label);

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  final cards = fixtureEntryCards();
  final meal = cards[0];
  final drink = cards[1];
  final toilet = cards[2];
  final gut = cards[3];
  final note = cards[4];

  /// [card] alone in its group.
  ChatCard single(ChatCard card) => card.copyWith(groupId: 'own-${card.id}');

  group('EntryCardCopy', () {
    final now = DateTime(2026, 12, 7, 18);

    test('the time is heute, gestern, else the date', () {
      expect(
        EntryCardCopy.time(DateTime(2026, 12, 7, 12, 30), now),
        'heute 12:30',
      );
      expect(
        EntryCardCopy.time(DateTime(2026, 12, 6, 19), now),
        'gestern 19:00',
      );
      expect(
        EntryCardCopy.time(DateTime(2026, 12, 4, 8, 5), now),
        '4. Dez. 08:05',
      );
    });

    test('a gut feeling names its values above 1 in words', () {
      final p = gut.proposal as GutFeelingProposal;
      expect(EntryCardCopy.gutFeelingLines(p), [
        'Blähbauch: stark',
        'Blähungen: leicht',
        'Krämpfe: sehr stark',
        'gestresst',
        'müde',
        'unwohl',
      ]);
    });

    test('a gut feeling without any is „Alles gut"', () {
      final p = GutFeelingProposal.tryParse({
        'bloating': 1,
        'gas': 1,
        'cramps': 1,
        'fullness': 1,
        'tracked_at': '2026-12-06T09:00:00+00:00',
      })!;
      expect(EntryCardCopy.gutFeelingLines(p), ['Alles gut']);
    });

    test('a new drink is „(neu)" only while proposed', () {
      final p = DrinkProposal.tryParse({
        ...drink.payload,
        'drink_id': null,
        'drink_name': 'Mate',
      })!;
      expect(EntryCardCopy.summary(p, proposed: true), '250 ml Mate (neu)');
      expect(EntryCardCopy.summary(p, proposed: false), '250 ml Mate');
    });
  });

  group('content', () {
    testWidgets('each kind shows what it proposes', (tester) async {
      await _pump(tester, [for (final c in cards) single(c)]);

      expect(find.text('Porridge mit Banane'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Zutaten: Haferflocken; Banane, Fruktane'),
        findsOneWidget,
      );
      expect(find.text('250 ml Kaffee'), findsOneWidget);
      expect(find.text('Hart'), findsOneWidget);
      expect(find.text('nach dem Kaffee'), findsOneWidget);
      expect(find.text('Blähbauch: stark'), findsOneWidget);
      expect(find.text('Krämpfe am Nachmittag'), findsOneWidget);
      expect(find.text('Schlecht geschlafen'), findsOneWidget);
      expect(find.text(EntryCardCopy.save), findsNWidgets(5));
      expect(find.text(EntryCardCopy.change), findsNWidgets(5));
    });

    testWidgets('a flagged ingredient is bold in the FODMAP colour, with no '
        'warning mark', (tester) async {
      await _pump(tester, [meal]);

      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
      final flagged = (meal.proposal as MealProposal).ingredients
          .where((i) => i.fodmaps.isNotEmpty)
          .toList();
      expect(flagged, isNotEmpty);
      final spans = ChatCardIngredients.spans(
        (meal.proposal as MealProposal).ingredients,
      ).whereType<TextSpan>();
      for (final i in flagged) {
        final span = spans.singleWhere((s) => s.text == i.name);
        expect(span.style?.fontWeight, FontWeight.w700, reason: i.name);
        expect(span.style?.color, AppTheme.gutFeelingNeutralIcon);
      }
      expect(
        spans.where((s) => s.text != ', ' && s.style == null),
        isNotEmpty,
        reason: 'an unflagged ingredient keeps the line\'s style',
      );
    });

    testWidgets('a drink the app does not have yet says it is new', (
      tester,
    ) async {
      final fresh = single(drink).copyWith(
        payload: {
          ...drink.payload,
          'drink_id': null,
          'drink_name': 'Alkoholfreier Glühwein',
        },
      );
      await _pump(tester, [fresh]);

      expect(find.text('250 ml Alkoholfreier Glühwein'), findsOneWidget);
      expect(find.text(EntryCardCopy.newDrink), findsOneWidget);
    });

    testWidgets('a new drink saved shows only its name', (tester) async {
      final fresh = single(drink).copyWith(
        state: ChatCardState.saved,
        entryId: 'e1',
        payload: {
          ...drink.payload,
          'drink_id': null,
          'drink_name': 'Alkoholfreier Glühwein',
        },
      );
      await _pump(tester, [fresh]);

      expect(find.text('250 ml Alkoholfreier Glühwein'), findsOneWidget);
      expect(find.text(EntryCardCopy.newDrink), findsNothing);
    });

    testWidgets('a drink of the app says nothing about new', (tester) async {
      await _pump(tester, [single(drink)]);

      expect(find.text(EntryCardCopy.newDrink), findsNothing);
    });

    testWidgets('a card whose payload cannot be read is not shown', (
      tester,
    ) async {
      final broken = single(
        toilet,
      ).copyWith(payload: {...toilet.payload, 'stool_type': 6});
      await _pump(tester, [broken, single(note)]);

      expect(find.text('Hart'), findsNothing);
      expect(find.text('Schlecht geschlafen'), findsOneWidget);
      expect(find.text(EntryCardCopy.save), findsOneWidget);
    });
  });

  group('Eintragen', () {
    testWidgets(
      'saves, shows „Eingetragen" with „Rückgängig", the Buddy eats',
      (tester) async {
        final h = await _pump(tester, [single(meal)]);

        await tester.tap(_button('${EntryCardCopy.save}: Mahlzeit'));
        await tester.pumpAndSettle();

        expect(h.entries.meals, hasLength(1));
        expect(h.card(meal.id).state, ChatCardState.saved);
        expect(find.text(EntryCardCopy.saved), findsOneWidget);
        expect(find.text(EntryCardCopy.undo), findsOneWidget);
        expect(find.text(EntryCardCopy.save), findsNothing);
        expect(h.played, [BuddyAction.eat]);
      },
    );

    testWidgets('a drink makes the Buddy drink', (tester) async {
      final h = await _pump(tester, [single(drink)]);

      await tester.tap(_button('${EntryCardCopy.save}: Getränk'));
      await tester.pumpAndSettle();

      expect(h.played, [BuddyAction.drink]);
    });

    testWidgets('a double tap saves once', (tester) async {
      final h = await _pump(tester, [single(toilet)]);

      await tester.tap(_button('${EntryCardCopy.save}: Klo'));
      await tester.tap(
        _button('${EntryCardCopy.save}: Klo'),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      expect(h.entries.toilets, hasLength(1));
      expect(h.service.resolved, hasLength(1));
      // A toilet entry plays nothing; nothing played twice either.
      expect(h.played, isEmpty);
    });

    testWidgets('a time in the future is refused; the card stays', (
      tester,
    ) async {
      final later = single(note).copyWith(
        payload: {
          ...note.payload,
          'tracked_at': wallClockToWire(
            DateTime.now().add(const Duration(hours: 3)),
          ),
        },
      );
      final h = await _pump(tester, [later]);

      await tester.tap(_button('${EntryCardCopy.save}: Notiz'));
      await tester.pumpAndSettle();

      expect(find.text(futureTimeMessage), findsOneWidget);
      expect(h.card(later.id).state, ChatCardState.proposed);
      expect(find.text(EntryCardCopy.save), findsOneWidget);
      expect(h.entries.adds, 0);
    });

    testWidgets('a drink no longer in the list says so and offers „Ändern"', (
      tester,
    ) async {
      final gone = single(
        drink,
      ).copyWith(payload: {...drink.payload, 'drink_id': 'gone'});
      await _pump(tester, [gone]);

      await tester.tap(_button('${EntryCardCopy.save}: Getränk'));
      await tester.pumpAndSettle();

      expect(find.text(ChatCardCopy.drinkNotFound), findsOneWidget);
      expect(find.text(EntryCardCopy.change), findsOneWidget);
    });

    testWidgets('offline: „Gespeichert, wird übertragen", reported later', (
      tester,
    ) async {
      final h = await _pump(tester, [single(meal)]);
      h.entries.result = WriteResult.queued;
      h.service.resolveErrors.add(chatOffline);

      await tester.tap(_button('${EntryCardCopy.save}: Mahlzeit'));
      await tester.pumpAndSettle();
      h.outbox.push([
        OutboxItem(
          id: h.entries.meals.single.id,
          type: DiaryEntryType.meal,
          op: OutboxOp.upsert,
          row: const {},
          queuedAt: DateTime(2026, 12, 6),
        ),
      ]);
      await tester.pump();

      expect(find.text(EntryCardCopy.queued), findsOneWidget);
      expect(h.card(meal.id).state, ChatCardState.saved);

      // Back online: the entry left the outbox, the next open reports it.
      h.outbox.push(const []);
      await tester.pump();
      expect(find.text(EntryCardCopy.saved), findsOneWidget);
    });
  });

  group('Rückgängig', () {
    testWidgets('deletes the entry and collapses the card', (tester) async {
      final h = await _pump(tester, [single(toilet)]);
      await tester.tap(_button('${EntryCardCopy.save}: Klo'));
      await tester.pumpAndSettle();
      final event = h.container.read(buddyEventsProvider)!;

      await tester.tap(_button('${EntryCardCopy.undo}: Klo'));
      await tester.pumpAndSettle();

      expect(h.entries.deleted.single.$1, 'toilet');
      expect(
        h.container.read(buddyEventsProvider.notifier).isWithdrawn(event),
        isTrue,
      );
      expect(h.card(toilet.id).state, ChatCardState.dismissed);
      expect(find.text('Klo · ${EntryCardCopy.dismissed}'), findsOneWidget);
      expect(find.text(EntryCardCopy.save), findsNothing);
    });

    testWidgets('not offered for a card saved in another session', (
      tester,
    ) async {
      await _pump(tester, [
        single(note).copyWith(state: ChatCardState.saved, entryId: 'e1'),
      ]);

      expect(find.text(EntryCardCopy.saved), findsOneWidget);
      expect(find.text(EntryCardCopy.undo), findsNothing);
    });
  });

  testWidgets('dismiss reports dismissed and collapses to one muted line', (
    tester,
  ) async {
    final h = await _pump(tester, [single(note)]);

    await tester.tap(find.byTooltip(EntryCardCopy.dismiss));
    await tester.pumpAndSettle();

    expect(h.service.resolved.single.state, ChatCardState.dismissed);
    expect(find.text('Notiz · ${EntryCardCopy.dismissed}'), findsOneWidget);
    expect(find.text('Schlecht geschlafen'), findsNothing);
  });

  testWidgets('„Ändern" opens the tracker filled; its save marks the card '
      'changed', (tester) async {
    final h = await _pump(tester, [single(note)]);

    await tester.tap(_button('${EntryCardCopy.change}: Notiz'));
    await tester.pumpAndSettle();

    expect(find.byType(NoteTrackerScreen), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Schlecht geschlafen',
    );
    await tester.enterText(find.byType(EditableText), 'Kaum geschlafen');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    final saved = h.entries.notes.single;
    expect(saved.text, 'Kaum geschlafen');
    expect(saved.trackedAt, DateTime(2026, 12, 6, 6, 45));
    expect(h.service.resolved.single, (
      id: note.id,
      state: ChatCardState.changed,
      entryId: saved.id,
    ));
    expect(h.card(note.id).state, ChatCardState.changed);
    expect(find.text(EntryCardCopy.saved), findsOneWidget);
  });

  testWidgets('the tracker\'s own „Rückgängig" after „Ändern" dismisses '
      'the card', (tester) async {
    final h = await _pump(tester, [single(note)]);
    await tester.tap(_button('${EntryCardCopy.change}: Notiz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(h.card(note.id).state, ChatCardState.changed);

    await tester.tap(find.text(EntryCardCopy.undo));
    await tester.pumpAndSettle();

    expect(h.entries.deleted.single, ('note', h.entries.notes.single.id));
    expect(h.service.resolved.last.state, ChatCardState.dismissed);
    expect(h.card(note.id).state, ChatCardState.dismissed);
    expect(find.text('Notiz · ${EntryCardCopy.dismissed}'), findsOneWidget);
  });

  testWidgets('„Ändern" opens one tracker for two taps', (tester) async {
    await _pump(tester, [single(note)]);

    await tester.tap(_button('${EntryCardCopy.change}: Notiz'));
    await tester.tap(
      _button('${EntryCardCopy.change}: Notiz'),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(find.byType(NoteTrackerScreen), findsOneWidget);
    GoRouter.of(tester.element(find.byType(NoteTrackerScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(NoteTrackerScreen), findsNothing);
    // Closed: „Ändern" opens it again.
    await tester.tap(_button('${EntryCardCopy.change}: Notiz'));
    await tester.pumpAndSettle();
    expect(find.byType(NoteTrackerScreen), findsOneWidget);
  });

  group('a group', () {
    testWidgets('shows one ticked list with „Alle 5 eintragen"', (
      tester,
    ) async {
      await _pump(tester, cards);

      expect(find.text('Alle 5 eintragen'), findsOneWidget);
      expect(find.text(EntryGroupCard.checkOneByOne), findsOneWidget);
      expect(find.text(EntryCardCopy.save), findsNothing);
      expect(find.text('250 ml Kaffee'), findsOneWidget);
    });

    testWidgets('saves the ticked ones in time order, the Buddy celebrates', (
      tester,
    ) async {
      final h = await _pump(tester, cards);

      // Untick the drink.
      await tester.tap(find.text('250 ml Kaffee'));
      await tester.pump();
      expect(find.text('4 eintragen'), findsOneWidget);

      await tester.tap(find.text('4 eintragen'));
      await tester.pumpAndSettle();

      expect(h.service.resolved.map((r) => r.id), [
        note.id,
        meal.id,
        toilet.id,
        gut.id,
      ]);
      expect(h.entries.drinks, isEmpty);
      expect(h.card(drink.id).state, ChatCardState.proposed);
      expect(h.played, [BuddyAction.celebrate]);
      // The rest shows card by card: the drink still to decide.
      expect(find.text(EntryCardCopy.save), findsOneWidget);
      expect(find.text(EntryCardCopy.saved), findsNWidgets(4));
    });

    testWidgets('„Einzeln prüfen" shows single cards', (tester) async {
      await _pump(tester, cards);

      await tester.tap(find.text(EntryGroupCard.checkOneByOne));
      await tester.pumpAndSettle();

      expect(find.text('Alle 5 eintragen'), findsNothing);
      expect(find.text(EntryCardCopy.save), findsNWidgets(5));
    });
  });

  testWidgets('every button is labelled', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, [single(meal), single(note)]);

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });
}
