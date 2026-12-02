/// One ingredient of a looked-up product; [ingredientId] is set when core
/// matched it to the shared catalogue.
class ProductIngredient {
  const ProductIngredient({required this.name, this.ingredientId});

  final String name;
  final String? ingredientId;
}

/// Where a product's ingredients come from: Open Food Facts' own list
/// ([off]), a list a user photographed ([photo]), typical ones of similar
/// products ([similar]) or none at all ([none]).
enum ProductIngredientSource {
  off,
  photo,
  similar,
  none;

  /// Core's `product.source`; missing or unknown reads as [off].
  static ProductIngredientSource parse(Object? raw) => switch (raw) {
    'photo' => photo,
    'similar' => similar,
    'none' => none,
    _ => off,
  };

  /// The ingredients are a guess the user should check.
  bool get isEstimated => this == similar || this == none;
}

/// A product as the meal tracker prefills it.
class ProductPrefill {
  const ProductPrefill({
    required this.barcode,
    required this.title,
    this.brand,
    required this.ingredients,
    this.source = ProductIngredientSource.off,
  });

  final String barcode;
  final String title;
  final String? brand;
  final List<ProductIngredient> ingredients;
  final ProductIngredientSource source;
}

/// One search result.
class ProductHit {
  const ProductHit({required this.barcode, required this.name, this.brand});

  final String barcode;
  final String name;
  final String? brand;
}

sealed class ProductLookup {}

final class ProductFound extends ProductLookup {
  ProductFound(this.product);

  final ProductPrefill product;
}

final class ProductNotFound extends ProductLookup {
  ProductNotFound(this.barcode);

  final String barcode;
}
