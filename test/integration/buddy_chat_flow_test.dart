import 'dart:async';
import 'dart:typed_data';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/app_config.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_event.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:belly_buddy/providers/app_config_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/screens/buddy_chat/buddy_chat_screen.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_input_bar.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/cards/entry_card.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_menu.dart';
import 'package:belly_buddy/screens/dashboard/widgets/buddy_talk_pill.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/widgets/common/bb_bottom_nav.dart';
import 'package:belly_buddy/widgets/log_sheet/log_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_host.dart';
import '../helpers/buddy_chat_fakes.dart';
import '../helpers/fakes.dart';
import '../helpers/logs.dart';

const _quota = ChatQuota(plus: false, dayLeft: 10);
const _opener = 'Hallo, wie geht es deinem Bauch heute?';
const _freshOpener = 'Neuer Tag, neues Gespräch. Was gibt es?';
const _chip = 'Ich hatte Porridge';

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

/// A proposed meal card of the reply `b2`.
ChatCard _mealCard({required bool hasPhoto}) => ChatCard(
  id: 'c0000000-0000-4000-8000-000000000201',
  messageId: 'b2',
  groupId: 'g0000000-0000-4000-8000-000000000201',
  kind: ChatCardKind.meal,
  state: ChatCardState.proposed,
  payload: {
    'title': 'Porridge mit Banane',
    'ingredients': [
      {'name': 'Haferflocken', 'fodmaps': <String>[]},
    ],
    'tracked_at': _anHourAgo(),
    'has_photo': hasPhoto,
  },
);

ChatMessage _message(
  String id,
  ChatRole role,
  String text, {
  List<ChatCard> cards = const [],
}) => testChatMessage(id, role: role, text: text, cards: cards);

/// The chat backend as core answers it, in memory: the opener and chips
/// (a fresh one after the conversation was deleted), a turn that streams
/// under the test's control, and the card results.
class _ChatBackend extends FakeBuddyChatService {
  var messages = <ChatMessage>[_message('o1', ChatRole.opener, _opener)];
  var chips = <String>[_chip];
  final sent = <String>[];
  int conversationDeletes = 0;

  /// The running turn's stream: the test pushes the events.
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
    chips: chips,
    quota: _quota,
    busy: false,
  );

  @override
  Stream<ChatEvent> send({
    required String text,
    Uint8List? image,
    String? imageMime,
  }) {
    sent.add(text);
    turn = StreamController<ChatEvent>();
    return turn.stream;
  }

  @override
  Future<void> deleteConversation() async {
    conversationDeletes++;
    messages = [_message('o2', ChatRole.opener, _freshOpener)];
    chips = const [];
  }
}

