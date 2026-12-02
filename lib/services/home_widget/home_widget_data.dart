/// What the app hands the home-screen widget, and the rules the widget
/// applies at render time.
///
/// The app pushes facts, not a look: the Buddy's mood follows the clock
/// (night starts at [DayParts.nightFrom]) and the widget renders while the
/// app sleeps. The native widgets (iOS `BellyBuddyWidget`, Android
/// `BellyBuddyWidgetProvider`) implement [widgetLitAt], [widgetStreakAt]
/// and [widgetBuddyAt] the same way; these Dart versions are the reference.
library;

import '../../providers/buddy_provider.dart';
import '../../utils/date_format_utils.dart';
import '../buddy/daily_care.dart';

/// The Buddy pictures the widget has.
enum WidgetBuddy { hungry, content, asleep }

/// The widget's data: the streak and the last day it counted.
class HomeWidgetData {
  const HomeWidgetData({required this.streak, required this.countedDay});

  /// From the signed-in user's Buddy ([status] null: signed out). A
  /// running streak not counted today ends yesterday.
  factory HomeWidgetData.from(BuddyStatus? status, DateTime today) {
    if (status == null) {
      return const HomeWidgetData(streak: 0, countedDay: null);
    }
    final day = startOfDay(today);
    final DateTime? counted = status.todayCounted
        ? day
        : status.streak > 0
        ? addDays(day, -1)
        : null;
    return HomeWidgetData(streak: status.streak, countedDay: counted);
  }

  /// Current streak in days as the app last evaluated it.
  final int streak;

  /// The last local day with an entry or a saved day; null for none.
  final DateTime? countedDay;

  // The store keys. Mirrored by `BuddyFacts.load` in
  // ios/BellyBuddyWidget/BellyBuddyWidget.swift and `Facts.load` in
  // android/app/src/main/kotlin/com/bellybuddy/belly_buddy/BellyBuddyWidgetProvider.kt.
  static const streakKey = 'streak';
  static const countedDayKey = 'countedDay';
  static const awakeFromKey = 'awakeFrom';
  static const nightFromKey = 'nightFrom';

  /// No streak and no counted day (signed out, or nothing logged yet).
  bool get isEmpty => streak == 0 && countedDay == null;

  /// The key/value pairs stored for the native widgets.
  Map<String, Object> toStore() => {
    streakKey: streak,
    countedDayKey: countedDay == null ? '' : formatIsoDate(countedDay!),
    awakeFromKey: DayParts.awakeFrom,
    nightFromKey: DayParts.nightFrom,
  };

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetData &&
      other.streak == streak &&
      other.countedDay == countedDay;

  @override
  int get hashCode => Object.hash(streak, countedDay);
}

/// Whether the flame burns at [now]: today has counted.
bool widgetLitAt(HomeWidgetData d, DateTime now) {
  final counted = d.countedDay;
  return counted != null && counted == startOfDay(now);
}

/// The streak shown at [now]: kept while today is still open (counted today
/// or yesterday), 0 once a whole day passed without one.
int widgetStreakAt(HomeWidgetData d, DateTime now) {
  final counted = d.countedDay;
  if (counted == null) return 0;
  final today = startOfDay(now);
  return counted == today || counted == addDays(today, -1) ? d.streak : 0;
}

/// The Buddy at [now]: content once today counted; otherwise asleep before
/// [DayParts.awakeFrom] and from [DayParts.nightFrom], hungry in between.
WidgetBuddy widgetBuddyAt(HomeWidgetData d, DateTime now) {
  if (widgetLitAt(d, now)) return WidgetBuddy.content;
  final minute = DayParts.minuteOf(now);
  return minute >= DayParts.awakeFrom && minute < DayParts.nightFrom
      ? WidgetBuddy.hungry
      : WidgetBuddy.asleep;
}
