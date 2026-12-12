import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/recipe.dart';
import '../../../services/recipes/recipe_copy.dart';
import '../../../services/recipes/recipe_fit.dart';
import '../../../utils/url_utils.dart';
import '../../../widgets/common/bb_card.dart';
import 'fit_badge_view.dart';
import 'recipe_collection_card.dart';

/// The head of a recipe page: the picture (16:9, with an optional [tag] on
/// it), the title as the page's heading, [meta] („35 Min · 2 Portionen")
/// and the fit [badge].
class RecipePageHead extends StatelessWidget {
  const RecipePageHead({
    super.key,
    required this.image,
    this.tag,
    required this.title,
    this.meta = '',
    this.badge,
  });

  final Widget image;

  /// On the picture, top left; an adapted recipe's says „Für dich
  /// angepasst".
  final RecipeCardTag? tag;
  final String title;

  /// Nothing when blank.
  final String meta;
  final FitBadge? badge;

  @override
  Widget build(BuildContext context) {
    final tag = this.tag;
    final badge = this.badge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppConstants.radiusLg),
          child: AspectRatio(
            aspectRatio: AppConstants.recipePageImageAspect,
            child: Stack(
              fit: StackFit.expand,
              children: [
                image,
                if (tag != null)
                  Positioned(
                    top: AppConstants.spacing12,
                    left: AppConstants.spacing12,
                    child: RecipeTagPill(
                      tag,
                      label: tag == RecipeCardTag.adapted
                          ? RecipeCopy.adaptedForYou
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
        AppConstants.gap16,
        Semantics(
          header: true,
          child: Text(
            title,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeDisplay,
              fontWeight: FontWeight.w700,
              color: AppTheme.foreground,
            ),
          ),
        ),
        if (meta.isNotEmpty) ...[AppConstants.gap8, RecipeMetaLine(meta)],
        if (badge != null && badge.isException) ...[
          AppConstants.gap8,
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FitBadgeView(badge),
          ),
        ],
      ],
    );
  }
}

/// A card of a recipe page („Zutaten", „Zubereitung") in [color], with a heading
/// and, at its right, „für [servings]" or a [trailing] (in
/// [AppTheme.captionMutedStyle]).
class RecipeSectionCard extends StatelessWidget {
  const RecipeSectionCard({
    super.key,
    required this.title,
    this.servings,
    this.trailing,
    this.color = Colors.white,
    required this.children,
  });

  final String title;

  /// E.g. „2 Portionen", said as „für 2 Portionen"; instead of [trailing].
  final String? servings;
  final Widget? trailing;

  /// White on the pink capture pages; [AppTheme.card] on white reading pages.
  final Color color;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final trailing = switch (servings) {
      final servings? => Text(
        'für $servings',
        style: AppTheme.captionMutedStyle,
      ),
      null => this.trailing,
    };
    return BbCard(
      color: color,
      showBorder: false,
      radius: AppConstants.radiusRound,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: AppConstants.spacingSm,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeTitle,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.foreground,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          AppConstants.gap8,
          ...children,
        ],
      ),
    );
  }
}

/// „35 Min · 2 Portionen" behind a clock.
class RecipeMetaLine extends StatelessWidget {
  const RecipeMetaLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.schedule,
          size: AppConstants.iconSizeSm,
          color: AppTheme.mutedForeground,
        ),
        const SizedBox(width: AppConstants.spacing6),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBodyLG,
              color: AppTheme.mutedForeground,
            ),
          ),
        ),
      ],
    );
  }
}

/// A muted line naming where a recipe comes from: [lead], the underlined
/// [name], [tail], and „ ›" when [onTap] opens it („Quelle: Reizdarmblog ›").
/// Without [onTap] it is plain text. Screen readers hear it without the
/// „›", as a link when it is one.
class RecipeLinkLine extends StatelessWidget {
  const RecipeLinkLine({
    super.key,
    required this.lead,
    required this.name,
    this.tail = '',
    this.onTap,
  });

  final String lead, name, tail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final link = onTap != null;
    final text = Text.rich(
      TextSpan(
        style: const TextStyle(
          fontSize: AppTheme.fontSizeBody,
          color: AppTheme.mutedForeground,
        ),
        children: [
          TextSpan(text: lead),
          TextSpan(
            text: name,
            style: TextStyle(
              color: AppTheme.foreground,
              fontWeight: FontWeight.w500,
              decoration: link ? TextDecoration.underline : null,
              decorationColor: AppTheme.border,
            ),
          ),
          TextSpan(text: tail),
          if (link) const TextSpan(text: ' ›'),
        ],
      ),
      semanticsLabel: '$lead$name$tail',
    );
    if (!link) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingXs),
        child: text,
      );
    }
    return Semantics(
      link: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppConstants.spacingXs,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: 1,
              child: text,
            ),
          ),
        ),
      ),
    );
  }
}

/// Where [recipe] comes from, opening its [Recipe.sourceLink] in the
/// in-app browser: „Quelle: <source> ›", or ([RecipeSourceLink.original])
/// „Original: <title> · <source> ›". Plain text without a web link.
class RecipeSourceLink extends StatelessWidget {
  /// „Quelle: <source> ›"; for a recipe with a [Recipe.sourceLabel].
  const RecipeSourceLink({
    super.key,
    required this.recipe,
    required this.openUrl,
  }) : original = false;

  /// „Original: <title> · <source> ›", the source left out when unknown.
  const RecipeSourceLink.original({
    super.key,
    required this.recipe,
    required this.openUrl,
  }) : original = true;

  final Recipe recipe;
  final bool original;

  /// Opens the link (`launchUrl`; tests record the launches).
  final UrlOpener openUrl;

  @override
  Widget build(BuildContext context) {
    final link = recipe.sourceLink;
    final source = recipe.sourceLabel;
    return RecipeLinkLine(
      lead: original ? 'Original: ' : 'Quelle: ',
      name: original ? recipe.title : source ?? '',
      tail: original && source != null ? ' · $source' : '',
      onTap: link == null
          ? null
          : () => openExternalUrl(
              context,
              link,
              failureMessage: RecipeCopy.sourceFailed,
              open: openUrl,
              mode: LaunchMode.inAppBrowserView,
            ),
    );
  }
}
