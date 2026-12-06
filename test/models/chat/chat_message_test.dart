import 'dart:convert';
import 'dart:io';

import 'package:belly_buddy/models/chat/buddy_memory.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/models/chat/chat_reminder.dart';
import 'package:belly_buddy/widgets/buddy/buddy_actions.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/chat/$name.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  group('ChatMessage', () {
    test('reads the contract example with its cards', () {
      final message = ChatMessage.tryParse(fixture('message'))!;

      expect(message.id, 'm0000000-0000-4000-8000-000000000002');
      expect(message.role, ChatRole.buddy);
      expect(message.text, startsWith('Klingt nach'));
      expect(message.mood, BuddyMood.happy);
      expect(message.action, BuddyAction.nodYes);
      expect(message.hadImage, isFalse);
      expect(message.cards.map((c) => c.kind), [
        ChatCardKind.meal,
        ChatCardKind.drink,
      ]);
      expect(message.cards[1].state, ChatCardState.saved);
      expect(message.cards[1].entryId, 'e0000000-0000-4000-8000-000000000001');
      // created_at is a real instant.
      expect(message.createdAt, DateTime.utc(2026, 12, 6, 8));
    });

    test('a card of an unknown kind is skipped, the message stays', () {
      final json = fixture('message');
      (json['cards'] as List)[0]['kind'] = 'recipe';

      final message = ChatMessage.tryParse(json)!;

      expect(message.cards.map((c) => c.kind), [ChatCardKind.drink]);
    });

    test('a card of an unknown state is skipped', () {
      final json = fixture('message');
      (json['cards'] as List)[1]['state'] = 'archived';

      expect(ChatMessage.tryParse(json)!.cards, hasLength(1));
    });

    test('a card whose payload does not fit its kind is skipped', () {
      final json = fixture('message');
      ((json['cards'] as List)[1]['payload'] as Map)['amount_ml'] = '250';

      expect(ChatMessage.tryParse(json)!.cards.map((c) => c.kind), [
        ChatCardKind.meal,
      ]);
    });

    test('an unknown mood or action reads as null', () {
      final json = fixture('message')
        ..['mood'] = 'grumpy'
        ..['action'] = 'eat';

      final message = ChatMessage.tryParse(json)!;

      expect(message.mood, isNull);
      expect(message.action, isNull);
    });

    test('a mood outside the chat set (hungry) reads as null', () {
      final json = fixture('message')..['mood'] = 'hungry';

      expect(ChatMessage.tryParse(json)!.mood, isNull);
    });

    test('null mood and action (a user message) read as null', () {
      final json = fixture('message')
        ..['role'] = 'user'
        ..['mood'] = null
        ..['action'] = null;

      final message = ChatMessage.tryParse(json)!;

      expect(message.role, ChatRole.user);
      expect(message.mood, isNull);
    });

    test('an unknown role, a missing field or a bad time give null', () {
      expect(
        ChatMessage.tryParse(fixture('message')..['role'] = 'system'),
        isNull,
      );
      expect(ChatMessage.tryParse(fixture('message')..remove('text')), isNull);
      expect(
        ChatMessage.tryParse(fixture('message')..['had_image'] = 'no'),
        isNull,
      );
      expect(
        ChatMessage.tryParse(fixture('message')..['created_at'] = 'gestern'),
        isNull,
      );
      expect(
        ChatMessage.tryParse(fixture('message')..['cards'] = null),
        isNull,
      );
      expect(ChatMessage.tryParse('not an object'), isNull);
    });

    test('extra fields are ignored', () {
      final json = fixture('message')..['tokens'] = 1234;

      expect(ChatMessage.tryParse(json), isNotNull);
    });
  });

  group('ChatCard', () {
    test('reads the contract example', () {
      final card = ChatCard.tryParse(fixture('card'))!;

      expect(card.id, 'c0000000-0000-4000-8000-000000000001');
      expect(card.messageId, 'm0000000-0000-4000-8000-000000000002');
      expect(card.groupId, 'g0000000-0000-4000-8000-000000000001');
      expect(card.kind, ChatCardKind.meal);
      expect(card.state, ChatCardState.proposed);
      expect(card.entryId, isNull);
      expect(card.proposal, isA<MealProposal>());
    });

    test('kind gut_feeling reads as gutFeeling', () {
      final json = fixture('card')
        ..['kind'] = 'gut_feeling'
        ..['payload'] = {
          'bloating': 5,
          'gas': 3,
          'cramps': 1,
          'fullness': 4,
          'stress': null,
          'happiness': null,
          'energy': null,
          'focus': null,
          'body_feel': null,
          'notes': null,
          'tracked_at': '2026-12-06T12:30:00+00:00',
        };

      expect(ChatCard.tryParse(json)!.kind, ChatCardKind.gutFeeling);
    });

    test('an unknown kind gives null', () {
      expect(ChatCard.tryParse(fixture('card')..['kind'] = 'recipe'), isNull);
    });
  });

  group('ChatQuota', () {
    test('reads the contract example', () {
      final quota = ChatQuota.tryParse(fixture('quota'))!;

      expect(quota, const ChatQuota(plus: false, tasterLeft: 3, dayLeft: 20));
    });

    test('taster_left may be null', () {
      final quota = ChatQuota.tryParse(
        fixture('quota')..['taster_left'] = null,
      );

      expect(quota!.tasterLeft, isNull);
    });

    test('a missing day_left gives null', () {
      expect(ChatQuota.tryParse(fixture('quota')..remove('day_left')), isNull);
    });
  });

  group('BuddyMemory', () {
    test('reads the contract example', () {
      final memory = BuddyMemory.tryParse(fixture('memory'))!;

      expect(memory.fact, 'Verträgt Hafermilch gut');
      expect(memory.createdAt, DateTime.utc(2026, 12, 6, 8, 15));
    });

    test('a wrongly typed fact gives null', () {
      expect(BuddyMemory.tryParse(fixture('memory')..['fact'] = 1), isNull);
    });
  });

  group('ChatReminder', () {
    test('reads the contract example; remind_at is a real instant', () {
      final reminder = ChatReminder.tryParse(fixture('reminder'))!;

      expect(reminder.text, 'Abendessen eintragen');
      expect(reminder.state, ChatReminderState.open);
      expect(reminder.remindAt, DateTime.utc(2026, 12, 7, 17));
    });

    test('an unknown state gives null', () {
      expect(
        ChatReminder.tryParse(fixture('reminder')..['state'] = 'snoozed'),
        isNull,
      );
    });
  });
}
