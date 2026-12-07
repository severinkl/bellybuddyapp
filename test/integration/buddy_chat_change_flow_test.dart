// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_photo.dart';
import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/models/note_entry.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/change_card.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/drink_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_card.dart';
import 'package:belly_buddy/screens/trackers/meal/meal_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/note/note_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/tracker_proposal.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_host.dart';
import '../helpers/buddy_chat_fakes.dart';
import '../helpers/fakes.dart';
import '../helpers/logs.dart';

const _quota = ChatQuota(plus: false, dayLeft: 10);

/// A 1x1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// A wall-clock time (the UTC slot) an hour ago, as the wire carries it.
String _anHourAgo() {
  final n = DateTime.now().subtract(const Duration(hours: 1));
  return DateTime.utc(
    n.year,
    n.month,
    n.day,
    n.hour,
    n.minute,
  ).toIso8601String();
}

ChatMessage _message(
  String id,
  ChatRole role,
  String text, {
  List<ChatCard> cards = const [],
}) => testChatMessage(id, role: role, text: text, cards: cards);

final _mealCard = ChatCard(
  id: 'c0000000-0000-4000-8000-000000000301',
  messageId: 'b2',
  groupId: 'g0000000-0000-4000-8000-000000000301',
  kind: ChatCardKind.meal,
  state: ChatCardState.proposed,
  payload: {
    'title': 'Porridge mit Banane',
    'ingredients': [
      {'name': 'Haferflocken', 'fodmaps': <String>[]},
    ],
    'tracked_at': _anHourAgo(),
    'has_photo': true,
  },
);

final _noteCard = ChatCard(
  id: 'c0000000-0000-4000-8000-000000000302',
  messageId: 'b2',
  groupId: 'g0000000-0000-4000-8000-000000000302',
  kind: ChatCardKind.note,
  state: ChatCardState.proposed,
  payload: {'text': 'Viel Stress heute', 'tracked_at': _anHourAgo()},
);

const _deletedNoteId = 'e0000000-0000-4000-8000-000000000303';

final _deleteCard = ChatCard(
  id: 'c0000000-0000-4000-8000-000000000303',
  messageId: 'b2',
  groupId: 'g0000000-0000-4000-8000-000000000303',
  kind: ChatCardKind.delete,
  state: ChatCardState.proposed,
  payload: {
    'entry_kind': 'note',
    'entry_id': _deletedNoteId,
    'before': {'text': 'Doppelt eingetragen', 'tracked_at': _anHourAgo()},
  },
);

/// The chat backend in memory: the conversation, a turn the test streams,
/// the card results ([FakeBuddyChatService.resolved]).
class _ChatBackend extends FakeBuddyChatService {
  var messages = <ChatMessage>[_message('o1', ChatRole.opener, 'Hallo!')];
  late StreamController<ChatEvent> turn;

  @override
  Future<ChatStateDto> state({
    String? before,
    int limit = 50,
    String? reminderId,
  }) async => ChatStateDto(
    enabled: true,
    messages: [...messages],
    hasMore: false,
    chips: const [],
    quota: _quota,
  );

  @override
  Stream<ChatEvent> send({
    required String text,
    Uint8List? image,
    String? imageMime,
  }) {
    turn = StreamController<ChatEvent>();
    return turn.stream;
  }
}

/// Entries whose inserts wait for [hold] while it is set (a slow save).
class _SlowEntries extends FakeEntryRepository {
  Completer<void>? hold;

  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    if (hold case final hold?) await hold.future;
    return super.insertEntry(table, data, userId: userId, overwrite: overwrite);
  }
}

