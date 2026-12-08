import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// [text] kept at [max] code points, as core counts its `char_length`
/// (Flutter's `maxLength` counts graphemes: one emoji can be several code
/// points). Cuts whole graphemes only; [text] itself when it fits.
String capCodePoints(String text, int max) {
  if (text.runes.length <= max) return text;
  final kept = StringBuffer();
  var count = 0;
  for (final grapheme in text.characters) {
    count += grapheme.runes.length;
    if (count > max) break;
    kept.write(grapheme);
  }
  return kept.toString();
}

/// Keeps a field's text at [max] code points ([capCodePoints]); a cut text
/// has its cursor at the end.
class CodePointLimit extends TextInputFormatter {
  const CodePointLimit(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = capCodePoints(newValue.text, max);
    if (identical(text, newValue.text)) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
