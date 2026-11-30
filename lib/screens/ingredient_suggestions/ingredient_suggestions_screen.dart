import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../utils/error_copy.dart';
import '../../utils/ingredient_key.dart';
import '../../config/app_theme.dart';
import '../../models/ingredient_suggestion_group.dart';
import '../../providers/ingredient_suggestion_provider.dart';
import '../../providers/learned_record_provider.dart';
import '../../providers/plus_provider.dart';
import '../../providers/why_line_provider.dart';
import '../../services/alternatives/alternative_ranking.dart';
import '../../services/plus/plus_copy.dart';
import '../../widgets/common/bb_async_state.dart';
import '../../widgets/common/bb_labeled_field.dart';
import '../../widgets/common/plus_locked_card.dart';
import '../../providers/alternative_choices_provider.dart';
import 'widgets/alternatives_empty_note.dart';
import 'widgets/suggestion_card.dart';
import 'widgets/tried_alternatives_section.dart';
import 'widgets/suggestion_detail_modal.dart';
import '../../config/constants.dart';
import '../../widgets/common/bb_bottom_sheet.dart';

class IngredientSuggestionsScreen extends ConsumerStatefulWidget {
  const IngredientSuggestionsScreen({super.key, this.initialQuery});

  /// The search, filled in on opening (e.g. „Alternativen zu Zwiebel").
  final String? initialQuery;

  @override
  ConsumerState<IngredientSuggestionsScreen> createState() =>
      _IngredientSuggestionsScreenState();
}

