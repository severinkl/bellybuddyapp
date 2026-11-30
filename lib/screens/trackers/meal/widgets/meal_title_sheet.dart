import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../widgets/common/bb_labeled_field.dart';
import '../../../../widgets/common/bb_bottom_sheet.dart';

/// Public keys for the sheet's interactive elements. Exposed so test code
/// can target them without duplicating the string literal.
const kMealTitleSheetFieldKey = Key('meal_title_sheet_field');
const kMealTitleSheetSubmitKey = Key('meal_title_sheet_submit');
const kMealTitleSheetSkipKey = Key('meal_title_sheet_skip');

/// Result of [showMealTitleSheet].
///
/// `null` from the future means the user dismissed the sheet — the caller
/// should cancel the save. [MealTitleEntered] carries the typed title.
/// [MealTitleSkipped] means the user explicitly chose to save without a
/// title and the caller should proceed with the current (default) title.
sealed class MealTitleSheetOutcome {
  const MealTitleSheetOutcome();
}

final class MealTitleEntered extends MealTitleSheetOutcome {
  final String title;
  const MealTitleEntered(this.title);
}

final class MealTitleSkipped extends MealTitleSheetOutcome {
  const MealTitleSkipped();
}

/// Prompts the user to give their meal a name before saving. Shown when the
/// title is still the pristine default, so the saved meal is identifiable
/// in the diary list. A [suggestion] (built from the ingredients) is
/// prefilled and selected: Speichern takes it, typing replaces it.
Future<MealTitleSheetOutcome?> showMealTitleSheet(
  BuildContext context, {
  String? suggestion,
}) {
  return showBbModalSheet<MealTitleSheetOutcome>(
    context: context,
    isScrollControlled: true, // makes room for the keyboard
    backgroundColor: AppTheme.background,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppConstants.radiusLg),
      ),
    ),
    builder: (_) => _MealTitleSheet(suggestion: suggestion),
  );
}

class _MealTitleSheet extends StatefulWidget {
  final String? suggestion;

  const _MealTitleSheet({this.suggestion});

  @override
  State<_MealTitleSheet> createState() => _MealTitleSheetState();
}

class _MealTitleSheetState extends State<_MealTitleSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final suggestion = widget.suggestion?.trim() ?? '';
    _controller = TextEditingController(text: suggestion)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: suggestion.length,
      );
    _controller.addListener(_onChange);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChange);
    _controller.dispose();
    super.dispose();
  }

  void _onChange() => setState(() {});

  bool get _canSubmit => _controller.text.trim().isNotEmpty;

  void _submit() {
    if (!_canSubmit) return;
    Navigator.of(context).pop(MealTitleEntered(_controller.text.trim()));
  }

  void _skip() {
    Navigator.of(context).pop(const MealTitleSkipped());
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(
        left: AppConstants.spacingLg,
        right: AppConstants.spacingLg,
        top: AppConstants.spacingLg,
        // Float above the keyboard while keeping our own breathing room.
        bottom: bottomInset + AppConstants.spacingLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Gib deiner Mahlzeit einen Namen',
            style: TextStyle(
              fontSize: AppTheme.fontSizeHeading,
              fontWeight: FontWeight.w600,
              color: AppTheme.foreground,
            ),
          ),
          AppConstants.gap8,
          const Text(
            'So findest du sie später schnell im Tagebuch wieder.',
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              color: AppTheme.mutedForeground,
            ),
          ),
          AppConstants.gap16,
          // The hint goes once the user types; the name stays.
          BbLabeledField(
            label: 'Name der Mahlzeit',
            child: TextField(
              key: kMealTitleSheetFieldKey,
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                hintText: 'z. B. Pasta mit Tomaten',
              ),
            ),
          ),
          AppConstants.gap16,
          FilledButton(
            key: kMealTitleSheetSubmitKey,
            onPressed: _canSubmit ? _submit : null,
            child: const Text('Speichern'),
          ),
          AppConstants.gap8,
          TextButton(
            key: kMealTitleSheetSkipKey,
            onPressed: _skip,
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.mutedForeground,
            ),
            child: const Text('Ohne Namen speichern'),
          ),
        ],
      ),
    );
  }
}
