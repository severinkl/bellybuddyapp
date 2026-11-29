import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/drink.dart';
import '../../../../models/drink_entry.dart';
import '../../../trackers/drink/widgets/drink_search.dart';
import '../../../../utils/drink_helpers.dart';
import '../../../../widgets/common/bb_labeled_field.dart';
import '../../../../widgets/common/note_field.dart';

class DrinkDetail extends StatelessWidget {
  final DrinkEntry drink;
  final bool isEditing;
  final TextEditingController amountController;
  final String? editNotes;
  final ValueChanged<String?> onNotesChanged;

  /// The drink picked while editing; null shows the entry's.
  final Drink? picked;

  /// Whether the drink search is open under the drink row.
  final bool pickingDrink;

  /// Opens or closes the drink search.
  final VoidCallback onToggleDrinkPick;

  /// A drink picked in the search.
  final ValueChanged<Drink> onDrinkPicked;

  static const drinkRowKey = Key('drink_detail_drink_row');

  const DrinkDetail({
    super.key,
    required this.drink,
    required this.isEditing,
    required this.amountController,
    this.editNotes,
    required this.onNotesChanged,
    required this.picked,
    required this.pickingDrink,
    required this.onToggleDrinkPick,
    required this.onDrinkPicked,
  });

  /// The drink shown while editing (the picked one, else the entry's).
  String get _drinkName => picked?.name ?? drink.drinkName;

  @override
  Widget build(BuildContext context) {
    if (isEditing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Getränk',
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: FontWeight.w600,
            ),
          ),
          AppConstants.gap8,
          Semantics(
            button: true,
            label: 'Getränk ändern, $_drinkName',
            excludeSemantics: true,
            onTap: onToggleDrinkPick,
            child: ListTile(
              key: drinkRowKey,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusSm),
                side: const BorderSide(color: AppTheme.border),
              ),
              title: Text(_drinkName),
              trailing: Icon(
                pickingDrink ? Icons.expand_less : Icons.expand_more,
              ),
              onTap: onToggleDrinkPick,
            ),
          ),
          if (pickingDrink) ...[
            AppConstants.gap8,
            DrinkSearch(autofocus: true, onPicked: onDrinkPicked),
          ],
          AppConstants.gap16,
          const Text(
            'Menge (ml)',
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: FontWeight.w600,
            ),
          ),
          AppConstants.gap8,
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: amountController,
            builder: (context, amount, _) => BbLabeledField(
              label: 'Menge in ml',
              child: TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                scrollPadding: AppConstants.fieldWithHintScrollPadding,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(5),
                ],
                decoration: InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppConstants.radiusSm),
                  ),
                  suffixText: 'ml',
                  errorText: DrinkHelpers.amountError(amount.text),
                ),
              ),
            ),
          ),
          AppConstants.gap8,
          NoteRow(initial: editNotes, onChanged: onNotesChanged),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${drink.amountMl} ml',
          style: const TextStyle(
            fontSize: AppTheme.fontSizeTitle,
            fontWeight: FontWeight.w600,
          ),
        ),
        NoteText(drink.notes),
      ],
    );
  }
}
