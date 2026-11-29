import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../config/constants.dart';
import '../../../../providers/diary_provider.dart';
import '../../../../providers/entries_provider.dart';
import '../../../../router/route_names.dart';
import 'detail_sheet_scaffold.dart';
import 'meal_detail.dart';

class MealDetailSheet extends StatelessWidget {
  final DiaryEntry entry;
  final MealDiaryData data;
  final WidgetRef parentRef;
  final ScrollController scrollController;

  const MealDetailSheet({
    super.key,
    required this.entry,
    required this.data,
    required this.parentRef,
    required this.scrollController,
  });

  static const repeatKey = Key('meal_detail_repeat');

  @override
  Widget build(BuildContext context) {
    return DetailSheetScaffold(
      title: entry.title,
      trackedAt: entry.trackedAt,
      scrollController: scrollController,
      canEdit: false,
      isEditing: false,
      saving: false,
      onDelete: () async {
        final result = await parentRef
            .read(entriesProvider.notifier)
            .deleteByType(entry.type.name, entry.id);
        refreshDiaryDays(parentRef);
        return result;
      },
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MealDetail(meal: data.meal),
          AppConstants.gap16,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Bearbeiten'),
              onPressed: () async {
                await context.push(
                  RoutePaths.mealTrackerEditFor(data.meal.id),
                  extra: data.meal,
                );
                // Dismiss the sheet on return so the user lands back on the
                // refreshed diary instead of the now-stale preview on top.
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ),
          AppConstants.gap8,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: MealDetailSheet.repeatKey,
              icon: const Icon(Icons.replay),
              label: const Text('Nochmal eintragen'),
              onPressed: () async {
                await context.push(
                  RoutePaths.mealTrackerRepeatFor(data.meal.id),
                  extra: data.meal,
                );
                // Back on the diary, which shows the new meal (if saved).
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ),
        ],
      ),
    );
  }
}