void main() {
  late _ChatBackend backend;
  late _SlowEntries entries;
  late ProviderContainer container;
  late GoRouter router;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// The chat and the two trackers its cards open, on the real chat
  /// notifier, card actions and entry writes.
  Future<void> pumpChat(WidgetTester tester) async {
    captureLogs();
    backend = _ChatBackend();
    entries = _SlowEntries();
    container = ProviderContainer.test(
      overrides: [
        buddyChatServiceProvider.overrideWithValue(backend),
        entryRepositoryProvider.overrideWithValue(entries),
        drinkRepositoryProvider.overrideWithValue(FakeDrinkRepository()),
        ingredientRepositoryProvider.overrideWithValue(
          FakeIngredientRepository(),
        ),
        mealMediaRepositoryProvider.overrideWithValue(
          FakeMealMediaRepository(),
        ),
        buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
        currentUserIdProvider.overrideWithValue('test-user'),
      ],
    );
    router = GoRouter(
      initialLocation: RoutePaths.buddyChat,
      routes: [
        GoRoute(
          path: RoutePaths.buddyChat,
          builder: (_, _) => const BuddyChatScreen(),
        ),
        GoRoute(
          path: RoutePaths.mealTracker,
          builder: (_, state) => MealTrackerScreen(
            proposal: state.extra as TrackerProposal<MealProposal>?,
          ),
        ),
        GoRoute(
          path: RoutePaths.noteTracker,
          builder: (_, state) => NoteTrackerScreen(
            proposal: state.extra as TrackerProposal<NoteProposal>?,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: germanRouterApp(router),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The Buddy answers the next turn with [cards].
  Future<void> reply(WidgetTester tester, List<ChatCard> cards) async {
    backend.turn
      ..add(ChatStarted(_message('u1', ChatRole.user, 'Mein Tag')))
      ..add(
        ChatDone(
          _message('b2', ChatRole.buddy, 'Danke!', cards: cards),
          _quota,
        ),
      );
    await backend.turn.close();
    await tester.pumpAndSettle();
  }

  ChatCard shown(String id) => [
    for (final m in container.read(buddyChatProvider).requireValue.messages)
      ...m.cards,
  ].singleWhere((c) => c.id == id);

  testWidgets('„Ändern" on a photo meal: the tracker has the photo and '
      'saves the meal with it under the card\'s entry id; the card is '
      'changed', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpChat(tester);
    // (Not awaited: the test's own awaits keep the fake time.)
    unawaited(
      container
          .read(buddyChatProvider.notifier)
          .send(
            'Mein Frühstück',
            photo: ChatPhoto(bytes: _png, mime: 'image/png'),
          ),
    );
    await tester.pump();
    await reply(tester, [_mealCard]);

    await tester.tap(
      find.bySemanticsLabel('${EntryCardCopy.change}: Mahlzeit'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MealTrackerScreen), findsOneWidget);
    expect(container.read(mealTrackerProvider).imageBytes, _png);

    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    final entryId = ChatCardActions.entryIdFor(_mealCard.id);
    final meal = entries.addedMeals.single;
    expect(meal.id, entryId);
    expect(meal.imageUrl, 'test-user/image.jpg');
    expect(backend.resolved.single.state, ChatCardState.changed);
    expect(backend.resolved.single.entryId, entryId);
    expect(shown(_mealCard.id).state, ChatCardState.changed);
    semantics.dispose();
  });

  testWidgets('backing out of „Ändern" during a slow save: the entry is '
      'the card\'s, and „Eintragen" adds no second one', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpChat(tester);
    unawaited(container.read(buddyChatProvider.notifier).send('Notiz'));
    await tester.pump();
    await reply(tester, [_noteCard]);

    await tester.tap(find.bySemanticsLabel('${EntryCardCopy.change}: Notiz'));
    await tester.pumpAndSettle();
    expect(find.byType(NoteTrackerScreen), findsOneWidget);

    // The save hangs; the user leaves the tracker meanwhile.
    final hold = entries.hold = Completer<void>();
    await tester.tap(find.text('Speichern'));
    await tester.pump();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(BuddyChatScreen), findsOneWidget);
    hold.complete();
    entries.hold = null;
    await tester.pumpAndSettle();

    final entryId = ChatCardActions.entryIdFor(_noteCard.id);
    if (find.text(EntryCardCopy.save).evaluate().isNotEmpty) {
      await tester.tap(find.bySemanticsLabel('${EntryCardCopy.save}: Notiz'));
      await tester.pumpAndSettle();
    }

    // Every write went under the card's entry id: the database keeps one.
    expect(entries.inserted, isNotEmpty);
    expect({for (final row in entries.inserted) row['id']}, {entryId});
    expect(shown(_noteCard.id).state, isNot(ChatCardState.proposed));
    expect(shown(_noteCard.id).entryId, entryId);
    semantics.dispose();
  });

  testWidgets('a delete card: „Rückgängig" brings the entry back and the '
      'card returns; deleted again, the delete is made once the undo '
      'window closes', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpChat(tester);
    entries.seedResult(
      EntryQueryResult(
        meals: const [],
        toiletEntries: const [],
        gutFeelings: const [],
        drinks: const [],
        notes: [
          NoteEntry(
            id: _deletedNoteId,
            text: 'Doppelt eingetragen',
            trackedAt: wallClockFromWire(_anHourAgo()),
          ),
        ],
      ),
    );
    unawaited(container.read(buddyChatProvider.notifier).send('Weg damit'));
    await tester.pump();
    await reply(tester, [_deleteCard]);

    await tester.tap(find.bySemanticsLabel('${ChangeCardCopy.delete}: Notiz'));
    await tester.pumpAndSettle();
    expect(find.text(ChangeCardCopy.deleted), findsOneWidget);
    expect(find.text('Eintrag gelöscht.'), findsOneWidget);
    expect(entries.deleted, isEmpty);

    // „Rückgängig" on the card: back, the card proposed, nothing reported.
    await tester.tap(
      find.bySemanticsLabel('${EntryCardCopy.undo}: Notiz löschen'),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(entries.deleted, isEmpty);
    expect(backend.resolved, isEmpty);
    expect(shown(_deleteCard.id).state, ChatCardState.proposed);

    // Deleted again and left alone: deleted once the SnackBar is gone.
    await tester.tap(find.bySemanticsLabel('${ChangeCardCopy.delete}: Notiz'));
    await tester.pumpAndSettle();
    expect(entries.deleted, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(entries.deleted.single.$2, _deletedNoteId);
    expect(backend.resolved.single.state, ChatCardState.saved);
    expect(backend.resolved.single.entryId, _deletedNoteId);
    expect(shown(_deleteCard.id).state, ChatCardState.saved);
    semantics.dispose();
  });
}
