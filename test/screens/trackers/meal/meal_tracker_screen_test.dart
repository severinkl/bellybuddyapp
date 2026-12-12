// ignore_for_file: invalid_use_of_internal_member
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/services/buddy/buddy_copy.dart';
import 'package:belly_buddy/widgets/buddy/animated_buddy.dart';
import 'package:belly_buddy/widgets/buddy/buddy_controller.dart';
import 'package:belly_buddy/widgets/buddy/buddy_reaction_view.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';
import 'package:belly_buddy/models/ingredient_suggestion_group.dart' as model;
import 'package:belly_buddy/models/meal_entry.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:belly_buddy/models/meal_prefill.dart';
import 'package:belly_buddy/models/product.dart';
import 'package:belly_buddy/services/product_service.dart';
import 'package:belly_buddy/widgets/scanner/barcode_scanner.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/product_finder_sheet.dart';
import 'package:belly_buddy/providers/user_recipes_provider.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/meal_image_section.dart';
import 'package:belly_buddy/services/photo_picker.dart';
import 'package:belly_buddy/services/outbox/meal_draft.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/product_ingredients_hint.dart';
import 'package:belly_buddy/widgets/common/ingredient_search.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/ingredient_suggestion_provider.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/utils/meal_helpers.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/ingredient_repository.dart';
import 'package:belly_buddy/repositories/meal_media_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/trackers/meal/meal_tracker_screen.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/meal_title_sheet.dart';
import 'package:belly_buddy/widgets/common/note_field.dart';
import 'package:belly_buddy/widgets/common/date_time_chips.dart';
import 'package:belly_buddy/widgets/common/quick_time_chips.dart';
import 'package:belly_buddy/models/user_recipe.dart';
import '../../../helpers/layout_checks.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod/src/internals.dart' show Override;

import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/recent_meals_section.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/models/diary_entry.dart' show DiaryEntryType;
import 'package:belly_buddy/widgets/common/bb_button.dart';
import 'package:belly_buddy/widgets/common/bb_success_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/app_host.dart';
import '../../../helpers/fake_photo_picker.dart';
import '../../../helpers/outbox_fakes.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/fixtures.dart';
import '../../../helpers/riverpod_helpers.dart';

/// Builds a 2-route GoRouter so the tracker screen (reached via /edit) can
/// `context.pop()` back to a sentinel home screen. This lets tests assert on
/// the pop behaviour without mocking the navigator directly.
GoRouter _buildRouter(String? mealId, {MealPrefill? recipe}) {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home-sentinel')),
      ),
      GoRoute(
        path: '/edit',
        builder: (_, _) =>
            MealTrackerScreen(mealId: mealId, initialRecipe: recipe),
      ),
    ],
  );
}

Future<void> _pumpEditScreen(
  WidgetTester tester, {
  required String? mealId,
  required List<Override> overrides,
  MealPrefill? recipe,
}) async {
  final router = _buildRouter(mealId, recipe: recipe);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: ProviderContainer.test(overrides: overrides),
      child: germanRouterApp(router),
    ),
  );
  // Push from home → edit so the tracker screen has something to pop back to.
  await tester.pumpAndSettle();
  router.push('/edit');
  await tester.pumpAndSettle();
}

MealEntry _seededMeal({
  String id = 'meal-42',
  String title = 'Pasta Bolognese',
  List<String> ingredients = const ['Nudeln', 'Tomatensoße'],
}) => MealEntry(
  id: id,
  trackedAt: DateTime(2026, 4, 10, 12, 30),
  title: title,
  ingredients: ingredients,
);

/// Puts every edit into the outbox, as offline.
class _OfflineWriter implements EntryWriter {
  @override
  Future<WriteResult> update(
    DiaryEntryType type,
    String id,
    Map<String, dynamic> row, {
    Uint8List? photo,
    String? photoExt,
    void Function(String url)? onUploaded,
    Map<String, dynamic> display = const {},
  }) async => WriteResult.queued;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _barcode = '4000000000013';

const _product = ProductPrefill(
  barcode: _barcode,
  title: 'Testjoghurt',
  brand: 'Testmarke',
  ingredients: [
    ProductIngredient(name: 'Milch', ingredientId: 'i-1'),
    ProductIngredient(name: 'Zucker'),
  ],
);

class _FoundProductService implements ProductService {
  @override
  Future<ProductLookup> lookup(String barcode) async => ProductFound(_product);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A product whose label read never answers (until [answer] completes).
class _HangingLabelService extends _EstimatedProductService {
  _HangingLabelService() : super(ProductIngredientSource.similar);

  final answer = Completer<List<ProductIngredient>>();

  @override
  Future<List<ProductIngredient>> readLabel(
    String barcode,
    String imageDataUrl,
  ) => answer.future;
}

/// A scanned product with [source]; its label read answers [label] or throws.
class _EstimatedProductService implements ProductService {
  _EstimatedProductService(this.source, {this.label, this.error});

  final ProductIngredientSource source;
  final List<ProductIngredient>? label;
  final ProductException? error;
  final labelCalls = <(String, String)>[];

  @override
  Future<ProductLookup> lookup(String barcode) async => ProductFound(
    ProductPrefill(
      barcode: _barcode,
      title: 'Zimt Milchreis',
      ingredients: source == ProductIngredientSource.none
          ? const []
          : const [ProductIngredient(name: 'Milch', ingredientId: 'i-1')],
      source: source,
    ),
  );

  @override
  Future<List<ProductIngredient>> readLabel(
    String barcode,
    String imageDataUrl,
  ) async {
    labelCalls.add((barcode, imageDataUrl));
    if (error != null) throw error!;
    return label!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _scannerStub(
  BuildContext context, {
  required bool active,
  required ValueChanged<String> onBarcode,
  required ValueChanged<ScannerFailure> onFailure,
}) => ElevatedButton(
  onPressed: () => onBarcode(_barcode),
  child: const Text('emit'),
);

/// Holds the meal insert until [answer] completes: the screen stays saving.
class _HangingEntryRepository extends FakeEntryRepository {
  final answer = Completer<void>();

  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    await answer.future;
    return super.insertEntry(table, data, userId: userId);
  }
}

class _HangingMediaRepository extends FakeMealMediaRepository {
  final answer = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> analyzeMealImage(
    Uint8List bytes,
    String filename,
  ) => answer.future;
}

List<Override> _productOverrides({
  List<MealEntry> meals = const [],
  FakeEntryRepository? entries,
  FakeMealMediaRepository? media,
  ProductService? service,
}) => [
  entriesProviderSeededWith(meals),
  entryRepositoryProvider.overrideWithValue(entries ?? FakeEntryRepository()),
  ingredientRepositoryProvider.overrideWithValue(FakeIngredientRepository()),
  mealMediaRepositoryProvider.overrideWithValue(
    media ?? FakeMealMediaRepository(),
  ),
  currentUserIdProvider.overrideWithValue('user-1'),
  productServiceProvider.overrideWithValue(service ?? _FoundProductService()),
  barcodeScannerProvider.overrideWithValue(_scannerStub),
];

Future<void> _scanAndTake(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(MealTrackerScreen.barcodeKey));
  await tester.tap(find.byKey(MealTrackerScreen.barcodeKey));
  await tester.pumpAndSettle();
  await tester.tap(find.text('emit'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ProductFinderSheet.applyKey));
  await tester.pumpAndSettle();
}

void _titleTests() {
  group('MealTrackerScreen meal title as page title', () {
    Finder inAppBar(Finder f) =>
        find.descendant(of: find.byType(AppBar), matching: f);

    Future<ProviderContainer> pump(WidgetTester tester) async {
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(),
      );
      return ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
    }

    testWidgets('unnamed: the question in the AppBar, no pencil, no second '
        'title line', (tester) async {
      await pump(tester);
      expect(
        inAppBar(find.text(MealTrackerScreen.appBarTitle)),
        findsOneWidget,
      );
      expect(find.text(MealTrackerScreen.appBarTitle), findsOneWidget);
      expect(find.text(kDefaultMealTitle), findsNothing);
      expect(inAppBar(find.byIcon(Icons.edit)), findsNothing);
      expect(
        inAppBar(find.byKey(MealTrackerScreen.mealTrackerTitleKey)),
        findsOneWidget,
      );
    });

    testWidgets('named: the name in the AppBar with a pencil, once', (
      tester,
    ) async {
      final container = await pump(tester);
      container.read(mealTrackerProvider.notifier).setTitle('Milchreis');
      await tester.pumpAndSettle();
      expect(inAppBar(find.text('Milchreis')), findsOneWidget);
      expect(find.text('Milchreis'), findsOneWidget);
      expect(find.text(MealTrackerScreen.appBarTitle), findsNothing);
      expect(inAppBar(find.byIcon(Icons.edit)), findsOneWidget);
    });

    testWidgets('tapping the unnamed title edits it in the AppBar', (
      tester,
    ) async {
      final container = await pump(tester);
      await tester.tap(find.byKey(MealTrackerScreen.mealTrackerTitleKey));
      await tester.pumpAndSettle();
      await tester.enterText(inAppBar(find.byType(TextField)), 'Pasta');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(container.read(mealTrackerProvider).title, 'Pasta');
      expect(inAppBar(find.text('Pasta')), findsOneWidget);
    });

    testWidgets('a long name wraps to two lines; tapping its text edits it', (
      tester,
    ) async {
      final container = await pump(tester);
      const long =
          'Ein sehr langer Mahlzeitname mit Reis und Gemüse und noch viel mehr';
      container.read(mealTrackerProvider.notifier).setTitle(long);
      await tester.pumpAndSettle();
      final text = inAppBar(find.text(long));
      expect(tester.widget<Text>(text).maxLines, 2);
      await tester.tap(text);
      await tester.pumpAndSettle();
      expect(inAppBar(find.byType(TextField)), findsOneWidget);
    });

    for (final scale in [1.0, 1.34, 2.0]) {
      testWidgets('a two-line title stays inside the AppBar at text scale '
          '$scale', (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final container = await pump(tester);
        const long =
            'Ein sehr langer Mahlzeitname mit Reis und Gemüse und noch viel '
            'mehr Beilagen dazu';
        container.read(mealTrackerProvider.notifier).setTitle(long);
        await tester.pumpAndSettle();
        final bar = tester.getRect(find.byType(AppBar));
        // The painted lines, not the (clamped) layout box of the Text.
        final finder = inAppBar(find.text(long));
        final origin = tester.getTopLeft(finder);
        final boxes = tester
            .renderObject<RenderParagraph>(
              find
                  .descendant(of: finder, matching: find.byType(RichText))
                  .first,
            )
            .getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: long.length),
            );
        final painted = boxes
            .map((b) => b.toRect().shift(origin))
            .reduce((a, b) => a.expandToInclude(b));
        expect(painted.height, greaterThan(AppTheme.fontSizeTitle * 1.5));
        expect(painted.top, greaterThanOrEqualTo(bar.top));
        expect(painted.bottom, lessThanOrEqualTo(bar.bottom));
        // Room to breathe: the toolbar grows with the two lines.
        expect(
          bar.height,
          greaterThanOrEqualTo(
            // (sub-pixel slack: the measured text scale rounds)
            painted.height + 2 * AppConstants.appBarTitlePaddingV - 0.5,
          ),
        );
      });
    }

