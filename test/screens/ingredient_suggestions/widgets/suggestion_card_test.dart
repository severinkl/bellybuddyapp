import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shimmer/shimmer.dart';

import 'package:belly_buddy/models/alternative_choice.dart';
import 'package:belly_buddy/models/ranked_replacement.dart';
import 'package:belly_buddy/models/ingredient_suggestion_group.dart';
import 'package:belly_buddy/models/replacement_ingredient.dart';
import 'package:belly_buddy/providers/why_line_provider.dart';
import 'package:belly_buddy/screens/ingredient_suggestions/widgets/suggestion_card.dart';
import 'package:belly_buddy/screens/ingredient_suggestions/widgets/suggestion_detail_modal.dart';
import '../../../helpers/purchases_fakes.dart';
import '../../../helpers/reduce_motion.dart';

void main() {
  const tofu = IngredientSuggestionGroup(
    ingredientId: 'ing-tofu',
    ingredientName: 'Tofu',
    mealCount: 1,
    isNew: true,
    suggestionIds: ['s1'],
  );

  testWidgets('an ingredient without an image gets a neutral placeholder, '
      'not a lettuce', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SuggestionCard(group: tofu, onTap: () {}, onDismiss: () {}),
        ),
      ),
    );

    expect(find.text('\u{1F96C}'), findsNothing);
    expect(find.byIcon(Icons.restaurant), findsOneWidget);
  });

  testWidgets('the detail sheet too', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: plusOpenOverrides,
        child: const MaterialApp(
          home: Scaffold(body: SuggestionDetailModal(group: tofu)),
        ),
      ),
    );

    expect(find.text('\u{1F96C}'), findsNothing);
    expect(find.byIcon(Icons.restaurant), findsOneWidget);
  });

  testWidgets('the card says why: its „Weil …" line', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SuggestionCard(
            group: tofu,
            why: 'Weil du Tofu meidest',
            onTap: () {},
            onDismiss: () {},
          ),
        ),
      ),
    );
    expect(find.text('Weil du Tofu meidest'), findsOneWidget);
  });

  testWidgets('the detail sheet says why under the name; none without a '
      'reason', (tester) async {
    for (final why in ['Weil Tofu bei dir auffällt', null]) {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            ...plusOpenOverrides,
            alternativeWhyProvider.overrideWithValue((_) => why),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SuggestionDetailModal(group: tofu)),
          ),
        ),
      );
      expect(
        find.byKey(SuggestionDetailModal.whyKey),
        why == null ? findsNothing : findsOneWidget,
      );
      if (why != null) expect(find.text(why), findsOneWidget);
    }
  });

  testWidgets('an Alternativen card offers „Ausblenden", which dismisses it '
      'like a swipe', (tester) async {
    final handle = tester.ensureSemantics();
    var dismissed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SuggestionCard(
            group: tofu,
            onTap: () {},
            onDismiss: () => dismissed++,
          ),
        ),
      ),
    );

    const action = CustomSemanticsAction(label: 'Ausblenden');
    final actionId = CustomSemanticsAction.getIdentifier(action);
    final card = find.semantics.byPredicate(
      (n) =>
          n.getSemanticsData().customSemanticsActionIds?.contains(actionId) ??
          false,
    );
    expect(card, findsOneWidget);
    tester.semantics.customAction(card, action);
    expect(dismissed, 1);
    handle.dispose();
  });

  testWidgets('an Alternativen card is a button that opens it, one node that '
      'still offers „Ausblenden"', (tester) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SuggestionCard(
            group: tofu,
            onTap: () => opened++,
            onDismiss: () {},
          ),
        ),
      ),
    );

    final actionId = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Ausblenden'),
    );
    final card = tester.getSemantics(find.text('Tofu'));
    expect(card, isSemantics(isButton: true, hasTapAction: true));
    expect(card.getSemanticsData().customSemanticsActionIds, [actionId]);
    tester.semantics.tap(find.semantics.byFlag(SemanticsFlag.isButton));
    expect(opened, 1);
    handle.dispose();
  });

  testWidgets('the card row leaves out the ones that do not fit', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SuggestionCard(
            group: const IngredientSuggestionGroup(
              ingredientId: 'ing-zwiebel',
              ingredientName: 'Zwiebel',
              mealCount: 1,
              isNew: false,
              suggestionIds: ['s1'],
              replacements: [
                RankedReplacement(
                  replacement: ReplacementIngredient(id: 'r1', name: 'Lauch'),
                  verdict: AlternativeChoiceKind.fits,
                  tier: 0,
                ),
                RankedReplacement(
                  replacement: ReplacementIngredient(id: 'r2', name: 'Ingwer'),
                  verdict: AlternativeChoiceKind.skip,
                  tier: 4,
                ),
              ],
            ),
            onTap: () {},
            onDismiss: () {},
          ),
        ),
      ),
    );

    expect(find.text('Lauch'), findsOneWidget);
    expect(find.text('Ingwer'), findsNothing);
  });

  testWidgets(
    'the card title is the ingredient, the chips carry the alternatives',
    (tester) async {
      Future<void> pump(List<String> names) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SuggestionCard(
              group: IngredientSuggestionGroup(
                ingredientId: 'ing-zwiebel',
                ingredientName: 'Zwiebel',
                mealCount: 1,
                isNew: false,
                suggestionIds: const ['s1'],
                replacements: RankedReplacement.inOrder([
                  for (final (i, n) in names.indexed)
                    ReplacementIngredient(id: 'r$i', name: n),
                ]),
              ),
              onTap: () {},
              onDismiss: () {},
            ),
          ),
        ),
      );

      await pump(['Schnittlauch', 'Lauchgrün']);
      expect(find.text('Zwiebel'), findsOneWidget);
      expect(find.text('Schnittlauch'), findsOneWidget);
      expect(find.text('Lauchgrün'), findsOneWidget);
      expect(find.textContaining('→'), findsNothing);

      await pump([]);
      expect(find.text('Zwiebel'), findsOneWidget);
      expect(find.byType(ListView), findsNothing);
    },
  );

  testWidgets('with every one skipped the card shows no row', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SuggestionCard(
            group: const IngredientSuggestionGroup(
              ingredientId: 'ing-zwiebel',
              ingredientName: 'Zwiebel',
              mealCount: 1,
              isNew: false,
              suggestionIds: ['s1'],
              replacements: [
                RankedReplacement(
                  replacement: ReplacementIngredient(id: 'r2', name: 'Ingwer'),
                  verdict: AlternativeChoiceKind.skip,
                  tier: 4,
                ),
              ],
            ),
            onTap: () {},
            onDismiss: () {},
          ),
        ),
      ),
    );

    expect(find.text('Ingwer'), findsNothing);
    expect(find.byType(ListView), findsNothing);
  });

  group('with disableAnimations the Alternativen placeholders', () {
    final withImages = IngredientSuggestionGroup(
      ingredientId: 'ing-milk',
      ingredientName: 'Milch',
      ingredientImageUrl: 'https://x.test/milk.jpg',
      mealCount: 2,
      isNew: false,
      suggestionIds: ['s2'],
      replacements: RankedReplacement.inOrder(const [
        ReplacementIngredient(
          id: 'r1',
          name: 'Haferdrink',
          imageUrl: 'https://x.test/oat.jpg',
        ),
      ]),
    );

    Future<void> expectCalm(WidgetTester tester, Widget child) async {
      reduceMotion(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: plusOpenOverrides,
          child: MaterialApp(home: Scaffold(body: child)),
        ),
      );
      final images = find.byType(CachedNetworkImage);
      expect(images, findsWidgets);
      for (final element in images.evaluate()) {
        final image = element.widget as CachedNetworkImage;
        expect(
          image.placeholder!(element, image.imageUrl),
          isNot(isA<Shimmer>()),
        );
      }
    }

    testWidgets('do not shimmer on the card', (tester) async {
      await expectCalm(
        tester,
        SuggestionCard(group: withImages, onTap: () {}, onDismiss: () {}),
      );
    });

    testWidgets('do not shimmer in the detail sheet', (tester) async {
      await expectCalm(tester, SuggestionDetailModal(group: withImages));
    });
  });
}
