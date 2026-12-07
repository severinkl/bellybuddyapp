import 'dart:math';

import '../../models/meal_entry.dart';
import '../../models/tolerance_test.dart';
import '../../models/user_profile.dart';
import '../../router/route_names.dart';
import '../../utils/date_format_utils.dart';
import '../insights/test_copy.dart';
import '../reminder_copy.dart';

enum PlannedKind {
  meal,
  evening,
  testStart,
  testReintro,
  testResult,
  weeklyRecap,
}

/// One local one-shot notification of the plan: its id, when (device
/// wall clock), the text and the route a tap opens. The title is always
/// „Belly Buddy" (the scheduler sets it).
class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.kind,
    required this.at,
    required this.body,
    required this.route,
  });

  final int id;
  final PlannedKind kind;
  final DateTime at;
  final String body;
  final String route;

  @override
  String toString() => 'PlannedNotification($id, $kind, $at)';
}

/// How many days the plan covers: today and the 6 after it.
const plannedDays = 7;

/// At most this many meal times a day are planned.
const maxMealSlots = 4;

/// Ids (spec §6): meal `1100 + day * 10 + slot`, evening `2100 + day`.
const mealIdBase = 1100;
const eveningIdBase = 2100;
const testReintroId = 3001;
const testResultId = 3002;
const testStartId = 3003;
const weeklyRecapId = 3200;

/// The ids of the reminders the Belly Buddy set in the chat:
/// `chatReminderIdBase` up to `chatReminderIdBase + chatReminderIdCount - 1`
/// (4000–4019). Only `LocalNotificationService.scheduleChatReminders`
/// touches them; no plan ever holds one ([isChatReminderId]).
const chatReminderIdBase = 4000;
const chatReminderIdCount = 20;

/// Whether [id] lies in the chat reminders' range.
bool isChatReminderId(int id) =>
    id >= chatReminderIdBase && id < chatReminderIdBase + chatReminderIdCount;

/// The test reminders' and the recap's time of day.
const _morningHour = 9;

/// A meal logged this long before a slot (up to the slot) skips it today.
const _mealSkipWindow = Duration(hours: 3);

