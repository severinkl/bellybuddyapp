import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/diary_provider.dart';
import '../../../widgets/common/bb_sheet_messenger.dart';
import 'detail_sheets/meal_detail_sheet.dart';
import 'detail_sheets/toilet_detail_sheet.dart';
import 'detail_sheets/gut_feeling_detail_sheet.dart';
import 'detail_sheets/detail_sheet_scaffold.dart';
import 'detail_sheets/drink_detail_sheet.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';

void showDiaryDetailSheet(
  BuildContext context,
  WidgetRef ref,
  DiaryEntry entry,
) {
  showBbBottomSheet<void>(
    context: context,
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
        // Placeholder until the note's own detail sheet: shows the text and
        // can delete it.
        NoteDiaryData(:final note) => DetailSheetScaffold(
          title: entry.title,
          trackedAt: note.trackedAt,
          scrollController: scrollController,
          canEdit: false,
          isEditing: false,
          saving: false,
          entry: entry,
          content: Text(note.text),
        ),
      },
    ),
  );
}