class _IngredientSuggestionsScreenState
    extends ConsumerState<IngredientSuggestionsScreen> {
  late final _search = TextEditingController(text: widget.initialQuery);
  late String _searchQuery = widget.initialQuery ?? '';

  /// Opened for one ingredient („Alternativen zu Ei"): only it, not every
  /// name containing it („Weizen"), until the user types.
  late bool _exactQuery = widget.initialQuery != null;

  /// The groups (by ingredient) that were new when the screen opened: they
  /// keep „Neu" while it is open, though opening marks them seen.
  Set<String> _newOnOpening = const {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final notifier = ref.read(ingredientSuggestionProvider.notifier);
      await notifier.fetchSuggestions();
      if (!mounted) return;
      _newOnOpening = {
        for (final g in ref.read(ingredientSuggestionProvider).value ?? [])
          if (g.isNew) g.ingredientId,
      };
      await notifier.markAllNewAsSeen();
    });
  }

  /// Prefetch valid http(s) image URLs into the CachedNetworkImage cache.
  /// Meal image paths are skipped — they require async signed URL resolution
  /// which is handled by MealThumbnail at render time.
  void _precacheImages(List<IngredientSuggestionGroup> groups) {
    for (final group in groups) {
      final urls = <String>[
        if (group.ingredientImageUrl != null &&
            group.ingredientImageUrl!.isNotEmpty)
          group.ingredientImageUrl!,
        ...group.replacements
            .where((r) => r.imageUrl != null && r.imageUrl!.isNotEmpty)
            .map((r) => r.imageUrl!),
      ];
      for (final url in urls) {
        if (url.startsWith('https://') || url.startsWith('http://')) {
          precacheImage(CachedNetworkImageProvider(url), context);
        }
      }
    }
  }

  void _openDetail(IngredientSuggestionGroup group) {
    showBbModalSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppConstants.radiusXl),
        ),
      ),
      builder: (_) => SuggestionDetailModal(group: group),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ingredientSuggestionProvider);
    final plusLocked = ref.watch(plusLockedProvider);
    final learned = ref.watch(learnedFoodsProvider);
    final whyOf = ref.watch(alternativeWhyProvider);
    final tried = ref.watch(triedAlternativesProvider);
    final lookRunning =
        ref.watch(alternativesGenerationProvider) ==
        AlternativesGeneration.running;

    return Scaffold(
      appBar: AppBar(title: const Text('Alternativen')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            const TriedAlternativesSection(),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppConstants.spacingMd,
                AppConstants.spacingSm,
                AppConstants.spacingMd,
                AppConstants.spacingSm,
              ),
              child: BbLabeledField(
                label: 'Alternativen suchen',
                child: TextField(
                  controller: _search,
                  decoration: const InputDecoration(
                    hintText: 'z. B. Zwiebel',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) => setState(() {
                    _searchQuery = v;
                    _exactQuery = false;
                  }),
                ),
              ),
            ),
            Expanded(
              child: state.when(
                loading: () => const BbLoadingState(
                  message: 'Alternativen werden geladen …',
                ),
                error: (e, _) => BbErrorState(
                  message: ErrorCopy.loadFailed(
                    'Deine Alternativen',
                    plural: true,
                  ),
                  onRetry: () => ref
                      .read(ingredientSuggestionProvider.notifier)
                      .fetchSuggestions(),
                ),
                data: (groups) {
                  _precacheImages(groups);
                  final filtered = avoidedFirst(
                    [
                      for (final g in filterSuggestionGroups(
                        groups,
                        _searchQuery,
                        exact: _exactQuery,
                      ))
                        _newOnOpening.contains(g.ingredientId)
                            ? g.copyWith(isNew: true)
                            : g,
                    ]..sort(IngredientSuggestionGroup.compareNewFirst),
                    learned,
                  );

                  // None received while Plus is locked: where they come from.
                  if (groups.isEmpty && plusLocked) {
                    return const Center(
                      child: Padding(
                        padding: AppConstants.paddingLg,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              PlusCopy.alternativesNote,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppTheme.mutedForeground),
                            ),
                            AppConstants.gap8,
                            PlusLink(),
                          ],
                        ),
                      ),
                    );
                  }

                  // None at all: where the server's work stands (W7), never
                  // „none" over the „Probiere ich" rows above.
                  if (groups.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: AppConstants.paddingLg,
                        child: AlternativesEmptyNote(
                          more: tried.isNotEmpty,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }

                  if (filtered.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: AppConstants.paddingLg,
                        child: Text(
                          // A look under way may still bring it: no „none".
                          lookRunning
                              ? AlternativesEmptyCopy.preparingMore
                              : AlternativesEmptyCopy.noMatch(_searchQuery),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppTheme.mutedForeground,
                          ),
                        ),
                      ),
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppConstants.spacingMd,
                          AppConstants.spacingXs,
                          AppConstants.spacingMd,
                          AppConstants.spacingSm,
                        ),
                        child: Text(
                          '${filtered.length} ${filtered.length == 1 ? 'Alternative' : 'Alternativen'}',
                          style: const TextStyle(
                            fontSize: AppTheme.fontSizeCaptionLG,
                            color: AppTheme.mutedForeground,
                          ),
                        ),
                      ),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(
                            AppConstants.spacingMd,
                            0,
                            AppConstants.spacingMd,
                            AppConstants.spacingMd,
                          ),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final group = filtered[index];
                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppConstants.spacingSm,
                              ),
                              child: SuggestionCard(
                                group: group,
                                why: whyOf(group.ingredientName),
                                onTap: () => _openDetail(group),
                                onDismiss: () {
                                  ref
                                      .read(
                                        ingredientSuggestionProvider.notifier,
                                      )
                                      .dismissSuggestion(group.suggestionIds);
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The groups [query] finds: a typed search by part of the name (case
/// ignored, blank finds all); an [exact] one (opened for an ingredient,
/// „Alternativen zu Ei") only the ingredient itself ([ingredientKey]), so
/// „Ei" never finds „Weizen" — the part match only when it has none.
List<IngredientSuggestionGroup> filterSuggestionGroups(
  List<IngredientSuggestionGroup> groups,
  String query, {
  bool exact = false,
}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return groups;
  if (exact) {
    final key = ingredientKey(query);
    final same = [
      for (final g in groups)
        if (ingredientKey(g.ingredientName) == key) g,
    ];
    if (same.isNotEmpty) return same;
  }
  return [
    for (final g in groups)
      if (g.ingredientName.toLowerCase().contains(q)) g,
  ];
}
