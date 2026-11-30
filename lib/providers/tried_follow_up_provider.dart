import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/alternative_choice.dart';
import '../models/meal_entry.dart';
import '../services/alternatives/alternative_ranking.dart';
import '../services/ingredient_service.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import '../utils/retry_helper.dart';
import 'alternative_choices_provider.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'entries_provider.dart';
import 'plus_provider.dart';
import 'today_provider.dart';

/// How many days after „Probiere ich" the Buddy asks how it went.
const triedFollowUpDays = 3;

/// After this many days a „Probiere ich" choice is no longer asked about
/// (stale; and its meals are no longer read).
const triedFollowUpMaxDays = 30;

/// The flag suffix of [BuddyAnnouncement.triedFollowUp] for [c]:
/// `<ingredientId>_<replacementId>`, so each pair is asked about once.
String triedFollowUpSuffix(AlternativeChoice c) =>
    '${c.ingredientId}_${c.replacementId}';

/// The „Probiere ich" choices the Buddy may ask about by [today]: stored,
/// chosen at least [triedFollowUpDays] and at most [triedFollowUpMaxDays]
/// local days before ([AlternativeChoice.chosenAt]: when „Probiere ich" was
/// given, also as a changed verdict; a real instant: its local date),
/// oldest first.
List<AlternativeChoice> triedFollowUpCandidates(
  List<AlternativeChoice> tried,
  DateTime today,
) {
  final day = startOfDay(today);
  return [
    for (final c in tried)
      if (!c.isPending && c.kind == AlternativeChoiceKind.tryIt)
        if (daysBetween(startOfDay(c.chosenAt.toLocal()), day) case final age
            when age >= triedFollowUpDays && age <= triedFollowUpMaxDays)
          c,
  ]..sort((a, b) => a.chosenAt.compareTo(b.chosenAt));
}

/// The first of [candidates] whose replacement was eaten since (a meal on a
/// later local day than „Probiere ich" was chosen lists it, by base name:
/// [KeyedMeals.eatenAfter]); null without one.
AlternativeChoice? firstEatenSince(
  List<AlternativeChoice> candidates,
  KeyedMeals meals,
) {
  for (final c in candidates) {
    if (meals.eatenAfter(c.replacementName, c.chosenAt) > 0) return c;
  }
  return null;
}

/// The „Probiere ich" pair the Buddy asks about on Home (spec §9): a
/// choice at least [triedFollowUpDays] days old whose replacement was
/// eaten since and that he has not asked about yet (its flag,
/// [BuddyNotifier.announcementShown]); the oldest such. Null while Plus is
/// locked (the Alternativen are Plus), signed out, without one, or when
/// the meals can't be read (logged; asked on a later visit).
///
/// Read again when today's meals change (a meal with the alternative
/// eaten today counts today, also before it reached the server: today's
/// entries join the stored meals; compared by content, so a reload after
/// another entry's write reads nothing again) and once a played follow-up left the
/// Buddy's pending ones, so the next pair not asked about comes up.
final triedFollowUpDueProvider = FutureProvider<AlternativeChoice?>((
  ref,
) async {
  if (ref.watch(plusLockedProvider)) return null;
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  final candidates = triedFollowUpCandidates(
    ref.watch(triedAlternativesProvider),
    ref.watch(todayProvider),
  );
  if (candidates.isEmpty) return null;
  final today = ref
      .watch(entriesProvider.select((s) => _SameMeals(s.meals)))
      .meals;
  ref.watch(
    buddyProvider.select(
      (s) =>
          s.value?.announcements.contains(BuddyAnnouncement.triedFollowUp) ??
          false,
    ),
  );
  final buddy = ref.read(buddyProvider.notifier);
  final open = <AlternativeChoice>[];
  for (final c in candidates) {
    final shown = await buddy.announcementShown(
      BuddyAnnouncement.triedFollowUp,
      triedFollowUpSuffix(c),
    );
    if (!shown) open.add(c);
  }
  if (open.isEmpty) return null;
  try {
    final rows = await ref
        .read(ingredientServiceProvider)
        .fetchMealsSince(userId, startOfDay(open.first.chosenAt.toLocal()));
    final stored = {for (final row in rows) row['id']};
    final meals = KeyedMeals([
      for (final m in today)
        if (!stored.contains(m.id))
          (trackedAt: m.trackedAt, ingredients: m.ingredients),
      for (final row in rows) mealIngredientsFromRow(row),
    ]);
    return firstEatenSince(open, meals);
  } catch (e, st) {
    const AppLogger('TriedFollowUp').error('reading the meals failed', e, st);
    return null;
  }
}, retry: noRetry);

/// [meals], equal for equal content ([MealEntry] compares by value).
class _SameMeals {
  const _SameMeals(this.meals);

  final List<MealEntry> meals;

  @override
  bool operator ==(Object other) =>
      other is _SameMeals && listEquals(other.meals, meals);

  @override
  int get hashCode => Object.hashAll(meals);
}

/// Whether a pending follow-up with flag suffix [suffix] still applies as
/// it plays: Plus open, and its pair is still „Probiere ich" (answered
/// meanwhile, e.g. in Alternativen, it is withdrawn). While the choices
/// load, or none pending, it applies.
bool triedFollowUpStillApplies(Ref ref, {required String? suffix}) {
  if (ref.watch(plusLockedProvider)) return false;
  if (suffix == null) return true;
  final choice = triedChoiceOf(ref, suffix);
  return choice != null || ref.watch(alternativeChoicesProvider).isLoading;
}

/// The „Probiere ich" choice with flag suffix [suffix]; null without one.
AlternativeChoice? triedChoiceOf(Ref ref, String suffix) {
  for (final c in ref.watch(triedAlternativesProvider)) {
    if (triedFollowUpSuffix(c) == suffix) return c;
  }
  return null;
}
