// ignore_for_file: invalid_use_of_internal_member
import 'dart:io';
import 'dart:typed_data';

import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/meal_draft_provider.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/providers/user_recipes_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/screens/trackers/meal/meal_tracker_screen.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/widgets/common/discard_guard.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;

import '../../../helpers/app_host.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/outbox_fakes.dart';
import '../../../helpers/riverpod_helpers.dart';

/// Photo analysis that fails with [error] and counts its calls.
class _AnalysisRepo extends FakeMealMediaRepository {
  _AnalysisRepo([this.error]);

  final Object? error;
  int analyses = 0;

  @override
  Future<Map<String, dynamic>> analyzeMealImage(
    Uint8List bytes,
    String filename,
  ) async {
    analyses++;
    if (error != null) throw error!;
    return super.analyzeMealImage(bytes, filename);
  }
}

/// A valid 1×1 transparent PNG.
final _photo = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);
final _at = DateTime(2026, 11, 29, 7, 45);

List<Override> _overrides(
  FakeMealDraftStore? store, {
  MealMediaRepository? media,
  List<MealEntry> seeded = const [],
}) => [
  if (seeded.isNotEmpty) entriesProviderSeededWith(seeded),
  entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
  ingredientRepositoryProvider.overrideWithValue(FakeIngredientRepository()),
  mealMediaRepositoryProvider.overrideWithValue(
    media ?? FakeMealMediaRepository(),
  ),
  buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
  userRecipeRepositoryProvider.overrideWithValue(FakeUserRecipeRepository()),
  currentUserIdProvider.overrideWithValue('user-1'),
  mealDraftStoreProvider.overrideWith((ref) async => store),
];

/// Home → the tracker ([screen]), so the tracker can pop back.
Future<ProviderContainer> _pump(
  WidgetTester tester,
  MealTrackerScreen screen,
  List<Override> overrides,
) async {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(path: '/meal', builder: (_, _) => screen),
    ],
  );
  final container = ProviderContainer.test(overrides: overrides);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: germanRouterApp(router),
    ),
  );
  await tester.pumpAndSettle();
  router.push('/meal');
  await tester.pumpAndSettle();
  return container;
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.arrow_back));
  await tester.pumpAndSettle();
}

List<String> _dialogButtons(WidgetTester tester) => [
  for (final b in tester.widgetList<TextButton>(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextButton),
    ),
  ))
    ((b.child! as Text).data!),
];

