import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../widgets/common/fodmap_info_sheet.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/tolerance_test.dart';
import '../../../providers/avoided_foods_provider.dart';
import '../../../providers/ingredient_autocomplete_provider.dart';
import '../../../services/insights/test_copy.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/ingredient_key.dart';
import '../../../widgets/common/bb_labeled_field.dart';
import '../../../widgets/common/bb_tap_area.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';

/// „Etwas hinzufügen" of „Meide ich gerade": a FODMAP group or an
/// ingredient from the catalog search; the picked subject, or null when
/// the sheet was closed. Subjects on the list already are not offered.
Future<TestSubject?> showAvoidPicker(BuildContext context) =>
    showBbModalSheet<TestSubject>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.background,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppConstants.radiusXl),
        ),
      ),
      builder: (_) => const AvoidPickerSheet(),
    );

class AvoidPickerSheet extends ConsumerStatefulWidget {
  const AvoidPickerSheet({super.key});

  static const searchKey = Key('avoid_picker_search');
  static Key groupKey(String key) => ValueKey('avoid_picker_group_$key');
  static Key resultKey(String id) => ValueKey('avoid_picker_result_$id');

  @override
  ConsumerState<AvoidPickerSheet> createState() => _AvoidPickerSheetState();
}

class _AvoidPickerSheetState extends ConsumerState<AvoidPickerSheet> {
  static const _debounce = Duration(milliseconds: 300);
  static const _maxResults = 6;

  Timer? _timer;
  String _query = '';

  /// Kept for [dispose], where [ref] is no longer for use.
  late final IngredientAutocompleteNotifier _search;

  @override
  void initState() {
    super.initState();
    _search = ref.read(ingredientAutocompleteProvider.notifier);
  }

  /// However the sheet closes (a pick, a swipe, back), the shared search
  /// starts empty for the next screen using it (the meal tracker). After
  /// this frame: not while the tree is being torn down.
  @override
  void dispose() {
    _timer?.cancel();
    final search = _search;
    Future.microtask(() => search.searchIngredients(''));
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _query = value.trim());
    _timer?.cancel();
    _timer = Timer(
      _debounce,
      () => ref
          .read(ingredientAutocompleteProvider.notifier)
          .searchIngredients(value),
    );
  }

  void _pick(TestSubject s) => Navigator.of(context).pop(s);

  @override
  Widget build(BuildContext context) {
    final listed = {
      for (final f in ref.watch(avoidedFoodsProvider).value ?? const <Never>[])
        f.subject.id,
    };
    final search = ref.watch(ingredientAutocompleteProvider);
    final searching = _query.length >= AppConstants.ingredientSearchMinChars;
    final results = searching
        ? [
            for (final r in search.suggestions)
              if (!listed.contains((
                'ingredient',
                ingredientKey(r.matchedName),
              )))
                r,
          ].take(_maxResults).toList()
        : const [];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: AppConstants.paddingMd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppConstants.spacing12,
            children: [
              Semantics(
                header: true,
                child: const Text(
                  TestCopy.avoidPickerTitle,
                  style: TextStyle(
                    fontSize: AppTheme.fontSizeTitle,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.foreground,
                  ),
                ),
              ),
              BbLabeledField(
                label: TestCopy.avoidPickerSearch,
                child: TextField(
                  key: AvoidPickerSheet.searchKey,
                  decoration: const InputDecoration(
                    hintText: TestCopy.avoidPickerHint,
                    prefixIcon: Icon(Icons.search),
                  ),
                  textInputAction: TextInputAction.search,
                  onChanged: _onChanged,
                ),
              ),
              if (searching && search.searchError != null)
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    ErrorCopy.generic,
                    style: AppTheme.bodyMutedStyle,
                  ),
                ),
              for (final r in results)
                _Row(
                  tapKey: AvoidPickerSheet.resultKey(r.id),
                  label: r.matchedName,
                  onTap: () => _pick(
                    TestSubject(
                      'ingredient',
                      ingredientKey(r.matchedName),
                      r.matchedName.trim(),
                    ),
                  ),
                ),
              Semantics(
                header: true,
                child: const Text(
                  TestCopy.avoidPickerGroups,
                  style: AppTheme.bodyMutedStyle,
                ),
              ),
              for (final g in TestCopy.groups)
                if (!listed.contains(g.id))
                  _Row(
                    tapKey: AvoidPickerSheet.groupKey(g.key),
                    label: g.name,
                    onTap: () => _pick(g),
                  ),
              const FodmapInfoLink(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.tapKey, required this.label, required this.onTap});

  final Key tapKey;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => BbTapArea(
    tapKey: tapKey,
    onTap: onTap,
    child: Row(
      children: [
        Expanded(child: Text(label, style: AppTheme.bodyStyle)),
        const ExcludeSemantics(
          child: Icon(Icons.add, color: AppTheme.mutedForeground),
        ),
      ],
    ),
  );
}
