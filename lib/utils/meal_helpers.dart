import 'dart:convert';
import 'dart:typed_data';

import 'ingredient_key.dart';
import 'mime_utils.dart';

/// Placeholder title written to state when the user hasn't given the meal
/// a name. Save-time code checks against this sentinel to decide whether
/// to prompt the user before persisting.
const kDefaultMealTitle = 'Neue Mahlzeit';

/// A name for a meal drawn from its ingredients: the first two (trimmed,
/// blanks skipped) in the order they were added, joined by „ mit ", e.g.
/// „Reis mit Hähnchen". One ingredient is its own name; none gives null.
/// Only the first letter is upper-cased.
String? suggestedMealTitle(List<String> ingredientNames) {
  final names = [
    for (final raw in ingredientNames)
      if (raw.trim().isNotEmpty) raw.trim(),
  ].take(2);
  if (names.isEmpty) return null;
  final joined = names.join(' mit ');
  return '${joined[0].toUpperCase()}${joined.substring(1)}';
}

abstract final class MealHelpers {
  /// Builds a data-URI (e.g. `data:image/jpeg;base64,...`) from raw bytes
  /// and a filename.
  static String buildImageBase64(Uint8List bytes, String filename) {
    final ext = filename.split('.').last.toLowerCase();
    final mimeType = mimeTypeForExtension(ext);
    return 'data:$mimeType;base64,${base64Encode(bytes)}';
  }

  /// Merges a photo analysis into what the user already typed: a typed title
  /// stays (only [kDefaultMealTitle] counts as "not typed"), typed ingredients
  /// come first and the photo's follow, without duplicates by [ingredientKey].
  /// [added] is how many photo ingredients were appended.
  static ({String title, List<String> ingredients, int added}) mergeAnalysis({
    required String currentTitle,
    required List<String> current,
    String? aiTitle,
    List<String>? aiIngredients,
  }) {
    final title = currentTitle.trim() == kDefaultMealTitle
        ? (aiTitle ?? currentTitle)
        : currentTitle;
    final seen = current.map(ingredientKey).toSet();
    final appended = <String>[];
    for (final raw in aiIngredients ?? const <String>[]) {
      final name = raw.trim();
      if (ingredientKey(name).isEmpty || !seen.add(ingredientKey(name))) {
        continue;
      }
      appended.add(name);
    }
    return (
      title: title,
      ingredients: [...current, ...appended],
      added: appended.length,
    );
  }
}