void main() {
  group('the discard dialog', () {
    testWidgets('a new meal with ingredients: „Entwurf behalten" between the '
        'two; it keeps the draft and leaves', (tester) async {
      final store = FakeMealDraftStore();
      final c = await _pump(
        tester,
        const MealTrackerScreen(),
        _overrides(store),
      );
      c.read(mealTrackerProvider.notifier)
        ..setTitle('Frühstück')
        ..addIngredient('Hafer')
        ..setTrackedAt(_at);
      await tester.pumpAndSettle();

      await _back(tester);
      expect(_dialogButtons(tester), [
        'Weiter bearbeiten',
        'Entwurf behalten',
        'Verwerfen',
      ]);
      await tester.tap(find.text(keepDraftLabel));
      await tester.pumpAndSettle();

      expect(find.text('home-sentinel'), findsOneWidget);
      expect(store.kept!.title, 'Frühstück');
      expect(store.kept!.ingredients, ['Hafer']);
      expect(store.kept!.trackedAt, _at);
      expect(c.read(mealDraftProvider).value?.title, 'Frühstück');
    });

    testWidgets('a new meal with a photo only offers the draft too', (
      tester,
    ) async {
      final store = FakeMealDraftStore();
      final c = await _pump(
        tester,
        const MealTrackerScreen(),
        _overrides(store),
      );
      c.read(mealTrackerProvider.notifier).setImage(_photo, 'IMG.jpg');
      await tester.pumpAndSettle();

      await _back(tester);
      await tester.tap(find.text(keepDraftLabel));
      await tester.pumpAndSettle();
      expect(store.kept!.imageBytes, _photo);
      expect(store.kept!.imageFileName, 'IMG.jpg');
    });

    testWidgets('a new meal with only a title: the two choices', (
      tester,
    ) async {
      final c = await _pump(
        tester,
        const MealTrackerScreen(),
        _overrides(FakeMealDraftStore()),
      );
      c.read(mealTrackerProvider.notifier).setTitle('Frühstück');
      await tester.pumpAndSettle();

      await _back(tester);
      expect(_dialogButtons(tester), ['Weiter bearbeiten', 'Verwerfen']);
    });

    testWidgets('editing a meal: the two choices', (tester) async {
      final meal = MealEntry(
        id: 'meal-42',
        trackedAt: _at,
        title: 'Pasta',
        ingredients: const ['Nudeln'],
      );
      final c = await _pump(
        tester,
        MealTrackerScreen(mealId: meal.id, initial: meal),
        _overrides(FakeMealDraftStore(), seeded: [meal]),
      );
      c.read(mealTrackerProvider.notifier).addIngredient('Speck');
      await tester.pumpAndSettle();

      await _back(tester);
      expect(_dialogButtons(tester), ['Weiter bearbeiten', 'Verwerfen']);
    });

    testWidgets('„Verwerfen" of a restored draft removes it', (tester) async {
      final draft = MealTrackerState(
        title: 'Frühstück',
        ingredients: const ['Hafer'],
        trackedAt: _at,
      );
      final store = FakeMealDraftStore(draft);
      await _pump(tester, MealTrackerScreen(draft: draft), _overrides(store));

      await _back(tester);
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();

      expect(find.text('home-sentinel'), findsOneWidget);
      expect(store.kept, isNull);
    });

    testWidgets('„Verwerfen" of a fresh meal leaves the kept draft alone', (
      tester,
    ) async {
      final old = MealTrackerState(title: 'Alt', trackedAt: _at);
      final store = FakeMealDraftStore(old);
      final c = await _pump(
        tester,
        const MealTrackerScreen(),
        _overrides(store),
      );
      c.read(mealTrackerProvider.notifier).addIngredient('Reis');
      await tester.pumpAndSettle();

      await _back(tester);
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();
      expect(store.kept, same(old));
    });
  });

  group('a restored draft', () {
    testWidgets('fills the tracker and is not analysed; its photo offers the '
        'analysis again', (tester) async {
      final media = _AnalysisRepo();
      final draft = MealTrackerState(
        title: 'Frühstück',
        notes: 'mit Zimt',
        trackedAt: _at,
        imageBytes: _photo,
        imageFileName: 'IMG.jpg',
      );
      final c = await _pump(
        tester,
        MealTrackerScreen(draft: draft),
        _overrides(FakeMealDraftStore(draft), media: media),
      );

      final state = c.read(mealTrackerProvider);
      expect(state.title, 'Frühstück');
      expect(state.notes, 'mit Zimt');
      expect(state.trackedAt, _at);
      expect(state.imageBytes, _photo);
      expect(state.isAnalyzing, isFalse);
      expect(media.analyses, 0);
      expect(find.byKey(MealTrackerScreen.analysisRetryKey), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(MealTrackerScreen.analysisRetryKey),
      );
      await tester.tap(find.byKey(MealTrackerScreen.analysisRetryKey));
      await tester.pumpAndSettle();
      expect(media.analyses, 1);
    });

    testWidgets('saving it removes the draft', (tester) async {
      final draft = MealTrackerState(
        title: 'Frühstück',
        ingredients: const ['Hafer'],
        trackedAt: DateTime.now().subtract(const Duration(hours: 1)),
      );
      final store = FakeMealDraftStore(draft);
      final c = await _pump(
        tester,
        MealTrackerScreen(draft: draft),
        _overrides(store),
      );
      // Home read the draft.
      expect(await c.read(mealDraftProvider.future), isNotNull);

      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('Mahlzeit gespeichert!'), findsOneWidget);
      expect(store.kept, isNull);
      expect(c.read(mealDraftProvider).value, isNull);
    });
  });

  group('offline, a photo without ingredients', () {
    Future<ProviderContainer> analyseOffline(
      WidgetTester tester,
      FakeMealDraftStore? store,
      Object error,
    ) async {
      final c = await _pump(
        tester,
        const MealTrackerScreen(),
        _overrides(store, media: _AnalysisRepo(error)),
      );
      final notifier = c.read(mealTrackerProvider.notifier)
        ..setImage(_photo, 'IMG.jpg');
      await notifier.analyzeImage(_photo, 'IMG.jpg');
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('says so and offers only „Entwurf behalten", which keeps it '
        'and leaves', (tester) async {
      final store = FakeMealDraftStore();
      final c = await analyseOffline(
        tester,
        store,
        const SocketException('Failed host lookup: core'),
      );

      expect(
        c.read(mealTrackerProvider).analysisOutcome,
        AnalysisOutcome.offline,
      );
      expect(
        find.text(
          'Du bist gerade offline. Ohne Zutaten kann ich die Mahlzeit noch '
          'nicht eintragen – ich heb sie dir als Entwurf auf.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(MealTrackerScreen.analysisRetryKey), findsNothing);
      expect(find.text('Die Analyse hat gerade nicht geklappt.'), findsNothing);

      await tester.ensureVisible(find.byKey(MealTrackerScreen.offlineDraftKey));
      await tester.tap(find.byKey(MealTrackerScreen.offlineDraftKey));
      await tester.pumpAndSettle();

      expect(find.text('home-sentinel'), findsOneWidget);
      expect(store.kept!.imageBytes, _photo);
      expect(store.kept!.ingredients, isEmpty);
    });

    testWidgets('another failure keeps the analysis-failed note', (
      tester,
    ) async {
      final c = await analyseOffline(
        tester,
        FakeMealDraftStore(),
        Exception('500'),
      );
      expect(
        c.read(mealTrackerProvider).analysisOutcome,
        AnalysisOutcome.failed,
      );
      expect(find.text(ErrorCopy.offlineMealDraft), findsNothing);
      expect(
        find.text('Die Analyse hat gerade nicht geklappt.'),
        findsOneWidget,
      );
      expect(find.byKey(MealTrackerScreen.analysisRetryKey), findsOneWidget);
    });

    testWidgets('without a place for drafts: the analysis-failed note', (
      tester,
    ) async {
      await analyseOffline(
        tester,
        null,
        const SocketException('Failed host lookup: core'),
      );
      expect(find.text(ErrorCopy.offlineMealDraft), findsNothing);
      expect(find.byKey(MealTrackerScreen.analysisRetryKey), findsOneWidget);
    });
  });
}
