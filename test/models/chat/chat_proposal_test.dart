import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:flutter_test/flutter_test.dart';

const _at = '2026-12-06T12:30:00+00:00';

Map<String, dynamic> meal() => {
  'title': 'Porridge',
  'ingredients': [
    {'name': 'Haferflocken', 'fodmaps': <String>[]},
    {
      'name': 'Apfel',
      'fodmaps': ['Fruktose', 'Polyole'],
    },
  ],
  'tracked_at': _at,
  'has_photo': false,
};

Map<String, dynamic> drink() => {
  'drink_id': 'd1',
  'drink_name': 'Tee',
  'amount_ml': 250,
  'tracked_at': _at,
};

Map<String, dynamic> toilet() => {
  'stool_type': 4,
  'notes': null,
  'tracked_at': _at,
};

Map<String, dynamic> gut() => {
  'bloating': 5,
  'gas': 3,
  'cramps': 1,
  'fullness': 5,
  'stress': 2,
  'happiness': null,
  'energy': null,
  'focus': null,
  'body_feel': 3,
  'notes': 'nach dem Essen',
  'tracked_at': _at,
};

Map<String, dynamic> note() => {'text': 'Viel Stress heute', 'tracked_at': _at};

void main() {
  group('tracked_at is the wall clock, never converted', () {
    test('12:30+00:00 reads as 12:30 local for every entry kind', () {
      final wall = DateTime(2026, 12, 6, 12, 30);
      expect(MealProposal.tryParse(meal())!.trackedAt, wall);
      expect(DrinkProposal.tryParse(drink())!.trackedAt, wall);
      expect(ToiletProposal.tryParse(toilet())!.trackedAt, wall);
      expect(GutFeelingProposal.tryParse(gut())!.trackedAt, wall);
      expect(NoteProposal.tryParse(note())!.trackedAt, wall);
      expect(NoteProposal.tryParse(note())!.trackedAt.isUtc, isFalse);
    });
  });

  group('MealProposal', () {
    test('reads title, ingredients with FODMAP labels and has_photo', () {
      final p = MealProposal.tryParse(meal())!;

      expect(p.title, 'Porridge');
      expect(p.ingredients.map((i) => i.name), ['Haferflocken', 'Apfel']);
      expect(p.ingredients[1].fodmaps, ['Fruktose', 'Polyole']);
      expect(p.hasPhoto, isFalse);
    });

    test('a bad ingredient, fodmap or has_photo gives null', () {
      expect(MealProposal.tryParse(meal()..['has_photo'] = 'yes'), isNull);
      expect(
        MealProposal.tryParse(
          meal()
            ..['ingredients'] = [
              {'name': 'Apfel'},
            ],
        ),
        isNull,
      );
      expect(
        MealProposal.tryParse(
          meal()
            ..['ingredients'] = [
              {
                'name': 'Apfel',
                'fodmaps': [1],
              },
            ],
        ),
        isNull,
      );
      expect(
        MealProposal.tryParse(meal()..['ingredients'] = ['Apfel']),
        isNull,
      );
    });
  });

  group('DrinkProposal', () {
    test('reads the payload', () {
      final p = DrinkProposal.tryParse(drink())!;

      expect((p.drinkId, p.drinkName, p.amountMl), ('d1', 'Tee', 250));
    });

    test('a fractional or text amount gives null', () {
      expect(DrinkProposal.tryParse(drink()..['amount_ml'] = 250.5), isNull);
      expect(DrinkProposal.tryParse(drink()..['amount_ml'] = '250'), isNull);
    });
  });

  group('ToiletProposal', () {
    test('reads the payload; notes may be null or missing', () {
      expect(ToiletProposal.tryParse(toilet())!.stoolType, 4);
      expect(ToiletProposal.tryParse(toilet()..remove('notes'))!.notes, isNull);
      expect(
        ToiletProposal.tryParse(toilet()..['notes'] = 'hart')!.notes,
        'hart',
      );
    });

    test('a stool type outside 1..5 or wrongly typed notes give null', () {
      expect(ToiletProposal.tryParse(toilet()..['stool_type'] = 0), isNull);
      expect(ToiletProposal.tryParse(toilet()..['stool_type'] = 6), isNull);
      expect(ToiletProposal.tryParse(toilet()..['stool_type'] = 5), isNotNull);
      expect(ToiletProposal.tryParse(toilet()..['notes'] = 3), isNull);
    });
  });

  group('GutFeelingProposal', () {
    test('reads the payload', () {
      final p = GutFeelingProposal.tryParse(gut())!;

      expect([p.bloating, p.gas, p.cramps, p.fullness], [5, 3, 1, 5]);
      expect(p.stress, 2);
      expect(p.happiness, isNull);
      expect(p.bodyFeel, 3);
      expect(p.notes, 'nach dem Essen');
    });

    test('a missing or out-of-range core scale gives null', () {
      expect(GutFeelingProposal.tryParse(gut()..remove('gas')), isNull);
      expect(GutFeelingProposal.tryParse(gut()..['fullness'] = 6), isNull);
      expect(GutFeelingProposal.tryParse(gut()..['bloating'] = 0), isNull);
      expect(GutFeelingProposal.tryParse(gut()..['stress'] = 'hoch'), isNull);
    });

    test('an optional scale outside 1..5 gives null', () {
      for (final key in [
        'stress',
        'happiness',
        'energy',
        'focus',
        'body_feel',
      ]) {
        expect(
          GutFeelingProposal.tryParse(gut()..[key] = 0),
          isNull,
          reason: key,
        );
        expect(
          GutFeelingProposal.tryParse(gut()..[key] = 6),
          isNull,
          reason: key,
        );
        expect(
          GutFeelingProposal.tryParse(gut()..[key] = 5),
          isNotNull,
          reason: key,
        );
      }
    });
  });

  group('NoteProposal', () {
    test('a missing text or an unreadable time gives null', () {
      expect(NoteProposal.tryParse(note()..remove('text')), isNull);
      expect(NoteProposal.tryParse(note()..['tracked_at'] = 'heute'), isNull);
      expect(NoteProposal.tryParse(note()..remove('tracked_at')), isNull);
    });

    test('the text is trimmed; blank or over 2000 characters gives null', () {
      expect(
        NoteProposal.tryParse(note()..['text'] = '  Müde  ')!.text,
        'Müde',
      );
      expect(NoteProposal.tryParse(note()..['text'] = '   '), isNull);
      expect(
        NoteProposal.tryParse(note()..['text'] = ' ${'ä' * 2000} '),
        isNotNull,
      );
      expect(NoteProposal.tryParse(note()..['text'] = 'ä' * 2001), isNull);
    });

    test('extra fields are ignored', () {
      expect(NoteProposal.tryParse(note()..['mood'] = 'happy'), isNotNull);
    });
  });

  group('ChangeProposal', () {
    test('reads before and after in the shape of entry_kind', () {
      final p = ChangeProposal.tryParse({
        'entry_kind': 'drink',
        'entry_id': 'e1',
        'before': drink(),
        'after': drink()..['amount_ml'] = 500,
      })!;

      expect(p.entryKind, ChatEntryKind.drink);
      expect(p.entryId, 'e1');
      expect((p.before as DrinkProposal).amountMl, 250);
      expect((p.after as DrinkProposal).amountMl, 500);
    });

    test('entry_kind gut_feeling reads as gutFeeling', () {
      final p = ChangeProposal.tryParse({
        'entry_kind': 'gut_feeling',
        'entry_id': 'e1',
        'before': gut(),
        'after': gut()..['bloating'] = 2,
      })!;

      expect(p.entryKind, ChatEntryKind.gutFeeling);
      expect(p.after, isA<GutFeelingProposal>());
    });

    test('an unknown kind or a before/after of another shape gives null', () {
      expect(
        ChangeProposal.tryParse({
          'entry_kind': 'recipe',
          'entry_id': 'e1',
          'before': note(),
          'after': note(),
        }),
        isNull,
      );
      expect(
        ChangeProposal.tryParse({
          'entry_kind': 'drink',
          'entry_id': 'e1',
          'before': drink(),
          'after': note(),
        }),
        isNull,
      );
      expect(
        ChangeProposal.tryParse({
          'entry_kind': 'note',
          'entry_id': 'e1',
          'before': note(),
        }),
        isNull,
      );
    });
  });

  group('DeleteProposal', () {
    test('reads the entry before', () {
      final p = DeleteProposal.tryParse({
        'entry_kind': 'toilet',
        'entry_id': 'e2',
        'before': toilet(),
      })!;

      expect(p.entryKind, ChatEntryKind.toilet);
      expect((p.before as ToiletProposal).stoolType, 4);
    });

    test('a missing entry_id gives null', () {
      expect(
        DeleteProposal.tryParse({'entry_kind': 'note', 'before': note()}),
        isNull,
      );
    });
  });

  group('ReminderProposal', () {
    test('remind_at is a real instant', () {
      final p = ReminderProposal.tryParse({
        'remind_at': '2026-12-07T18:00:00+01:00',
        'text': 'Abendessen eintragen',
      })!;

      expect(p.remindAt, DateTime.utc(2026, 12, 7, 17));
      expect(p.text, 'Abendessen eintragen');
    });

    test('a missing text gives null', () {
      expect(
        ReminderProposal.tryParse({'remind_at': '2026-12-07T18:00:00+01:00'}),
        isNull,
      );
    });
  });

  group('ReliefLink', () {
    test('reads each exercise of the contract', () {
      for (final id in [
        'bauchatmung',
        'box_atmung',
        'muskelentspannung',
        'bauchmassage',
        'waerme',
        'gedanken',
      ]) {
        expect(ReliefLink.tryParse({'exercise_id': id})!.exerciseId, id);
      }
    });

    test('an unknown exercise gives null', () {
      expect(ReliefLink.tryParse({'exercise_id': 'yoga'}), isNull);
    });
  });

  test('ChatProposal.tryParse picks the reader of the kind', () {
    expect(
      ChatProposal.tryParse(ChatCardKind.note, note()),
      isA<NoteProposal>(),
    );
    expect(ChatProposal.tryParse(ChatCardKind.drink, note()), isNull);
  });
}
