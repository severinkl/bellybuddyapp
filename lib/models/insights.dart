import 'package:flutter/foundation.dart' show setEquals;

import '../utils/date_format_utils.dart';
import 'insight_progress.dart';
import 'insight_rules.dart';

/// How a day went, from the mean of its gut-feeling entries' scores (each
/// the entry's worst gut symptom, `gutFeelingScore`) and the levels of
/// `gutFeelingLevelFor` (higher = worse).
enum DayClass {
  /// „Sehr gut" or „Gut": a mean of at most 2.5.
  good,

  /// „Mittel": above 2.5, at most 3.5.
  medium,

  /// „Schlecht": above 3.5.
  hard,

  /// No gut-feeling entry that day („kein Bauchgefühl" in the Muster
  /// calendar, „kein Eintrag" elsewhere).
  none,
}

/// One day of the insights calendar.
class InsightDay {
  const InsightDay({required this.day, required this.dayClass});

  /// The local day, at midnight.
  final DateTime day;

  final DayClass dayClass;

  @override
  bool operator ==(Object other) =>
      other is InsightDay && other.day == day && other.dayClass == dayClass;

  @override
  int get hashCode => Object.hash(day, dayClass);

  @override
  String toString() => 'InsightDay($day, ${dayClass.name})';
}

/// An ingredient that was there before [count] of the [of] days of a
/// column: „Reis · an 3 von 4 guten Tagen".
class IngredientCount {
  const IngredientCount(this.name, this.count, {required this.of});

  /// The trimmed spelling from the most recent meal that lists it.
  final String name;

  /// Days of the column it was there on (in the 24 h before the day's
  /// first entry of the column's class).
  final int count;

  /// All days of the column ([DayColumn.days]).
  final int of;

  @override
  bool operator ==(Object other) =>
      other is IngredientCount &&
      other.name == name &&
      other.count == count &&
      other.of == of;

  @override
  int get hashCode => Object.hash(name, count, of);

  @override
  String toString() => 'IngredientCount($name, $count of $of)';
}

/// The good or the hard days of the window („Deine guten Tage" /
/// „Deine schweren Tage") and what was often there before them.
class DayColumn {
  const DayColumn({
    required this.days,
    this.often = const [],
    this.staplesLeftOut = false,
  });

  /// Days of the column's class in the window.
  final int days;

  /// Whether there are enough [days] ([InsightRules.minColumnDays]) to show
  /// the column. Otherwise the page says „Noch zu wenige gute/schwere
  /// Tage".
  bool get shown => days >= InsightRules.minColumnDays;

  /// „oft dabei": ingredients there on at least
  /// [InsightRules.minOftenCount] of the [days] and on at least
  /// [InsightRules.minOftenShare] of them, minus the staples (also „oft
  /// dabei" in the other shown column). Most frequent first, then by name;
  /// at most [InsightRules.maxOften]. Empty while the column is not
  /// [shown].
  final List<IngredientCount> often;

  /// Whether staples were left out of [often] (the page says so). App
  /// only: not in core's vectors.
  final bool staplesLeftOut;

  @override
  bool operator ==(Object other) =>
      other is DayColumn &&
      other.days == days &&
      other.staplesLeftOut == staplesLeftOut &&
      _listEquals(other.often, often);

  @override
  int get hashCode => Object.hash(days, staplesLeftOut, Object.hashAll(often));

  @override
  String toString() =>
      'DayColumn(days: $days, often: $often, '
      'staplesLeftOut: $staplesLeftOut)';
}

/// An ingredient that was there before hard days clearly more often than
/// before good days („Fällt mir auf"): „Zwiebel · an 4 von 5 schweren Tagen
/// dabei · an guten Tagen: 1 von 6".
class Noticed {
  const Noticed({
    required this.name,
    required this.hard,
    required this.hardDays,
    required this.good,
    required this.goodDays,
    this.uncertain = false,
  });

  /// The trimmed spelling from the most recent meal that lists it.
  final String name;

  /// Hard days it was there on.
  final int hard;

  /// All hard days in the window.
  final int hardDays;

