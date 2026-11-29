import 'dart:convert';
import 'dart:typed_data';

import '../providers/meal_tracker_provider.dart' show kDefaultMealTitle;
import 'ingredient_key.dart';
import 'mime_utils.dart';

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
    final title = currentTitle == kDefaultMealTitle
        ? (aiTitle ?? currentTitle)
        : currentTitle;
    final seen = current.map(ingredientKey).toSet();
    final appended = <String>[];
    for (final name in aiIngredients ?? const <String>[]) {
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
