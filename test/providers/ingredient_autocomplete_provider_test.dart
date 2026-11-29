import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/ingredient_search_result.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/ingredient_autocomplete_provider.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';

import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockIngredientRepository mockRepo;

  setUp(() {
    mockRepo = MockIngredientRepository();
  });

  ProviderContainer makeContainer({String? userId = testUserId}) =>
      createContainer(
        overrides: [
          ingredientRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(userId),
        ],
      );

  group('IngredientAutocompleteNotifier.searchIngredients', () {
    test(
      'returns empty list when the trimmed query is under 2 chars',
      () async {
        final container = makeContainer();
        await container
            .read(ingredientAutocompleteProvider.notifier)
            .searchIngredients(' E ');

        expect(
          container.read(ingredientAutocompleteProvider).suggestions,
          isEmpty,
        );
        verifyNever(() => mockRepo.search(any(), userId: any(named: 'userId')));
      },
    );

    test("'Ei' searches", () async {
      when(
        () => mockRepo.search(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async => const []);
      final container = makeContainer();
      await container
          .read(ingredientAutocompleteProvider.notifier)
          .searchIngredients('Ei');
      verify(() => mockRepo.search('Ei', userId: testUserId)).called(1);
    });

    test('populates suggestions for a 3+ char query', () async {
      when(
        () => mockRepo.search(any(), userId: any(named: 'userId')),
      ).thenAnswer(
        (_) async => const [
          IngredientSearchResult(
            id: 'i-1',
            name: 'Zwiebel',
            matchedName: 'Zwiebel',
            isOwn: false,
          ),
        ],
      );

      final container = makeContainer();
      await container
          .read(ingredientAutocompleteProvider.notifier)
          .searchIngredients('Zwi');

      final state = container.read(ingredientAutocompleteProvider);
      expect(state.suggestions, hasLength(1));
      expect(state.suggestions.first.name, equals('Zwiebel'));
    });

    test('captures error in state instead of throwing', () async {
      when(
        () => mockRepo.search(any(), userId: any(named: 'userId')),
      ).thenThrow(Exception('boom'));

      final container = makeContainer();
      await container
          .read(ingredientAutocompleteProvider.notifier)
          .searchIngredients('Zwi');

      expect(
        container.read(ingredientAutocompleteProvider).searchError,
        isNotNull,
      );
    });

    test('a failed search drops the earlier suggestions', () async {
      when(
        () => mockRepo.search('Zwi', userId: any(named: 'userId')),
      ).thenAnswer(
        (_) async => const [
          IngredientSearchResult(
            id: 'i-1',
            name: 'Zwiebel',
            matchedName: 'Zwiebel',
            isOwn: false,
          ),
        ],
      );
      when(
        () => mockRepo.search('Zwie', userId: any(named: 'userId')),
      ).thenThrow(Exception('boom'));

      final container = makeContainer();
      final notifier = container.read(ingredientAutocompleteProvider.notifier);
      await notifier.searchIngredients('Zwi');
      await notifier.searchIngredients('Zwie');

      final state = container.read(ingredientAutocompleteProvider);
      expect(state.searchError, isNotNull);
      expect(state.suggestions, isEmpty);
    });
  });

  group('IngredientAutocompleteNotifier.addIngredient', () {
    test('clears suggestions and calls insertIfNew', () async {
      when(
        () => mockRepo.insertIfNew(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      await container
          .read(ingredientAutocompleteProvider.notifier)
          .addIngredient('  Tomate  ');

      expect(
        container.read(ingredientAutocompleteProvider).suggestions,
        isEmpty,
      );
      verify(
        () => mockRepo.insertIfNew('Tomate', userId: testUserId),
      ).called(1);
    });

    test('skips DB write when name is empty after trim', () async {
      final container = makeContainer();
      await container
          .read(ingredientAutocompleteProvider.notifier)
          .addIngredient('   ');

      verifyNever(
        () => mockRepo.insertIfNew(any(), userId: any(named: 'userId')),
      );
    });
  });

  group('IngredientAutocompleteNotifier.deleteUserIngredient', () {
    test('removes the entry from state and calls the repo', () async {
      when(
        () => mockRepo.search(any(), userId: any(named: 'userId')),
      ).thenAnswer(
        (_) async => const [
          IngredientSearchResult(
            id: 'i-1',
            name: 'A',
            matchedName: 'A',
            isOwn: true,
          ),
          IngredientSearchResult(
            id: 'i-2',
            name: 'B',
            matchedName: 'B',
            isOwn: false,
          ),
        ],
      );
      when(() => mockRepo.deleteUserIngredient('i-1')).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(ingredientAutocompleteProvider.notifier);
      await notifier.searchIngredients('abc');
      expect(await notifier.deleteUserIngredient('i-1'), isTrue);

      expect(
        container
            .read(ingredientAutocompleteProvider)
            .suggestions
            .map((s) => s.id),
        ['i-2'],
      );
      verify(() => mockRepo.deleteUserIngredient('i-1')).called(1);
    });

    test('a failed delete returns false and keeps the suggestion', () async {
      when(
        () => mockRepo.search(any(), userId: any(named: 'userId')),
      ).thenAnswer(
        (_) async => const [
          IngredientSearchResult(
            id: 'i-1',
            name: 'A',
            matchedName: 'A',
            isOwn: true,
          ),
        ],
      );
      when(
        () => mockRepo.deleteUserIngredient('i-1'),
      ).thenThrow(Exception('boom'));

      final container = makeContainer();
      final notifier = container.read(ingredientAutocompleteProvider.notifier);
      await notifier.searchIngredients('abc');

      expect(await notifier.deleteUserIngredient('i-1'), isFalse);
      expect(
        container.read(ingredientAutocompleteProvider).suggestions,
        hasLength(1),
      );
    });
  });

  group('IngredientAutocompleteState.copyWith', () {
    test('preserves searchError when copying with only suggestions', () {
      const state = IngredientAutocompleteState(searchError: 'prev');
      final next = state.copyWith(suggestions: const []);
      expect(next.searchError, equals('prev'));
    });

    test('clearSearchError: true wipes the error', () {
      const state = IngredientAutocompleteState(searchError: 'prev');
      final next = state.copyWith(clearSearchError: true);
      expect(next.searchError, isNull);
    });
  });

  group('successful search after error', () {
    test('clears a prior searchError on the next successful query', () async {
      when(
        () => mockRepo.search(any(), userId: any(named: 'userId')),
      ).thenAnswer(
        (_) async => const [
          IngredientSearchResult(
            id: 'i-1',
            name: 'Zwiebel',
            matchedName: 'Zwiebel',
            isOwn: false,
          ),
        ],
      );

      final container = makeContainer();
      // Simulate a prior error.
      container.read(ingredientAutocompleteProvider.notifier).state =
          const IngredientAutocompleteState(searchError: 'old failure');

      await container
          .read(ingredientAutocompleteProvider.notifier)
          .searchIngredients('Zwi');

      expect(
        container.read(ingredientAutocompleteProvider).searchError,
        isNull,
      );
    });
  });
}