void main() {
  setUp(() {
    // The notification opt-in modal is past, it would cover Home.
    SharedPreferences.setMockInitialValues({
      AppConstants.keyNotificationModalShown: true,
    });
  });

  late _ChatBackend backend;
  late FakeEntryRepository entries;
  late ProviderContainer container;

  Future<void> pumpApp(WidgetTester tester) async {
    captureLogs();
    backend = _ChatBackend();
    entries = FakeEntryRepository();
    container = ProviderContainer.test(
      overrides: [
        ...baseOverrides(entries: entries),
        appConfigProvider.overrideWith(
          (_) async => const AppConfig(
            minimum: '0.0.0',
            latest: '0.0.0',
            buddyChatEnabled: true,
          ),
        ),
        buddyChatServiceProvider.overrideWithValue(backend),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AppTestHost(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('talk, save a proposed meal, delete the conversation', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpApp(tester);

    // Home with the switch on: the pill opens the chat.
    final pill = find.byKey(BuddyTalkPill.pillKey);
    await tester.ensureVisible(pill);
    await tester.pumpAndSettle();
    await tester.tap(pill);
    await tester.pumpAndSettle();

    expect(find.byType(BuddyChatScreen), findsOneWidget);
    expect(find.text(_opener), findsOneWidget);
    expect(find.text(_chip), findsOneWidget);

    // Send a message; the reply streams, then two cards arrive.
    await tester.enterText(find.byKey(ChatInputBar.fieldKey), 'Porridge');
    await tester.pump();
    await tester.tap(find.byKey(ChatInputBar.sendKey));
    await tester.pump();
    expect(backend.sent, ['Porridge']);

    final mealCard = ChatCard(
      id: 'c0000000-0000-4000-8000-000000000101',
      messageId: 'm2',
      groupId: 'g0000000-0000-4000-8000-000000000101',
      kind: ChatCardKind.meal,
      state: ChatCardState.proposed,
      payload: {
        'title': 'Porridge mit Banane',
        'ingredients': [
          {'name': 'Haferflocken', 'fodmaps': <String>[]},
          {
            'name': 'Banane',
            'fodmaps': ['Fruktane'],
          },
        ],
        'tracked_at': _anHourAgo(),
        'has_photo': false,
      },
    );
    final gutCard = ChatCard(
      id: 'c0000000-0000-4000-8000-000000000102',
      messageId: 'm2',
      groupId: 'g0000000-0000-4000-8000-000000000102',
      kind: ChatCardKind.gutFeeling,
      state: ChatCardState.proposed,
      payload: {
        'bloating': 3,
        'gas': 2,
        'cramps': 1,
        'fullness': 1,
        'stress': null,
        'happiness': null,
        'energy': null,
        'focus': null,
        'body_feel': null,
        'notes': null,
        'tracked_at': _anHourAgo(),
      },
    );
    backend.turn
      ..add(ChatStarted(_message('u1', ChatRole.user, 'Porridge')))
      ..add(const ChatDelta('Das klingt '));
    await tester.pump();
    expect(find.text('Das klingt'), findsNothing);
    expect(find.textContaining('Das klingt'), findsOneWidget);
    expect(container.read(buddyChatProvider).requireValue.sending, isTrue);

    backend.turn
      ..add(const ChatDelta('nach einem guten Start.'))
      ..add(ChatCardShown(mealCard))
      ..add(ChatCardShown(gutCard))
      ..add(
        ChatDone(
          _message(
            'b2',
            ChatRole.buddy,
            'Das klingt nach einem guten Start.',
            cards: [mealCard, gutCard],
          ),
          _quota,
        ),
      );
    await backend.turn.close();
    await tester.pumpAndSettle();

    expect(find.text('Das klingt nach einem guten Start.'), findsOneWidget);
    expect(find.text(EntryCardCopy.save), findsNWidgets(2));
    expect(find.text('Porridge mit Banane'), findsOneWidget);
    expect(container.read(buddyChatProvider).requireValue.sending, isFalse);

    // Save the meal card (the first „Eintragen"): the real card actions,
    // entry outbox and write path; the fake backend gets the write.
    await tester.tap(find.bySemanticsLabel('${EntryCardCopy.save}: Mahlzeit'));
    await tester.pumpAndSettle();
    final entryId = ChatCardActions.entryIdFor(mealCard.id);
    expect(entries.inserted, hasLength(1));
    expect(entries.inserted.single['id'], entryId);
    expect(entries.addedMeals.single.id, entryId);
    expect(backend.resolved.single.id, mealCard.id);
    expect(backend.resolved.single.state, ChatCardState.saved);
    expect(backend.resolved.single.entryId, entryId);
    final shown = [
      for (final m in container.read(buddyChatProvider).requireValue.messages)
        ...m.cards,
    ];
    final saved = shown.singleWhere((c) => c.id == mealCard.id);
    expect(saved.state, ChatCardState.saved);
    expect(saved.entryId, entryId);
    expect(
      shown.singleWhere((c) => c.id == gutCard.id).state,
      ChatCardState.proposed,
    );

    // The header menu: „Gespräch löschen" with its confirmation.
    await tester.tap(find.byKey(ChatMenu.menuKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text(ChatMenu.deleteConversation));
    await tester.pumpAndSettle();
    expect(find.text(ChatMenuCopy.deleteConversationBody), findsOneWidget);
    expect(backend.conversationDeletes, 0);
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();

    expect(backend.conversationDeletes, 1);
    expect(find.text('Das klingt nach einem guten Start.'), findsNothing);
    expect(find.text('Porridge mit Banane'), findsNothing);
    expect(find.text(_freshOpener), findsOneWidget);
    // The saved entry is untouched.
    expect(entries.deleted, isEmpty);
    expect(entries.inserted, hasLength(1));
    semantics.dispose();
  });

  testWidgets('„Buddy erzählen" opens the chat, back returns to the page '
      'below with no sheet', (tester) async {
    await pumpApp(tester);
    final location = container.read(routerProvider).state.uri.toString();

    await tester.tap(find.byKey(BbBottomNav.centerButtonKey));
    await tester.pumpAndSettle();
    expect(find.byType(LogSheet), findsOneWidget);
    await tester.tap(find.byKey(LogSheet.talkOptionKey));
    await tester.pumpAndSettle();

    expect(find.byType(LogSheet), findsNothing);
    expect(find.byType(BuddyChatScreen), findsOneWidget);
    expect(find.text(_opener), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.byType(BuddyChatScreen), findsNothing);
    expect(find.byType(LogSheet), findsNothing);
    expect(container.read(routerProvider).state.uri.toString(), location);
  });

  /// Opens the chat through Home's pill.
  Future<void> openChat(WidgetTester tester) async {
    final pill = find.byKey(BuddyTalkPill.pillKey);
    await tester.ensureVisible(pill);
    await tester.pumpAndSettle();
    await tester.tap(pill);
    await tester.pumpAndSettle();
  }

  testWidgets('a meal the tracker saved unheard settles its card as the chat '
      'opens; no second entry', (tester) async {
    final card = _mealCard(hasPhoto: false);
    final entryId = ChatCardActions.entryIdFor(card.id);
    await pumpApp(tester);
    // The tracker of „Ändern" saved the meal under the card's entry id,
    // but was closed before it could tell the card.
    entries.seedResult(
      EntryQueryResult(
        meals: [
          MealEntry(
            id: entryId,
            trackedAt: wallClockFromWire(_anHourAgo()),
            title: 'Porridge',
            ingredients: const ['Haferflocken'],
          ),
        ],
        toiletEntries: const [],
        gutFeelings: const [],
        drinks: const [],
      ),
    );
    backend.messages = [
      _message('o1', ChatRole.opener, _opener),
      _message('u1', ChatRole.user, 'Porridge'),
      _message('b2', ChatRole.buddy, 'Lecker!', cards: [card]),
    ];
    await openChat(tester);

    expect(backend.resolved.single.id, card.id);
    expect(backend.resolved.single.state, ChatCardState.changed);
    expect(backend.resolved.single.entryId, entryId);
    expect(find.text(EntryCardCopy.save), findsNothing);
    expect(find.text(EntryCardCopy.saved), findsOneWidget);
    expect(entries.inserted, isEmpty);
  });
}
