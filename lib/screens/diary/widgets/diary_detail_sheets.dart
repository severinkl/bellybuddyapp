import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/diary_provider.dart';
import '../../../widgets/common/bb_sheet_messenger.dart';
import 'detail_sheets/meal_detail_sheet.dart';
import 'detail_sheets/toilet_detail_sheet.dart';
import 'detail_sheets/gut_feeling_detail_sheet.dart';
import 'detail_sheets/drink_detail_sheet.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';

void showDiaryDetailSheet(
  BuildContext context,
  WidgetRef ref,
  DiaryEntry entry,
) {
  showBbModalSheet(
    context: context,
    // Above the bottom bar and its plus, not under them (the Tagebuch's
    // own navigator lies below the bar).
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (context) {
      // Above the soft keyboard while a note or amount is edited: padding
      // outside the draggable shrinks it.
      return Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) => BbSheetMessenger(
            child: switch (entry.data) {
              MealDiaryData() => MealDetailSheet(
                entry: entry,
                data: entry.data as MealDiaryData,
                scrollController: scrollController,
              ),
              ToiletDiaryData() => ToiletDetailSheet(
                entry: entry,
                data: entry.data as ToiletDiaryData,
                parentRef: ref,
                scrollController: scrollController,
              ),
              GutFeelingDiaryData() => GutFeelingDetailSheet(
                entry: entry,
                data: entry.data as GutFeelingDiaryData,
                parentRef: ref,
                scrollController: scrollController,
              ),
              DrinkDiaryData() => DrinkDetailSheet(
                entry: entry,
                data: entry.data as DrinkDiaryData,
                parentRef: ref,
                scrollController: scrollController,
              ),
            },
          ),
        ),
      );
    },
  );
}
