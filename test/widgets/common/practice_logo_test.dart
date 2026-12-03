import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/widgets/common/practice_logo.dart';

void main() {
  group('nameInitials', () {
    test('first and last word', () {
      expect(nameInitials('Julia Berger'), 'JB');
      expect(nameInitials('Praxis'), 'P');
      expect(nameInitials('  '), '?');
    });

    test('leading titles are skipped', () {
      expect(nameInitials('Mag. Julia Berger'), 'JB');
      expect(nameInitials('Dr. Mag. Julia Berger'), 'JB');
      expect(nameInitials('DI Julia Berger'), 'JB');
      expect(nameInitials('Prof Dr Julia Berger'), 'JB');
      expect(nameInitials('Dipl Julia Berger'), 'JB');
      expect(nameInitials('BSc MSc Julia Berger'), 'JB');
    });

    test('a name that is only titles keeps them', () {
      expect(nameInitials('Dr. Mag.'), 'DM');
    });
  });
}
