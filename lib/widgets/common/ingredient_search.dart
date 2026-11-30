import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/ingredient_search_result.dart';
import '../../utils/error_copy.dart';
import 'bb_labeled_field.dart';
import 'confirm_dialog.dart';
import 'bb_tap_area.dart';
import 'tap_target.dart';

/// The „Zutaten" card: the added ingredients as chips, and „+ Hinzufügen",
/// a search field with the catalog's best matches ([suggestions], ranked by
/// the search) below it, above the keyboard. A name that isn't in the
/// catalog is added only explicitly, with its „Name hinzufügen" row:
/// Return adds an exact catalog match, never the raw text (it points to the
/// row instead); „Fertig" adds what is typed, then closes.
class IngredientSearch extends StatefulWidget {
  final List<String> ingredients;
  final List<IngredientSearchResult> suggestions;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  /// Deletes an own ingredient (after the user confirmed); `false` = it
  /// failed.
  final Future<bool> Function(String id) onDeleteIngredient;

  /// The last search failed: a row says so, the add row stays.
  final bool searchError;

  const IngredientSearch({
    super.key,
    required this.ingredients,
    required this.suggestions,
    required this.onSearch,
    required this.onAdd,
    required this.onRemove,
    required this.onDeleteIngredient,
    this.searchError = false,
    this.onActiveChanged,
  });

  /// Told when the search field opens (true) and closes (false), so the
  /// screen can make room for it above the keyboard.
  final ValueChanged<bool>? onActiveChanged;

  /// The row adding the typed name („Name hinzufügen").
  static const addTypedKey = Key('ingredient_search_add_typed');

  @override
  State<IngredientSearch> createState() => _IngredientSearchState();
}

class _IngredientSearchState extends State<IngredientSearch> {
  static const _searchDebounce = Duration(milliseconds: 300);

  /// How many catalog matches show at once (they must fit above the
  /// keyboard).
  static const _maxSuggestions = 5;

  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  final _suggestionsKey = GlobalKey();
  bool _isAdding = false;
  Timer? _searchDebounceTimer;

  /// Return was pressed before the search answered: an exact match among
  /// its results is added then.
  bool _addExactOnResults = false;

