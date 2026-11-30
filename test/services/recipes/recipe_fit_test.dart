import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/fodmap_flags.dart';
import 'package:belly_buddy/models/intolerance_rules.dart';
import 'package:belly_buddy/models/recipe.dart';
import 'package:belly_buddy/services/recipes/recipe_copy.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/services/recipes/recipe_fit.dart';
import 'package:belly_buddy/services/recipes/recipe_learned.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/learned_fixtures.dart';

final _rules = testIntoleranceRules();

RecipeFit _fit(
  List<RecipeIngredient> lines,
  List<String>? intolerances, {
  bool withRules = true,
}) => fitOf(
  testRecipe(ingredients: lines),
  rules: withRules ? _rules : null,
  intolerances: intolerances,
);

/// The mark per line name.
Map<String, LineMark> _marks(RecipeFit fit) => {
  for (final l in fit.lines) l.line.name: l.mark,
};

final _reis = testLine('Reis');
final _quark = testLine(
  'Quark',
  fodmaps: const FodmapFlags(lactose: true),
  allergens: {'milch'},
);
final _joghurt = testLine('Laktosefreier Joghurt', allergens: {'milch'});
final _parmesan = testLine(
  'Parmesan',
  fodmaps: const FodmapFlags(lactose: true),
  allergens: {'milch'},
  lowAtAmount: true,
);
final _butter = testLine('Butter', allergens: {'milch'});
final _knoblauch = testLine(
  'Knoblauch',
  fodmaps: const FodmapFlags(fructans: true),
);
final _dinkelmehl = testLine(
  'Dinkelmehl',
  fodmaps: const FodmapFlags(fructans: true),
  allergens: {'gluten', 'weizen'},
  lowAtAmount: true,
);
final _weizenmehl = testLine(
  'Weizenmehl',
  fodmaps: const FodmapFlags(fructans: true),
  allergens: {'gluten', 'weizen'},
);
final _honig = testLine('Honig', fodmaps: const FodmapFlags(fructose: true));
final _drachenfrucht = testLine('Drachenfrucht', mapped: false);

