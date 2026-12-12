import 'package:flutter/foundation.dart';

import '../../models/intolerance_rules.dart';
import '../../models/recipe.dart';
import '../../utils/food_words.dart';
import 'recipe_copy.dart';
import 'recipe_learned.dart';

/// How one ingredient line fits the user.
enum LineMark {
  /// Nothing of the user's intolerances (✓), all of which the catalog can
  /// judge.
  fits,

  /// Nothing of the intolerances the catalog can judge, while the user has
  /// one it can't (Histamin), or a food the user's findings flag
  /// ([RecipeLearned.flagged]): no ✓, which would read like a verdict.
  neutral,

  /// Hits one of the user's intolerances or their avoid list (⚠ „—
  /// meidest du").
  kritisch,

  /// Not in the catalog while an intolerance needs its FODMAP flags
  /// („nicht im Katalog").
  unknown,
}

/// One ingredient line and how it fits the user.
class LineFit {
  const LineFit(this.line, this.mark, {this.because = const []});

  final RecipeIngredient line;
  final LineMark mark;

  /// The intolerances a kritisch line hits, in profile order, then the
  /// avoid entries it hits („wegen …").
  final List<String> because;
}

/// The badge of a recipe: „Passt zu dir", „N Zutaten, die du meidest"
/// or „Histamin bitte selbst prüfen".
sealed class FitBadge {
  const FitBadge();

  String get label;

  /// Whether the badge shows on cards and the recipe page: every warning
  /// does, the positive „Passt zu dir" does not (most recipes fit, so it
  /// says nothing).
  bool get isException => this is! FitsBadge;
}

final class FitsBadge extends FitBadge {
  const FitsBadge();

  @override
  String get label => RecipeCopy.fits;

  @override
  bool operator ==(Object other) => other is FitsBadge;

  @override
  int get hashCode => (FitsBadge).hashCode;

  @override
  String toString() => 'FitsBadge()';
}

final class KritischBadge extends FitBadge {
  const KritischBadge(this.count);

  /// The kritisch lines, at least 1.
  final int count;

  @override
  String get label => RecipeCopy.kritisch(count);

  @override
  bool operator ==(Object other) =>
      other is KritischBadge && other.count == count;

  @override
  int get hashCode => count.hashCode;

  @override
  String toString() => 'KritischBadge($count)';
}

final class SelfCheckBadge extends FitBadge {
  const SelfCheckBadge(this.intolerances);

  /// The user's intolerances the catalog can't judge.
  final List<String> intolerances;

  @override
  String get label => RecipeCopy.selfCheck(intolerances);

  @override
  bool operator ==(Object other) =>
      other is SelfCheckBadge && listEquals(other.intolerances, intolerances);

  @override
  int get hashCode => Object.hashAll(intolerances);

  @override
  String toString() => 'SelfCheckBadge($intolerances)';
}

/// Whether [recipe] fits the profile's [diet] (`alles`, `vegetarisch`,
/// `vegan`; anything else keeps every recipe).
bool fitsDiet(Recipe recipe, String? diet) => switch (diet) {
  'vegan' => recipe.dietTags.contains('vegan'),
  'vegetarisch' => recipe.dietTags.contains('vegetarisch'),
  _ => true,
};

/// How a collection recipe fits the user ([fitOf]).
class RecipeFit {
  RecipeFit({
    required this.recipe,
    required this.checked,
    this.lines = const [],
    this.selfCheck = const [],
    this.judged = false,
    this.offDiet,
    required RecipeLearned learned,
  }) : _learned = learned,
       kritischCount = lines.where((l) => l.mark == LineMark.kritisch).length;

  final Recipe recipe;

  final RecipeLearned _learned;

  /// What was learned, as the lines were judged with.
  RecipeLearned get learned => _learned;

  /// The profile's diet (`vegan`, `vegetarisch`) when the recipe doesn't
  /// fit it ([fitsDiet]); null when it does or none is set. Such a recipe
  /// is never „Passt zu dir" and its clean lines get no ✓.
  final String? offDiet;

  /// Whether the intolerance table and the user's intolerances are known.
  /// Otherwise nothing is judged: no lines, no badge.
  final bool checked;