    for (final scale in [1.0, 1.34]) {
      testWidgets('a short title keeps the default toolbar height at text '
          'scale $scale', (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final container = await pump(tester);
        container.read(mealTrackerProvider.notifier).setTitle('Pasta');
        await tester.pumpAndSettle();

        expect(tester.getSize(find.byType(AppBar)).height, kToolbarHeight);
      });
    }

    testWidgets('clearing the name goes back to the question', (tester) async {
      final container = await pump(tester);
      container.read(mealTrackerProvider.notifier).setTitle('Pasta');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(MealTrackerScreen.mealTrackerTitleKey));
      await tester.pumpAndSettle();
      await tester.enterText(inAppBar(find.byType(TextField)), '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(container.read(mealTrackerProvider).title, kDefaultMealTitle);
      expect(
        inAppBar(find.text(MealTrackerScreen.appBarTitle)),
        findsOneWidget,
      );
    });
  });
}

void _productTests() {
  group('MealTrackerScreen product button', () {
    for (final edit in [false, true]) {
      testWidgets(
        'is the „Barcode" option of the photo area, above the ingredients '
        '(${edit ? 'edit' : 'create'})',
        (tester) async {
          await _pumpEditScreen(
            tester,
            mealId: edit ? 'meal-42' : null,
            overrides: _productOverrides(meals: [_seededMeal()]),
          );
          final button = find.byKey(MealTrackerScreen.barcodeKey);
          expect(button, findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(MealImageSection),
              matching: find.text('Barcode'),
            ),
            findsOneWidget,
          );
          expect(
            tester.getTopLeft(find.byType(IngredientSearch)).dy,
            greaterThan(tester.getTopLeft(button).dy),
          );
        },
      );
    }

    testWidgets('a product fills title and chips; Speichern saves a normal '
        'meal', (tester) async {
      tester.view
        ..physicalSize = const Size(1170, 2532)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final entries = FakeEntryRepository();
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(entries: entries),
      );
      await _scanAndTake(tester);
      expect(find.text('Milch'), findsOneWidget);
      expect(find.text('Zucker'), findsOneWidget);
      expect(find.text('Testjoghurt'), findsWidgets);

      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pumpAndSettle();
      expect(entries.addedMeals, hasLength(1));
      final saved = entries.addedMeals.single;
      expect(saved.title, 'Testjoghurt');
      expect(saved.ingredients, ['Milch', 'Zucker']);
      expect(saved.imageUrl, isNull);
    });

    group('estimated ingredients', () {
      Future<void> pumpScanned(
        WidgetTester tester,
        ProductService service, {
        FakePhotoPicker? pick,
        FakeEntryRepository? entries,
      }) async {
        tester.view
          ..physicalSize = const Size(1170, 2532)
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await _pumpEditScreen(
          tester,
          mealId: null,
          overrides: [
            ..._productOverrides(service: service, entries: entries),
            if (pick != null) photoPickerProvider.overrideWithValue(pick),
          ],
        );
        await _scanAndTake(tester);
      }

      FakePhotoPicker labelPhoto() => FakePhotoPicker(
        result: MemoryXFile(Uint8List.fromList([1, 2, 3]), 'liste.jpg'),
      );

      testWidgets('similar: hint shown and Speichern is enabled', (
        tester,
      ) async {
        await pumpScanned(
          tester,
          _EstimatedProductService(ProductIngredientSource.similar),
        );
        expect(find.text(ProductIngredientsHint.typicalText), findsOneWidget);
        expect(find.text(ProductIngredientsHint.photoLabel), findsOneWidget);
        final save = tester.widget<BbButton>(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        expect(save.onPressed, isNotNull);
      });

      testWidgets('none: asks to add ingredients, Speichern waits', (
        tester,
      ) async {
        await pumpScanned(
          tester,
          _EstimatedProductService(ProductIngredientSource.none),
        );
        expect(find.text(ProductIngredientsHint.noneText), findsOneWidget);
      });

      for (final source in [
        ProductIngredientSource.off,
        ProductIngredientSource.photo,
      ]) {
        testWidgets('$source: no hint', (tester) async {
          await pumpScanned(tester, _EstimatedProductService(source));
          expect(find.byType(ProductIngredientsHint), findsNothing);
        });
      }

      testWidgets('the label photo replaces the guess, keeps own ones, '
          'hides the hint', (tester) async {
        final service = _EstimatedProductService(
          ProductIngredientSource.similar,
          label: const [
            ProductIngredient(name: 'Reis', ingredientId: 'i-2'),
            ProductIngredient(name: 'Zimt', ingredientId: 'i-3'),
          ],
        );
        await pumpScanned(tester, service, pick: labelPhoto());
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );
        container.read(mealTrackerProvider.notifier).addIngredient('Honig');
        await tester.pump();

        await tester.tap(find.text(ProductIngredientsHint.photoLabel));
        await tester.pumpAndSettle();

        expect(service.labelCalls.single.$1, _barcode);
        expect(
          service.labelCalls.single.$2,
          MealHelpers.buildImageBase64(
            Uint8List.fromList([1, 2, 3]),
            'liste.jpg',
          ),
        );
        expect(container.read(mealTrackerProvider).ingredients, [
          'Honig',
          'Reis',
          'Zimt',
        ]);
        expect(find.byType(ProductIngredientsHint), findsNothing);
      });

      testWidgets('the hint rests while the form is locked', (tester) async {
        final entries = _HangingEntryRepository();
        final picker = labelPhoto();
        await pumpScanned(
          tester,
          _EstimatedProductService(ProductIngredientSource.similar),
          pick: picker,
          entries: entries,
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );
        unawaited(container.read(mealTrackerProvider.notifier).save());
        await tester.pump();
        await tester.tap(find.text(ProductIngredientsHint.photoLabel));
        await tester.pump();
        expect(picker.picks, isEmpty);
      });

      testWidgets('a label read that hangs ends with a message and frees '
          'the form', (tester) async {
        final service = _HangingLabelService();
        await pumpScanned(tester, service, pick: labelPhoto());
        await tester.tap(find.text(ProductIngredientsHint.photoLabel));
        await tester.pump();
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        await tester.pump(
          MealTrackerScreen.labelTimeout + const Duration(seconds: 1),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(MealTrackerScreen.labelTimeoutMessage),
          findsOneWidget,
        );
        expect(find.text(ProductIngredientsHint.photoLabel), findsOneWidget);
        final save = tester.widget<BbButton>(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        expect(save.onPressed, isNotNull);
      });

      testWidgets('an empty label result says there is no list', (
        tester,
      ) async {
        final service = _EstimatedProductService(
          ProductIngredientSource.similar,
          label: const [],
        );
        await pumpScanned(tester, service, pick: labelPhoto());
        await tester.tap(find.text(ProductIngredientsHint.photoLabel));
        await tester.pumpAndSettle();
        expect(find.text(MealTrackerScreen.noListMessage), findsOneWidget);
        expect(find.text(ProductIngredientsHint.typicalText), findsOneWidget);
      });

      testWidgets('„Nochmal versuchen" of a failed analysis rests while the '
          'form is locked', (tester) async {
        final service = _HangingLabelService();
        final media = _ScriptedMediaRepository(null);
        tester.view
          ..physicalSize = const Size(1170, 2532)
          ..devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await _pumpEditScreen(
          tester,
          mealId: null,
          overrides: [
            ..._productOverrides(service: service, media: media),
            photoPickerProvider.overrideWithValue(labelPhoto()),
          ],
        );
        await _scanAndTake(tester);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );
        final notifier = container.read(mealTrackerProvider.notifier);
        notifier.setImage(_png, 'a.png');
        await notifier.analyzeImage(_png, 'a.png');
        await tester.pump();
        TextButton retry() => tester.widget<TextButton>(
          find.byKey(MealTrackerScreen.analysisRetryKey),
        );
        expect(retry().onPressed, isNotNull);

        await tester.ensureVisible(
          find.text(ProductIngredientsHint.photoLabel),
        );
        await tester.tap(find.text(ProductIngredientsHint.photoLabel));
        await tester.pump();
        await tester.pump();
        expect(retry().onPressed, isNull);
        service.answer.complete(const [ProductIngredient(name: 'Zimt')]);
        await tester.pumpAndSettle();
      });

      testWidgets('a draft with the product brings the hint back', (
        tester,
      ) async {
        final service = _EstimatedProductService(
          ProductIngredientSource.similar,
        );
        await pumpScanned(tester, service);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );
        final draft = MealDraftStore.restorable(
          container.read(mealTrackerProvider),
        );
        container.read(mealTrackerProvider.notifier).reset();
        await tester.pumpAndSettle();
        expect(find.byType(ProductIngredientsHint), findsNothing);
        container.read(mealTrackerProvider.notifier).restoreDraft(draft);
        await tester.pumpAndSettle();
        expect(find.byType(ProductIngredientsHint), findsOneWidget);
      });

      testWidgets('a failed read shows core text and keeps the hint', (
        tester,
      ) async {
        final service = _EstimatedProductService(
          ProductIngredientSource.similar,
          error: const ProductException(
            status: 422,
            message: 'Keine Liste da.',
          ),
        );
        await pumpScanned(tester, service, pick: labelPhoto());
        await tester.tap(find.text(ProductIngredientsHint.photoLabel));
        await tester.pumpAndSettle();
        expect(find.text('Keine Liste da.'), findsOneWidget);
        expect(find.text(ProductIngredientsHint.typicalText), findsOneWidget);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );
        expect(container.read(mealTrackerProvider).ingredients, ['Milch']);
      });
    });

    testWidgets('dismissing the sheet changes nothing', (tester) async {
      tester.view
        ..physicalSize = const Size(1170, 2532)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(),
      );
      await tester.tap(find.byKey(MealTrackerScreen.barcodeKey));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
      final state = container.read(mealTrackerProvider);
      expect(state.ingredients, isEmpty);
      expect(state.title, kDefaultMealTitle);
    });

    testWidgets('disabled while a photo is analysed', (tester) async {
      final media = _HangingMediaRepository();
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(media: media),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
      final analysis = container
          .read(mealTrackerProvider.notifier)
          .analyzeImage(Uint8List(1), 'a.jpg');
      await tester.pump();
      final button = tester.widget<GestureDetector>(
        find.byKey(MealTrackerScreen.barcodeKey),
      );
      expect(button.onTap, isNull);
      media.answer.complete({'title': 'X', 'ingredients': <String>[]});
      await analysis;
      await tester.pump();
    });

    testWidgets('disabled while the meal is saved', (tester) async {
      final entries = _HangingEntryRepository();
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(entries: entries),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
      GestureDetector button() => tester.widget<GestureDetector>(
        find.byKey(MealTrackerScreen.barcodeKey),
      );
      expect(button().onTap, isNotNull);

      final saving = container.read(mealTrackerProvider.notifier).save();
      await tester.pump();
      expect(container.read(mealTrackerProvider).isSaving, isTrue);
      expect(button().onTap, isNull);

      entries.answer.complete();
      await saving;
      await tester.pumpAndSettle();
    });
  });
}

