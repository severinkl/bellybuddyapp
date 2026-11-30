import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';

import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockIngredientRepository mockRepo;

  setUp(() {
    mockRepo = MockIngredientRepository();
  });

  group('AlternativesGenerationNotifier (W7)', () {
    late MockMealMediaRepository media;

    setUp(() {
      media = MockMealMediaRepository();
      when(
        () => mockRepo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => const []);
    });

    ProviderContainer container({String? userId = testUserId}) =>
        createContainer(
          overrides: [
            ingredientRepositoryProvider.overrideWithValue(mockRepo),
            mealMediaRepositoryProvider.overrideWithValue(media),
            currentUserIdProvider.overrideWithValue(userId),
          ],
        );

    test('unknown → running while the server looks → done once the list '
        'is loaded after it', () async {
      final look = Completer<int>();
      when(() => media.refreshSuggestions()).thenAnswer((_) => look.future);
      final c = container();
      final notifier = c.read(alternativesGenerationProvider.notifier);
      expect(
        c.read(alternativesGenerationProvider),
        AlternativesGeneration.unknown,
      );

      final run = notifier.run();
      expect(
        c.read(alternativesGenerationProvider),
        AlternativesGeneration.running,
      );
      look.complete(0);
      await run;
      expect(
        c.read(alternativesGenerationProvider),
        AlternativesGeneration.done,
      );
      verify(() => mockRepo.fetchSuggestionGroups(testUserId)).called(1);
    });

    test('the look done but the reload failed: failed, not done (what '
        'shows may not be what there is)', () async {
      when(() => media.refreshSuggestions()).thenAnswer((_) async => 1);
      when(
        () => mockRepo.fetchSuggestionGroups(any()),
      ).thenThrow(Exception('offline'));
      final c = container();
      await c.read(alternativesGenerationProvider.notifier).run();
      expect(
        c.read(alternativesGenerationProvider),
        AlternativesGeneration.failed,
      );
    });

    test('a failed look: failed, no load', () async {
      when(() => media.refreshSuggestions()).thenThrow(Exception('offline'));
      final c = container();
      await c.read(alternativesGenerationProvider.notifier).run();
      expect(
        c.read(alternativesGenerationProvider),
        AlternativesGeneration.failed,
      );
      verifyNever(() => mockRepo.fetchSuggestionGroups(any()));
    });

    test(
      'two looks at once (two meals): running until both are done',
      () async {
        final first = Completer<int>();
        final second = Completer<int>();
        final looks = [first, second];
        when(
          () => media.refreshSuggestions(),
        ).thenAnswer((_) => looks.removeAt(0).future);
        final c = container();
        final notifier = c.read(alternativesGenerationProvider.notifier);
        final a = notifier.run();
        final b = notifier.run();
        first.complete(1);
        await a;
        expect(
          c.read(alternativesGenerationProvider),
          AlternativesGeneration.running,
        );
        second.complete(0);
        await b;
        expect(
          c.read(alternativesGenerationProvider),
          AlternativesGeneration.done,
        );
      },
    );

    test(
      'ensureChecked asks once per session; known states ask nothing',
      () async {
        when(() => media.refreshSuggestions()).thenAnswer((_) async => 0);
        final c = container();
        final notifier = c.read(alternativesGenerationProvider.notifier);
        notifier.ensureChecked();
        await pumpEventQueue();
        notifier.ensureChecked();
        await pumpEventQueue();
        verify(() => media.refreshSuggestions()).called(1);
      },
    );

    test('signed out: nothing is asked', () async {
      final c = container(userId: null);
      await c.read(alternativesGenerationProvider.notifier).run();
      expect(
        c.read(alternativesGenerationProvider),
        AlternativesGeneration.unknown,
      );
      verifyNever(() => media.refreshSuggestions());
    });
  });
}
