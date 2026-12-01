import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/my_recipe_item.dart';
import '../../providers/recipe_collection_provider.dart';
import '../../providers/recipe_search_provider.dart';
import '../../providers/user_recipes_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../router/route_names.dart';
import '../../widgets/common/bb_async_state.dart';
import '../../widgets/common/mascot_image.dart';
import 'widgets/add_recipe_chooser_sheet.dart';
import 'widgets/recipe_card.dart';
import 'widgets/recipes_search_field.dart';
import 'widgets/saved_recipes_failed_note.dart';

class MyRecipesTab extends ConsumerStatefulWidget {
  const MyRecipesTab({super.key});

  @override
  ConsumerState<MyRecipesTab> createState() => _MyRecipesTabState();
}

class _MyRecipesTabState extends ConsumerState<MyRecipesTab> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(userRecipesProvider.notifier).fetch();
    });
  }

  static const _host = RecipeSearchHost.myRecipes;

  @override
  Widget build(BuildContext context) {
    // The search belongs to this screen (auto-disposed with it): Entdecken's
    // Meine Rezepte never shows its matches, nor does the meal tracker's
    // picker share its query.
    final async = ref.watch(recipeSearchProvider(_host));
    return async.when(
      loading: () => const BbLoadingState(),
      error: (e, _) => BbErrorState(
        message: 'Konnte Rezepte nicht laden',
        onRetry: () => ref.read(recipeSearchProvider(_host).notifier).retry(),
      ),
      data: (found) {
        // The query [found] answers (after the debounce), so the saved
        // recipes are filtered along with the own ones.
        final query = ref.read(recipeSearchProvider(_host).notifier).shownQuery;
        final hasActiveQuery = query != null;
        // The search finds own recipes only; the saved ones are matched by
        // title here, as the server matches the own ones.
        final recipes = mergeMyRecipes(found, [
          for (final saved in ref.watch(savedRecipesProvider))
            if (query == null || titleMatches(saved.recipe.title, query)) saved,
        ]);
        // Failed saved recipes leave the rest usable (e.g. a backend
        // without the collection): a quiet line with a retry.
        final saved = ref.watch(savedRecipesStateProvider);
        final retrySaved = saved.hasError
            ? () => unawaited(refreshSavedRecipes(ref))
            : null;
        if (recipes.isEmpty && !hasActiveQuery) {
          // Saved recipes may still be on their way.
          return saved.isLoading
              ? const BbLoadingState()
              : _EmptyState(onRetrySaved: retrySaved);
        }
        return Column(
          children: [
            const Padding(
              padding: AppConstants.paddingMd,
              child: RecipesSearchField(host: _host),
            ),
            if (retrySaved != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppConstants.spacingMd,
                  0,
                  AppConstants.spacingMd,
                  AppConstants.spacingSm,
                ),
                child: SavedRecipesFailedNote(onRetry: retrySaved),
              ),
            Expanded(
              child: recipes.isEmpty
                  ? const _EmptySearchResults()
                  : _RecipeGrid(
                      recipes: recipes,
                      card: (item) => MyRecipeCard(
                        item: item,
                        onOpenOwn: (recipe) =>
                            context.push(RoutePaths.recipeDetailFor(recipe.id)),
                        onOpenSaved: (id) => unawaited(context.openRecipe(id)),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// The recipes two to a row. A row is as tall as a card at
/// [AppConstants.recipeGridCardAspect], or taller when its texts need it
/// (larger text sizes), so a card never cuts its title or badge off.
class _RecipeGrid extends StatelessWidget {
  const _RecipeGrid({required this.recipes, required this.card});

  final List<MyRecipeItem> recipes;
  final Widget Function(MyRecipeItem item) card;

  static const _columns = 2;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth =
            (constraints.maxWidth -
                2 * AppConstants.spacingMd -
                (_columns - 1) * AppConstants.spacingSm) /
            _columns;
        final rowHeight = cardWidth / AppConstants.recipeGridCardAspect;
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(
            AppConstants.spacingMd,
            0,
            AppConstants.spacingMd,
            AppConstants.spacingMd,
          ),
          itemCount: (recipes.length + _columns - 1) ~/ _columns,
          separatorBuilder: (_, _) => AppConstants.gap8,
          itemBuilder: (context, row) => ConstrainedBox(
            constraints: BoxConstraints(minHeight: rowHeight),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < _columns; c++) ...[
                    if (c > 0) const SizedBox(width: AppConstants.spacingSm),
                    Expanded(
                      child: row * _columns + c < recipes.length
                          ? card(recipes[row * _columns + c])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptySearchResults extends StatelessWidget {
  const _EmptySearchResults();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: AppConstants.spacingXl),
        child: Text(
          'Keine Treffer',
          style: TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.mutedForeground,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({this.onRetrySaved});

  /// Set while the saved recipes couldn't be loaded: a quiet line under
  /// the offer.
  final VoidCallback? onRetrySaved;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingXl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const MascotImage(
              assetPath: AppConstants.mascotWink,
              width: AppConstants.emptyStateMascotSize,
              height: AppConstants.emptyStateMascotSize,
            ),
            AppConstants.gap24,
            const Text(
              'Dein Kochbuch ist noch leer',
              style: TextStyle(
                fontSize: AppTheme.fontSizeTitle,
                fontWeight: FontWeight.w600,
                color: AppTheme.foreground,
              ),
            ),
            AppConstants.gap8,
            const Text(
              'Speichere wiederkehrende Mahlzeiten als Rezepte, dann geht das '
              'Eintragen ruck, zuck. Ich koste auch gern vor.',
              style: TextStyle(
                fontSize: AppTheme.fontSizeBody,
                color: AppTheme.mutedForeground,
                height: AppTheme.lineHeightRelaxed,
              ),
              textAlign: TextAlign.center,
            ),
            AppConstants.gap24,
            FilledButton(
              onPressed: () => showAddRecipeChooserSheet(context),
              child: const Text('Erstes Rezept erstellen'),
            ),
            if (onRetrySaved case final retry?) ...[
              AppConstants.gap16,
              SavedRecipesFailedNote(onRetry: retry, centered: true),
            ],
          ],
        ),
      ),
    );
  }
}