/// Answers every analysis with [result] or throws when it is null; counts calls.
class _ScriptedMediaRepository extends FakeMealMediaRepository {
  _ScriptedMediaRepository(this.result);

  Map<String, dynamic>? result;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> analyzeMealImage(
    Uint8List bytes,
    String filename,
  ) async {
    calls++;
    final r = result;
    if (r == null) throw Exception('analysis down');
    return r;
  }
}

/// What the success page's Buddy says, once his reaction has started (a
/// meal photo decodes for real first; gives up after ~500 ms of real time).
Future<String?> _successBubble(WidgetTester tester) async {
  BuddyController controller() => tester
      .widget<AnimatedBuddy>(
        find.descendant(
          of: find.byType(BuddyReactionView),
          matching: find.byType(AnimatedBuddy),
        ),
      )
      .controller;
  for (var i = 0; i < 50 && controller().currentAction == null; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  return controller().bubble;
}

/// A 1x1 PNG, so the photo preview decodes.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

/// Answers the n-th analysis when [answers] n completes.
class _QueuedMediaRepository extends FakeMealMediaRepository {
  final answers = <Completer<Map<String, dynamic>>>[];

  @override
  Future<Map<String, dynamic>> analyzeMealImage(
    Uint8List bytes,
    String filename,
  ) {
    final c = Completer<Map<String, dynamic>>();
    answers.add(c);
    return c.future;
  }
}

void _explainTests() {
  group('MealTrackerScreen explains itself', () {
    Future<ProviderContainer> pump(
      WidgetTester tester,
      FakeMealMediaRepository media,
    ) async {
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(media: media),
      );
      return ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
    }

    testWidgets('hint under the disabled Speichern, gone with an ingredient', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final container = await pump(tester, FakeMealMediaRepository());
      expect(find.byKey(MealTrackerScreen.saveHintKey), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(MealTrackerScreen.mealEditSaveKey)).hint,
        MealTrackerScreen.saveHint,
      );
      expect(
        find.text(
          'Mach ein Foto oder füg eine Zutat hinzu, dann kannst du speichern.',
        ),
        findsOneWidget,
      );
      container.read(mealTrackerProvider.notifier).addIngredient('Reis');
      await tester.pump();
      expect(find.byKey(MealTrackerScreen.saveHintKey), findsNothing);
      expect(
        tester.getSemantics(find.byKey(MealTrackerScreen.mealEditSaveKey)).hint,
        isEmpty,
      );
      semantics.dispose();
    });

    testWidgets('while the ingredient search is open the hint goes (the '
        'button keeps it), so the field stays in view', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, FakeMealMediaRepository());
      expect(find.byKey(MealTrackerScreen.saveHintKey), findsOneWidget);

      await tester.ensureVisible(find.text('+ Hinzufügen'));
      await tester.tap(find.text('+ Hinzufügen'));
      await tester.pumpAndSettle();
      expect(find.byKey(MealTrackerScreen.saveHintKey), findsNothing);
      expect(
        tester.getSemantics(find.byKey(MealTrackerScreen.mealEditSaveKey)).hint,
        MealTrackerScreen.saveHint,
      );

      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      expect(find.byKey(MealTrackerScreen.saveHintKey), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('failed analysis: message, retry runs it again', (
      tester,
    ) async {
      final media = _ScriptedMediaRepository(null);
      final container = await pump(tester, media);
      final notifier = container.read(mealTrackerProvider.notifier);
      notifier.setImage(_png, 'a.png');
      await notifier.analyzeImage(_png, 'a.png');
      await tester.pump();
      expect(
        find.text('Die Analyse hat gerade nicht geklappt.'),
        findsOneWidget,
      );
      expect(find.text('Nochmal versuchen'), findsOneWidget);
      expect(find.text('Fehler bei der Analyse.'), findsNothing);
      expect(media.calls, 1);

      media.result = {
        'title': 'X',
        'ingredients': ['Reis'],
      };
      await tester.ensureVisible(
        find.byKey(MealTrackerScreen.analysisRetryKey),
      );
      await tester.tap(find.byKey(MealTrackerScreen.analysisRetryKey));
      await tester.pumpAndSettle();
      expect(media.calls, 2);
      expect(container.read(mealTrackerProvider).ingredients, ['Reis']);
      expect(find.text('Die Analyse hat gerade nicht geklappt.'), findsNothing);
    });

    testWidgets('empty analysis: asks to type the ingredients; typing clears', (
      tester,
    ) async {
      final media = _ScriptedMediaRepository({
        'title': 'X',
        'ingredients': <String>[],
      });
      final container = await pump(tester, media);
      final notifier = container.read(mealTrackerProvider.notifier);
      await notifier.analyzeImage(Uint8List(1), 'a.jpg');
      await tester.pump();
      expect(
        find.text(
          'Auf dem Foto hab ich nichts erkannt. '
          'Trag die Zutaten bitte selbst ein.',
        ),
        findsOneWidget,
      );
      expect(find.text('Nochmal versuchen'), findsNothing);
      notifier.addIngredient('Reis');
      await tester.pump();
      expect(find.byKey(MealTrackerScreen.analysisNoteKey), findsNothing);
    });

    testWidgets('a photo removed during its failing analysis leaves no retry', (
      tester,
    ) async {
      final media = _HangingMediaRepository();
      final container = await pump(tester, media);
      final notifier = container.read(mealTrackerProvider.notifier)
        ..setImage(_png, 'a.png');
      final analysis = notifier.analyzeImage(_png, 'a.png');
      notifier.clearImage();
      media.answer.completeError(Exception('late'));
      await analysis;
      await tester.pump();
      final state = container.read(mealTrackerProvider);
      expect(state.analysisOutcome, AnalysisOutcome.none);
      expect(state.isAnalyzing, isFalse);
      expect(find.byKey(MealTrackerScreen.analysisRetryKey), findsNothing);
    });

    testWidgets('a result for a replaced photo is dropped', (tester) async {
      final media = _QueuedMediaRepository();
      final container = await pump(tester, media);
      final notifier = container.read(mealTrackerProvider.notifier);
      final first = notifier.analyzeImage(_png, 'a.png');
      final second = notifier.analyzeImage(_png, 'b.png');
      media.answers[1].complete({
        'title': 'Neu',
        'ingredients': ['Reis'],
      });
      await second;
      media.answers[0].complete({
        'title': 'Alt',
        'ingredients': ['Brot'],
      });
      await first;
      final state = container.read(mealTrackerProvider);
      expect(state.ingredients, ['Reis']);
      expect(state.title, 'Neu');
    });

    testWidgets('a merged analysis tells how many ingredients were added', (
      tester,
    ) async {
      final media = _ScriptedMediaRepository({
        'title': 'X',
        'ingredients': ['Reis', 'Ei'],
      });
      final container = await pump(tester, media);
      final notifier = container.read(mealTrackerProvider.notifier)
        ..addIngredient('Ei');
      await notifier.analyzeImage(Uint8List(1), 'a.jpg');
      await tester.pump();
      expect(find.text('Ich hab 1 Zutat vom Foto ergänzt.'), findsOneWidget);
      expect(container.read(mealTrackerProvider).analysisNotice, isNull);
      // A later analysis without additions leaves no stale notice.
      await notifier.analyzeImage(Uint8List(1), 'a.jpg');
      await tester.pump();
      expect(container.read(mealTrackerProvider).analysisNotice, isNull);
    });
  });
}

