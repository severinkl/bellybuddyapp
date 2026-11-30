import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/utils/success_copy.dart';

void main() {
  test('the headline is calm without the „!"', () {
    expect(SuccessCopy.headline(false), 'Eingetragen!');
    expect(SuccessCopy.headline(true), 'Eingetragen.');
  });

  test('the sub-line names the kind of entry', () {
    expect(SuccessCopy.sub(EntryKind.meal), 'Mahlzeit ist in deinem Tagebuch.');
    expect(SuccessCopy.sub(EntryKind.drink), 'Getränk ist in deinem Tagebuch.');
    expect(
      SuccessCopy.sub(EntryKind.gutFeeling),
      'Bauchgefühl ist in deinem Tagebuch.',
    );
    expect(
      SuccessCopy.sub(EntryKind.toilet),
      'Klo-Eintrag ist in deinem Tagebuch.',
    );
  });
}