void main() {
  group('fitOf', () {
    test('Laktose', () {
      final fit = _fit([_quark, _joghurt, _parmesan, _butter], ['Laktose']);

      expect(fit.checked, isTrue);
      expect(fit.lines.map((l) => l.line), [
        _quark,
        _joghurt,
        _parmesan,
        _butter,
      ]);
      expect(_marks(fit), {
        'Quark': LineMark.kritisch,
        'Laktosefreier Joghurt': LineMark.fits,
        'Parmesan': LineMark.fits,
        'Butter': LineMark.fits,
      });
      expect(fit.lines.first.because, ['Laktose']);
      expect(fit.lines.skip(1).map((l) => l.because), everyElement(isEmpty));
      expect(fit.kritisch.map((l) => l.line), [_quark]);
      expect(fit.kritischCount, 1);
      expect(fit.badge, const KritischBadge(1));
      expect(fit.badge!.label, '1 Zutat, die du meidest');
      expect(fit.passtZuMir, isFalse);
    });

    test('Gluten is allergen-only', () {
      final fit = _fit([_knoblauch, _dinkelmehl], ['Gluten']);

      expect(_marks(fit), {
        'Knoblauch': LineMark.fits,
        'Dinkelmehl': LineMark.kritisch,
      });
      expect(fit.kritisch.single.because, ['Gluten']);
    });

    test('Weizen', () {
      final fit = _fit([_knoblauch, _dinkelmehl, _reis], ['Weizen']);

      // Fructans count unless the amount is low; allergens always.
      expect(_marks(fit), {
        'Knoblauch': LineMark.kritisch,
        'Dinkelmehl': LineMark.kritisch,
        'Reis': LineMark.fits,
      });
      expect(fit.kritisch.map((l) => l.because), [
        ['Weizen'],
        ['Weizen'],
      ]);
    });

    test('Gluten and Weizen hit one line', () {
      final fit = _fit([_weizenmehl, _reis], ['Gluten', 'Weizen']);

      expect(fit.kritischCount, 1);
      expect(fit.kritisch.single.line, _weizenmehl);
      expect(fit.kritisch.single.because, ['Gluten', 'Weizen']);
      expect(fit.badge!.label, '1 Zutat, die du meidest');

      // In profile order.
      final reversed = _fit([_weizenmehl], ['Weizen', 'Gluten']);
      expect(reversed.kritisch.single.because, ['Weizen', 'Gluten']);
    });

    test('Histamin only', () {
      final fit = _fit([_reis, _honig, _drachenfrucht], ['Histamin']);

      expect(fit.kritischCount, 0);
      // No ✓: it would read like a verdict on Histamin.
      expect(fit.lines.map((l) => l.mark), everyElement(LineMark.neutral));
      expect(fit.selfCheck, ['Histamin']);
      expect(fit.judged, isTrue);
      expect(fit.badge, const SelfCheckBadge(['Histamin']));
      expect(fit.badge!.label, 'Histamin bitte selbst prüfen');
      expect(fit.passtZuMir, isTrue);
    });

    test('Histamin and Fruktose', () {
      final fit = _fit([_reis, _honig], ['Histamin', 'Fruktose']);

      expect(_marks(fit), {
        'Reis': LineMark.neutral,
        'Honig': LineMark.kritisch,
      });
      expect(fit.kritisch.single.because, ['Fruktose']);
      expect(fit.selfCheck, ['Histamin']);
      expect(fit.badge, const KritischBadge(1));
      expect(fit.passtZuMir, isFalse);
    });

    test('Laktose and Histamin', () {
      final fit = _fit(
        [_quark, _joghurt, _drachenfrucht],
        ['Laktose', 'Histamin'],
      );

      expect(_marks(fit), {
        'Quark': LineMark.kritisch,
        'Laktosefreier Joghurt': LineMark.neutral,
        'Drachenfrucht': LineMark.unknown,
      });
      expect(fit.kritisch.single.because, ['Laktose']);
      expect(fit.badge, const KritischBadge(1));

      // Nothing kritisch: still no ✓, and the self-check badge.
      final calm = _fit([_joghurt, _reis], ['Laktose', 'Histamin']);
      expect(calm.lines.map((l) => l.mark), everyElement(LineMark.neutral));
      expect(calm.badge, const SelfCheckBadge(['Histamin']));
      expect(calm.passtZuMir, isTrue);
    });

    test('no intolerances', () {
      final fit = _fit([_reis, _drachenfrucht, _quark], const []);

      expect(fit.lines.map((l) => l.mark), everyElement(LineMark.fits));
      expect(fit.judged, isTrue);
      expect(fit.badge, const FitsBadge());
      expect(fit.badge!.label, 'Passt zu dir');
      expect(fit.passtZuMir, isTrue);
    });

    test('unmapped line with Fruktose', () {
      final fit = _fit([_reis, _drachenfrucht], ['Fruktose']);

      expect(_marks(fit), {
        'Reis': LineMark.fits,
        'Drachenfrucht': LineMark.unknown,
      });
      expect(fit.judged, isFalse);
      expect(fit.badge, isNull);
      expect(fit.passtZuMir, isFalse);

      // A kritisch line still wins the badge.
      final withHonig = _fit([_honig, _drachenfrucht], ['Fruktose']);
      expect(withHonig.judged, isFalse);
      expect(withHonig.badge, const KritischBadge(1));
    });

    test('allergen-only user, unmapped lines', () {
      final ei = testLine('Ei', mapped: false, allergens: {'eier'});
      final fit = _fit([ei, _drachenfrucht], ['Eier']);

      expect(_marks(fit), {
        'Ei': LineMark.kritisch,
        'Drachenfrucht': LineMark.fits,
      });
      expect(fit.kritisch.single.because, ['Eier']);
      expect(fit.judged, isTrue);
    });

    test('not in the table', () {
      final fit = _fit([_butter, _quark], ['Kohl']);

      expect(fit.kritischCount, 0);
      expect(fit.badge, const FitsBadge());
    });

    test('rules unknown', () {
      final fit = _fit([_honig, _reis], ['Fruktose'], withRules: false);

      expect(fit.checked, isFalse);
      expect(fit.lines, isEmpty);
      expect(fit.selfCheck, isEmpty);
      expect(fit.judged, isFalse);
      expect(fit.kritischCount, 0);
      expect(fit.badge, isNull);
      expect(fit.passtZuMir, isFalse);
    });

    test('profile unknown', () {
      final fit = _fit([_honig, _reis], null);

      expect(fit.checked, isFalse);
      expect(fit.lines, isEmpty);
      expect(fit.badge, isNull);
      expect(fit.passtZuMir, isFalse);
    });

    test('older recipe', () {
      final older = testRecipe(ingredients: const []);
      expect(older.isLegacy, isTrue);

      final fructose = fitOf(older, rules: _rules, intolerances: ['Fruktose']);
      expect(fructose.lines, isEmpty);
      expect(fructose.judged, isFalse);
      expect(fructose.badge, isNull);
      expect(fructose.passtZuMir, isFalse);

      final none = fitOf(older, rules: _rules, intolerances: const []);
      expect(none.judged, isTrue);
      expect(none.badge, const FitsBadge());
    });

    test('Milch and Erdnuss: kritisch by their allergens, named in the '
        'reason', () {
      final butter = testLine('Butter', allergens: {'milch'});
      final erdnussmus = testLine('Erdnussmus', allergens: {'erdnuss'});
      final fit = _fit([butter, erdnussmus, _reis], ['Milch', 'Erdnuss']);

      expect(_marks(fit), {
        'Butter': LineMark.kritisch,
        'Erdnussmus': LineMark.kritisch,
        'Reis': LineMark.fits,
      });
      expect(fit.lines.map((l) => RecipeCopy.because(l.because)).take(2), [
        'wegen Milch',
        'wegen Erdnuss',
      ]);
      expect(fit.badge, const KritischBadge(2));
    });

    test('two kritisch lines', () {
      final fit = _fit([_honig, _reis, _quark], ['Fruktose', 'Laktose']);

      expect(fit.kritisch.map((l) => l.line), [_honig, _quark]);
      expect(fit.badge, const KritischBadge(2));
      expect(fit.badge!.label, '2 Zutaten, die du meidest');
    });

    test('an empty table hits nothing', () {
      final fit = fitOf(
        testRecipe(ingredients: [_honig]),
        rules: const IntoleranceRules({}),
        intolerances: ['Fruktose'],
      );

      expect(fit.checked, isTrue);
      expect(fit.badge, const FitsBadge());
    });
  });

  // Mirrors core's backend/tests/domain/test_recipe_fit.py (bellybuddy-core,
  // `critical_hits` and the kritisch rule), so the app judges a line as the
  // adapt route does. Keep both in step: a non-empty hit set there is a
  // kritisch line here, an empty one is not.
  group("core's critical_hits cases", () {
    FodmapFlags flags(Set<String> keys) => FodmapFlags(
      fructans: keys.contains('fructans'),
      gos: keys.contains('gos'),
      lactose: keys.contains('lactose'),
      fructose: keys.contains('fructose'),
      sorbitol: keys.contains('sorbitol'),
      mannitol: keys.contains('mannitol'),
    );

    bool kritisch(
      String intolerance, {
      Set<String>? fodmaps,
      Set<String> allergens = const {},
      bool lowAtAmount = false,
    }) {
      final line = testLine(
        'Zutat',
        fodmaps: flags(fodmaps ?? const {}),
        allergens: allergens,
        lowAtAmount: lowAtAmount,
        // None: an unmapped ingredient, without flags.
        mapped: fodmaps != null,
      );
      return _fit([line], [intolerance]).kritischCount == 1;
    }

    const all = FodmapFlags.keys;
    for (final (intolerance, fodmaps, allergens, expected)
        in <(String, Set<String>, Set<String>, bool)>[
          ('Laktose', {'lactose'}, {}, true),
          // Lactose-free dairy and hard cheese are fine: Laktose is the
          // FODMAP flag, not the milk tag.
          ('Laktose', {}, {'milch'}, false),
          ('Gluten', {'fructans'}, {}, false),
          ('Gluten', {}, {'gluten'}, true),
          ('Weizen', {'fructans'}, {'weizen', 'gluten'}, true),
          ('Nüsse', {}, {'nuesse'}, true),
          ('Eier', {}, {'eier'}, true),
          ('Soja', {'gos'}, {'soja'}, true),
          // Milch is the milk tag, not the Laktose flag.
          ('Milch', {}, {'milch'}, true),
          ('Milch', {'lactose'}, {}, false),
          ('Erdnuss', {}, {'erdnuss'}, true),
          ('Fruktose', {'fructose', 'sorbitol'}, {}, true),
          ('Sorbit', {'fructose', 'sorbitol'}, {}, true),
          ('GOS', {'gos'}, {}, true),
          ('FODMAPs', {'mannitol'}, {}, true),
          ('Histamin', all, {'milch'}, false),
          ('Unbekannt', all, {'milch'}, false),
        ]) {
      test('$intolerance, $fodmaps, $allergens: '
          '${expected ? 'kritisch' : 'not kritisch'}', () {
        expect(
          kritisch(intolerance, fodmaps: fodmaps, allergens: allergens),
          expected,
        );
      });
    }

    test('the kritisch rule', () {
      const garlic = {'fructans'};
      // A FODMAP hit is kritisch only above the low-FODMAP amount.
      expect(kritisch('Weizen', fodmaps: garlic), isTrue);
      expect(kritisch('Weizen', fodmaps: garlic, lowAtAmount: true), isFalse);
      // An allergen always is.
      expect(
        kritisch('Eier', fodmaps: {}, allergens: {'eier'}, lowAtAmount: true),
        isTrue,
      );
      // No hit, no problem; an unmapped ingredient is judged by its
      // allergens only.
      expect(
        kritisch('Fruktose', fodmaps: garlic, allergens: {'milch'}),
        isFalse,
      );
      expect(kritisch('Weizen'), isFalse);
      expect(
        kritisch('Nüsse', allergens: {'nuesse'}, lowAtAmount: true),
        isTrue,
      );
    });

    test('a rule that is not judgeable still hits by what it names', () {
      // As core's critical_hits, which ignores `judgeable`: should the
      // table give Histamin an allergen, a line with it is kritisch.
      const rules = IntoleranceRules({
        'Histamin': IntoleranceRule(allergens: {'tomate'}, judgeable: false),
      });
      final fit = fitOf(
        testRecipe(
          ingredients: [
            testLine('Tomate', allergens: {'tomate'}),
            _reis,
            testLine('Drachenfrucht', mapped: false),
          ],
        ),
        rules: rules,
        intolerances: ['Histamin'],
      );

      expect(_marks(fit), {
        'Tomate': LineMark.kritisch,
        'Reis': LineMark.neutral,
        // Nothing judgeable needs the catalog's flags.
        'Drachenfrucht': LineMark.neutral,
      });
      expect(fit.lines.first.because, ['Histamin']);
      expect(fit.selfCheck, ['Histamin']);
      expect(fit.badge, const KritischBadge(1));
    });

    test('every app option is in the table; only Histamin unjudgeable', () {
      for (final option in AppConstants.intoleranceOptions) {
        expect(_rules[option], isNotNull, reason: option);
      }
      expect(
        [
          for (final MapEntry(:key, :value) in _rules.byName.entries)
            if (!value.judgeable) key,
        ],
        ['Histamin'],
      );
    });
  });

  group('diet', () {
    RecipeFit dietFit(
      List<RecipeIngredient> lines, {
      Set<String> dietTags = const {'vegetarisch'},
      String? diet = 'vegan',
      List<String> intolerances = const ['Fruktose'],
      bool withRules = true,
    }) => UserIntolerances(withRules ? _rules : null, intolerances).fit(
      testRecipe(ingredients: lines, dietTags: dietTags),
      diet: diet,
      learned: RecipeLearned.none,
    );

    test('against the diet: no „Passt zu dir", no ✓, not „Passt zu dir"', () {
      final fit = dietFit([_reis]);

      expect(fit.offDiet, 'vegan');
      expect(fit.badge, isNull);
      expect(_marks(fit), {'Reis': LineMark.neutral});
      expect(fit.passtZuMir, isFalse);
      // An adaptation is made for the diet: its lines may still get a ✓.
      expect(fit.cleanMark, LineMark.fits);
    });

    test('against the diet, with a kritisch line: that one still counts', () {
      final fit = dietFit([_reis, _honig]);

      expect(fit.badge, const KritischBadge(1));
      expect(_marks(fit), {
        'Reis': LineMark.neutral,
        'Honig': LineMark.kritisch,
      });
    });

    test('fitting the diet, or none set: as before', () {
      for (final (tags, diet) in [
        ({'vegan', 'vegetarisch'}, 'vegan'),
        ({'vegetarisch'}, 'vegetarisch'),
        (<String>{}, 'alles'),
        (<String>{}, null),
      ]) {
        final fit = dietFit([_reis], dietTags: tags, diet: diet);
        expect(fit.offDiet, isNull, reason: '$diet');
        expect(fit.badge, const FitsBadge(), reason: '$diet');
        expect(_marks(fit), {'Reis': LineMark.fits}, reason: '$diet');
      }
    });

    test('unchecked: still against the diet', () {
      final fit = dietFit([_reis], withRules: false);

      expect(fit.checked, isFalse);
      expect(fit.offDiet, 'vegan');
      expect(fit.badge, isNull);
    });

    test('fitsDiet: vegan needs the vegan tag, vegetarisch the vegetarian '
        'one', () {
      final vegan = testRecipe(dietTags: const {'vegan', 'vegetarisch'});
      final vegetarian = testRecipe(dietTags: const {'vegetarisch'});
      expect(fitsDiet(vegan, 'vegan'), isTrue);
      expect(fitsDiet(vegetarian, 'vegan'), isFalse);
      expect(fitsDiet(vegetarian, 'vegetarisch'), isTrue);
      expect(fitsDiet(testRecipe(dietTags: const {}), 'alles'), isTrue);
    });
  });

  test('kritischCount counts the kritisch lines once', () {
    final fit = RecipeFit(
      recipe: testRecipe(),
      checked: true,
      judged: true,
      learned: RecipeLearned.none,
      lines: [
        LineFit(_honig, LineMark.kritisch, because: const ['Fruktose']),
        LineFit(_reis, LineMark.fits),
        LineFit(_knoblauch, LineMark.kritisch, because: const ['Fruktose']),
      ],
    );

    expect(fit.kritischCount, 2);
    expect(fit.kritisch.map((l) => l.line.name), ['Honig', 'Knoblauch']);
    expect(fit.badge, const KritischBadge(2));
  });

  test('cleanMark: ✓ only while every intolerance can be judged', () {
    expect(_fit([_reis], ['Fruktose']).cleanMark, LineMark.fits);
    expect(_fit([_reis], ['Fruktose', 'Histamin']).cleanMark, LineMark.neutral);
    expect(_fit([_reis], null).cleanMark, LineMark.neutral);
    expect(
      _fit([_reis], ['Fruktose'], withRules: false).cleanMark,
      LineMark.neutral,
    );
  });

  group('badges', () {
    test('compare by value', () {
      final histamin = SelfCheckBadge(List.of(['Histamin']));

      expect(KritischBadge(int.parse('2')), const KritischBadge(2));
      expect(const KritischBadge(2), isNot(const KritischBadge(1)));
      expect(histamin, const SelfCheckBadge(['Histamin']));
      expect(histamin.hashCode, const SelfCheckBadge(['Histamin']).hashCode);
      expect(histamin, isNot(const SelfCheckBadge(['Histamin', 'Sorbit'])));
      expect(const FitsBadge(), isNot(const KritischBadge(0)));
    });
  });

  group('UserIntolerances', () {
    test('equal for the same intolerances against the same table', () {
      final a = UserIntolerances(_rules, List.of(['Fruktose', 'Histamin']));
      final b = UserIntolerances(_rules, const ['Fruktose', 'Histamin']);

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(UserIntolerances(_rules, const ['Fruktose'])));
      expect(a, isNot(UserIntolerances(null, const ['Fruktose', 'Histamin'])));
      expect(
        UserIntolerances(null, const ['Fruktose']),
        UserIntolerances(_rules, null),
      );
      expect(
        a,
        isNot(UserIntolerances(testIntoleranceRules(), const ['Fruktose'])),
        reason: 'another table may judge differently',
      );
    });
  });

  group('RecipeCopy', () {
    test('against the diet, and the adapt hint for it', () {
      expect(
        RecipeCopy.offDiet('vegan'),
        'Nicht für deine Ernährungsform (vegan)',
      );
      expect(
        RecipeCopy.adaptHint(const ['Honig']),
        'Ich tausche Honig und schreibe die Schritte passend um.',
      );
      expect(
        RecipeCopy.adaptHint(const [], diet: 'vegan'),
        'Ich mache es vegan und schreibe die Schritte passend um.',
      );
      expect(
        RecipeCopy.adaptHint(const ['Honig', 'Quark'], diet: 'vegetarisch'),
        'Ich tausche Honig und Quark, mache es vegetarisch und schreibe die '
        'Schritte passend um.',
      );
    });

    test('joins names in German', () {
      expect(RecipeCopy.kritisch(1), '1 Zutat, die du meidest');
      expect(RecipeCopy.kritisch(3), '3 Zutaten, die du meidest');
      expect(
        RecipeCopy.selfCheck(['Histamin']),
        'Histamin bitte selbst prüfen',
      );
      expect(
        RecipeCopy.because(['Gluten', 'Weizen']),
        'wegen Gluten und Weizen',
      );
      expect(
        RecipeCopy.adaptHint(['Honig', 'Zwiebel', 'Knoblauch']),
        'Ich tausche Honig, Zwiebel und Knoblauch und schreibe die Schritte '
        'passend um.',
      );
      expect(
        RecipeCopy.selfCheckFilter(['Histamin']),
        'Histamin kann ich nicht prüfen, bitte schau da selbst.',
      );
      expect(RecipeCopy.fits, 'Passt zu dir');
      expect(RecipeCopy.meidestSuffix, '— meidest du');
      expect(RecipeCopy.notInCatalog, 'nicht im Katalog');
    });
  });

  group('what was learned (avoid list, findings)', () {
    final zwiebel = testLine(
      'rote Zwiebel',
      fodmaps: const FodmapFlags(fructans: true),
    );
    // As core's catalogue has it: an oil, no FODMAP flag.
    final zwiebeloel = testLine('Zwiebelöl', lowAtAmount: true);
    final lines = [_reis, zwiebel, zwiebeloel, _knoblauch, _honig];

    RecipeFit fitWith(
      RecipeLearned learned, {
      List<String> intolerances = const [],
    }) => UserIntolerances(
      _rules,
      intolerances,
    ).fit(testRecipe(ingredients: lines), learned: learned);

    StatItem item(String kind, String key, String name, StatLevel level) =>
        StatItem(
          kind: kind,
          key: key,
          name: name,
          level: level,
          exposed: 4,
          exposedHard: 3,
          unexposed: 6,
          unexposedHard: 1,
        );

    test('W13: a Zwiebel finding takes the ✓ of Zwiebel lines only', () {
      final learned = RecipeLearned.of(
        learnedFoods(),
        insights: learnedInsights(noticed: [learnedNoticed('Zwiebel')]),
      );
      final fit = fitWith(learned);
      expect(_marks(fit), {
        'Reis': LineMark.fits,
        'rote Zwiebel': LineMark.neutral,
        // Not „Zwiebel" by the app's matching (an oil is no processing
        // end) and without a FODMAP flag in the catalogue: keeps its ✓.
        'Zwiebelöl': LineMark.fits,
        'Knoblauch': LineMark.fits,
        'Honig': LineMark.fits,
      });
      // Flagged only: no warning, still „Passt zu dir".
      expect(fit.kritischCount, 0);
      expect(fit.passtZuMir, isTrue);
    });

    test('W13: an uncertain item and a stats ingredient flag too', () {
      final learned = RecipeLearned.of(
        learnedFoods(),
        insights: learnedInsights(
          noticed: [learnedNoticed('Honig', uncertain: true)],
        ),
        stats: PatternStats(
          windowDays: 90,
          ratedDays: 10,
          hardDays: 3,
          ready: true,
          ingredients: [
            item('ingredient', 'knoblauch', 'Knoblauch', StatLevel.strong),
            item('ingredient', 'reis', 'Reis', StatLevel.calm),
          ],
        ),
      );
      expect(_marks(fitWith(learned)), {
        'Reis': LineMark.fits,
        'rote Zwiebel': LineMark.fits,
        'Zwiebelöl': LineMark.fits,
        'Knoblauch': LineMark.neutral,
        'Honig': LineMark.neutral,
      });
    });

    test('W13: a group finding flags its lines, never a low amount', () {
      final learned = RecipeLearned.of(
        learnedFoods(),
        stats: PatternStats(
          windowDays: 90,
          ratedDays: 10,
          hardDays: 3,
          ready: true,
          groups: [item('group', 'fructans', 'Fruktane', StatLevel.noticed)],
        ),
      );
      final marks = _marks(
        UserIntolerances(_rules, const []).fit(
          testRecipe(ingredients: [zwiebel, _dinkelmehl, _honig]),
          learned: learned,
        ),
      );
      expect(marks, {
        'rote Zwiebel': LineMark.neutral,
        'Dinkelmehl': LineMark.fits,
        'Honig': LineMark.fits,
      });
    });

    test('Review Focus 1: a tolerated Fruktane test clears Zwiebel '
        '(Fruktane only), not Knoblauch (Fruktane + Fruktose)', () {
      final knoblauch = testLine(
        'Knoblauch',
        fodmaps: const FodmapFlags(fructans: true, fructose: true),
      );
      final learned = RecipeLearned.of(
        learnedFoods(
          tested: [learnedTest(learnedFructans, TestOutcome.better)],
        ),
        stats: PatternStats(
          windowDays: 90,
          ratedDays: 10,
          hardDays: 3,
          ready: true,
          groups: [item('group', 'fructans', 'Fruktane', StatLevel.strong)],
        ),
      );
      final marks = _marks(
        UserIntolerances(
          _rules,
          const [],
        ).fit(testRecipe(ingredients: [zwiebel, knoblauch]), learned: learned),
      );
      expect(marks, {
        'rote Zwiebel': LineMark.fits,
        'Knoblauch': LineMark.neutral,
      });
    });

    test('W13: findings on a locked Muster page (no insights) flag none', () {
      final learned = RecipeLearned.of(learnedFoods());
      expect(_marks(fitWith(learned)).values.toSet(), {LineMark.fits});
    });

    test('a tolerated test keeps the ✓ (not flagged for 60 days)', () {
      final learned = RecipeLearned.of(
        learnedFoods(tested: [learnedTest(learnedOnion, TestOutcome.better)]),
        insights: learnedInsights(noticed: [learnedNoticed('Zwiebel')]),
      );
      expect(_marks(fitWith(learned))['rote Zwiebel'], LineMark.fits);
    });

    test('avoided ingredient: „meidest du" wegen its name, not „Passt"', () {
      final fit = fitWith(
        RecipeLearned.of(learnedFoods(avoided: [learnedAvoid(learnedOnion)])),
      );
      expect(_marks(fit)['rote Zwiebel'], LineMark.kritisch);
      expect(_marks(fit)['Zwiebelöl'], LineMark.fits);
      expect(fit.kritisch.single.because, ['Zwiebel']);
      expect(fit.badge, const KritischBadge(1));
      expect(fit.passtZuMir, isFalse);
    });

    test('avoided group: every line with it, not at a low amount', () {
      final fit = UserIntolerances(_rules, const []).fit(
        testRecipe(ingredients: [zwiebel, _knoblauch, _dinkelmehl, _honig]),
        learned: RecipeLearned.of(
          learnedFoods(avoided: [learnedAvoid(learnedFructans)]),
        ),
      );
      expect(_marks(fit), {
        'rote Zwiebel': LineMark.kritisch,
        'Knoblauch': LineMark.kritisch,
        'Dinkelmehl': LineMark.fits,
        'Honig': LineMark.fits,
      });
      expect(fit.kritisch.first.because, ['Fruktane']);
    });

    test('avoided and an intolerance: both named once', () {
      final fit = fitWith(
        RecipeLearned.of(learnedFoods(avoided: [learnedAvoid(learnedGarlic)])),
        intolerances: ['Fructane'],
      );
      final garlic = fit.lines.firstWhere((l) => l.line.name == 'Knoblauch');
      expect(garlic.because, ['Fructane', 'Knoblauch']);
    });

    test('an unmapped avoided line is kritisch, not „nicht im Katalog"', () {
      final fit = UserIntolerances(_rules, ['Fruktose']).fit(
        testRecipe(ingredients: [testLine('Zwiebeln', mapped: false)]),
        learned: RecipeLearned.of(
          learnedFoods(avoided: [learnedAvoid(learnedOnion)]),
        ),
      );
      expect(fit.lines.single.mark, LineMark.kritisch);
    });

    test('unchecked (no table) stays unjudged, avoid list or not', () {
      final fit = UserIntolerances(null, const []).fit(
        testRecipe(ingredients: lines),
        learned: RecipeLearned.of(
          learnedFoods(avoided: [learnedAvoid(learnedOnion)]),
        ),
      );
      expect(fit.lines, isEmpty);
      expect(fit.badge, isNull);
    });

    test('adaptedMark: the same food keeps the original line\'s verdict', () {
      final fit = fitWith(
        RecipeLearned.of(
          learnedFoods(avoided: [learnedAvoid(learnedGarlic)]),
          insights: learnedInsights(noticed: [learnedNoticed('Zwiebel')]),
        ),
      );
      expect(fit.adaptedMark('Reis').mark, LineMark.fits);
      // Flagged by the Zwiebel finding: no ✓.
      expect(fit.adaptedMark('Zwiebeln').mark, LineMark.neutral);
      // Avoided: still „meidest du", with why.
      final garlic = fit.adaptedMark('Knoblauchzehen');
      expect(garlic.mark, LineMark.kritisch);
      expect(garlic.because, ['Knoblauch']);
      expect(fit.adaptedMark('Zwiebelöl').mark, LineMark.fits);
      // A new food, named by nothing, no group active: ✓.
      expect(fit.adaptedMark('Quinoa').mark, LineMark.fits);
    });

    test('adaptedMark: a group avoided or flagged, a new food gets no ✓', () {
      final avoided = fitWith(
        RecipeLearned.of(
          learnedFoods(avoided: [learnedAvoid(learnedFructans)]),
        ),
      );
      expect(avoided.adaptedMark('Knoblauch').mark, LineMark.kritisch);
      expect(avoided.adaptedMark('Zwiebel').mark, LineMark.kritisch);
      expect(avoided.adaptedMark('Reis').mark, LineMark.fits);
      // No flags for it here: it may carry the group.
      expect(avoided.adaptedMark('Lauch').mark, LineMark.neutral);
      final flagged = fitWith(
        RecipeLearned.of(
          learnedFoods(),
          stats: PatternStats(
            windowDays: 90,
            ratedDays: 10,
            hardDays: 3,
            ready: true,
            groups: [item('group', 'fructans', 'Fruktane', StatLevel.strong)],
          ),
        ),
      );
      expect(flagged.adaptedMark('Knoblauch').mark, LineMark.neutral);
      expect(flagged.adaptedMark('Lauch').mark, LineMark.neutral);
      expect(flagged.adaptedMark('Reis').mark, LineMark.fits);
    });

    test('RecipeLearned: equal content is equal', () {
      RecipeLearned make() => RecipeLearned.of(
        learnedFoods(
          avoided: [learnedAvoid(learnedOnion)],
          tested: [learnedTest(learnedFructans, TestOutcome.better)],
        ),
        insights: learnedInsights(noticed: [learnedNoticed('Knoblauch')]),
      );
      expect(make(), make());
      expect(make().hashCode, make().hashCode);
      expect(make(), isNot(RecipeLearned.of(learnedFoods())));
    });
  });
}