void _pillTests() {
  group('MealTrackerScreen date and time pill', () {
    Future<ProviderContainer> pump(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(1170, 2532)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(),
      );
      return ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
    }

    testWidgets('one pill „Heute, HH:mm", no separate date, time or quick '
        'chips', (tester) async {
      final container = await pump(tester);
      final at = container.read(mealTrackerProvider).trackedAt;
      expect(find.byType(DateTimePill), findsOneWidget);
      expect(find.byType(DateTimeChips), findsNothing);
      expect(find.byType(QuickTimeChips), findsNothing);
      expect(find.text('Heute, ${formatTime(at)}'), findsOneWidget);
    });

    testWidgets('a tap opens the Wann sheet; its date and time pills pick '
        'a day and a time, each applied at once', (tester) async {
      final container = await pump(tester);
      final notifier = container.read(mealTrackerProvider.notifier);
      final start = DateTime(2026, 11, 20, 12);
      notifier.setTrackedAt(start);
      await tester.pump();
      expect(find.text(_pillLabel(start)), findsOneWidget);

      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      expect(find.byKey(DateTimePill.sheetKey), findsOneWidget);
      expect(find.byType(DatePickerDialog), findsNothing);

      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('18'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(
        container.read(mealTrackerProvider).trackedAt,
        DateTime(2026, 11, 18, 12),
      );
      expect(find.byKey(DateTimePill.sheetKey), findsOneWidget);

      await tester.tap(find.byIcon(Icons.access_time_outlined).last);
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(DateTimePill.doneKey));
      await tester.pumpAndSettle();
      final picked = DateTime(2026, 11, 18, 12);
      expect(container.read(mealTrackerProvider).trackedAt, picked);
      expect(find.text(_pillLabel(picked)), findsOneWidget);
    });

    testWidgets('dismissing the date picker changes nothing and opens no '
        'time picker', (tester) async {
      final container = await pump(tester);
      final before = container.read(mealTrackerProvider).trackedAt;
      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsNothing);
      expect(container.read(mealTrackerProvider).trackedAt, before);
    });

    testWidgets('the same day and time confirmed again change nothing (the '
        'seconds stay, the meal is not edited)', (tester) async {
      final container = await pump(tester);
      final start = DateTime(2026, 11, 20, 12, 0, 42);
      container.read(mealTrackerProvider.notifier).setTrackedAt(start);
      await tester.pump();
      final changes = <DateTime>[];
      container.listen(
        mealTrackerProvider.select((s) => s.trackedAt),
        (_, at) => changes.add(at),
      );

      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.access_time_outlined).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(changes, isEmpty);
      expect(container.read(mealTrackerProvider).trackedAt, start);
    });
  });

  testWidgets('the pill reads like the other trackers: Heute, Gestern, an '
      'older day, another year', (tester) async {
    final now = DateTime(2026, 12, 1, 23, 30);
    for (final (at, label) in [
      (DateTime(2026, 12, 1, 23, 26), 'Heute, 23:26'),
      (DateTime(2026, 11, 30, 8, 10), 'Gestern, 08:10'),
      (
        DateTime(2026, 11, 28, 19, 30),
        '${formatDiaryDayLabel(DateTime(2026, 11, 28), now)}, 19:30',
      ),
      (
        DateTime(2025, 11, 24, 9),
        '${formatDiaryDayLabel(DateTime(2025, 11, 24), now)}, 09:00',
      ),
    ]) {
      await tester.pumpWidget(
        germanRouterApp(
          GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => Scaffold(
                  body: DateTimePill(
                    value: at,
                    clock: () => now,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });
}

/// The pill's label for [at], as of now.
String _pillLabel(DateTime at) =>
    '${formatDiaryDayLabel(at, DateTime.now())}, ${formatTime(at)}';

void _photoOnlySaveTests() {
  group('MealTrackerScreen saves with a photo alone', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required FakeMealMediaRepository media,
      required FakeEntryRepository entries,
    }) async {
      tester.view
        ..physicalSize = const Size(1170, 2532)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: _productOverrides(media: media, entries: entries),
      );
      return ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
    }

    BbButton save(WidgetTester tester) =>
        tester.widget<BbButton>(find.byKey(MealTrackerScreen.mealEditSaveKey));

    /// Picks [_png] as the photo and starts its analysis, as the screen does.
    Future<void> pickPhoto(
      WidgetTester tester,
      ProviderContainer container,
    ) async {
      final notifier = container.read(mealTrackerProvider.notifier)
        ..setImage(_png, 'a.png');
      unawaited(notifier.analyzeImage(_png, 'a.png'));
      await tester.pump();
    }

    testWidgets('while the photo is analysed Speichern is enabled; tapped, '
        'it waits (busy) and saves once the ingredients arrive', (
      tester,
    ) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);

      expect(container.read(mealTrackerProvider).ingredients, isEmpty);
      expect(save(tester).onPressed, isNotNull);
      expect(find.byKey(MealTrackerScreen.saveHintKey), findsNothing);

      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();
      expect(save(tester).isLoading, isTrue);
      expect(entries.addedMeals, isEmpty);

      media.answer.complete({
        'title': 'Reisbowl',
        'ingredients': ['Reis', 'Ei'],
      });
      await tester.pumpAndSettle();

      final saved = entries.addedMeals.single;
      expect(saved.title, 'Reisbowl');
      expect(saved.ingredients, ['Reis', 'Ei']);
      expect(find.byType(BbSuccessOverlay), findsOneWidget);
    });

    testWidgets("the success page's Buddy says the analysis' line", (
      tester,
    ) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      media.answer.complete({
        'title': 'Pizza',
        'ingredients': ['Teig', 'Käse'],
        'buddyLine': 'Pizza! Ich hab extra Platz gelassen.',
      });
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pumpAndSettle();

      expect(find.byType(BbSuccessOverlay), findsOneWidget);
      expect(
        await _successBubble(tester),
        'Pizza! Ich hab extra Platz gelassen.',
      );
    });

    testWidgets('without a photo the Buddy says a line of the meal pool', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      final container = await pump(
        tester,
        media: FakeMealMediaRepository(),
        entries: entries,
      );
      container.read(mealTrackerProvider.notifier)
        ..setTitle('Brot')
        ..addIngredient('Brot');
      await tester.pump();

      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pumpAndSettle();

      expect(find.byType(BbSuccessOverlay), findsOneWidget);
      expect(BuddyCopy.meal, contains(await _successBubble(tester)));
    });

    testWidgets('a failed analysis saves nothing: the form stays and says an '
        'ingredient is needed', (tester) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();

      media.answer.completeError(Exception('analysis down'));
      await tester.pumpAndSettle();

      expect(entries.addedMeals, isEmpty);
      expect(save(tester).isLoading, isFalse);
      expect(save(tester).onPressed, isNull);
      expect(find.text(MealTrackerScreen.savePhotoHint), findsOneWidget);
      expect(find.byKey(MealTrackerScreen.analysisRetryKey), findsOneWidget);
      expect(container.read(mealTrackerProvider).imageBytes, isNotNull);
    });

    testWidgets('an analysis that found nothing saves nothing either', (
      tester,
    ) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();

      media.answer.complete({'title': 'X', 'ingredients': <String>[]});
      await tester.pumpAndSettle();

      expect(entries.addedMeals, isEmpty);
      expect(find.text(MealTrackerScreen.savePhotoHint), findsOneWidget);
    });

    testWidgets('a photo replaced while the save waits: it saves with the new '
        'photo\'s ingredients', (tester) async {
      final media = _QueuedMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();

      await pickPhoto(tester, container);
      // The first photo's late answer is dropped and saves nothing.
      media.answers[0].complete({
        'title': 'Alt',
        'ingredients': ['Brot'],
      });
      await tester.pump();
      expect(entries.addedMeals, isEmpty);
      expect(save(tester).isLoading, isTrue);

      media.answers[1].complete({
        'title': 'Neu',
        'ingredients': ['Reis'],
      });
      await tester.pumpAndSettle();
      expect(entries.addedMeals.single.title, 'Neu');
      expect(entries.addedMeals.single.ingredients, ['Reis']);
    });

    testWidgets('typed ingredients and a failed analysis: the waiting save '
        'still saves them', (tester) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      container.read(mealTrackerProvider.notifier)
        ..setTitle('Mittag')
        ..addIngredient('Reis');
      await tester.pump();
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();
      expect(entries.addedMeals, isEmpty);

      media.answer.completeError(Exception('analysis down'));
      await tester.pumpAndSettle();

      expect(entries.addedMeals.single.ingredients, ['Reis']);
      expect(entries.addedMeals.single.title, 'Mittag');
    });

    testWidgets('typed ingredients and the photo removed while the save '
        'waits: it saves them, without the photo', (tester) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      container.read(mealTrackerProvider.notifier)
        ..setTitle('Mittag')
        ..addIngredient('Reis');
      await tester.pump();
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();

      container.read(mealTrackerProvider.notifier).clearImage();
      await tester.pumpAndSettle();

      expect(entries.addedMeals.single.ingredients, ['Reis']);
      expect(entries.addedMeals.single.imageUrl, isNull);
      media.answer.complete({'title': 'X', 'ingredients': <String>[]});
    });

    testWidgets('while the save waits, title, ingredients and note rest', (
      tester,
    ) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();

      for (final finder in [
        find.byKey(MealTrackerScreen.mealTrackerTitleKey),
        find.byType(IngredientSearch),
        find.byType(NoteRow),
      ]) {
        final ignoring = tester
            .widgetList<IgnorePointer>(
              find.ancestor(of: finder, matching: find.byType(IgnorePointer)),
            )
            .any((p) => p.ignoring);
        expect(ignoring, isTrue, reason: '$finder');
      }
      await tester.tap(find.text('+ Hinzufügen'), warnIfMissed: false);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(IngredientSearch),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );

      media.answer.complete({
        'title': 'Reisbowl',
        'ingredients': ['Reis'],
      });
      await tester.pumpAndSettle();
      expect(entries.addedMeals.single.ingredients, ['Reis']);
      expect(container.read(mealTrackerProvider).showSuccess, isTrue);
    });

    testWidgets('a tap racing a failed analysis saves no meal without '
        'ingredients', (tester) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      // The button as built while the photo was still analysed.
      final onPressed = save(tester).onPressed!;
      media.answer.completeError(Exception('analysis down'));
      await tester.pump();
      expect(container.read(mealTrackerProvider).isAnalyzing, isFalse);

      onPressed();
      await tester.pumpAndSettle();
      expect(entries.addedMeals, isEmpty);
      expect(find.text('Gib deiner Mahlzeit einen Namen'), findsNothing);
      expect(find.byType(MealTrackerScreen), findsOneWidget);
    });

    testWidgets('a saved photo without ingredients gets the neutral hint, '
        'not the analysis one', (tester) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      container
          .read(mealTrackerProvider.notifier)
          .prefillFromRecipe(
            const MealPrefill(
              title: 'Bowl',
              ingredients: [],
              imageUrl: 'user/bowl.jpg',
            ),
          );
      await tester.pump();
      expect(find.text(MealTrackerScreen.saveHint), findsOneWidget);
      expect(find.text(MealTrackerScreen.savePhotoHint), findsNothing);
    });

    testWidgets('an analysis that never answers ends after 30 s as offline, '
        'and the waiting save ends with it', (tester) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();
      expect(save(tester).isLoading, isTrue);

      await tester.pump(MealTrackerNotifier.analysisTimeout);
      await tester.pump();
      final state = container.read(mealTrackerProvider);
      expect(state.isAnalyzing, isFalse);
      expect(state.analysisOutcome, AnalysisOutcome.offline);
      expect(save(tester).isLoading, isFalse);
      expect(entries.addedMeals, isEmpty);
    });

    testWidgets('a photo removed while the save waits saves nothing', (
      tester,
    ) async {
      final media = _HangingMediaRepository();
      final entries = FakeEntryRepository();
      final container = await pump(tester, media: media, entries: entries);
      await pickPhoto(tester, container);
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pump();

      container.read(mealTrackerProvider.notifier).clearImage();
      await tester.pump();
      media.answer.complete({
        'title': 'Reisbowl',
        'ingredients': ['Reis'],
      });
      await tester.pumpAndSettle();

      expect(entries.addedMeals, isEmpty);
      expect(save(tester).isLoading, isFalse);
      expect(find.text(MealTrackerScreen.saveHint), findsOneWidget);
    });
  });
}

