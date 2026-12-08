import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../utils/error_copy.dart';
import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/drink.dart';
import '../../../../providers/drink_tracker_provider.dart';
import '../../../../providers/core_providers.dart';
import '../../../../services/haptic_service.dart';
import '../../../../widgets/common/bb_labeled_field.dart';
import '../../../../widgets/common/confirm_dialog.dart';

/// Drink autocomplete. Suggestions render inline under the TextField in the
/// normal widget tree — not in an OverlayPortal — so dragging inside the
/// list scrolls the enclosing page naturally and taps on the list do not
/// collapse the dropdown. Mirrors the pattern used in `IngredientSearch`.
class DrinkSearch extends ConsumerStatefulWidget {
  const DrinkSearch({super.key, this.autofocus = false, this.onPicked});

  /// Pick mode: a tapped suggestion goes to this callback instead of
  /// becoming the tracker's chosen drink (a diary entry changing its drink).
  final ValueChanged<Drink>? onPicked;

  /// Focus the field (and so show its suggestions) as soon as it appears.
  final bool autofocus;

  static const searchFieldKey = Key('drink_search_field');

  /// Shown under a typed search while the drinks are still loading.
  static const loadingLabel = 'Getränke werden geladen …';
  static const suggestionsKey = Key('drink_search_suggestions');

  @override
  ConsumerState<DrinkSearch> createState() => _DrinkSearchState();
}

