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
/// - „Genauer hingeschaut" (90 days, another window and statistic) keeps
///   an ingredient row of a food listed in either block above, in short
///   form: name, badge, its one-line 90-day figure and actions
///   ([statsShort]); a FODMAP group row stays in full.
/// - „Bei dir unauffällig" leaves out a food „Fällt mir auf" holds
///   ([calmShown]); one only in a column stays.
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
  MusterColumn column(DayColumn column) {
    final rows = <IngredientCount>[];
    final inNoticed = <String>[];
    for (final i in column.often) {
      _noticed.contains(ingredientKey(i.name))
          ? inNoticed.add(i.name)
          : rows.add(i);
    }
    return (rows: rows, inNoticed: inNoticed);
  }

  /// Whether the 90-day ingredient row [item] shows in short form.
  bool statsShort(StatItem item) =>
      item.kind == 'ingredient' && _above.contains(item.key);

  /// Whether „Bei dir unauffällig" lists [item].
  bool calmShown(StatItem item) => !_noticed.contains(item.key);
}