  /// Good days it was there on.
  final int good;

  /// All good days in the window; 0 reads „an guten Tagen: noch keine".
  final int goodDays;

  /// There on only [InsightRules.uncertainHard] hard days so far: marked
  /// „noch unsicher".
  final bool uncertain;

  @override
  bool operator ==(Object other) =>
      other is Noticed &&
      other.name == name &&
      other.hard == hard &&
      other.hardDays == hardDays &&
      other.good == good &&
      other.goodDays == goodDays &&
      other.uncertain == uncertain;

  @override
  int get hashCode =>
      Object.hash(name, hard, hardDays, good, goodDays, uncertain);

  @override
  String toString() =>
      'Noticed($name: hard $hard of $hardDays, good $good of $goodDays'
      '${uncertain ? ', uncertain' : ''})';
}

/// What Home's insight card shows once the insights are unlocked.
sealed class InsightPick {
  const InsightPick();
}

/// The top „Fällt mir auf" item (never an uncertain one).
final class NoticedPick extends InsightPick {
  const NoticedPick(this.noticed);

  final Noticed noticed;

  @override
  bool operator ==(Object other) =>
      other is NoticedPick && other.noticed == noticed;

  @override
  int get hashCode => noticed.hashCode;

  @override
  String toString() => 'NoticedPick($noticed)';
}

/// Nothing stands out, but the good days have ingredients „oft dabei":
/// „An guten Tagen gab's oft Haferflocken, Reis und Karotte".
final class GoodDaysPick extends InsightPick {
  const GoodDaysPick(this.goodDays);

  /// The shown good-days column, with at least one item.
  final DayColumn goodDays;

  @override
  bool operator ==(Object other) =>
      other is GoodDaysPick && other.goodDays == goodDays;

  @override
  int get hashCode => goodDays.hashCode;

  @override
  String toString() => 'GoodDaysPick($goodDays)';
}

/// Nothing to tell yet: „Noch fällt mir nichts Eindeutiges auf".
final class NothingYetPick extends InsightPick {
  const NothingYetPick();

  @override
  bool operator ==(Object other) => other is NothingYetPick;

  @override
  int get hashCode => (NothingYetPick).hashCode;

  @override
  String toString() => 'NothingYetPick()';
}

/// One day of the first-patterns journey: a local day with any entry, and
/// whether one of them was a Bauchgefühl.
class JourneyDay {
  const JourneyDay(this.day, {required this.gutFeeling});

  /// The local day, at midnight.
  final DateTime day;

  final bool gutFeeling;

  @override
  bool operator ==(Object other) =>
      other is JourneyDay && other.day == day && other.gutFeeling == gutFeeling;

  @override
  int get hashCode => Object.hash(day, gutFeeling);

  @override
  String toString() => 'JourneyDay($day, gutFeeling: $gutFeeling)';
}

/// What the last 30 local days of entries show (`computeInsights`):
/// observations from the user's own entries, never a finding. Everything
/// except [progress] is meant for display only once [unlocked]: by the
/// 30-day rule, or for good once the first patterns were unlocked
/// ([everUnlocked]).
class Insights {
  const Insights({
    required this.progress,
    required this.calendar,
    required this.goodDays,
    required this.hardDays,
    required this.noticed,
    required this.pick,
    this.journey = const [],
    this.calmDayIngredients = const {},
    this.everUnlocked = false,
    this.lastEntryDay,
  });

  /// Toward the first patterns: active days and gut-feeling entries.
  final InsightProgress progress;

  /// The first patterns were unlocked once (the profile's
  /// `patterns_unlocked_at`): they stay unlocked, whatever [progress] says.
  final bool everUnlocked;

  bool get unlocked => progress.unlocked || everUnlocked;

  /// Unlocked only through [everUnlocked], the 30-day counts below the rule
  /// again: the Muster page says it rests on few entries.
  bool get thin => everUnlocked && !progress.unlocked;

  /// The local day of the latest entry up to today (its wall-clock day);
  /// null when unknown: none in the window and none looked up before it.
  final DateTime? lastEntryDay;

