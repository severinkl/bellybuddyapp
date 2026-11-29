import '../../models/meal_entry.dart';
import '../../utils/german_list.dart';

/// The part of the day a meal is eaten in.
enum MealSlot { morning, midday, evening }

/// Morning 5–10, midday 11–16, evening otherwise (as the reminders'
/// `timeSlotForHour`).
MealSlot mealSlotForHour(int hour) {
  if (hour >= 5 && hour <= 10) return MealSlot.morning;
  if (hour >= 11 && hour <= 16) return MealSlot.midday;
  return MealSlot.evening;
}

/// How far back „Zuletzt gegessen" looks.
const recentMealsWindow = Duration(days: 14);

/// A meal eaten lately, as „Zuletzt gegessen" offers it again: the title and
/// ingredients of its latest log, and how often it was eaten in the current
/// slot ([slotCount]).
class RecentMeal {
  const RecentMeal({
    required this.title,
    required this.ingredients,
    required this.slotCount,
  });

  /// [meal]'s title and ingredients (a diary entry to log again).
  RecentMeal.of(MealEntry meal)
    : title = meal.title,
      ingredients = List.unmodifiable(meal.ingredients),
      slotCount = 0;

  final String title;
  final List<String> ingredients;
  final int slotCount;

  /// Eaten often enough in this slot to be labelled „Oft um diese Zeit".
  bool get usual => slotCount >= 3;

  /// The first three ingredients as German copy („Reis, Tofu und Brokkoli").
  String get summary => joinGerman(ingredients.take(3).toList());
}

/// The same meal whatever the case, spacing or ingredient order.
String _keyOf(MealEntry meal) {
  final ingredients =
      meal.ingredients.map((i) => i.trim().toLowerCase()).toList()..sort();
  return '${meal.title.trim().toLowerCase()}\u0000${ingredients.join('\u0000')}';
}

/// Up to [max] distinct meals of [meals] eaten in the [recentMealsWindow]
/// before [now] (wall clock, as `trackedAt`), with ingredients: the ones eaten
/// most often in [now]'s slot first, then the one eaten last.
List<RecentMeal> rankRecentMeals(
  List<MealEntry> meals,
  DateTime now, {
  int max = 3,
}) {
  final since = now.subtract(recentMealsWindow);
  final slot = mealSlotForHour(now.hour);
  final latest = <String, MealEntry>{};
  final counts = <String, int>{};
  for (final meal in meals) {
    if (meal.ingredients.isEmpty || meal.trackedAt.isBefore(since)) continue;
    final key = _keyOf(meal);
    final seen = latest[key];
    if (seen == null || meal.trackedAt.isAfter(seen.trackedAt)) {
      latest[key] = meal;
    }
    final inSlot = mealSlotForHour(meal.trackedAt.hour) == slot;
    counts[key] = (counts[key] ?? 0) + (inSlot ? 1 : 0);
  }
  final keys = latest.keys.toList()
    ..sort((a, b) {
      final bySlot = counts[b]!.compareTo(counts[a]!);
      if (bySlot != 0) return bySlot;
      return latest[b]!.trackedAt.compareTo(latest[a]!.trackedAt);
    });
  return [
    for (final key in keys.take(max))
      RecentMeal(
        title: latest[key]!.title,
        ingredients: List.unmodifiable(latest[key]!.ingredients),
        slotCount: counts[key]!,
      ),
  ];
}