/// The local notifications for today and the next 6 days (spec §6), sorted
/// by time; at most 4 × 7 meals + 7 evenings + 3 test + 1 recap = 39 (iOS
/// keeps 64 pending).
///
/// [now] and every [PlannedNotification.at] are device wall-clock times;
/// days are calendar dates, so a DST switch keeps each time of day.
/// [todayMeals]' `trackedAt` is wall clock and read by its fields.
/// Nothing at or before [now] and nothing inside the quiet hours is
/// planned, except that a test reminder inside moves to the quiet end. The
/// OS permission is not an input: the scheduler checks it.
List<PlannedNotification> planNotifications({
  required UserProfile profile,
  required DateTime now,
  required List<MealEntry> todayMeals,
  required bool gutFeelingToday,
  required bool reviewDoneToday,
  ToleranceTestView? test,
  required bool recapOpenedThisWeek,
  String? buddyName,
  required Random random,
}) {
  if (!profile.notificationsEnabled) return const [];

  final quiet = profile.quietHoursEnabled
      ? _QuietHours.parse(profile.quietStart, profile.quietEnd)
      : null;
  bool inside(DateTime t) => quiet?.contains(t.hour * 60 + t.minute) ?? false;
  DateTime on(int day, int minutes) =>
      DateTime(now.year, now.month, now.day + day, minutes ~/ 60, minutes % 60);

  final plan = <PlannedNotification>[];
  void add(int id, PlannedKind kind, DateTime at, String body, String route) =>
      plan.add(
        PlannedNotification(
          id: id,
          kind: kind,
          at: at,
          body: body,
          route: route,
        ),
      );

  if (profile.remindersEnabled) {
    final slots = profile.mealReminderTimes.take(maxMealSlots).toList();
    final mealTimes = [for (final m in todayMeals) _wallClock(m.trackedAt)];
    for (var day = 0; day < plannedDays; day++) {
      for (var slot = 0; slot < slots.length; slot++) {
        final minutes = minutesOfHhmm(slots[slot]);
        if (minutes == null) continue;
        final at = on(day, minutes);
        if (inside(at)) continue;
        if (day == 0 && _loggedBefore(mealTimes, at)) continue;
        add(
          mealIdBase + day * 10 + slot,
          PlannedKind.meal,
          at,
          ReminderCopy.pickMealBody(at.hour, random, buddyName: buddyName),
          RoutePaths.mealTracker,
        );
      }
    }
  }

  final eveningMinutes = minutesOfHhmm(profile.dailyReviewTime);
  if (profile.dailySummaryEnabled && eveningMinutes != null) {
    for (var day = 0; day < plannedDays; day++) {
      final at = on(day, eveningMinutes);
      if (inside(at)) continue;
      final ({String body, String route})? text = switch (day) {
        0 when !gutFeelingToday => (
          body: ReminderCopy.eveningGutFeeling,
          route: RoutePaths.gutFeelingTracker,
        ),
        0 when !reviewDoneToday => (
          body: ReminderCopy.eveningReview,
          route: RoutePaths.dashboard,
        ),
        0 => null,
        _ => (body: ReminderCopy.eveningAhead, route: RoutePaths.dashboard),
      };
      if (text == null) continue;
      add(eveningIdBase + day, PlannedKind.evening, at, text.body, text.route);
    }
  }

  if (profile.testReminders && test != null && test.isActive) {
    final lastDay = addDays(now, plannedDays - 1);
    for (final (id, kind, day, body) in [
      (
        testStartId,
        PlannedKind.testStart,
        test.startsOn,
        TestCopy.startNotification(test.subject, test.leaveOutDays),
      ),
      (
        testReintroId,
        PlannedKind.testReintro,
        test.reintroStartsOn,
        TestCopy.reintroNotification(test.subject),
      ),
      (
        testResultId,
        PlannedKind.testResult,
        test.resultDay,
        TestCopy.resultNotification,
      ),
    ]) {
      if (daysBetween(day, lastDay) < 0) continue;
      var at = DateTime(day.year, day.month, day.day, _morningHour);
      if (inside(at)) {
        final end = quiet!.end;
        at = DateTime(day.year, day.month, day.day, end ~/ 60, end % 60);
      }
      add(id, kind, at, body, RoutePaths.toleranceTest);
    }
  }

  if (profile.weeklyRecapReminder) {
    final day = (DateTime.monday - now.weekday) % 7;
    final at = on(day, _morningHour * 60);
    final thisWeeksMonday = day == 0;
    if (!inside(at) && !(thisWeeksMonday && recapOpenedThisWeek)) {
      // No recap screen yet (T6): Home.
      add(
        weeklyRecapId,
        PlannedKind.weeklyRecap,
        at,
        ReminderCopy.weeklyRecap,
        RoutePaths.dashboard,
      );
    }
  }

  assert(
    !plan.any((n) => isChatReminderId(n.id)),
    'the plan must not hold a chat reminder id',
  );
  return plan.where((n) => n.at.isAfter(now)).toList()..sort((a, b) {
    final byTime = a.at.compareTo(b.at);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  });
}

/// A meal in `[slot - 3 h, slot]` skips that slot.
bool _loggedBefore(List<DateTime> meals, DateTime slot) {
  final from = slot.subtract(_mealSkipWindow);
  return meals.any((t) => !t.isBefore(from) && !t.isAfter(slot));
}

/// [t]'s wall-clock fields as a local time (a `trackedAt` may sit in the
/// UTC slot; never converted).
DateTime _wallClock(DateTime t) =>
    DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);

/// Whether the time of day [hhmm] lies inside [profile]'s quiet hours while
/// they are on: the planner's rule ([_QuietHours.contains]), for a time
/// the user picks. A malformed time or quiet hours are never inside.
bool insideQuietHours(UserProfile profile, String hhmm) {
  if (!profile.quietHoursEnabled) return false;
  final minutes = minutesOfHhmm(hhmm);
  final quiet = _QuietHours.parse(profile.quietStart, profile.quietEnd);
  return minutes != null && quiet != null && quiet.contains(minutes);
}

/// The quiet hours as minutes of the day: `[start, end)`, over midnight
/// when start > end, never when equal (as core).
class _QuietHours {
  const _QuietHours(this.start, this.end);

  final int start;
  final int end;

  static _QuietHours? parse(String start, String end) {
    final s = minutesOfHhmm(start);
    final e = minutesOfHhmm(end);
    return s == null || e == null ? null : _QuietHours(s, e);
  }

  bool contains(int minutes) {
    if (start < end) return minutes >= start && minutes < end;
    if (start > end) return minutes >= start || minutes < end;
    return false;
  }
}
