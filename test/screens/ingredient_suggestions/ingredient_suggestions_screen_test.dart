// ignore_for_file: invalid_use_of_internal_member
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/models/ranked_replacement.dart';
import 'package:belly_buddy/models/ingredient_suggestion_group.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:belly_buddy/screens/ingredient_suggestions/ingredient_suggestions_screen.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/screens/ingredient_suggestions/widgets/alternatives_empty_note.dart';
import 'package:belly_buddy/widgets/common/plus_locked_card.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/mocks.dart';
import '../../helpers/riverpod_helpers.dart';
import '../../helpers/semantics_checks.dart';
import '../../helpers/purchases_fakes.dart';

List<Override> _overrides() => [
  ingredientRepositoryProvider.overrideWithValue(FakeIngredientRepository()),
  currentUserIdProvider.overrideWithValue('test-user'),
];

void main() {
  group('IngredientSuggestionsScreen', () {
    testWidgets('the app bar is titled Alternativen', (tester) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Alternativen'), findsOneWidget);
    });

    testWidgets('renders search field', (tester) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('z. B. Zwiebel'), findsOneWidget);
    });

    testWidgets('while empty, „Alternativen suchen" is read once, with an '
        'example', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expectSearchFieldReadOnce(
        tester,
        name: 'Alternativen suchen',
        example: 'z. B. Zwiebel',
      );
      handle.dispose();
    });

    testWidgets('renders suggestion card for Zwiebel', (tester) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: _overrides(),
      );
      // Let initState microtask + fetchSuggestions + markAllNewAsSeen complete
      await tester.pump(const Duration(milliseconds: 200));

      // FakeIngredientRepository.fetchSuggestionGroups returns testSuggestionGroup
      // with ingredientName: 'Zwiebel'
      expect(find.text('Zwiebel'), findsOneWidget);
    });

    testWidgets('a failed reload (offline resume) keeps the open groups', (
      tester,
    ) async {
      final repo = MockIngredientRepository();
      when(
        () => repo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => [testSuggestionGroup()]);
      when(() => repo.markAllSeen(any())).thenAnswer((_) async {});
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: [
          ingredientRepositoryProvider.overrideWithValue(repo),
          currentUserIdProvider.overrideWithValue('test-user'),
        ],
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Zwiebel'), findsOneWidget);

      // The resume refresh reloads them, offline.
      when(
        () => repo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => throw Exception('offline'));
      await ProviderScope.containerOf(
        tester.element(find.byType(IngredientSuggestionsScreen)),
      ).read(ingredientSuggestionProvider.notifier).fetchSuggestions();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.text('Deine Alternativen konnten gerade nicht geladen werden.'),
        findsNothing,
      );
      expect(find.text('Zwiebel'), findsOneWidget);
    });

    testWidgets('the groups new on opening keep „Neu" while it is open; '
        'they count as seen at once', (tester) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 200));

      final container = ProviderScope.containerOf(
        tester.element(find.byType(IngredientSuggestionsScreen)),
      );
      expect(container.read(newIngredientSuggestionCountProvider), 0);
      expect(find.text('Neu'), findsOneWidget);
    });

    testWidgets('renders Alternativen count text after loading', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('1 Alternative'), findsOneWidget);
    });
  });

  group('Belly Buddy Plus, none received', () {
    const note =
        'Alternativen zu auffälligen Zutaten gibt es mit Belly Buddy Plus.';

    List<Override> none(Override plus) {
      final repo = MockIngredientRepository();
      when(
        () => repo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => const []);
      when(() => repo.markAllSeen(any())).thenAnswer((_) async {});
      return [
        ingredientRepositoryProvider.overrideWithValue(repo),
        currentUserIdProvider.overrideWithValue('test-user'),
        alternativesGenerationProvider.overrideWith(
          () => FixedAlternativesGeneration(AlternativesGeneration.done),
        ),
        plus,
      ];
    }

    testWidgets('locked: the note and the link instead of the empty line', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: none(plusLockedOverrides.single),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text(note), findsOneWidget);
      expect(find.byKey(PlusLink.openKey), findsOneWidget);
      expect(find.text(AlternativesEmptyCopy.none), findsNothing);
    });

    for (final (name, plus) in [
      ('open', plusOpenOverrides.single),
      ('switch off', plusSwitchOffOverrides.single),
    ]) {
      testWidgets('$name: the empty line after the look', (tester) async {
        await tester.pumpWithProviders(
          const IngredientSuggestionsScreen(),
          overrides: none(plus),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text(AlternativesEmptyCopy.none), findsOneWidget);
        expect(
          find.textContaining('Ich halte die Nase in deine Mahlzeiten'),
          findsOneWidget,
        );
        expect(find.text(note), findsNothing);
        expect(find.byKey(PlusLink.openKey), findsNothing);
      });
    }

    testWidgets('locked with groups, a search with no match: says so for '
        'the search', (tester) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(),
        overrides: [..._overrides(), ...plusLockedOverrides],
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byType(TextField), 'xyz');
      await tester.pump();

      expect(find.text(AlternativesEmptyCopy.noMatch('xyz')), findsOneWidget);
      expect(find.text(AlternativesEmptyCopy.none), findsNothing);
      expect(find.text(note), findsNothing);
    });

    testWidgets('a search with no match while a look runs: being prepared, '
        'not „none"', (tester) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(initialQuery: 'xyz'),
        overrides: [
          ..._overrides(),
          ...plusOpenOverrides,
          alternativesGenerationProvider.overrideWith(
            () => FixedAlternativesGeneration(AlternativesGeneration.running),
          ),
        ],
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text(AlternativesEmptyCopy.preparingMore), findsOneWidget);
      expect(find.text(AlternativesEmptyCopy.noMatch('xyz')), findsNothing);
    });

    testWidgets('opened for an ingredient: the search is filled in and '
        'filters', (tester) async {
      await tester.pumpWithProviders(
        const IngredientSuggestionsScreen(initialQuery: 'xyz'),
        overrides: _overrides(),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.widgetWithText(TextField, 'xyz'), findsOneWidget);
      expect(find.text('Zwiebel'), findsNothing);
    });
  });

  group('filterSuggestionGroups', () {
    IngredientSuggestionGroup g(String name) => IngredientSuggestionGroup(
      ingredientId: name,
      ingredientName: name,
      mealCount: 1,
      isNew: false,
      suggestionIds: const [],
      meals: const [],
      replacements: RankedReplacement.inOrder(const []),
    );
    final groups = [g('Ei'), g('Weizen'), g('Eier')];
    List<String> names(List<IngredientSuggestionGroup> l) => [
      for (final x in l) x.ingredientName,
    ];

    test('opened for „Ei": only Ei, not Weizen (case and spaces ignored)', () {
      expect(names(filterSuggestionGroups(groups, ' ei', exact: true)), ['Ei']);
    });

    test('opened for a name without a group of its own: the part match', () {
      expect(names(filterSuggestionGroups(groups, 'Eie', exact: true)), [
        'Eier',
      ]);
    });

    test('typed: by part of the name; blank: all', () {
      expect(names(filterSuggestionGroups(groups, 'ei')), [
        'Ei',
        'Weizen',
        'Eier',
      ]);
      expect(filterSuggestionGroups(groups, ' '), groups);
    });
  });
}