  /// Return found no exact match: a hint points to the „hinzufügen" row
  /// until the text changes.
  bool _showSubmitHint = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      // Leaving an empty field closes it; typed text stays for its rows.
      if (!_focusNode.hasFocus && _isAdding && _typed.isEmpty) _close();
    });
  }

  @override
  void didUpdateWidget(IngredientSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.suggestions, widget.suggestions)) {
      final exact = _addExactOnResults ? _exactMatch : null;
      _addExactOnResults = false;
      if (exact != null) {
        // Not during this build: adding updates the host.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _isAdding) _add(exact.matchedName);
        });
        return;
      }
      _revealSuggestions();
    }
  }

  @override
  void dispose() {
    _searchDebounceTimer?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = Timer(_searchDebounce, () => widget.onSearch(value));
  }

  void _flushSearch(String value) {
    _searchDebounceTimer?.cancel();
    widget.onSearch(value);
  }

  static String _norm(String s) => s.trim().toLowerCase();

  String get _typed => _controller.text.trim();

  /// The suggestion named exactly like the typed text (ignoring case).
  IngredientSearchResult? get _exactMatch {
    final typed = _typed.toLowerCase();
    if (typed.isEmpty) return null;
    for (final s in widget.suggestions) {
      if (s.matchedName.trim().toLowerCase() == typed) return s;
    }
    return null;
  }

  Future<void> _confirmDelete(IngredientSearchResult s) async {
    final confirmed = await showConfirmDialog(
      context,
      title: '${s.matchedName} löschen?',
      body:
          'Die Zutat verschwindet aus deiner Liste. Mahlzeiten, in denen sie '
          'vorkommt, bleiben.',
      cancelLabel: 'Abbrechen',
      confirmLabel: 'Löschen',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _delete(s);
  }

  /// Deletes [s]; a failure offers „Nochmal".
  Future<void> _delete(IngredientSearchResult s) async {
    final ok = await widget.onDeleteIngredient(s.id);
    if (!ok && mounted) {
      showErrorSnack(
        context,
        ErrorCopy.actionFailed('Löschen'),
        onRetry: () {
          if (mounted) unawaited(_delete(s));
        },
      );
    }
  }

  /// Adds [name]; the field is cleared and keeps the focus for the next
  /// one („Fertig" or leaving the empty field closes it).
  void _add(String name) {
    widget.onAdd(name);
    _controller.clear();
    _flushSearch('');
    setState(() => _showSubmitHint = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isAdding) _focusNode.requestFocus();
    });
  }

  void _close() {
    _controller.clear();
    _flushSearch('');
    setState(() {
      _isAdding = false;
      _showSubmitHint = false;
    });
    widget.onActiveChanged?.call(false);
  }

  /// „Fertig": what is typed is not dropped. It adds the exact catalog
  /// match, else the typed name (the user ends with it, like tapping its
  /// „hinzufügen" row), unless it is added already; then closes.
  void _finish() {
    final typed = _typed;
    final name = _exactMatch?.matchedName ?? typed;
    final isAdded = widget.ingredients.any((i) => _norm(i) == _norm(name));
    if (name.isNotEmpty && !isAdded) widget.onAdd(name);
    _close();
  }

  /// Return: adds the exact catalog match; anything else stays in the field
  /// (keyboard open) to pick a suggestion or its „hinzufügen" row.
  void _onSubmitted(String value) {
    final exact = _exactMatch;
    if (exact != null) {
      _add(exact.matchedName);
    } else if (_typed.isEmpty) {
      _close();
    } else {
      // The results may not be in yet: an exact match still gets added.
      _addExactOnResults = true;
      setState(() => _showSubmitHint = true);
      _flushSearch(value);
    }
  }

  /// Scrolls the suggestions up above the keyboard once they changed.
  void _revealSuggestions() {
    if (!_isAdding) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _suggestionsKey.currentContext;
      if (!mounted || !_isAdding || ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: AppConstants.animFast,
        curve: Curves.easeOut,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  void _scrollToField() {
    // Bail if no longer in adding mode — the TextField has unmounted and
    // _focusNode.context now points at a deactivated element. This can
    // happen when the user submits the field and Flutter fires the
    // delayed scroll callback after _isAdding flips back to false.
    if (!mounted || !_isAdding) return;
    final ctx = _focusNode.context;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: AppConstants.animMedium,
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // One food once: a suggestion is hidden when its name or the word it
    // was found by is added already (ignoring case and outer spaces).
    final added = {for (final i in widget.ingredients) _norm(i)};
    final filteredSuggestions = widget.suggestions
        .where((s) => !added.contains(_norm(s.name)))
        .where((s) => !added.contains(_norm(s.matchedName)))
        .take(_maxSuggestions)
        .toList();
    final typed = _typed;
    final showSearchError =
        _isAdding &&
        widget.searchError &&
        typed.length >= AppConstants.ingredientSearchMinChars;
    final showAddTyped =
        _isAdding &&
        typed.isNotEmpty &&
        _exactMatch == null &&
        !widget.ingredients.any((i) => i.toLowerCase() == typed.toLowerCase());

    return Container(
      padding: AppConstants.paddingMd,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Zutaten',
                style: TextStyle(
                  fontSize: AppTheme.fontSizeSubtitle,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: AppConstants.spacing12),
              if (_isAdding)
                Expanded(
                  child: BbLabeledField(
                    label: 'Zutat suchen',
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      style: const TextStyle(fontSize: AppTheme.fontSizeBody),
                      decoration: InputDecoration(
                        hintText: 'z. B. Haferflocken',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppConstants.spacing12,
                          vertical: AppConstants.spacingSm,
                        ),
                        suffixIcon: BbTapArea(
                          label: 'Fertig',
                          excludeChild: true,
                          onTap: _finish,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: AppConstants.spacingSm,
                            ),
                            child: Text(
                              'Fertig',
                              style: TextStyle(
                                fontSize: AppTheme.fontSizeBody,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryText,
                              ),
                            ),
                          ),
                        ),
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: AppConstants.minTapTarget,
                          minHeight: AppConstants.minTapTarget,
                        ),
                      ),
                      textInputAction: TextInputAction.done,
                      onChanged: (value) {
                        _addExactOnResults = false;
                        // for the „hinzufügen" row and the Return hint
                        setState(() => _showSubmitHint = false);
                        _onQueryChanged(value);
                        _revealSuggestions();
                      },
                      // Return must not close the keyboard by itself:
                      // [_onSubmitted] decides.
                      onEditingComplete: () {},
                      onSubmitted: _onSubmitted,
                    ),
                  ),
                )
              else
                // Wraps rather than overflows at a large text size.
                Flexible(
                  // One button; its name says what it adds.
                  child: BbTapArea(
                    label: 'Zutat hinzufügen',
                    tapTarget: false,
                    excludeChild: true,
                    onTap: () {
                      setState(() => _isAdding = true);
                      widget.onActiveChanged?.call(true);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        _focusNode.requestFocus();
                        // Delay to let the keyboard fully animate in before
                        // scrolling, otherwise the scroll target is wrong.
                        Future.delayed(AppConstants.animSlow, _scrollToField);
                      });
                    },
                    // 48 high to tap; the text stays where it was.
                    child: const TapTarget(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        '+ Hinzufügen',
                        style: TextStyle(
                          fontSize: AppTheme.fontSizeBody,
                          color: AppTheme.primaryText,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (showAddTyped && _showSubmitHint)
            Padding(
              padding: const EdgeInsets.only(top: AppConstants.spacingXs),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Tippe auf „‚$typed‘ hinzufügen“.',
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeCaptionLG,
                    color: AppTheme.mutedForeground,
                  ),
                ),
              ),
            ),
          if (showSearchError)
            Padding(
              padding: const EdgeInsets.only(top: AppConstants.spacingXs),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Die Suche geht gerade nicht. Du kannst „$typed“ trotzdem '
                  'hinzufügen.',
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeCaptionLG,
                    color: AppTheme.mutedForeground,
                  ),
                ),
              ),
            ),
          if (_isAdding &&
              (filteredSuggestions.isNotEmpty || showAddTyped)) ...[
            Container(
              key: _suggestionsKey,
              margin: const EdgeInsets.only(top: AppConstants.spacingXs),
              decoration: BoxDecoration(
                color: AppTheme.card,
                borderRadius: BorderRadius.circular(AppConstants.radiusMd),
                border: Border.all(color: AppTheme.border),
              ),
              // Transparent Material so the suggestion ListTiles have a
              // Material ancestor (Flutter ≥3.42 asserts otherwise); the card
              // background still shows through.
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    for (final s in filteredSuggestions)
                      ListTile(
                        title: s.showsCanonicalName
                            // One label: „Paradeiser, auch Tomate".
                            ? Semantics(
                                label: '${s.matchedName}, auch ${s.name}',
                                excludeSemantics: true,
                                child: Text(s.matchedName),
                              )
                            : Text(s.matchedName),
                        subtitle: s.showsCanonicalName
                            ? ExcludeSemantics(
                                child: Text(
                                  '= ${s.name}',
                                  style: const TextStyle(
                                    fontSize: AppTheme.fontSizeCaption,
                                    color: AppTheme.mutedForeground,
                                  ),
                                ),
                              )
                            : null,
                        dense: true,
                        onTap: () => _add(s.matchedName),
                        trailing: s.isOwn
                            ? IconButton(
                                tooltip: 'Zutat löschen',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: AppConstants.iconSizeClose,
                                  color: AppTheme.mutedForeground,
                                ),
                                onPressed: () => _confirmDelete(s),
                              )
                            : null,
                      ),
                    if (showAddTyped)
                      ListTile(
                        key: IngredientSearch.addTypedKey,
                        leading: const Icon(
                          Icons.add,
                          size: AppConstants.iconSizeSm,
                          color: AppTheme.primary,
                        ),
                        title: Text('„$typed“ hinzufügen'),
                        dense: true,
                        onTap: () => _add(typed),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (widget.ingredients.isNotEmpty) ...[
            AppConstants.gap8,
            Wrap(
              spacing: AppConstants.spacingSm,
              runSpacing: AppConstants.spacingSm,
              children: widget.ingredients.map((ingredient) {
                return Chip(
                  label: Text(ingredient),
                  labelStyle: const TextStyle(color: Colors.black),
                  onDeleted: () => widget.onRemove(ingredient),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}