  /// One per [Recipe.ingredients] when [checked]; empty otherwise.
  final List<LineFit> lines;

  /// The user's intolerances the catalog can't judge (Histamin), in profile
  /// order.
  final List<String> selfCheck;

  /// Whether every line could be judged: [checked], no
  /// [LineMark.unknown] line, and not an older recipe while the user has a
  /// judgeable intolerance.
  final bool judged;

  List<LineFit> get kritisch => [
    for (final l in lines)
      if (l.mark == LineMark.kritisch) l,
  ];

  /// How many [lines] are kritisch; counted once, as the ranking compares it
  /// often.
  final int kritischCount;

  /// Null while unchecked, and while an unjudged recipe, or one against
  /// the diet, has no kritisch line: nothing that reads like a verdict.
  FitBadge? get badge {
    if (!checked) return null;
    final count = kritischCount;
    if (count > 0) return KritischBadge(count);
    if (!judged || offDiet != null) return null;
    if (selfCheck.isNotEmpty) return SelfCheckBadge(selfCheck);
    return const FitsBadge();
  }

  /// Whether the recipe passes „Passt zu dir" (which ignores [selfCheck]).
  bool get passtZuMir =>
      checked && judged && kritischCount == 0 && offDiet == null;

  /// The mark of a line that hits nothing in a recipe made for the user
  /// (an adaptation, which fits the diet): ✓ only while every intolerance
  /// is known and can be judged, else neutral (a ✓ would read like a
  /// verdict on Histamin).
  LineMark get cleanMark =>
      checked && selfCheck.isEmpty ? LineMark.fits : LineMark.neutral;

  /// The mark of an adapted line named [name] (in the catalog), with the
  /// names a kritisch one hits. The same food as one of [lines]
  /// ([RecipeIngredient.isFood]): that line's verdict (kritisch stays
  /// kritisch, flagged gets no ✓, else [cleanMark]). Another food has no
  /// flags here: no ✓ while the avoid list or the findings name it
  /// ([RecipeLearned.flaggedName]) or an avoided or flagged group is active
  /// ([RecipeLearned.judgesGroups]), else [cleanMark].
  ({LineMark mark, List<String> because}) adaptedMark(String name) {
    final food = FoodName(name);
    for (final l in lines) {
      if (!l.line.isFood(food)) continue;
      if (l.mark == LineMark.kritisch) {
        return (mark: LineMark.kritisch, because: l.because);
      }
      if (_learned.flagged(l.line)) {
        return (mark: LineMark.neutral, because: const []);
      }
      return (mark: cleanMark, because: const []);
    }
    final unclear = _learned.flaggedName(name) || _learned.judgesGroups;
    return (mark: unclear ? LineMark.neutral : cleanMark, because: const []);
  }
}

/// How [recipe] fits a user with [intolerances] (profile values) by
/// [rules], nothing learned ([RecipeLearned.none]); unchecked while either
/// is unknown.
RecipeFit fitOf(
  Recipe recipe, {
  required IntoleranceRules? rules,
  required List<String>? intolerances,
  String? diet,
}) => UserIntolerances(
  rules,
  intolerances,
).fit(recipe, diet: diet, learned: RecipeLearned.none);

/// The user's intolerances resolved against the table, once for many
/// recipes ([fit] is [fitOf]).
///
/// An ingredient is kritisch, as in core's `critical_hits`, when it carries
/// an allergen of one of the user's rules, or when its catalog row has a
/// FODMAP flag of one of them and the stated amount is not low-FODMAP;
/// whether a rule is judgeable doesn't matter here. An unmapped line has no
/// flags, so only its allergens count. The other lines are
/// [LineMark.fits], or [LineMark.neutral] while an intolerance can't be
/// judged or the recipe is against the diet.
class UserIntolerances {
  factory UserIntolerances(
    IntoleranceRules? rules,
    List<String>? intolerances,
  ) {
    if (rules == null || intolerances == null) {
      return const UserIntolerances._(checked: false);
    }
    final named = List<_NamedRule>.unmodifiable([
      for (final name in intolerances.toSet())
        if (rules[name] case final rule?) (name: name, rule: rule),
    ]);
    return UserIntolerances._(
      checked: true,
      named: named,
      selfCheck: List.unmodifiable([
        for (final r in named)
          if (!r.rule.judgeable) r.name,
      ]),
    );
  }

