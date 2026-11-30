import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/user_recipe.dart';
import '../../../../providers/recipe_search_provider.dart';
import '../../../../providers/user_recipes_provider.dart';
import '../../../../router/route_names.dart';
import '../../../../widgets/common/bb_drag_handle.dart';
import '../../../../widgets/common/bb_ingredient_chip.dart';
import '../../../../widgets/common/bb_pastel_thumb.dart';
import '../../../../widgets/common/bb_sheet_row.dart';
import '../../../recipes/widgets/recipes_search_field.dart';
import '../../../../widgets/common/bb_bottom_sheet.dart';

/// Opens a modal bottom sheet that lets the user pick one of their saved
/// recipes. Resolves with the chosen [UserRecipe], or `null` if dismissed
/// (including when the user taps "Neues Rezept erstellen" to create a new
/// one instead).
Future<UserRecipe?> showRecipeSelectorSheet(BuildContext context) {
  return showBbModalSheet<UserRecipe>(
    context: context,
    isScrollControlled: true,
    // The sheet draws its own handle.
    showDragHandle: false,
    backgroundColor: AppTheme.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppConstants.radiusXl),
      ),
    ),
    builder: (sheetCtx) => Padding(
      // Push the entire sheet above the soft keyboard. Padding *outside*
      // DraggableScrollableSheet shrinks its available height (instead of
      // adding to the body and overflowing the draggable's allocated box).
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
      ),
      child: DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        expand: false,
        builder: (_, scrollController) => SafeArea(
          top: false,
          child: _RecipeSelectorBody(scrollController: scrollController),
        ),
      ),
    ),
  );
}

class _RecipeSelectorBody extends ConsumerStatefulWidget {
  const _RecipeSelectorBody({required this.scrollController});

  final ScrollController scrollController;

  @override
  ConsumerState<_RecipeSelectorBody> createState() =>
      _RecipeSelectorBodyState();
}

class _RecipeSelectorBodyState extends ConsumerState<_RecipeSelectorBody> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(userRecipesProvider.notifier).fetch();
    });
  }

  void _openNewRecipe(BuildContext context) {
    Navigator.of(context).pop();
    context.push(RoutePaths.recipeNew);
  }

  static const _host = RecipeSearchHost.recipePicker;

  @override
  Widget build(BuildContext context) {
    // The sheet's own search, auto-disposed with it.
    final async = ref.watch(recipeSearchProvider(_host));
    // Snapshot — `build` already re-runs whenever the AsyncValue changes
    // (which happens after every setQuery → search round-trip), so a watch
    // on the notifier instance would only add a redundant subscription.
    final hasActiveQuery = ref
        .read(recipeSearchProvider(_host).notifier)
        .hasActiveQuery;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppConstants.spacingSm),
        const BbDragHandle(),
        const Padding(
          padding: EdgeInsets.fromLTRB(
            AppConstants.spacingLg,
            AppConstants.spacingMd,
            AppConstants.spacingLg,
            AppConstants.spacingSm,
          ),
          child: Text(
            'Rezept auswählen',
            style: TextStyle(
              fontSize: AppTheme.fontSizeTitle,
              fontWeight: FontWeight.w600,
              color: AppTheme.foreground,
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppConstants.spacingMd),
          child: RecipesSearchField(host: _host),
        ),
        AppConstants.gap8,
        Expanded(
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, st) => const Center(
              child: Text(
                'Konnte Rezepte nicht laden',
                style: TextStyle(
                  fontSize: AppTheme.fontSizeBody,
                  color: AppTheme.mutedForeground,
                ),
              ),
            ),
            data: (recipes) {
              if (recipes.isEmpty) {
                return Center(
                  child: Text(
                    hasActiveQuery ? 'Keine Treffer' : 'Noch keine Rezepte',
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeBody,
                      color: AppTheme.mutedForeground,
                    ),
                  ),
                );
              }
              return ListView.separated(
                controller: widget.scrollController,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingMd,
                ),
                itemCount: recipes.length,
                separatorBuilder: (_, _) => AppConstants.gap8,
                itemBuilder: (context, i) {
                  final recipe = recipes[i];
                  return _RecipeRowCard(
                    recipe: recipe,
                    onTap: () => Navigator.of(context).pop(recipe),
                  );
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppConstants.spacingMd,
            AppConstants.spacingSm,
            AppConstants.spacingMd,
            AppConstants.spacingMd,
          ),
          child: _NewRecipeRow(onTap: () => _openNewRecipe(context)),
        ),
      ],
    );
  }
}

class _RecipeRowCard extends StatelessWidget {
  const _RecipeRowCard({required this.recipe, required this.onTap});

  final UserRecipe recipe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return BbSheetRow(
      onTap: onTap,
      leading: BbPastelThumb(title: recipe.title, imageUrl: recipe.imageUrl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            recipe.title.isEmpty ? 'Ohne Namen' : recipe.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: FontWeight.w600,
              color: AppTheme.foreground,
            ),
          ),
          if (recipe.ingredients.isNotEmpty) ...[
            AppConstants.gap4,
            Wrap(
              spacing: AppConstants.spacingXs,
              runSpacing: AppConstants.spacingXs,
              children: [
                for (final ingredient in recipe.ingredients.take(3))
                  BbIngredientChip(label: ingredient),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NewRecipeRow extends StatelessWidget {
  const _NewRecipeRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return BbSheetRow(
      onTap: onTap,
      leading: Container(
        width: AppConstants.iconBadgeXl,
        height: AppConstants.iconBadgeXl,
        decoration: BoxDecoration(
          color: AppTheme.primary.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        ),
        alignment: Alignment.center,
        child: const Icon(Icons.add, color: AppTheme.primary),
      ),
      child: const Text(
        'Neues Rezept erstellen',
        style: TextStyle(
          fontSize: AppTheme.fontSizeBody,
          fontWeight: FontWeight.w600,
          color: AppTheme.primaryText,
        ),
      ),
    );
  }
}