  /// Days from [lastEntryDay] to today (the last [calendar] day); null
  /// while [lastEntryDay] is.
  int? get daysSinceLastEntry {
    final last = lastEntryDay;
    if (last == null || calendar.isEmpty) return null;
    return daysBetween(last, calendar.last.day);
  }

  /// Every day of the window, oldest first; the last one is today.
  final List<InsightDay> calendar;

  /// Days in the window with at least one gut-feeling entry.
  int get gutFeelingDays =>
      calendar.where((d) => d.dayClass != DayClass.none).length;

  final DayColumn goodDays;

  final DayColumn hardDays;

  /// „Fällt mir auf": the shown items (at most [InsightRules.maxNoticed]),
  /// then the „noch unsicher" ones (at most [InsightRules.maxUncertain]).
  /// Empty unless [showNoticed].
  final List<Noticed> noticed;

  /// Whether the Muster page shows „Fällt mir auf" (even empty): from
  /// [InsightRules.minHardDays] hard days on.
  bool get showNoticed => hardDays.days >= InsightRules.minHardDays;

  /// What Home's card shows once [unlocked].
  final InsightPick pick;

  /// The latest [InsightRules.daysNeeded] local days of the window with any
  /// entry, oldest first: the dots of the first-patterns journey. Its length
  /// is the active days, up to [InsightRules.daysNeeded].
  final List<JourneyDay> journey;

  /// The ingredient keys (`ingredientKey`: trimmed, lower case; a recipe
  /// line is one by `RecipeIngredient.isFood`) of the window's meals on
  /// local days without a „Schlecht" gut-feeling entry (days without any
  /// count): what ranks recipes up while [unlocked] is false.
  final Set<String> calmDayIngredients;

  /// Whether today (the last [calendar] day) has an entry already: today's
  /// entry then no longer moves the [progress] on, the next day does.
  bool get loggedToday {
    final last = journey.lastOrNull;
    return last != null &&
        calendar.isNotEmpty &&
        isSameDay(last.day, calendar.last.day);
  }

  /// These insights with only [taste] as a finding (Belly Buddy Plus
  /// locked, variant B): „Fällt mir auf" holds just a [NoticedPick]'s item,
  /// the good days' „oft dabei" only for a [GoodDaysPick], the hard days'
  /// never; the day counts stay.
  Insights tasteOnly(InsightPick taste) => Insights(
    progress: progress,
    calendar: calendar,
    goodDays: taste is GoodDaysPick ? goodDays : DayColumn(days: goodDays.days),
    hardDays: DayColumn(days: hardDays.days),
    noticed: [if (taste case NoticedPick(:final noticed)) noticed],
    pick: taste,
    journey: journey,
    calmDayIngredients: calmDayIngredients,
    everUnlocked: everUnlocked,
    lastEntryDay: lastEntryDay,
  );

  @override
  bool operator ==(Object other) =>
      other is Insights &&
      other.progress == progress &&
      _listEquals(other.calendar, calendar) &&
      other.goodDays == goodDays &&
      other.hardDays == hardDays &&
      _listEquals(other.noticed, noticed) &&
      other.pick == pick &&
      _listEquals(other.journey, journey) &&
      setEquals(other.calmDayIngredients, calmDayIngredients) &&
      other.everUnlocked == everUnlocked &&
      other.lastEntryDay == lastEntryDay;

  @override
  int get hashCode => Object.hash(
    progress,
    Object.hashAll(calendar),
    goodDays,
    hardDays,
    Object.hashAll(noticed),
    pick,
    Object.hashAll(journey),
    Object.hashAllUnordered(calmDayIngredients),
    everUnlocked,
    lastEntryDay,
  );

  @override
  String toString() =>
      'Insights($progress, goodDays: $goodDays, hardDays: $hardDays, '
      'noticed: $noticed, pick: $pick, journey: $journey, '
      'calmDayIngredients: $calmDayIngredients, '
      'everUnlocked: $everUnlocked, lastEntryDay: $lastEntryDay)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