class _DrinkSearchState extends ConsumerState<DrinkSearch> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
    // A chat proposal's new drink: its name is typed already, so „… neu
    // hinzufügen" is one tap away. Taken after the frame: no state change
    // while the tree builds.
    final seed = ref.read(drinkTrackerProvider).searchSeed;
    if (seed != null) {
      _controller.text = seed;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(drinkTrackerProvider.notifier).takeSearchSeed();
      });
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    // Rebuild so the inline suggestion list shows/hides with focus.
    if (mounted) setState(() {});
  }

  bool _shouldShowCreateOption(List<Drink> suggestions) {
    final query = _controller.text.trim();
    if (query.isEmpty) return false;
    final lower = query.toLowerCase();
    return !suggestions.any(
      (d) =>
          d.name.toLowerCase() == lower ||
          d.synonyms.any((s) => s.toLowerCase() == lower),
    );
  }

  void _selectDrink(Drink drink) {
    HapticService.selection();
    _controller.clear();
    _focusNode.unfocus();
    final onPicked = widget.onPicked;
    if (onPicked != null) return onPicked(drink);
    unawaited(ref.read(drinkTrackerProvider.notifier).selectDrink(drink));
  }

  Future<void> _createDrink() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    HapticService.selection();
    final messenger = ScaffoldMessenger.of(context);
    _controller.clear();
    _focusNode.unfocus();
    try {
      final created = await ref
          .read(drinkTrackerProvider.notifier)
          .createDrink(query);
      if (created == null) return;
      // Pick mode: the new drink is the pick (createDrink also leaves it
      // chosen in the tracker, which starts afresh when it opens).
      widget.onPicked?.call(created);
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text('„$query“ hinzugefügt')));
      }
    } catch (_) {
      if (mounted) {
        showErrorSnackOn(messenger, ErrorCopy.actionFailed('Anlegen'));
      }
    }
  }

  Future<void> _removeDrink(Drink drink) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(drinkTrackerProvider.notifier);
    final confirmed = await showConfirmDialog(
      context,
      title: '${drink.name} aus deiner Liste entfernen?',
      body: 'Deine bisherigen Einträge mit ${drink.name} bleiben im Tagebuch.',
      cancelLabel: 'Abbrechen',
      confirmLabel: 'Entfernen',
      destructive: true,
    );
    if (!confirmed) return;
    await _archive(messenger, notifier, drink);
  }

  /// Archives [drink], offering „Rückgängig" (or „Nochmal" on a failure).
  Future<void> _archive(
    ScaffoldMessengerState messenger,
    DrinkTrackerNotifier notifier,
    Drink drink,
  ) async {
    try {
      await notifier.archiveDrink(drink);
      messenger.showSnackBar(
        SnackBar(
          content: Text('${drink.name} entfernt.'),
          action: SnackBarAction(
            label: 'Rückgängig',
            onPressed: () => _restoreDrink(messenger, notifier, drink),
          ),
        ),
      );
    } catch (_) {
      showErrorSnackOn(
        messenger,
        ErrorCopy.actionFailed('Entfernen'),
        onRetry: () {
          if (mounted) unawaited(_archive(messenger, notifier, drink));
        },
      );
    }
  }

  Future<void> _restoreDrink(
    ScaffoldMessengerState messenger,
    DrinkTrackerNotifier notifier,
    Drink drink,
  ) async {
    try {
      await notifier.restoreDrink(drink);
    } catch (_) {
      showErrorSnackOn(
        messenger,
        ErrorCopy.actionFailed('Zurückholen'),
        onRetry: () => unawaited(_restoreDrink(messenger, notifier, drink)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Drinks that arrive after the user typed (the diary's pick, opened
    // before they loaded): the search runs again over them.
    ref.listen(drinkTrackerProvider.select((s) => s.allDrinks), (_, _) {
      final query = _controller.text;
      if (query.trim().isNotEmpty) {
        ref.read(drinkTrackerProvider.notifier).searchDrinks(query);
      }
    });
    final loading = ref.watch(
      drinkTrackerProvider.select((s) => s.isLoading && s.allDrinks.isEmpty),
    );
    final suggestions = ref.watch(
      drinkTrackerProvider.select((s) => s.suggestions),
    );
    final currentUserId = ref.watch(currentUserIdProvider);
    // Only for what is typed now: an emptied or reopened field shows no
    // list from an earlier search.
    final typing = _focusNode.hasFocus && _controller.text.trim().isNotEmpty;
    // While loading no drink is known yet: nothing to create.
    final showCreate = !loading && _shouldShowCreateOption(suggestions);
    final showLoading = typing && loading;
    final showSuggestions = typing && (suggestions.isNotEmpty || showCreate);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The hint goes once the user types; the name stays.
        BbLabeledField(
          label: 'Getränk suchen',
          child: TextField(
            key: DrinkSearch.searchFieldKey,
            controller: _controller,
            autofocus: widget.autofocus,
            focusNode: _focusNode,
            // The inline suggestion list replaces the old onTapOutside-to-
            // dismiss path. Expose an explicit keyboard submit so the user
            // can collapse the dropdown without selecting an item.
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _focusNode.unfocus(),
            decoration: InputDecoration(
              hintText: 'z. B. Pfefferminztee',
              prefixIcon: const Icon(
                Icons.search,
                size: AppConstants.iconSizeClose,
              ),
              filled: true,
              fillColor: AppTheme.muted.withValues(alpha: 0.5),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppConstants.spacing20,
                vertical: AppConstants.spacing14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusFull),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusFull),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusFull),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: ref.read(drinkTrackerProvider.notifier).searchDrinks,
          ),
        ),
        if (showLoading)
          Padding(
            padding: const EdgeInsets.all(AppConstants.spacingSm),
            child: Semantics(
              liveRegion: true,
              child: const Row(
                children: [
                  SizedBox.square(
                    dimension: AppConstants.iconSizeSm,
                    child: CircularProgressIndicator(
                      strokeWidth: AppConstants.borderWidthLg,
                    ),
                  ),
                  SizedBox(width: AppConstants.spacingSm),
                  Expanded(
                    child: Text(
                      DrinkSearch.loadingLabel,
                      style: TextStyle(
                        fontSize: AppTheme.fontSizeBody,
                        color: AppTheme.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (showSuggestions)
          Container(
            key: DrinkSearch.suggestionsKey,
            margin: const EdgeInsets.only(top: AppConstants.spacingXs),
            decoration: BoxDecoration(
              color: AppTheme.card,
              borderRadius: BorderRadius.circular(AppConstants.radiusMd),
              border: Border.all(color: AppTheme.border),
            ),
            // Clip so ListTile ripples stay inside the rounded corners.
            clipBehavior: Clip.antiAlias,
            // Transparent Material so the suggestion ListTiles have a Material
            // ancestor (Flutter ≥3.42 asserts otherwise); the card background
            // still shows through.
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  ...suggestions.map((drink) {
                    final isOwn =
                        currentUserId != null &&
                        drink.addedByUserId == currentUserId;
                    return ListTile(
                      title: Text(
                        drink.name,
                        style: const TextStyle(fontSize: AppTheme.fontSizeBody),
                      ),
                      dense: true,
                      onTap: () => _selectDrink(drink),
                      trailing: isOwn
                          ? IconButton(
                              tooltip: 'Aus der Liste entfernen',
                              icon: Icon(
                                Icons.delete_outline,
                                size: AppConstants.iconSizeSm,
                                color: AppTheme.destructive.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                              onPressed: () => _removeDrink(drink),
                            )
                          : null,
                    );
                  }),
                  if (showCreate)
                    ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.add,
                        size: AppConstants.iconSizeSm,
                        color: AppTheme.primary,
                      ),
                      title: Text(
                        '„${_controller.text.trim()}“ hinzufügen',
                        style: const TextStyle(
                          fontSize: AppTheme.fontSizeBody,
                          color: AppTheme.primaryText,
                        ),
                      ),
                      onTap: _createDrink,
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