  const UserIntolerances._({
    required this.checked,
    List<_NamedRule> named = const [],
    this.selfCheck = const [],
  }) : _named = named;

  /// Whether the table and the intolerances are known.
  final bool checked;

  /// The intolerances whose rule is not judgeable, in profile order.
  final List<String> selfCheck;

  /// The FODMAP keys the user's intolerances cover; none while unchecked.
  Set<String> get fodmapGroups => {for (final r in _named) ...r.rule.fodmaps};

  /// The first of the user's intolerances (profile order) whose rule
  /// covers one of the FODMAP [groups]; null without one.
  String? coveringGroups(Set<String> groups) {
    for (final r in _named) {
      if (r.rule.fodmaps.any(groups.contains)) return r.name;
    }
    return null;
  }

  /// The user's rules, in profile order; intolerances missing from the
  /// table hit nothing. All of them decide which lines are kritisch.
  final List<_NamedRule> _named;

  /// The rules the catalog can judge: they decide ✓ and „nicht im
  /// Katalog".
  Iterable<_NamedRule> get _judgeable => _named.where((r) => r.rule.judgeable);

  /// How [recipe] fits; against the profile's [diet], no line gets a ✓
  /// ([RecipeFit.offDiet]). [learned] marks avoided lines kritisch and
  /// takes the ✓ of flagged ones (only once [checked]).
  RecipeFit fit(Recipe recipe, {String? diet, required RecipeLearned learned}) {
    final offDiet = fitsDiet(recipe, diet) ? null : diet;
    if (!checked) {
      return RecipeFit(
        recipe: recipe,
        checked: false,
        offDiet: offDiet,
        learned: learned,
      );
    }
    final clean = selfCheck.isEmpty && offDiet == null
        ? LineMark.fits
        : LineMark.neutral;
    final lines = [
      for (final line in recipe.ingredients) _lineFit(line, clean, learned),
    ];
    final judged =
        !lines.any((l) => l.mark == LineMark.unknown) &&
        !(recipe.isLegacy && _judgeable.isNotEmpty);
    return RecipeFit(
      recipe: recipe,
      checked: true,
      lines: List.unmodifiable(lines),
      selfCheck: selfCheck,
      judged: judged,
      offDiet: offDiet,
      learned: learned,
    );
  }

  /// Equal for the same intolerances against the same table, so a profile
  /// write that leaves them doesn't re-rank ([selfCheck] follows from them).
  @override
  bool operator ==(Object other) =>
      other is UserIntolerances &&
      other.checked == checked &&
      listEquals(other._named, _named);

  @override
  int get hashCode => Object.hash(checked, Object.hashAll(_named));

  /// [line]'s fit; [clean] when it hits nothing, can be judged and is not
  /// flagged by [learned].
  LineFit _lineFit(
    RecipeIngredient line,
    LineMark clean,
    RecipeLearned learned,
  ) {
    final because = [
      for (final r in _named)
        if (_hits(r.rule, line)) r.name,
    ];
    for (final name in learned.avoidedBecause(line)) {
      if (!because.contains(name)) because.add(name);
    }
    if (because.isNotEmpty) {
      return LineFit(line, LineMark.kritisch, because: because);
    }
    if (!line.mapped && _judgeable.any((r) => r.rule.fodmaps.isNotEmpty)) {
      return LineFit(line, LineMark.unknown);
    }
    if (learned.flagged(line)) return LineFit(line, LineMark.neutral);
    return LineFit(line, clean);
  }

  static bool _hits(IntoleranceRule rule, RecipeIngredient line) {
    if (rule.allergens.any(line.allergens.contains)) return true;
    final fodmaps = line.fodmaps;
    return !line.lowAtAmount &&
        fodmaps != null &&
        rule.fodmaps.any(fodmaps.has);
  }
}

/// An intolerance of the user and its rule.
typedef _NamedRule = ({String name, IntoleranceRule rule});
