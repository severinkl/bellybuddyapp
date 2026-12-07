import '../../models/insights.dart';
import '../../models/pattern_stats.dart';
import '../../utils/ingredient_key.dart';

/// A day column as the Muster page lists it ([MusterBlocks.column]).
typedef MusterColumn = ({
  /// The „oft dabei" rows with their numbers.
  List<IngredientCount> rows,

  /// The names left out because „Fällt mir auf" holds them; the column
  /// refers to them by name only.
  List<String> inNoticed,
});

/// One block per food on the Muster page: a food shows its numbers in one
/// block only, matched by [ingredientKey].
///
/// - „Fällt mir auf" (while shown) is the home of a flagged food, the
///   „noch unsicher" ones included.
/// - „Deine guten und schweren Tage" leave such a food out and name it in
///   one line without numbers ([MusterColumn.inNoticed]); the rest of a
///   column keeps its numbers.
/// - „Genauer hingeschaut" (90 days) shows an ingredient row of a food
///   listed in either block above by name, badge and actions only, without
///   its counts ([statsNameOnly]); a FODMAP group row keeps its numbers.
/// - „Bei dir unauffällig" leaves a food listed above out ([calmShown]).
///
/// Pure.
class MusterBlocks {
  const MusterBlocks._(this._noticed, this._above);

  /// Nothing listed above: every block keeps everything.
  static const none = MusterBlocks._({}, {});

  factory MusterBlocks.of(Insights insights) {
    final noticed = insights.showNoticed
        ? {for (final n in insights.noticed) ingredientKey(n.name)}
        : const <String>{};
    return MusterBlocks._(noticed, {
      ...noticed,
      for (final c in [insights.goodDays, insights.hardDays])
        for (final i in c.often) ingredientKey(i.name),
    });
  }

  /// Keys in „Fällt mir auf".
  final Set<String> _noticed;

  /// Keys listed with numbers in a 30-day block (columns, „Fällt mir auf").
  final Set<String> _above;

  /// [column]'s rows without the foods „Fällt mir auf" holds.
  MusterColumn column(DayColumn column) => (
    rows: [
      for (final i in column.often)
        if (!_noticed.contains(ingredientKey(i.name))) i,
    ],
    inNoticed: [
      for (final i in column.often)
        if (_noticed.contains(ingredientKey(i.name))) i.name,
    ],
  );

  /// Whether the 90-day ingredient row [item] shows without its counts.
  bool statsNameOnly(StatItem item) =>
      item.kind == 'ingredient' && _above.contains(item.key);

  /// Whether „Bei dir unauffällig" lists [item].
  bool calmShown(StatItem item) => !_above.contains(item.key);
}
