import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/meal_prefill.dart';
import 'package:belly_buddy/models/product.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/diary_provider.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/utils/meal_helpers.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/outbox_fakes.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockMealMediaRepository mockMealMediaRepo;
  late MockIngredientRepository mockIngredientRepo;
  late MockEntryRepository mockEntryRepo;

  setUp(() {
    mockMealMediaRepo = MockMealMediaRepository();
    mockIngredientRepo = MockIngredientRepository();
    mockEntryRepo = MockEntryRepository();
    registerFallbackValue(testMealEntry());
    registerFallbackValue(Uint8List(0));
  });

  ProviderContainer makeContainer({String? userId = testUserId}) =>
      createContainer(
        overrides: [
          mealMediaRepositoryProvider.overrideWithValue(mockMealMediaRepo),
          ingredientRepositoryProvider.overrideWithValue(mockIngredientRepo),
          entryRepositoryProvider.overrideWithValue(mockEntryRepo),
          currentUserIdProvider.overrideWithValue(userId),
        ],
      );

  group('MealTrackerNotifier.prefillFromRecipe', () {
    const prefill = MealPrefill(
      title: 'Porridge',
      ingredients: ['Hafer', 'Banane'],
      imageUrl: 'https://example.com/p.jpg',
    );

    test('takes title, ingredients and image of the prefill', () {
      final container = makeContainer();
      container.read(mealTrackerProvider.notifier).prefillFromRecipe(prefill);
      final state = container.read(mealTrackerProvider);
      expect(state.title, 'Porridge');
      expect(state.ingredients, ['Hafer', 'Banane']);
      expect(state.imageUrl, 'https://example.com/p.jpg');
    });

    test('matchesRecipe holds until the meal is changed', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..prefillFromRecipe(prefill);
      expect(
        container.read(mealTrackerProvider).matchesRecipe(prefill),
        isTrue,
      );
      notifier.addIngredient('Zimt');
      expect(
        container.read(mealTrackerProvider).matchesRecipe(prefill),
        isFalse,
      );
    });

    test('a note typed on the prefill no longer matches it', () {
      final container = makeContainer();
      container.read(mealTrackerProvider.notifier)
        ..prefillFromRecipe(prefill)
        ..setNotes('Mit Hafermilch');
      expect(
        container.read(mealTrackerProvider).matchesRecipe(prefill),
        isFalse,
      );
    });
  });

  group('MealTrackerNotifier.setTitle', () {
    test('updates title in state', () {
      final container = makeContainer();
      container.read(mealTrackerProvider.notifier).setTitle('Pizza');
      expect(container.read(mealTrackerProvider).title, equals('Pizza'));
    });
  });

  group('MealTrackerNotifier.setNotes', () {
    test('updates notes in state', () {
      final container = makeContainer();
      container.read(mealTrackerProvider.notifier).setNotes('Notiz');
      expect(container.read(mealTrackerProvider).notes, equals('Notiz'));
    });
  });

  group('MealTrackerNotifier.setTrackedAt', () {
    test('updates trackedAt in state', () {
      final container = makeContainer();
      final dt = DateTime(2026, 1, 1, 10, 0);
      container.read(mealTrackerProvider.notifier).setTrackedAt(dt);
      expect(container.read(mealTrackerProvider).trackedAt, equals(dt));
    });
  });

  group('MealTrackerNotifier.analyzeImage', () {
    test(
      'sets isAnalyzing, calls repo, then updates title and ingredients',
      () async {
        final bytes = Uint8List.fromList([1, 2, 3]);
        when(() => mockMealMediaRepo.analyzeMealImage(any(), any())).thenAnswer(
          (_) async => {
            'title': 'Analysiertes Gericht',
            'ingredients': ['Tomate', 'Käse'],
          },
        );

        final container = makeContainer();
        await container
            .read(mealTrackerProvider.notifier)
            .analyzeImage(bytes, 'photo.jpg');

        final state = container.read(mealTrackerProvider);
        expect(state.title, equals('Analysiertes Gericht'));
        expect(state.ingredients, containsAll(['Tomate', 'Käse']));
        expect(state.isAnalyzing, isFalse);
      },
    );

    test('typed title and ingredients survive, photo ones are added', () async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      when(() => mockMealMediaRepo.analyzeMealImage(any(), any())).thenAnswer(
        (_) async => {
          'title': 'Analysiertes Gericht',
          'ingredients': ['tomate', 'Basilikum'],
        },
      );

      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.setTitle('Mein Mittag');
      notifier.addIngredient('Tomate');
      notifier.addIngredient('Käse');
      await notifier.analyzeImage(bytes, 'photo.jpg');

      final state = container.read(mealTrackerProvider);
      expect(state.title, 'Mein Mittag');
      expect(state.ingredients, ['Tomate', 'Käse', 'Basilikum']);
      expect(state.analysisNotice, 'Ich hab 1 Zutat vom Foto ergänzt.');

      notifier.consumeAnalysisNotice();
      expect(container.read(mealTrackerProvider).analysisNotice, isNull);
    });

    test('notice uses the plural for several added ingredients', () async {
      when(() => mockMealMediaRepo.analyzeMealImage(any(), any())).thenAnswer(
        (_) async => {
          'ingredients': ['Ei', 'Brot'],
        },
      );
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.addIngredient('Butter');
      await notifier.analyzeImage(Uint8List(1), 'photo.jpg');

      expect(
        container.read(mealTrackerProvider).analysisNotice,
        'Ich hab 2 Zutaten vom Foto ergänzt.',
      );
    });

    test('no notice when nothing was typed or nothing is new', () async {
      when(() => mockMealMediaRepo.analyzeMealImage(any(), any())).thenAnswer(
        (_) async => {
          'ingredients': ['Ei'],
        },
      );
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(Uint8List(1), 'photo.jpg');
      expect(container.read(mealTrackerProvider).analysisNotice, isNull);

      await notifier.analyzeImage(Uint8List(1), 'photo.jpg');
      expect(container.read(mealTrackerProvider).analysisNotice, isNull);
    });

    test('clearing the photo keeps a typed title', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.setTitle('Mein Mittag');
      notifier.setImage(Uint8List(1), 'photo.jpg');
      notifier.clearImage();

      final state = container.read(mealTrackerProvider);
      expect(state.title, 'Mein Mittag');
      expect(state.imageBytes, isNull);
    });

    test('removing a photo gives the next photo its own title', () async {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      when(() => mockMealMediaRepo.analyzeMealImage(any(), any())).thenAnswer(
        (_) async => {
          'title': 'Pizza',
          'ingredients': ['Teig', 'Käse'],
        },
      );
      notifier.setImage(Uint8List(1), 'pizza.jpg');
      await notifier.analyzeImage(Uint8List(1), 'pizza.jpg');
      expect(container.read(mealTrackerProvider).title, 'Pizza');

      notifier.clearImage();
      final cleared = container.read(mealTrackerProvider);
      expect(cleared.title, kDefaultMealTitle);
      // The photo's ingredients stay; only the title is the photo's.
      expect(cleared.ingredients, ['Teig', 'Käse']);

      when(() => mockMealMediaRepo.analyzeMealImage(any(), any())).thenAnswer(
        (_) async => {
          'title': 'Salat',
          'ingredients': ['Gurke'],
        },
      );
      notifier.setImage(Uint8List(2), 'salat.jpg');
      await notifier.analyzeImage(Uint8List(2), 'salat.jpg');
      expect(container.read(mealTrackerProvider).title, 'Salat');
    });

    test('replacing a photo gives the new photo its own title', () async {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      when(
        () => mockMealMediaRepo.analyzeMealImage(any(), any()),
      ).thenAnswer((_) async => {'title': 'Pizza'});
      notifier.setImage(Uint8List(1), 'pizza.jpg');
      await notifier.analyzeImage(Uint8List(1), 'pizza.jpg');

      when(
        () => mockMealMediaRepo.analyzeMealImage(any(), any()),
      ).thenAnswer((_) async => {'title': 'Salat'});
      notifier.setImage(Uint8List(2), 'salat.jpg');
      expect(container.read(mealTrackerProvider).title, kDefaultMealTitle);
      await notifier.analyzeImage(Uint8List(2), 'salat.jpg');
      expect(container.read(mealTrackerProvider).title, 'Salat');
    });

    test('a title typed over the photo title survives removal', () async {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      when(
        () => mockMealMediaRepo.analyzeMealImage(any(), any()),
      ).thenAnswer((_) async => {'title': 'Pizza'});
      notifier.setImage(Uint8List(1), 'pizza.jpg');
      await notifier.analyzeImage(Uint8List(1), 'pizza.jpg');
      notifier.setTitle('Pizza vom Italiener');

      notifier.clearImage();
      expect(container.read(mealTrackerProvider).title, 'Pizza vom Italiener');
    });

    test('a failed analysis is kept as the outcome, not thrown', () async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      when(
        () => mockMealMediaRepo.analyzeMealImage(any(), any()),
      ).thenThrow(Exception('analyze failed'));

      final container = makeContainer();

      await container
          .read(mealTrackerProvider.notifier)
          .analyzeImage(bytes, 'photo.jpg');

      final state = container.read(mealTrackerProvider);
      expect(state.isAnalyzing, isFalse);
      expect(state.analysisOutcome, AnalysisOutcome.failed);
    });
  });

  group('mealBuddyLine', () {
    test('a trimmed line of 1 to 90 characters, else null', () {
      expect(mealBuddyLine('  Lecker!  '), 'Lecker!');
      expect(mealBuddyLine(''), isNull);
      expect(mealBuddyLine('   '), isNull);
      expect(mealBuddyLine(42), isNull);
      expect(mealBuddyLine(null), isNull);
      expect(mealBuddyLine('a' * 91), isNull);
      expect(mealBuddyLine('a' * 90), 'a' * 90);
    });

    test('counts code points as core does: an emoji is one', () {
      final line = '${'a' * 89}😋';
      expect(line.length, 91);
      expect(mealBuddyLine(line), line);
      expect(mealBuddyLine('${'a' * 90}😋'), isNull);
    });
  });

  group("MealTrackerNotifier: the analysis' Buddy line", () {
    final bytes = Uint8List.fromList([1, 2, 3]);

    void answer(Map<String, dynamic> result) => when(
      () => mockMealMediaRepo.analyzeMealImage(any(), any()),
    ).thenAnswer((_) async => result);

    const withLine = {
      'title': 'Pizza',
      'ingredients': ['Teig', 'Käse'],
      'buddyLine': 'Pizza! Ich hab extra Platz gelassen.',
    };

    test('an analysis with a line sets it; title and ingredient edits keep '
        'it', () async {
      answer(withLine);
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(bytes, 'photo.jpg');
      expect(
        container.read(mealTrackerProvider).buddyLine,
        'Pizza! Ich hab extra Platz gelassen.',
      );

      notifier
        ..setTitle('Margherita')
        ..addIngredient('Basilikum')
        ..removeIngredient('Teig');
      expect(
        container.read(mealTrackerProvider).buddyLine,
        'Pizza! Ich hab extra Platz gelassen.',
      );
    });

    test('removing the photo drops it', () async {
      answer(withLine);
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(bytes, 'photo.jpg');
      notifier.clearImage();
      expect(container.read(mealTrackerProvider).buddyLine, isNull);
    });

    test('a second photo whose analysis has none: null', () async {
      answer(withLine);
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(bytes, 'photo.jpg');
      answer({
        'title': 'Salat',
        'ingredients': ['Gurke'],
      });
      notifier.setImage(bytes, 'second.jpg');
      expect(container.read(mealTrackerProvider).buddyLine, isNull);
      await notifier.analyzeImage(bytes, 'second.jpg');
      expect(container.read(mealTrackerProvider).buddyLine, isNull);
    });

    test('a failed analysis: null', () async {
      answer(withLine);
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(bytes, 'photo.jpg');
      when(
        () => mockMealMediaRepo.analyzeMealImage(any(), any()),
      ).thenThrow(Exception('analyze failed'));
      await notifier.analyzeImage(bytes, 'photo.jpg');
      expect(container.read(mealTrackerProvider).buddyLine, isNull);
    });

    test('a recipe put in the form (its photo goes) drops it', () async {
      answer(withLine);
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(bytes, 'photo.jpg');
      notifier.prefillFromRecipe(
        const MealPrefill(title: 'Suppe', ingredients: ['Karotte']),
      );
      expect(container.read(mealTrackerProvider).buddyLine, isNull);
    });

    test('a recipe put in the form while the photo is analysed drops the '
        'analysis', () async {
      final answer = Completer<Map<String, dynamic>>();
      when(
        () => mockMealMediaRepo.analyzeMealImage(any(), any()),
      ).thenAnswer((_) => answer.future);
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      final analysing = notifier.analyzeImage(bytes, 'photo.jpg');
      notifier.prefillFromRecipe(
        const MealPrefill(title: 'Suppe', ingredients: ['Karotte']),
      );
      expect(container.read(mealTrackerProvider).isAnalyzing, isFalse);
      answer.complete(withLine);
      await analysing;
      final state = container.read(mealTrackerProvider);
      expect(state.buddyLine, isNull);
      expect(state.title, 'Suppe');
      expect(state.ingredients, ['Karotte']);
    });

    test('reset drops it', () async {
      answer(withLine);
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(bytes, 'photo.jpg');
      notifier.reset();
      expect(container.read(mealTrackerProvider).buddyLine, isNull);
    });
  });

  group('MealTrackerNotifier.addIngredient', () {
    test('adds ingredient to state.ingredients', () {
      final container = makeContainer();
      container.read(mealTrackerProvider.notifier).addIngredient('Tomate');

      expect(
        container.read(mealTrackerProvider).ingredients,
        contains('Tomate'),
      );
    });

    test('skips duplicate ingredients', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.addIngredient('Tomate');
      notifier.addIngredient('Tomate');

      expect(
        container
            .read(mealTrackerProvider)
            .ingredients
            .where((i) => i == 'Tomate'),
        hasLength(1),
      );
    });

    test('delegates DB write to the shared autocomplete provider', () {
      when(
        () =>
            mockIngredientRepo.insertIfNew(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      container.read(mealTrackerProvider.notifier).addIngredient('Tomate');

      verify(
        () => mockIngredientRepo.insertIfNew('Tomate', userId: testUserId),
      ).called(1);
    });
  });

  group('edit mode', () {
    final existing = MealEntry(
      id: 'meal-42',
      trackedAt: DateTime(2026, 4, 10, 12, 30),
      title: 'Pasta Bolognese',
      ingredients: const ['Nudeln', 'Tomatensoße', 'Hackfleisch'],
      imageUrl: 'https://cdn.example/old.jpg',
      notes: 'Mit extra Parmesan',
    );

    ProviderContainer makeEditContainer({
      FakeEntryRepository? entries,
      FakeMealMediaRepository? media,
      FakeIngredientRepository? ingredients,
    }) {
      return createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(
            entries ?? FakeEntryRepository(),
          ),
          mealMediaRepositoryProvider.overrideWithValue(
            media ?? FakeMealMediaRepository(),
          ),
          ingredientRepositoryProvider.overrideWithValue(
            ingredients ?? FakeIngredientRepository(),
          ),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );
    }

    test('seed(meal) copies all fields into state', () {
      final container = makeEditContainer();
      addTearDown(container.dispose);

      container.read(mealTrackerProvider.notifier).seed(existing);
      final s = container.read(mealTrackerProvider);

      expect(s.seed, existing);
      expect(s.title, 'Pasta Bolognese');
      expect(s.ingredients, ['Nudeln', 'Tomatensoße', 'Hackfleisch']);
      expect(s.imageUrl, 'https://cdn.example/old.jpg');
      expect(s.notes, 'Mit extra Parmesan');
      expect(s.trackedAt, DateTime(2026, 4, 10, 12, 30));
      expect(s.isDirty, isFalse);
    });

    test('isDirty flips to true after any seeded field changes', () {
      final container = makeEditContainer();
      addTearDown(container.dispose);

      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.seed(existing);
      expect(container.read(mealTrackerProvider).isDirty, isFalse);

      notifier.setTitle('Pasta Carbonara');
      expect(container.read(mealTrackerProvider).isDirty, isTrue);
    });

    test(
      'isDirty stays false if user toggles a field back to the seed value',
      () {
        final container = makeEditContainer();
        addTearDown(container.dispose);

        final notifier = container.read(mealTrackerProvider.notifier);
        notifier.seed(existing);
        notifier.setTitle('Etwas Anderes');
        notifier.setTitle('Pasta Bolognese');

        expect(container.read(mealTrackerProvider).isDirty, isFalse);
      },
    );

    test(
      'save in edit mode calls updateMeal with seed.id and current form state',
      () async {
        final fakeEntries = FakeEntryRepository();
        final container = makeEditContainer(entries: fakeEntries);
        addTearDown(container.dispose);

        final notifier = container.read(mealTrackerProvider.notifier);
        notifier.seed(existing);
        notifier.setTitle('Pasta Carbonara');
        notifier.addIngredient('Speck');

        await notifier.save();

        expect(fakeEntries.updatedMeals, hasLength(1));
        final saved = fakeEntries.updatedMeals.single;
        expect(saved.id, 'meal-42');
        expect(saved.title, 'Pasta Carbonara');
        expect(saved.ingredients, contains('Speck'));
        expect(
          saved.imageUrl,
          'https://cdn.example/old.jpg',
          reason: 'no new bytes picked → keep seed imageUrl',
        );
        expect(
          fakeEntries.addedMeals,
          isEmpty,
          reason: 'edit mode must not call addMeal',
        );
      },
    );

    test('save in edit mode uploads new bytes and uses the new URL', () async {
      final fakeEntries = FakeEntryRepository();
      final fakeMedia = FakeMealMediaRepository(
        uploadResult: 'https://cdn.example/new.jpg',
      );
      final container = makeEditContainer(
        entries: fakeEntries,
        media: fakeMedia,
      );
      addTearDown(container.dispose);

      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.seed(existing);
      notifier.setImage(Uint8List.fromList([1, 2, 3]), 'new.jpg');

      await notifier.save();

      final saved = fakeEntries.updatedMeals.single;
      expect(saved.imageUrl, 'https://cdn.example/new.jpg');
    });

    test(
      'save in edit mode invalidates both the old and new diary dates when the day changes',
      () async {
        // The original day shows the meal (the fake answers every day so).
        final entries = FakeEntryRepository()
          ..seedResult(testEntryQueryResult(meals: [existing]));
        final container = makeEditContainer(entries: entries);
        addTearDown(container.dispose);

        final originalDay = DateTime(2026, 4, 10);
        final newDay = DateTime(2026, 4, 15);

        // Eagerly read both providers so they materialize; count listener fires
        // to detect invalidation (an invalidate causes a refetch, which fires
        // the listener with a new AsyncValue).
        var originalFires = 0;
        var newDayFires = 0;
        container.listen<AsyncValue<List<DiaryEntry>>>(
          diaryEntriesProvider(originalDay),
          (_, _) => originalFires++,
          fireImmediately: true,
        );
        container.listen<AsyncValue<List<DiaryEntry>>>(
          diaryEntriesProvider(newDay),
          (_, _) => newDayFires++,
          fireImmediately: true,
        );
        // Wait for the initial async resolution to flush through both.
        await container.read(diaryEntriesProvider(originalDay).future);
        await container.read(diaryEntriesProvider(newDay).future);
        final beforeOriginal = originalFires;
        final beforeNewDay = newDayFires;

        final notifier = container.read(mealTrackerProvider.notifier);
        notifier.seed(existing);
        notifier.setTrackedAt(DateTime(2026, 4, 15, 9, 0));

        await notifier.save();

        // Give Riverpod a tick to propagate the invalidation.
        await container.read(diaryEntriesProvider(originalDay).future);
        await container.read(diaryEntriesProvider(newDay).future);

        expect(
          originalFires,
          greaterThan(beforeOriginal),
          reason: 'old day invalidated',
        );
        expect(
          newDayFires,
          greaterThan(beforeNewDay),
          reason: 'new day invalidated',
        );
      },
    );

    test('isDirty ignores ingredient reorder (set semantics)', () {
      final container = makeEditContainer();
      addTearDown(container.dispose);

      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.seed(existing); // ['Nudeln', 'Tomatensoße', 'Hackfleisch']
      // Remove then re-add in a different order.
      notifier.removeIngredient('Nudeln');
      notifier.addIngredient('Nudeln');
      expect(
        container.read(mealTrackerProvider).isDirty,
        isFalse,
        reason: 'same ingredients in a different order must not flag dirty',
      );
    });

    test(
      'save in create mode still calls addMeal (regression check)',
      () async {
        final fakeEntries = FakeEntryRepository();
        final container = makeEditContainer(entries: fakeEntries);
        addTearDown(container.dispose);

        final notifier = container.read(mealTrackerProvider.notifier);
        notifier.addIngredient('Brot');
        await notifier.save();

        expect(fakeEntries.addedMeals, hasLength(1));
        expect(fakeEntries.updatedMeals, isEmpty);
      },
    );
  });

  group('MealTrackerNotifier.save', () {
    test('with image: uploads image then creates entry', () async {
      final bytes = Uint8List.fromList([1, 2, 3]);

      when(
        () => mockMealMediaRepo.uploadMealImage(
          userId: any(named: 'userId'),
          fileBytes: any(named: 'fileBytes'),
          extension: any(named: 'extension'),
        ),
      ).thenAnswer((_) async => 'https://example.com/image.jpg');

      when(
        () => mockEntryRepo.insertEntry(
          any(),
          any(),
          userId: any(named: 'userId'),
        ),
      ).thenAnswer((_) async {});

      when(
        () => mockMealMediaRepo.refreshSuggestions(),
      ).thenAnswer((_) async => 0);
      when(
        () => mockIngredientRepo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => []);

      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.setImage(bytes, 'photo.jpg');

      await notifier.save();

      verify(
        () => mockMealMediaRepo.uploadMealImage(
          userId: testUserId,
          fileBytes: bytes,
          extension: 'jpg',
        ),
      ).called(1);
      verify(
        () => mockEntryRepo.insertEntry(any(), any(), userId: testUserId),
      ).called(1);

      expect(container.read(mealTrackerProvider).showSuccess, isTrue);
      expect(container.read(mealTrackerProvider).isSaving, isFalse);
    });

    test('without image: skips upload, creates entry', () async {
      when(
        () => mockEntryRepo.insertEntry(
          any(),
          any(),
          userId: any(named: 'userId'),
        ),
      ).thenAnswer((_) async {});

      when(
        () => mockMealMediaRepo.refreshSuggestions(),
      ).thenAnswer((_) async => 0);
      when(
        () => mockIngredientRepo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => []);

      final container = makeContainer();
      await container.read(mealTrackerProvider.notifier).save();

      verifyNever(
        () => mockMealMediaRepo.uploadMealImage(
          userId: any(named: 'userId'),
          fileBytes: any(named: 'fileBytes'),
          extension: any(named: 'extension'),
        ),
      );
      verify(
        () => mockEntryRepo.insertEntry(any(), any(), userId: testUserId),
      ).called(1);
    });

    void stubInsert() => when(
      () =>
          mockEntryRepo.insertEntry(any(), any(), userId: any(named: 'userId')),
    ).thenAnswer((_) async {});

    test('save: refreshSuggestions is called once, then fetchSuggestions once '
        'it completes', () async {
      stubInsert();
      final refresh = Completer<int>();
      when(
        () => mockMealMediaRepo.refreshSuggestions(),
      ).thenAnswer((_) => refresh.future);
      when(
        () => mockIngredientRepo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => []);

      final container = makeContainer();
      await container.read(mealTrackerProvider.notifier).save();

      // The success screen does not wait for the refresh.
      expect(container.read(mealTrackerProvider).showSuccess, isTrue);
      verify(() => mockMealMediaRepo.refreshSuggestions()).called(1);
      verifyNever(() => mockIngredientRepo.fetchSuggestionGroups(any()));

      refresh.complete(0);
      await pumpEventQueue();

      verify(
        () => mockIngredientRepo.fetchSuggestionGroups(testUserId),
      ).called(1);
    });

    test('the suggestions are rebuilt during the refresh (sign-out): the '
        'refetch goes to the new notifier', () async {
      stubInsert();
      final refresh = Completer<int>();
      when(
        () => mockMealMediaRepo.refreshSuggestions(),
      ).thenAnswer((_) => refresh.future);
      when(
        () => mockIngredientRepo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => []);

      final container = makeContainer();
      container.read(ingredientSuggestionProvider);
      await container.read(mealTrackerProvider.notifier).save();
      container.invalidate(ingredientSuggestionProvider);

      refresh.complete(0);
      await pumpEventQueue();

      verify(
        () => mockIngredientRepo.fetchSuggestionGroups(testUserId),
      ).called(1);
      expect(container.read(ingredientSuggestionProvider).value, isEmpty);
    });

    test(
      'refreshSuggestions throws: logged, the success state is set, no fetch',
      () async {
        stubInsert();
        when(
          () => mockMealMediaRepo.refreshSuggestions(),
        ).thenAnswer((_) async => throw Exception('offline'));

        final container = makeContainer();
        await container.read(mealTrackerProvider.notifier).save();
        await pumpEventQueue();

        final state = container.read(mealTrackerProvider);
        expect(state.showSuccess, isTrue);
        expect(state.isSaving, isFalse);
        verify(() => mockMealMediaRepo.refreshSuggestions()).called(1);
        verifyNever(() => mockIngredientRepo.fetchSuggestionGroups(any()));
      },
    );

    test('create mode stores savedMealId; edit mode does not', () async {
      stubInsert();
      when(
        () => mockMealMediaRepo.refreshSuggestions(),
      ).thenAnswer((_) async => 0);
      when(
        () => mockIngredientRepo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => []);

      final created = makeContainer();
      await created.read(mealTrackerProvider.notifier).save();
      final inserted = verify(
        () => mockEntryRepo.insertEntry(
          captureAny(),
          captureAny(),
          userId: testUserId,
        ),
      ).captured.whereType<Map<String, dynamic>>().single;
      expect(created.read(mealTrackerProvider).savedMealId, inserted['id']);

      final edited = createContainer(
        overrides: [
          entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
          mealMediaRepositoryProvider.overrideWithValue(
            FakeMealMediaRepository(),
          ),
          ingredientRepositoryProvider.overrideWithValue(
            FakeIngredientRepository(),
          ),
          currentUserIdProvider.overrideWithValue(testUserId),
        ],
      );
      final notifier = edited.read(mealTrackerProvider.notifier)
        ..seed(testMealEntry(id: 'meal-42'));
      await notifier.save();
      expect(edited.read(mealTrackerProvider).savedMealId, isNull);
    });
  });

  group('MealTrackerState.hasUnsavedChanges', () {
    test('a fresh new meal has nothing to lose', () {
      expect(MealTrackerState().hasUnsavedChanges, isFalse);
    });

    test('a new meal with an ingredient, title or photo has a draft', () {
      expect(
        MealTrackerState(ingredients: const ['Reis']).hasUnsavedChanges,
        isTrue,
      );
      expect(MealTrackerState(title: 'Bowl').hasUnsavedChanges, isTrue);
      expect(
        MealTrackerState(imageBytes: Uint8List(1)).hasUnsavedChanges,
        isTrue,
      );
    });

    test('a saved meal has nothing to lose', () {
      expect(
        MealTrackerState(
          ingredients: const ['Reis'],
          showSuccess: true,
        ).hasUnsavedChanges,
        isFalse,
      );
    });

    test('in edit mode it follows isDirty', () {
      final meal = MealEntry(
        id: 'm',
        trackedAt: DateTime(2026, 4, 10),
        title: 'Pasta',
        ingredients: const ['Nudeln'],
      );
      final seeded = MealTrackerState(
        seed: meal,
        title: meal.title,
        ingredients: meal.ingredients,
        trackedAt: meal.trackedAt,
      );
      expect(seeded.hasUnsavedChanges, isFalse);
      expect(
        seeded.copyWith(ingredients: ['Nudeln', 'Speck']).hasUnsavedChanges,
        isTrue,
      );
    });
  });

  group('MealTrackerNotifier.applyProduct', () {
    ProductPrefill product(
      List<ProductIngredient> ingredients, {
      String title = 'Haferflocken Zart',
    }) => ProductPrefill(
      barcode: '4000000000000',
      title: title,
      ingredients: ingredients,
    );

    setUp(() {
      when(
        () =>
            mockIngredientRepo.insertIfNew(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});
    });

    test(
      'empty tracker: title becomes the product name, ingredients in order',
      () {
        final container = makeContainer();
        container
            .read(mealTrackerProvider.notifier)
            .applyProduct(
              product(const [
                ProductIngredient(name: 'Hafer'),
                ProductIngredient(name: 'Wasser', ingredientId: 'i-2'),
              ]),
            );
        final state = container.read(mealTrackerProvider);
        expect(state.title, 'Haferflocken Zart');
        expect(state.ingredients, ['Hafer', 'Wasser']);
      },
    );

    test(
      'own title kept; ingredients appended without case-insensitive duplicates',
      () {
        final container = makeContainer();
        final notifier = container.read(mealTrackerProvider.notifier)
          ..setTitle('Mein Frühstück')
          ..addIngredient('hafer');
        notifier.applyProduct(
          product(const [
            ProductIngredient(name: 'Hafer'),
            ProductIngredient(name: 'Wasser'),
            ProductIngredient(name: ' wasser '),
            ProductIngredient(name: '  '),
          ]),
        );
        final state = container.read(mealTrackerProvider);
        expect(state.title, 'Mein Frühstück');
        expect(state.ingredients, ['hafer', 'Wasser']);
      },
    );

    test('photo bytes, imageUrl, trackedAt and notes are untouched', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..setImage(Uint8List.fromList([1, 2, 3]), 'a.jpg')
        ..setNotes('Notiz')
        ..setTrackedAt(DateTime(2026, 5, 1, 8, 0));
      notifier.applyProduct(product(const [ProductIngredient(name: 'Hafer')]));
      final state = container.read(mealTrackerProvider);
      expect(state.imageBytes, Uint8List.fromList([1, 2, 3]));
      expect(state.imageFileName, 'a.jpg');
      expect(state.notes, 'Notiz');
      expect(state.trackedAt, DateTime(2026, 5, 1, 8, 0));

      final seeded = makeContainer();
      final n2 = seeded.read(mealTrackerProvider.notifier)
        ..seed(testMealEntry(imageUrl: 'https://example.com/x.jpg'));
      n2.applyProduct(product(const [ProductIngredient(name: 'Hafer')]));
      expect(
        seeded.read(mealTrackerProvider).imageUrl,
        'https://example.com/x.jpg',
      );
    });

    test(
      'names without ingredientId go through the autocomplete provider; names with an id do not',
      () {
        final container = makeContainer();
        container
            .read(mealTrackerProvider.notifier)
            .applyProduct(
              product(const [
                ProductIngredient(name: 'Hafer'),
                ProductIngredient(name: 'Wasser', ingredientId: 'i-2'),
              ]),
            );
        verify(
          () => mockIngredientRepo.insertIfNew('Hafer', userId: testUserId),
        ).called(1);
        verifyNever(
          () => mockIngredientRepo.insertIfNew(
            'Wasser',
            userId: any(named: 'userId'),
          ),
        );
      },
    );

    test('a product without ingredients only sets the title', () {
      final container = makeContainer();
      container
          .read(mealTrackerProvider.notifier)
          .applyProduct(product(const []));
      final state = container.read(mealTrackerProvider);
      expect(state.title, 'Haferflocken Zart');
      expect(state.ingredients, isEmpty);
    });

    test('edit mode: applying makes the state dirty', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..seed(testMealEntry(ingredients: ['Reis']));
      expect(container.read(mealTrackerProvider).isDirty, isFalse);
      notifier.applyProduct(product(const [ProductIngredient(name: 'Hafer')]));
      expect(container.read(mealTrackerProvider).isDirty, isTrue);
    });
  });

  group('MealTrackerNotifier product source and label', () {
    ProductPrefill product(
      List<ProductIngredient> ingredients, {
      ProductIngredientSource source = ProductIngredientSource.similar,
      String barcode = '4000000000000',
    }) => ProductPrefill(
      barcode: barcode,
      title: 'Zimt Milchreis',
      ingredients: ingredients,
      source: source,
    );

    setUp(() {
      when(
        () =>
            mockIngredientRepo.insertIfNew(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) async {});
    });

    test('similar and none are estimated; off and photo are not', () {
      for (final (source, estimated) in [
        (ProductIngredientSource.similar, true),
        (ProductIngredientSource.none, true),
        (ProductIngredientSource.off, false),
        (ProductIngredientSource.photo, false),
      ]) {
        final container = makeContainer();
        container
            .read(mealTrackerProvider.notifier)
            .applyProduct(
              product(const [ProductIngredient(name: 'Milch')], source: source),
            );
        final p = container.read(mealTrackerProvider).product!;
        expect(p.estimated, estimated, reason: '$source');
        expect(p.barcode, '4000000000000');
        expect(p.source, source);
        expect(p.keys, {'milch'});
      }
    });

    test('the product owns only what it added', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..addIngredient('milch');
      notifier.applyProduct(
        product(const [
          ProductIngredient(name: 'Milch'),
          ProductIngredient(name: 'Reis'),
        ]),
      );
      expect(container.read(mealTrackerProvider).product!.keys, {'reis'});
    });

    test('applyLabel replaces the product ingredients, keeps user-added', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..addIngredient('Banane');
      notifier.applyProduct(
        product(const [
          ProductIngredient(name: 'Milch'),
          ProductIngredient(name: 'Reis'),
        ]),
      );
      notifier.addIngredient('Honig');

      notifier.applyLabel(const [
        ProductIngredient(name: 'reis', ingredientId: 'i-1'),
        ProductIngredient(name: 'Zimt'),
        ProductIngredient(name: 'banane'),
      ]);

      final state = container.read(mealTrackerProvider);
      expect(state.ingredients, ['Banane', 'Honig', 'reis', 'Zimt']);
      expect(state.product!.estimated, isFalse);
      expect(state.product!.keys, {'reis', 'zimt'});
      verify(
        () => mockIngredientRepo.insertIfNew('Zimt', userId: testUserId),
      ).called(1);
    });

    test('applyLabel without a product only adds', () {
      final container = makeContainer();
      container.read(mealTrackerProvider.notifier).applyLabel(const [
        ProductIngredient(name: 'Zimt'),
      ]);
      final state = container.read(mealTrackerProvider);
      expect(state.ingredients, ['Zimt']);
      expect(state.product, isNull);
    });

    test(
      'the same estimated product twice: a label photo still replaces it',
      () {
        final container = makeContainer();
        final notifier = container.read(mealTrackerProvider.notifier)
          ..addIngredient('Banane');
        final p = product(const [
          ProductIngredient(name: 'Milch'),
          ProductIngredient(name: 'Reis'),
        ]);
        notifier.applyProduct(p);
        notifier.applyProduct(p);
        expect(container.read(mealTrackerProvider).product!.keys, {
          'milch',
          'reis',
        });
        notifier.applyLabel(const [ProductIngredient(name: 'Zimt')]);
        expect(container.read(mealTrackerProvider).ingredients, [
          'Banane',
          'Zimt',
        ]);
      },
    );

    test('another product starts over with what it added', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..addIngredient('Reis');
      notifier.applyProduct(product(const [ProductIngredient(name: 'Milch')]));
      notifier.applyProduct(
        product(const [
          ProductIngredient(name: 'Milch'),
          ProductIngredient(name: 'Reis'),
          ProductIngredient(name: 'Salz'),
        ], barcode: '5000'),
      );
      final state = container.read(mealTrackerProvider);
      expect(state.product!.barcode, '5000');
      expect(state.product!.keys, {'milch', 'salz'});
      expect(state.ingredients, ['Reis', 'Milch', 'Salz']);
    });

    test('applyLabel with an empty list changes nothing', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..applyProduct(product(const [ProductIngredient(name: 'Milch')]));
      notifier.applyLabel(const []);
      final state = container.read(mealTrackerProvider);
      expect(state.ingredients, ['Milch']);
      expect(state.product!.estimated, isTrue);
    });

    test('an ingredient the user removed is not put back by the label', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..applyProduct(
          product(const [
            ProductIngredient(name: 'Milch'),
            ProductIngredient(name: 'Reis'),
          ]),
        );
      notifier.removeIngredient('Milch');
      notifier.applyLabel(const [ProductIngredient(name: 'Zimt')]);
      expect(container.read(mealTrackerProvider).ingredients, ['Zimt']);
    });

    test('another product replaces the previous one\'s guesses', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..addIngredient('Banane');
      notifier.applyProduct(
        product(const [
          ProductIngredient(name: 'Milch'),
          ProductIngredient(name: 'Reis'),
        ]),
      );
      notifier.applyProduct(
        product(const [ProductIngredient(name: 'Salz')], barcode: '5000'),
      );
      expect(container.read(mealTrackerProvider).ingredients, [
        'Banane',
        'Salz',
      ]);
    });

    test(
      'another product keeps the previous one\'s names when it was no guess',
      () {
        final container = makeContainer();
        final notifier = container.read(mealTrackerProvider.notifier)
          ..applyProduct(
            product(const [
              ProductIngredient(name: 'Milch'),
            ], source: ProductIngredientSource.off),
          );
        notifier.applyProduct(
          product(const [ProductIngredient(name: 'Salz')], barcode: '5000'),
        );
        expect(container.read(mealTrackerProvider).ingredients, [
          'Milch',
          'Salz',
        ]);
      },
    );

    test('the same product again with a real list replaces its guesses', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..applyProduct(product(const [ProductIngredient(name: 'Milch')]));
      notifier.applyProduct(
        product(const [
          ProductIngredient(name: 'Reis'),
        ], source: ProductIngredientSource.off),
      );
      expect(container.read(mealTrackerProvider).ingredients, ['Reis']);
    });

    test(
      'guessed names stay out of the user\'s autocomplete list; real ones go in',
      () {
        final container = makeContainer();
        final notifier = container.read(mealTrackerProvider.notifier);
        notifier.applyProduct(
          product(const [ProductIngredient(name: 'Milch')]),
        );
        verifyNever(
          () => mockIngredientRepo.insertIfNew(
            'Milch',
            userId: any(named: 'userId'),
          ),
        );
        notifier.applyProduct(
          product(
            const [ProductIngredient(name: 'Hafer')],
            source: ProductIngredientSource.off,
            barcode: '5000',
          ),
        );
        verify(
          () => mockIngredientRepo.insertIfNew('Hafer', userId: testUserId),
        ).called(1);
      },
    );

    test('typing or removing an ingredient takes it from the product', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..applyProduct(
          product(const [
            ProductIngredient(name: 'Milch'),
            ProductIngredient(name: 'Reis'),
          ]),
        );
      notifier.removeIngredient('Milch');
      expect(container.read(mealTrackerProvider).product!.keys, {'reis'});
      notifier.removeIngredient('Reis');
      notifier.addIngredient('Reis'); // the user typed it now
      expect(container.read(mealTrackerProvider).product!.keys, isEmpty);
      notifier.applyLabel(const [ProductIngredient(name: 'Zimt')]);
      expect(container.read(mealTrackerProvider).ingredients, ['Reis', 'Zimt']);
    });

    test('restoreDraft brings the product back', () {
      final container = makeContainer();
      container
          .read(mealTrackerProvider.notifier)
          .restoreDraft(
            MealTrackerState(
              ingredients: const ['Milch'],
              product: const ProductProvenance(
                barcode: '4000000000000',
                source: ProductIngredientSource.similar,
                keys: {'milch'},
              ),
            ),
          );
      final p = container.read(mealTrackerProvider).product!;
      expect(p.estimated, isTrue);
      expect(p.keys, {'milch'});
    });

    test('reset clears the product', () {
      final container = makeContainer();
      final notifier = container.read(mealTrackerProvider.notifier)
        ..applyProduct(product(const [ProductIngredient(name: 'Milch')]));
      notifier.reset();
      expect(container.read(mealTrackerProvider).product, isNull);
    });
  });

  group('MealTrackerNotifier.save through the writer', () {
    late Directory root;
    late FakeEntryServer server;
    final bytes = Uint8List.fromList([1, 2, 3]);

    setUp(() {
      root = Directory.systemTemp.createTempSync('meal_save_test');
      server = FakeEntryServer();
      when(
        () => mockMealMediaRepo.refreshSuggestions(),
      ).thenAnswer((_) async => 0);
      when(
        () => mockIngredientRepo.fetchSuggestionGroups(any()),
      ).thenAnswer((_) async => []);
    });
    tearDown(() => root.deleteSync(recursive: true));

    ProviderContainer container() => createContainer(
      overrides: [
        mealMediaRepositoryProvider.overrideWithValue(mockMealMediaRepo),
        ingredientRepositoryProvider.overrideWithValue(mockIngredientRepo),
        entryRepositoryProvider.overrideWithValue(server),
        outboxRootProvider.overrideWith((ref) async => root),
        currentUserIdProvider.overrideWithValue(testUserId),
      ],
    );

    void stubUpload() => when(
      () => mockMealMediaRepo.uploadMealImage(
        userId: any(named: 'userId'),
        fileBytes: any(named: 'fileBytes'),
        extension: any(named: 'extension'),
      ),
    ).thenAnswer((_) async => 'https://cdn.example/m.jpg');

    test('online: the photo is uploaded by the writer, the row and the '
        'state carry its URL, suggestions refresh', () async {
      stubUpload();
      final c = container();
      final notifier = c.read(mealTrackerProvider.notifier)
        ..setImage(bytes, 'photo.png');

      final result = await notifier.save();

      expect(result, WriteResult.sent);
      verify(
        () => mockMealMediaRepo.uploadMealImage(
          userId: testUserId,
          fileBytes: bytes,
          extension: 'png',
        ),
      ).called(1);
      final state = c.read(mealTrackerProvider);
      final row = server.tables['meal_entries']!.values.single;
      expect(row['image_url'], 'https://cdn.example/m.jpg');
      expect(row['id'], state.savedMealId);
      expect(state.savedImageUrl, 'https://cdn.example/m.jpg');
      verify(() => mockMealMediaRepo.refreshSuggestions()).called(1);
    });

    test('offline: the photo waits in the outbox item, no image URL, no '
        'suggestions refresh, the id is the real one', () async {
      server.offline = true;
      when(
        () => mockMealMediaRepo.uploadMealImage(
          userId: any(named: 'userId'),
          fileBytes: any(named: 'fileBytes'),
          extension: any(named: 'extension'),
        ),
      ).thenThrow(const SocketException('Failed host lookup: core'));
      final c = container();
      final notifier = c.read(mealTrackerProvider.notifier)
        ..setImage(bytes, 'photo.png');

      final result = await notifier.save();

      expect(result, WriteResult.queued);
      final state = c.read(mealTrackerProvider);
      expect(state.showSuccess, isTrue);
      expect(state.savedImageUrl, isNull);
      final item = (await Outbox(root, testUserId).items()).single;
      expect(item.id, state.savedMealId);
      expect(item.photoExt, 'png');
      expect(await File(item.photoPath!).readAsBytes(), bytes);
      expect(server.rowCount('meal_entries'), 0);
      verifyNever(() => mockMealMediaRepo.refreshSuggestions());
    });
  });
}
