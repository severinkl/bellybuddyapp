import 'package:belly_buddy/utils/code_point_limit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('capCodePoints', () {
    test('a text that fits is returned as it is', () {
      const text = 'Hallo';
      expect(identical(capCodePoints(text, 5), text), isTrue);
    });

    test('cuts at the limit in code points', () {
      expect(capCodePoints('Hallo Welt', 5), 'Hallo');
    });

    test('never cuts inside a grapheme', () {
      // The family emoji is 7 code points (4 people, 3 joiners).
      const family = '👨‍👩‍👧‍👦';
      expect(capCodePoints('ab$family', 5), 'ab');
      expect(capCodePoints('ab$family', 9), 'ab$family');
    });
  });

  group('CodePointLimit', () {
    TextEditingValue format(String text) => const CodePointLimit(
      3,
    ).formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text));

    test('lets a text within the limit through', () {
      const value = TextEditingValue(text: 'abc');
      expect(
        const CodePointLimit(3).formatEditUpdate(TextEditingValue.empty, value),
        same(value),
      );
    });

    test('cuts a longer text and puts the cursor at its end', () {
      final value = format('abcdef');
      expect(value.text, 'abc');
      expect(value.selection, const TextSelection.collapsed(offset: 3));
    });
  });
}