void main() {
  _titleTests();
  _productTests();
  _explainTests();
  _recentTests();
  _pillTests();
  _photoOnlySaveTests();
  group('MealTrackerScreen edit mode', () {
    testWidgets('seeds the form from the meal', (tester) async {
      final meal = _seededMeal();
      final fakeEntries = FakeEntryRepository();

      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: [
          entriesProviderSeededWith([meal]),
          entryRepositoryProvider.overrideWithValue(fakeEntries),
          ingredientRepositoryProvider.overrideWithValue(
            FakeIngredientRepository(),
          ),
          mealMediaRepositoryProvider.overrideWithValue(
            FakeMealMediaRepository(),
          ),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );

      // Title text is rendered inside the AppBar titleWidget.
      expect(find.text('Pasta Bolognese'), findsWidgets);
      // Ingredients appear as chips in the ingredient search section.
      expect(find.text('Nudeln'), findsOneWidget);
      expect(find.text('Tomatensoße'), findsOneWidget);
    });

    testWidgets(
      'save with no changes pops silently without calling updateMeal',
      (tester) async {
        final meal = _seededMeal();
        final fakeEntries = FakeEntryRepository();

        await _pumpEditScreen(
          tester,
          mealId: 'meal-42',
          overrides: [
            entriesProviderSeededWith([meal]),
            entryRepositoryProvider.overrideWithValue(fakeEntries),
            ingredientRepositoryProvider.overrideWithValue(
              FakeIngredientRepository(),
            ),
            mealMediaRepositoryProvider.overrideWithValue(
              FakeMealMediaRepository(),
            ),
            currentUserIdProvider.overrideWithValue('user-1'),
          ],
        );

        await tester.ensureVisible(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
        await tester.pumpAndSettle();

        // Popped back to the home sentinel.
        expect(find.byType(MealTrackerScreen), findsNothing);
        expect(find.text('home-sentinel'), findsOneWidget);
        // No network round-trip happened.
        expect(fakeEntries.updatedMeals, isEmpty);
        expect(fakeEntries.addedMeals, isEmpty);
        expect(find.text('Änderung gespeichert.'), findsNothing);
      },
    );

    testWidgets(
      'save after a title change calls updateMeal with the new title and pops',
      (tester) async {
        final meal = _seededMeal();
        final fakeEntries = FakeEntryRepository();

        await _pumpEditScreen(
          tester,
          mealId: 'meal-42',
          overrides: [
            entriesProviderSeededWith([meal]),
            entryRepositoryProvider.overrideWithValue(fakeEntries),
            ingredientRepositoryProvider.overrideWithValue(
              FakeIngredientRepository(),
            ),
            mealMediaRepositoryProvider.overrideWithValue(
              FakeMealMediaRepository(),
            ),
            currentUserIdProvider.overrideWithValue('user-1'),
          ],
        );

        // Enter edit mode on the title by tapping the existing title row.
        await tester.tap(find.byKey(MealTrackerScreen.mealTrackerTitleKey));
        await tester.pumpAndSettle();

        // Replace the title text in the now-visible TextField.
        await tester.enterText(find.byType(TextField).first, 'Pasta Carbonara');
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
        await tester.pumpAndSettle();

        expect(fakeEntries.updatedMeals, hasLength(1));
        final saved = fakeEntries.updatedMeals.single;
        expect(saved.id, 'meal-42');
        expect(saved.title, 'Pasta Carbonara');
        expect(fakeEntries.addedMeals, isEmpty);

        // Screen popped.
        expect(find.byType(MealTrackerScreen), findsNothing);
        expect(find.text('home-sentinel'), findsOneWidget);
        // The page it lands on says it was saved.
        expect(find.text('Änderung gespeichert.'), findsOneWidget);
      },
    );

    testWidgets('an edit that waits on the phone says so', (tester) async {
      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: [
          entriesProviderSeededWith([_seededMeal()]),
          entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
          entryWriterProvider.overrideWithValue(_OfflineWriter()),
          ingredientRepositoryProvider.overrideWithValue(
            FakeIngredientRepository(),
          ),
          mealMediaRepositoryProvider.overrideWithValue(
            FakeMealMediaRepository(),
          ),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );
      await tester.tap(find.byKey(MealTrackerScreen.mealTrackerTitleKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Pasta Carbonara');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pumpAndSettle();

      expect(find.byType(MealTrackerScreen), findsNothing);
      expect(find.text(ErrorCopy.savedOnPhone), findsOneWidget);
      expect(find.text('Änderung gespeichert.'), findsNothing);
    });

    testWidgets('clearing the note of an edited meal saves none', (
      tester,
    ) async {
      final fakeEntries = FakeEntryRepository();
      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: [
          entriesProviderSeededWith([
            _seededMeal().copyWith(notes: 'im Restaurant'),
          ]),
          entryRepositoryProvider.overrideWithValue(fakeEntries),
          ingredientRepositoryProvider.overrideWithValue(
            FakeIngredientRepository(),
          ),
          mealMediaRepositoryProvider.overrideWithValue(
            FakeMealMediaRepository(),
          ),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );
      expect(find.text('im Restaurant'), findsOneWidget);

      await tester.enterText(find.byKey(NoteField.fieldKey), '   ');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pumpAndSettle();

      expect(fakeEntries.updatedMeals.single.notes, isNull);
    });

    testWidgets(
      'save after an ingredient change persists the new list and pops',
      (tester) async {
        final meal = _seededMeal();
        final fakeEntries = FakeEntryRepository();

        await _pumpEditScreen(
          tester,
          mealId: 'meal-42',
          overrides: [
            entriesProviderSeededWith([meal]),
            entryRepositoryProvider.overrideWithValue(fakeEntries),
            ingredientRepositoryProvider.overrideWithValue(
              FakeIngredientRepository(),
            ),
            mealMediaRepositoryProvider.overrideWithValue(
              FakeMealMediaRepository(),
            ),
            currentUserIdProvider.overrideWithValue('user-1'),
          ],
        );

        // IngredientSearch has a search-field; adding bypasses search by
        // calling the notifier directly via the container — simpler than
        // driving the autocomplete UI in this test.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );
        container.read(mealTrackerProvider.notifier).addIngredient('Parmesan');
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
        await tester.pumpAndSettle();

        expect(fakeEntries.updatedMeals, hasLength(1));
        final saved = fakeEntries.updatedMeals.single;
        expect(saved.id, 'meal-42');
        expect(
          saved.ingredients,
          containsAll(['Nudeln', 'Tomatensoße', 'Parmesan']),
        );
        expect(fakeEntries.addedMeals, isEmpty);
        expect(find.text('home-sentinel'), findsOneWidget);
        // Edits are not new logs: the Buddy does not react.
        expect(container.read(buddyEventsProvider), isNull);
      },
    );

    testWidgets('edit-mode save stays on screen when updateMeal fails', (
      tester,
    ) async {
      final meal = _seededMeal();
      final failingEntries = FakeEntryRepository(throwOnUpdate: true);

      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: [
          entriesProviderSeededWith([meal]),
          entryRepositoryProvider.overrideWithValue(failingEntries),
          ingredientRepositoryProvider.overrideWithValue(
            FakeIngredientRepository(),
          ),
          mealMediaRepositoryProvider.overrideWithValue(
            FakeMealMediaRepository(),
          ),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );

      // Force a dirty state so save attempts a write.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
      container.read(mealTrackerProvider.notifier).addIngredient('Parmesan');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.tap(find.byKey(MealTrackerScreen.mealEditSaveKey));
      await tester.pumpAndSettle();

      // Error SnackBar surfaced, screen did NOT pop.
      expect(
        find.text('Speichern hat nicht geklappt. Versuch es bitte nochmal.'),
        findsOneWidget,
      );
      expect(find.byType(MealTrackerScreen), findsOneWidget);
      expect(find.text('home-sentinel'), findsNothing);
    });

    testWidgets(
      'unknown mealId renders the "Mahlzeit nicht gefunden" fallback',
      (tester) async {
        await _pumpEditScreen(
          tester,
          mealId: 'gone-meal',
          overrides: [
            entriesProviderSeededWith(const []),
            entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
            ingredientRepositoryProvider.overrideWithValue(
              FakeIngredientRepository(),
            ),
            mealMediaRepositoryProvider.overrideWithValue(
              FakeMealMediaRepository(),
            ),
            currentUserIdProvider.overrideWithValue('user-1'),
          ],
        );

        expect(find.text('Mahlzeit nicht gefunden'), findsOneWidget);
      },
    );
  });

  group('MealTrackerScreen discard-changes guard', () {
    List<Override> defaultOverrides(MealEntry meal) => [
      entriesProviderSeededWith([meal]),
      entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
      ingredientRepositoryProvider.overrideWithValue(
        FakeIngredientRepository(),
      ),
      mealMediaRepositoryProvider.overrideWithValue(FakeMealMediaRepository()),
      currentUserIdProvider.overrideWithValue('user-1'),
    ];

    testWidgets('back with unsaved changes shows the discard dialog', (
      tester,
    ) async {
      final meal = _seededMeal();
      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: defaultOverrides(meal),
      );

      // Dirty the state without touching the title controller (title is only
      // synced at save-time), so isDirty flips to true.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
      container.read(mealTrackerProvider.notifier).addIngredient('Speck');
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      expect(find.text('Deine Änderungen gehen verloren.'), findsOneWidget);
      expect(find.text('Weiter bearbeiten'), findsOneWidget);
      expect(find.text('Verwerfen'), findsOneWidget);
      // Screen still present behind the dialog.
      expect(find.byType(MealTrackerScreen), findsOneWidget);
    });

    testWidgets(
      'tapping "Weiter bearbeiten" closes the dialog and stays on the screen',
      (tester) async {
        final meal = _seededMeal();
        await _pumpEditScreen(
          tester,
          mealId: 'meal-42',
          overrides: defaultOverrides(meal),
        );

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );
        container.read(mealTrackerProvider.notifier).addIngredient('Speck');
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Weiter bearbeiten'));
        await tester.pumpAndSettle();

        expect(find.text('Änderungen verwerfen?'), findsNothing);
        expect(find.byType(MealTrackerScreen), findsOneWidget);
        expect(find.text('home-sentinel'), findsNothing);
      },
    );

    testWidgets('tapping "Verwerfen" pops the screen', (tester) async {
      final meal = _seededMeal();
      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: defaultOverrides(meal),
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MealTrackerScreen)),
        listen: false,
      );
      container.read(mealTrackerProvider.notifier).addIngredient('Speck');
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();

      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.byType(MealTrackerScreen), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('saving an edit with a time in the future is refused', (
      tester,
    ) async {
      final meal = _seededMeal();
      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: defaultOverrides(meal),
      );
      ProviderScope.containerOf(
            tester.element(find.byType(MealTrackerScreen)),
            listen: false,
          )
          .read(mealTrackerProvider.notifier)
          .setTrackedAt(DateTime.now().add(const Duration(days: 1)));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();

      expect(find.text(futureTimeMessage), findsOneWidget);
      expect(find.byType(MealTrackerScreen), findsOneWidget);
      // An edit that saved would have closed the screen.
    });

    testWidgets('back with no unsaved changes pops silently', (tester) async {
      final meal = _seededMeal();
      await _pumpEditScreen(
        tester,
        mealId: 'meal-42',
        overrides: defaultOverrides(meal),
      );

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.byType(MealTrackerScreen), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });
  });

  group('MealTrackerScreen new meal', () {
    List<Override> overrides() => [
      entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
      ingredientRepositoryProvider.overrideWithValue(
        FakeIngredientRepository(),
      ),
      mealMediaRepositoryProvider.overrideWithValue(FakeMealMediaRepository()),
      userRecipeRepositoryProvider.overrideWithValue(
        FakeUserRecipeRepository(),
      ),
      currentUserIdProvider.overrideWithValue('user-1'),
    ];

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(MealTrackerScreen)),
          listen: false,
        );

    testWidgets('back with an ingredient added asks before discarding', (
      tester,
    ) async {
      await _pumpEditScreen(tester, mealId: null, overrides: overrides());
      containerOf(
        tester,
      ).read(mealTrackerProvider.notifier).addIngredient('Haferflocken');
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('saving an unnamed meal: the name sheet suggests a name from '
        'the first two ingredients and saves it in one tap', (tester) async {
      final entries = FakeEntryRepository();
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: [
          entryRepositoryProvider.overrideWithValue(entries),
          ingredientRepositoryProvider.overrideWithValue(
            FakeIngredientRepository(),
          ),
          mealMediaRepositoryProvider.overrideWithValue(
            FakeMealMediaRepository(),
          ),
          userRecipeRepositoryProvider.overrideWithValue(
            FakeUserRecipeRepository(),
          ),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );
      final notifier = containerOf(tester).read(mealTrackerProvider.notifier);
      notifier.addIngredient('Reis');
      notifier.addIngredient('Hähnchen');
      notifier.addIngredient('Brokkoli');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final field = tester.widget<TextField>(
        find.byKey(kMealTitleSheetFieldKey),
      );
      expect(field.controller!.text, 'Reis mit Hähnchen');

      await tester.tap(find.byKey(kMealTitleSheetSubmitKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(entries.addedMeals.single.title, 'Reis mit Hähnchen');
    });

    testWidgets('a meal started from a recipe has a title: no name sheet', (
      tester,
    ) async {
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: overrides(),
        recipe: const MealPrefill(title: 'Porridge', ingredients: ['Hafer']),
      );

      await tester.ensureVisible(find.text('Speichern'));
      await tester.tap(find.text('Speichern'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byKey(kMealTitleSheetFieldKey), findsNothing);
    });

    testWidgets('back from an empty new meal leaves silently', (tester) async {
      await _pumpEditScreen(tester, mealId: null, overrides: overrides());

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('back from an unchanged meal started from a recipe leaves '
        'silently', (tester) async {
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: overrides(),
        recipe: const MealPrefill(title: 'Porridge', ingredients: ['Hafer']),
      );

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.text('home-sentinel'), findsOneWidget);
    });

    testWidgets('a meal started from a recipe and then changed asks', (
      tester,
    ) async {
      await _pumpEditScreen(
        tester,
        mealId: null,
        overrides: overrides(),
        recipe: const MealPrefill(title: 'Porridge', ingredients: ['Hafer']),
      );
      containerOf(
        tester,
      ).read(mealTrackerProvider.notifier).addIngredient('Banane');
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    });
  });

  group('MealTrackerScreen success screen: flagged ingredients', () {
    model.IngredientSuggestionGroup groupFor(String name, String mealId) =>
        testSuggestionGroup(
          ingredientId: 'ing-$name',
          ingredientName: name,
        ).copyWith(
          meals: [
            model.MealDetail(
              id: mealId,
              title: 'Bowl',
              trackedAt: DateTime(2026, 11, 27, 12),
            ),
          ],
        );

    Future<ProviderContainer> pumpSuccess(
      WidgetTester tester,
      List<model.IngredientSuggestionGroup> groups,
    ) async {
      final container = ProviderContainer.test(
        overrides: [
          entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
          ingredientRepositoryProvider.overrideWithValue(
            FakeIngredientRepository(groups: groups),
          ),
          mealMediaRepositoryProvider.overrideWithValue(
            FakeMealMediaRepository(),
          ),
          buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
          userRecipeRepositoryProvider.overrideWithValue(
            FakeUserRecipeRepository(),
          ),
          currentUserIdProvider.overrideWithValue('user-1'),
        ],
      );
      final router = GoRouter(
        initialLocation: '/meal-tracker',
        routes: [
          GoRoute(
            path: '/meal-tracker',
            builder: (_, _) => const MealTrackerScreen(),
          ),
          GoRoute(
            path: RoutePaths.ingredientSuggestions,
            builder: (_, _) =>
                const Scaffold(body: Text('alternatives-sentinel')),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: germanRouterApp(router),
        ),
      );
      await tester.pumpAndSettle();
      container
          .read(mealTrackerProvider.notifier)
          .markShowSuccess(savedMealId: 'meal-1');
      // The success screen's Buddy animates forever: no pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      return container;
    }

    testWidgets('success screen: groups for the meal arrive while it is up '
        '→ the line and the link appear', (tester) async {
      final container = await pumpSuccess(tester, [
        groupFor('Zwiebel', 'meal-1'),
        groupFor('Knoblauch', 'meal-1'),
        groupFor('Lauch', 'other-meal'),
      ]);
      const line =
          'Knoblauch und Zwiebel könnten deinem Bauch zu schaffen machen.';
      expect(find.text(line), findsNothing);

      await container
          .read(ingredientSuggestionProvider.notifier)
          .fetchSuggestions();
      await tester.pump();

      expect(find.text(line), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(line)).dy,
        lessThan(tester.getTopLeft(find.text('Trinken eintragen')).dy),
      );

      await tester.tap(find.text('Alternativen ansehen ›'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('alternatives-sentinel'), findsOneWidget);
    });

    testWidgets('success screen: no groups → no line, no placeholder', (
      tester,
    ) async {
      final container = await pumpSuccess(tester, [
        groupFor('Lauch', 'other-meal'),
      ]);
      await container
          .read(ingredientSuggestionProvider.notifier)
          .fetchSuggestions();
      await tester.pump();

      expect(find.textContaining('zu schaffen machen'), findsNothing);
      expect(find.text('Alternativen ansehen ›'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Trinken eintragen'), findsOneWidget);
    });
  });
}

/// Today at [hour]:00 minus [days] (wall clock), never in the future.
DateTime _ago(int days, {int? hour}) {
  final now = DateTime.now();
  final at = DateTime(now.year, now.month, now.day - days, hour ?? now.hour);
  return at.isAfter(now) ? now : at;
}

void _recentTests() {
  group('MealTrackerScreen „Zuletzt gegessen"', () {
    final bowl = MealEntry(
      id: 'r1',
      trackedAt: _ago(1),
      title: 'Bowl',
      ingredients: const ['Reis', 'Tofu', 'Brokkoli', 'Sesam'],
      imageUrl: 'user/bowl.jpg',
    );

    /// Bowl three times in this slot, Toast once.
    List<MealEntry> recent() => [
      bowl,
      bowl.copyWith(id: 'r2', trackedAt: _ago(2)),
      bowl.copyWith(id: 'r3', trackedAt: _ago(3)),
      MealEntry(
        id: 'r4',
        trackedAt: _ago(4),
        title: 'Toast',
        ingredients: const ['Brot'],
      ),
    ];

    List<Override> overrides(
      FakeEntryRepository entries, {
      bool queued = false,
      List<MealEntry>? meals,
      List<UserRecipe> recipes = const [],
    }) => [
      entryRepositoryProvider.overrideWithValue(
        entries..seedResult(
          testEntryQueryResult(
            meals: meals == null ? recent() : [testMealEntry(), ...meals],
          ),
        ),
      ),
      ingredientRepositoryProvider.overrideWithValue(
        FakeIngredientRepository(),
      ),
      mealMediaRepositoryProvider.overrideWithValue(FakeMealMediaRepository()),
      buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
      userRecipeRepositoryProvider.overrideWithValue(
        FakeUserRecipeRepository(seed: recipes),
      ),
      currentUserIdProvider.overrideWithValue('user-1'),
      if (queued) entryWriterProvider.overrideWithValue(QueuedEntryWriter()),
    ];

    /// The tracker ([screen], a new meal by default) pushed over
    /// `page:/from`, so that closing it is visible.
    Future<ProviderContainer> pump(
      WidgetTester tester,
      FakeEntryRepository entries, {
      bool queued = false,
      List<MealEntry>? meals,
      List<UserRecipe> recipes = const [],
      MealTrackerScreen screen = const MealTrackerScreen(),
      bool setView = true,
    }) async {
      SharedPreferences.setMockInitialValues({});
      if (setView) {
        tester.view
          ..physicalSize = const Size(1170, 2532)
          ..devicePixelRatio = 3;
      }
      addTearDown(tester.view.reset);
      final container = ProviderContainer.test(
        overrides: overrides(
          entries,
          queued: queued,
          meals: meals,
          recipes: recipes,
        ),
      );
      final router = GoRouter(
        initialLocation: '/from',
        routes: [
          ...stubRoutes(['/from', RoutePaths.dashboard]),
          GoRoute(path: '/track', builder: (_, _) => screen),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: germanRouterApp(router),
        ),
      );
      router.push('/track');
      await tester.pumpAndSettle();
      return container;
    }

    /// Types [text] into the title, still focused (not committed yet).
    Future<void> typeTitle(WidgetTester tester, String text) async {
      final title = find.byKey(MealTrackerScreen.mealTrackerTitleKey);
      await tester.ensureVisible(title);
      await tester.tap(title);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: title, matching: find.byType(TextField)),
        text,
      );
      await tester.pump();
    }

    Future<void> tapRepeat(WidgetTester tester, [int index = 0]) async {
      await tester.tap(find.byKey(RecentMealsSection.repeatKey(index)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
    }

    testWidgets('below the photo card: the meals of the last 14 days, the '
        'usual one first, labelled „Oft um diese Zeit"', (tester) async {
      await pump(tester, FakeEntryRepository());

      expect(find.text('Zuletzt gegessen'), findsOneWidget);
      expect(find.text('Was hast du gegessen?'), findsOneWidget);
      expect(find.byKey(RecentMealsSection.repeatKey(0)), findsOneWidget);
      expect(find.byKey(RecentMealsSection.repeatKey(1)), findsOneWidget);
      expect(find.byKey(RecentMealsSection.repeatKey(2)), findsNothing);
      expect(find.text('Reis, Tofu und Brokkoli'), findsOneWidget);
      expect(find.text('Oft um diese Zeit'), findsOneWidget);
      final bowlY = tester.getTopLeft(find.text('Bowl')).dy;
      expect(bowlY, lessThan(tester.getTopLeft(find.text('Toast')).dy));
      expect(
        bowlY,
        greaterThan(tester.getBottomLeft(find.byType(MealImageSection)).dy),
      );
      expect(
        tester.getTopLeft(find.text('Toast')).dy,
        lessThan(tester.getTopLeft(find.byType(IngredientSearch)).dy),
      );
    });

    group('goes once another way is taken', () {
      Future<void> expectGone(WidgetTester tester) async {
        await tester.pumpAndSettle();
        expect(find.text('Zuletzt gegessen'), findsNothing);
        expect(find.byKey(RecentMealsSection.repeatKey(0)), findsNothing);
      }

      testWidgets('an ingredient', (tester) async {
        final container = await pump(tester, FakeEntryRepository());
        expect(find.text('Zuletzt gegessen'), findsOneWidget);
        container.read(mealTrackerProvider.notifier).addIngredient('Apfel');
        await expectGone(tester);
      });

      testWidgets('a photo', (tester) async {
        final container = await pump(tester, FakeEntryRepository());
        container.read(mealTrackerProvider.notifier).setImage(_png, 'a.png');
        await expectGone(tester);
      });

      testWidgets('a recipe', (tester) async {
        final container = await pump(tester, FakeEntryRepository());
        container
            .read(mealTrackerProvider.notifier)
            .prefillFromRecipe(
              const MealPrefill(title: 'Reisbowl', ingredients: ['Reis']),
            );
        await expectGone(tester);
      });

      testWidgets('a product (what the barcode finder applies)', (
        tester,
      ) async {
        final container = await pump(tester, FakeEntryRepository());
        container.read(mealTrackerProvider.notifier).applyProduct(_product);
        await expectGone(tester);
      });

      testWidgets('a recipe from the „Rezept" option', (tester) async {
        final container = await pump(
          tester,
          FakeEntryRepository(),
          recipes: [testUserRecipe()],
        );
        await tester.tap(find.text('Rezept'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Curry mit Reis').last);
        await tester.pumpAndSettle();
        expect(container.read(mealTrackerProvider).ingredients, [
          'Reis',
          'Curry',
        ]);
        await expectGone(tester);
      });

      testWidgets('the first ingredient added through the search: the '
          'search stays open and focused for the next one', (tester) async {
        final container = await pump(tester, FakeEntryRepository());
        expect(find.text('Zuletzt gegessen'), findsOneWidget);
        await tester.ensureVisible(find.text('+ Hinzufügen'));
        await tester.tap(find.text('+ Hinzufügen'));
        await tester.pumpAndSettle();
        final field = find.descendant(
          of: find.byType(IngredientSearch),
          matching: find.byType(TextField),
        );
        await tester.enterText(field, 'Apfel');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
        // Return adds the catalog's exact match (the fake catalog has it).
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(container.read(mealTrackerProvider).ingredients, ['Apfel']);
        expect(find.text('Zuletzt gegessen'), findsNothing);
        expect(field, findsOneWidget);
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        // Still searching: the save hint keeps out of the way.
        expect(find.byKey(MealTrackerScreen.saveHintKey), findsNothing);
      });

      testWidgets('a typed title alone keeps it', (tester) async {
        final container = await pump(tester, FakeEntryRepository());
        container.read(mealTrackerProvider.notifier).setTitle('Pizza');
        await tester.pumpAndSettle();
        expect(find.text('Zuletzt gegessen'), findsOneWidget);
      });
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('fits a 360×640 phone at text scale $scale: title, pill, '
          'the four options in one row, recent meals; nothing overflows and '
          'Speichern sits above the navigation bar', (tester) async {
        tester.view
          ..physicalSize = const Size(720, 1280)
          ..devicePixelRatio = 2
          ..padding = const FakeViewPadding(top: 48, bottom: 96)
          ..viewPadding = const FakeViewPadding(top: 48, bottom: 96);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final errors = await collectFlutterErrors(
          () => pump(
            tester,
            FakeEntryRepository(),
            recipes: [testUserRecipe()],
            setView: false,
          ),
        );
        expect(verticalOverflows(errors), isEmpty);

        final labels = ['Kamera', 'Galerie', 'Barcode', 'Rezept'];
        final rows = {
          for (final l in labels) tester.getCenter(find.text(l)).dy.round(),
        };
        expect(rows, hasLength(1), reason: 'one row of four');
        expect(find.byType(DateTimePill), findsOneWidget);
        expect(find.text('Zuletzt gegessen'), findsOneWidget);

        // 640 high, 48 of it the navigation bar.
        final save = tester.getRect(
          find.byKey(MealTrackerScreen.mealEditSaveKey),
        );
        expect(save.bottom, lessThanOrEqualTo(640 - 48));
        expect(save.top, greaterThan(0));
      });
    }

    testWidgets('hidden when nothing was eaten lately', (tester) async {
      // Only the fixture's meal from March: outside the 14 days.
      await pump(tester, FakeEntryRepository(), meals: const []);
      expect(find.text('Zuletzt gegessen'), findsNothing);
      expect(find.byKey(RecentMealsSection.repeatKey(0)), findsNothing);
    });

    testWidgets('not in edit mode (and not even fetched)', (tester) async {
      final container = await pump(
        tester,
        FakeEntryRepository(),
        // Without the photo: its shimmer never settles.
        screen: MealTrackerScreen(
          mealId: bowl.id,
          initial: bowl.copyWith(imageUrl: null),
        ),
      );
      expect(find.text('Zuletzt gegessen'), findsNothing);
      expect(container.read(recentMealsProvider.exists), isFalse);
    });

    testWidgets(
      '„Nochmal" saves the meal (by default now, no photo), closes without the '
      'success screen and shows the undo snack',
      (tester) async {
        final entries = FakeEntryRepository();
        final container = await pump(tester, entries);
        final before = DateTime.now();

        await tester.tap(find.byKey(RecentMealsSection.repeatKey(0)));
        for (var ms = 0; ms < 1200; ms += 16) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(find.byType(BbSuccessOverlay), findsNothing, reason: '$ms ms');
        }

        final saved = entries.addedMeals.single;
        expect(saved.title, 'Bowl');
        expect(saved.ingredients, bowl.ingredients);
        expect(saved.imageUrl, isNull);
        expect(saved.id, isNot(bowl.id));
        expect(
          saved.trackedAt.difference(before).inMinutes.abs(),
          lessThanOrEqualTo(1),
        );
        expect(container.read(buddyEventsProvider)?.kind, EntryKind.meal);
        expect(find.byType(MealTrackerScreen), findsNothing);
        expect(find.text('page:/from'), findsOneWidget);
        expect(find.text('Bowl eingetragen.'), findsOneWidget);
        expect(find.text('Rückgängig'), findsOneWidget);
        expect(find.text('Änderungen verwerfen?'), findsNothing);
      },
    );

    testWidgets('„Nochmal" on a meal being typed asks first; „Weiter '
        'bearbeiten" saves nothing and keeps it', (tester) async {
      final entries = FakeEntryRepository();
      final container = await pump(tester, entries);
      container.read(mealTrackerProvider.notifier).setTitle('Pizza');
      await tester.pump();

      await tester.tap(find.byKey(RecentMealsSection.repeatKey(0)));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      expect(find.text('Deine Änderungen gehen verloren.'), findsOneWidget);
      await tester.tap(find.text('Weiter bearbeiten'));
      await tester.pumpAndSettle();

      expect(entries.addedMeals, isEmpty);
      expect(find.byType(MealTrackerScreen), findsOneWidget);
      expect(container.read(mealTrackerProvider).title, 'Pizza');
    });

    testWidgets('„Nochmal" on a meal being typed: „Verwerfen" logs the '
        'recent meal and closes', (tester) async {
      final entries = FakeEntryRepository();
      final container = await pump(tester, entries);
      container.read(mealTrackerProvider.notifier).setTitle('Pizza');
      await tester.pump();

      await tester.tap(find.byKey(RecentMealsSection.repeatKey(0)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();

      expect(entries.addedMeals.single.title, 'Bowl');
      expect(find.byType(MealTrackerScreen), findsNothing);
      expect(find.text('page:/from'), findsOneWidget);
      expect(find.text('Bowl eingetragen.'), findsOneWidget);
    });

    testWidgets('„Nochmal" saves at the chosen time', (tester) async {
      final entries = FakeEntryRepository();
      final container = await pump(tester, entries);
      final chosen = DateTime.now().subtract(const Duration(hours: 1));
      container.read(mealTrackerProvider.notifier).setTrackedAt(chosen);
      await tester.pumpAndSettle();
      expect(find.text(_pillLabel(chosen)), findsOne);

      await tapRepeat(tester);

      expect(entries.addedMeals.single.trackedAt, chosen);
      expect(find.text('Bowl eingetragen.'), findsOneWidget);
    });

    testWidgets('„Nochmal" at a time in the future is refused and not saved', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      final container = await pump(tester, entries);
      container
          .read(mealTrackerProvider.notifier)
          .setTrackedAt(DateTime.now().add(const Duration(days: 2)));
      await tester.pump();

      await tapRepeat(tester);

      expect(entries.addedMeals, isEmpty);
      expect(find.byType(MealTrackerScreen), findsOneWidget);
      expect(find.text('Bowl eingetragen.'), findsNothing);
    });

    testWidgets('„Nochmal" tapped twice while saving saves once', (
      tester,
    ) async {
      final entries = _HangingEntryRepository();
      await pump(tester, entries);

      await tester.tap(find.byKey(RecentMealsSection.repeatKey(0)));
      await tester.pump();
      await tester.tap(
        find.byKey(RecentMealsSection.repeatKey(0)),
        warnIfMissed: false,
      );
      await tester.tap(
        find.byKey(RecentMealsSection.repeatKey(1)),
        warnIfMissed: false,
      );
      // The main Speichern rests too.
      expect(
        tester
            .widget<BbButton>(find.byKey(MealTrackerScreen.mealEditSaveKey))
            .onPressed,
        isNull,
      );
      await tester.pump();
      entries.answer.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(entries.addedMeals, hasLength(1));
      expect(find.text('Bowl eingetragen.'), findsOneWidget);
    });

    testWidgets('„Rückgängig" deletes the new entry and takes back its Buddy '
        'event', (tester) async {
      final entries = FakeEntryRepository();
      final container = await pump(tester, entries);
      await tapRepeat(tester);
      final event = container.read(buddyEventsProvider);
      expect(event?.kind, EntryKind.meal);

      await tester.tap(find.text('Rückgängig'));
      await tester.pump();

      expect(entries.deleted, [('meal', entries.addedMeals.single.id)]);
      // Home never thanks for it.
      expect(container.read(buddyEventsProvider), isNull);
      expect(
        container.read(buddyEventsProvider.notifier).isWithdrawn(event),
        isTrue,
      );
    });

    testWidgets('a failing „Rückgängig" shows the error on the screen below', (
      tester,
    ) async {
      await pump(tester, FakeEntryRepository(throwOnDelete: true));
      await tapRepeat(tester);

      await tester.tap(find.text('Rückgängig'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
      expect(
        find.text(ErrorCopy.actionFailed('Das Rückgängigmachen')),
        findsOneWidget,
      );
    });

    testWidgets('a queued „Nochmal" says it is on the phone, with '
        '„Rückgängig"', (tester) async {
      await pump(tester, FakeEntryRepository(), queued: true);
      await tapRepeat(tester);

      expect(find.text(ErrorCopy.savedOnPhone), findsOneWidget);
      expect(find.text('Bowl eingetragen.'), findsNothing);
      expect(find.text('Rückgängig'), findsOneWidget);
    });

    testWidgets('tapping the row fills the tracker without saving', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      final container = await pump(tester, entries);

      await tester.tap(find.byKey(RecentMealsSection.rowKey(0)));
      await tester.pumpAndSettle();

      final state = container.read(mealTrackerProvider);
      expect(state.title, 'Bowl');
      expect(state.ingredients, bowl.ingredients);
      expect(state.imageUrl, isNull);
      expect(entries.addedMeals, isEmpty);
      expect(find.byType(MealTrackerScreen), findsOneWidget);
    });

    testWidgets('the row over a meal being entered asks first; „Weiter '
        'bearbeiten" keeps it', (tester) async {
      final container = await pump(tester, FakeEntryRepository());
      final notifier = container.read(mealTrackerProvider.notifier);
      // A note: the meal is being entered, and the recent meals stay.
      notifier.setNotes('Mit Freunden');
      await tester.pump();

      await tester.tap(find.byKey(RecentMealsSection.rowKey(0)));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      await tester.tap(find.text('Weiter bearbeiten'));
      await tester.pumpAndSettle();
      expect(container.read(mealTrackerProvider).notes, 'Mit Freunden');

      await tester.tap(find.byKey(RecentMealsSection.rowKey(0)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verwerfen'));
      await tester.pumpAndSettle();
      expect(container.read(mealTrackerProvider).title, 'Bowl');
      expect(container.read(mealTrackerProvider).ingredients, bowl.ingredients);
    });

    testWidgets('a title still being typed counts: the row asks first', (
      tester,
    ) async {
      final container = await pump(tester, FakeEntryRepository());
      await typeTitle(tester, 'Mein Frühstück');

      await tester.ensureVisible(find.byKey(RecentMealsSection.rowKey(0)));
      await tester.tap(find.byKey(RecentMealsSection.rowKey(0)));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      await tester.tap(find.text('Weiter bearbeiten'));
      await tester.pumpAndSettle();
      expect(container.read(mealTrackerProvider).title, 'Mein Frühstück');
    });

    testWidgets('„Nochmal" with a title still being typed asks first', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await pump(tester, entries);
      await typeTitle(tester, 'Mein Frühstück');

      await tester.ensureVisible(find.byKey(RecentMealsSection.repeatKey(0)));
      await tester.tap(find.byKey(RecentMealsSection.repeatKey(0)));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsOneWidget);
      await tester.tap(find.text('Weiter bearbeiten'));
      await tester.pumpAndSettle();
      expect(entries.addedMeals, isEmpty);
    });

    testWidgets('„Nochmal" and the row are named buttons, at least 48 high', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, FakeEntryRepository());

      final repeat = find.bySemanticsLabel('Bowl nochmal eintragen');
      expect(repeat, findsOneWidget);
      expect(tester.getSize(repeat).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(repeat).width, greaterThanOrEqualTo(48));
      final row = tester.getSemantics(find.byKey(RecentMealsSection.rowKey(0)));
      expect(row.label, startsWith('Bowl, Reis, Tofu und Brokkoli'));
      expect(row.rect.height, greaterThanOrEqualTo(48));
      handle.dispose();
    });

    testWidgets('a diary meal to log again: filled, at now, no photo; '
        'unchanged it leaves silently', (tester) async {
      final container = await pump(
        tester,
        FakeEntryRepository(),
        screen: MealTrackerScreen(repeatOf: bowl),
      );

      final state = container.read(mealTrackerProvider);
      expect(state.seed, isNull, reason: 'a new meal, not an edit');
      expect(state.title, 'Bowl');
      expect(state.ingredients, bowl.ingredients);
      expect(state.imageUrl, isNull);
      expect(
        state.trackedAt.difference(DateTime.now()).inMinutes.abs(),
        lessThanOrEqualTo(1),
      );

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Änderungen verwerfen?'), findsNothing);
      expect(find.text('page:/from'), findsOneWidget);
    });
  });
}
