import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/dietitian_test_offer.dart';

Map<String, dynamic> _json({Map<String, dynamic>? over}) => {
  'id': 'o1',
  'dietitian_name': 'Julia Berger',
  'subject_kind': 'group',
  'subject_key': 'fructans',
  'subject_name': 'Fruktane',
  'starts_on': '2026-12-05',
  'note': ' Wir testen das bis zum Termin. ',
  ...?over,
};

void main() {
  test('parses every field, trimming the note', () {
    final o = DietitianTestOffer.tryParse(_json())!;
    expect(o.id, 'o1');
    expect(o.dietitianName, 'Julia Berger');
    expect(o.subject.kind, 'group');
    expect(o.subject.key, 'fructans');
    expect(o.subject.name, 'Fruktane');
    expect(o.startsOn, DateTime(2026, 12, 5));
    expect(o.note, 'Wir testen das bis zum Termin.');
  });

  test('missing optional fields fall back', () {
    final o = DietitianTestOffer.tryParse(
      _json(over: {'note': null, 'dietitian_name': null}),
    )!;
    expect(o.note, isNull);
    expect(o.dietitianName, isNull);
  });

  test('a blank note is none; a datetime start keeps its date', () {
    final o = DietitianTestOffer.tryParse(
      _json(over: {'note': '  ', 'starts_on': '2026-12-05T00:00:00Z'}),
    )!;
    expect(o.note, isNull);
    expect(o.startsOn.day, 5);
  });

  for (final missing in ['id', 'subject_name', 'subject_key', 'starts_on']) {
    test('without $missing the offer is unreadable', () {
      expect(DietitianTestOffer.tryParse(_json(over: {missing: null})), isNull);
    });
  }

  test('an invalid date is unreadable', () {
    expect(
      DietitianTestOffer.tryParse(_json(over: {'starts_on': 'bald'})),
      isNull,
    );
  });

  test('listFromJson skips unreadable entries and tolerates no list', () {
    final list = DietitianTestOffer.listFromJson({
      'offers': [
        _json(),
        'x',
        _json(over: {'id': null}),
      ],
    });
    expect(list.map((o) => o.id), ['o1']);
    expect(DietitianTestOffer.listFromJson({}), isEmpty);
    expect(DietitianTestOffer.listFromJson({'offers': 3}), isEmpty);
  });

  test('logo_url is parsed, trimmed; missing is null', () {
    expect(
      DietitianTestOffer.tryParse(
        _json(over: {'logo_url': ' https://l '}),
      )!.logoUrl,
      'https://l',
    );
    expect(DietitianTestOffer.tryParse(_json())!.logoUrl, isNull);
  });

  test('practice_name is parsed, trimmed; missing is null', () {
    expect(
      DietitianTestOffer.tryParse(
        _json(over: {'practice_name': ' Praxis B '}),
      )!.practiceName,
      'Praxis B',
    );
    expect(DietitianTestOffer.tryParse(_json())!.practiceName, isNull);
  });
}
