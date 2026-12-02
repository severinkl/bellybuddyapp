import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/models/dietitian_tip.dart';
import 'package:belly_buddy/models/practice_info.dart';
import 'package:belly_buddy/services/practice_service.dart';

void main() {
  group('PracticeInfo.tryParse', () {
    test('parses every field, trimming', () {
      final p = PracticeInfo.tryParse({
        'name': ' Praxis Berger ',
        'logo_url': 'https://x.test/l.png',
        'contact': {
          'phone': '0316 123 45 67',
          'email': 'a@b.test',
          'website': 'praxis.test',
        },
        'next_termin': '2026-12-04T10:00:00',
      })!;
      expect(p.name, 'Praxis Berger');
      expect(p.logoUrl, 'https://x.test/l.png');
      expect(p.contact.phone, '0316 123 45 67');
      expect(p.contact.email, 'a@b.test');
      expect(p.contact.website, 'praxis.test');
      expect(p.nextTermin, DateTime(2026, 12, 4, 10));
      expect(p.terminHasTime, isTrue);
    });

    test('keeps the wall-clock parts of a zoned time', () {
      final p = PracticeInfo.tryParse({
        'name': 'P',
        'next_termin': '2026-12-04T10:00:00Z',
      })!;
      expect(p.nextTermin, DateTime(2026, 12, 4, 10));
    });

    test('a date alone has no time', () {
      final p = PracticeInfo.tryParse({
        'name': 'P',
        'next_termin': '2026-12-04',
      })!;
      expect(p.nextTermin, DateTime(2026, 12, 4));
      expect(p.terminHasTime, isFalse);
    });

    test('only the name is required', () {
      final p = PracticeInfo.tryParse({'name': 'P'})!;
      expect(p.logoUrl, isNull);
      expect(p.contact.isEmpty, isTrue);
      expect(p.nextTermin, isNull);
    });

    test('blank or wrong-typed parts are missing', () {
      final p = PracticeInfo.tryParse({
        'name': 'P',
        'logo_url': '  ',
        'contact': 'nope',
        'next_termin': 'not a date',
      })!;
      expect(p.logoUrl, isNull);
      expect(p.contact.isEmpty, isTrue);
      expect(p.nextTermin, isNull);
    });

    test('no name or no map is no practice', () {
      expect(PracticeInfo.tryParse({'name': ' '}), isNull);
      expect(PracticeInfo.tryParse({'logo_url': 'x'}), isNull);
      expect(PracticeInfo.tryParse(null), isNull);
      expect(PracticeInfo.tryParse('x'), isNull);
    });
  });

  group('PracticeService.practiceFromAnswer', () {
    test('takes the first dietitian with a practice', () {
      final p = PracticeService.practiceFromAnswer({
        'dietitians': [
          {'name': 'x'},
          {
            'practice': {'name': 'B'},
          },
        ],
      });
      expect(p!.name, 'B');
    });

    test('nothing without a practice', () {
      expect(PracticeService.practiceFromAnswer({}), isNull);
      expect(PracticeService.practiceFromAnswer({'dietitians': []}), isNull);
    });
  });

  group('DietitianTip logo_url', () {
    Map<String, dynamic> json() => {
      'id': 't1',
      'sender_name': 'Julia Berger',
      'sender_profession': 'dietologin',
      'body': 'Reis',
      'created_at': '2026-12-01T10:00:00Z',
    };

    test('is parsed when present', () {
      final tip = DietitianTip.fromJson({...json(), 'logo_url': 'https://l'});
      expect(tip.logoUrl, 'https://l');
    });

    test('fromRow lifts the embedded dietitian logo', () {
      final tip = DietitianTip.fromRow({
        ...json(),
        'dietitian': {'logo_url': ' https://l ', 'practice': 'P'},
      });
      expect(tip.logoUrl, 'https://l');
    });

    test('fromRow without an embedded dietitian (account gone) has none', () {
      expect(
        DietitianTip.fromRow({...json(), 'dietitian': null}).logoUrl,
        isNull,
      );
      expect(DietitianTip.fromRow(json()).logoUrl, isNull);
    });

    test('is null when missing', () {
      expect(DietitianTip.fromJson(json()).logoUrl, isNull);
    });
  });
}
