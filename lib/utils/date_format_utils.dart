import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show TimeOfDay;

import '../config/constants.dart';

/// Returns the start of the given day (midnight).
DateTime startOfDay(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

/// Returns the start of the next day (exclusive end bound for date queries):
/// the next calendar midnight, also on a day with 23 or 25 hours.
DateTime endOfDay(DateTime dt) => addDays(dt, 1);

/// The day [days] calendar days after [d]'s date (before it when negative),
/// at midnight. Calendar arithmetic, so it never drifts across DST switches
/// the way adding `Duration(days: …)` does.
DateTime addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

/// „10.12.": day and month of [d] as given (convert to local first for a real
/// instant).
String formatDayMonth(DateTime d) => '${d.day}.${d.month}.';

/// Whole calendar days from [from]'s date to [to]'s (negative when [to] is
/// earlier). Counted in UTC, so a DST switch never shortens or lengthens a
/// day.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// The Monday of [d]'s week, at midnight.
DateTime mondayOf(DateTime d) => addDays(d, 1 - d.weekday);

/// The ISO 8601 week number of [d]'s date (1–53): weeks start on Monday,
/// and a week belongs to the year its Thursday falls in. Pass a local time
/// for the user's week.
int isoWeekOf(DateTime d) {
  final thursday = addDays(d, DateTime.thursday - d.weekday);
  // Counted in UTC, so a DST switch never shortens a day.
  final dayOfYear = DateTime.utc(
    thursday.year,
    thursday.month,
    thursday.day,
  ).difference(DateTime.utc(thursday.year)).inDays;
  return dayOfYear ~/ 7 + 1;
}

/// The German weekday names, Monday first (index: `weekday - 1`).
const kWeekdayNames = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// Their two-letter short forms, Monday first („Mo" … „So").
final List<String> kWeekdayShortNames = List.unmodifiable([
  for (final name in kWeekdayNames) name.substring(0, 2),
]);

/// Formats [d]'s date as ISO 'yyyy-MM-dd' (e.g. a Postgres `date`).
String formatIsoDate(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// Formats a DateTime as a German relative time string (e.g. "vor 5 Min.")
String formatTimeAgo(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'gerade eben';
  if (diff.inMinutes < 60) return 'vor ${diff.inMinutes} Min.';
  if (diff.inHours < 24) return 'vor ${diff.inHours} Std.';
  if (diff.inDays == 1) return 'vor 1 Tag';
  return 'vor ${diff.inDays} Tagen';
}

/// Formats a 7-day analysis date range string (e.g. "Analysiert: 6. Mär – 13. Mär 2026")
String formatAnalysisDateRange(DateTime createdAt) {
  final end = createdAt;
  final start = end.subtract(const Duration(days: 7));
  final df = DateFormat('d. MMM', 'de_DE');
  final yearFmt = DateFormat('yyyy');
  return 'Analysiert: ${df.format(start)} \u2013 ${df.format(end)} ${yearFmt.format(end)}';
}

/// Formats a DateTime as "DD.MM.YYYY HH:mm Uhr" (e.g., "13.03.2026 14:30 Uhr")
String formatDateTimeShort(DateTime dt) {
  return '${dt.day}.${dt.month}.${dt.year} '
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')} Uhr';
}

/// Formats a DateTime as "d. MMMM yyyy" in German locale (e.g., "13. März 2026")
String formatDateLong(DateTime dt) {
  return DateFormat('d. MMMM yyyy', 'de_DE').format(dt);
}

/// [hour] and [minute] as zero-padded „HH:MM" (e.g., "07:05").
String formatHourMinute(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

/// [minutes] of the day as „HH:MM" (e.g., 425 → "07:05").
String formatMinutes(int minutes) =>
    formatHourMinute(minutes ~/ 60, minutes % 60);

/// [t] as „HH:MM".
String formatTimeOfDay(TimeOfDay t) => formatHourMinute(t.hour, t.minute);

/// „HH:MM" as minutes of the day; null when malformed or out of range.
int? minutesOfHhmm(String hhmm) {
  final parts = hhmm.split(':');
  if (parts.length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return h * 60 + m;
}

/// [minutes] of the day as a [TimeOfDay].
TimeOfDay timeOfDayOfMinutes(int minutes) =>
    TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

/// [t] as minutes of the day.
int minutesOfTimeOfDay(TimeOfDay t) => t.hour * 60 + t.minute;

/// „HH:MM" as a [TimeOfDay]; null when malformed ([minutesOfHhmm]).
TimeOfDay? timeOfDayOfHhmm(String hhmm) {
  final minutes = minutesOfHhmm(hhmm);
  return minutes == null ? null : timeOfDayOfMinutes(minutes);
}

/// Formats a DateTime as "HH:mm" (e.g., "14:30")
String formatTime(DateTime dt) {
  return DateFormat('HH:mm', 'de_DE').format(dt);
}

/// Formats a DateTime as "EEEE, dd.MM.yyyy HH:mm Uhr" in German locale
/// (e.g., "Freitag, 13.03.2026 14:30 Uhr")
String formatDateTimeFull(DateTime dt) {
  return '${DateFormat('EEEE, dd.MM.yyyy HH:mm', 'de_DE').format(dt)} Uhr';
}

/// Formats a DateTime as "EEEE, d. MMMM yyyy" in German locale
/// (e.g., "Freitag, 13. März 2026"): a date spelled out for screen readers.
String formatDateWeekdayLong(DateTime dt) {
  return DateFormat('EEEE, d. MMMM yyyy', 'de_DE').format(dt);
}

/// Formats a DateTime as "EEEE dd.MM.yyyy" in German locale
/// (e.g., "Freitag 13.03.2026")
String formatDateWeekday(DateTime dt) {
  return DateFormat('EEEE dd.MM.yyyy', 'de_DE').format(dt);
}

/// Formats a DateTime as "EEEE, dd.MM" in German locale for compact
/// contexts like AppBar titles (e.g., "Montag, 15.04").
String formatDateWeekdayShort(DateTime dt) {
  return DateFormat('EEEE, dd.MM', 'de_DE').format(dt);
}

/// Formats a DateTime as "dd.MM.yyyy" (e.g., "13.03.2026")
String formatDateShort(DateTime dt) {
  return DateFormat('dd.MM.yyyy', 'de_DE').format(dt);
}

/// Returns true if [a] and [b] fall on the same calendar day.
bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Whether [a] and [b] fall in the same clock minute (seconds do not
/// count: a time picked again, or „Jetzt" tapped, is no change).
bool isSameMinute(DateTime a, DateTime b) =>
    isSameDay(a, b) && a.hour == b.hour && a.minute == b.minute;

/// The moment an entry for [initialDate] is logged at: [now] when null; on
/// today the current clock time (h:m of [now]); on any other day 12:00.
/// [now] defaults to [DateTime.now()]. Idempotent.
DateTime buildTrackedAt(DateTime? initialDate, {DateTime? now}) {
  final current = now ?? DateTime.now();
  if (initialDate == null) return current;
  final sameDay = isSameDay(initialDate, current);
  return DateTime(
    initialDate.year,
    initialDate.month,
    initialDate.day,
    sameDay ? current.hour : 12,
    sameDay ? current.minute : 0,
  );
}

/// The months' three-letter short forms, January first („Jan" … „Dez").
const List<String> kMonthShortNames = [
  'Jan',
  'Feb',
  'Mär',
  'Apr',
  'Mai',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Okt',
  'Nov',
  'Dez',
];

/// [day] as „Mi, 18. Nov".
String formatLogTargetDay(DateTime day) =>
    '${kWeekdayShortNames[day.weekday - 1]}, ${day.day}. '
    '${kMonthShortNames[day.month - 1]}';

/// [d] as „28. Mär 2025".
String formatDayMonthYear(DateTime d) =>
    '${d.day}. ${kMonthShortNames[d.month - 1]} ${d.year}';

/// [at] (a local time) as „heute, 09:12", „gestern, 09:12" or
/// „19. Nov., 09:12", by calendar days back from [now] (by date, so a
/// 23-hour DST day is still one day).
String formatRecentDayTime(DateTime at, DateTime now) {
  final day =
      _relativeDayWord(at, now)?.toLowerCase() ??
      DateFormat('d. MMM', 'de_DE').format(at);
  return '$day, ${formatTime(at)}';
}

/// [at] as one short label, as the trackers' date-and-time pill shows it:
/// „Heute, 23:26", „Gestern, 08:10", „Sa, 29.11., 19:30", and a day of
/// another year than [now]'s with its year („24.11.2025, 09:00").
String formatPillDayTime(DateTime at, DateTime now) {
  final day =
      _relativeDayWord(at, now) ??
      (at.year == now.year
          ? '${kWeekdayShortNames[at.weekday - 1]}, ${formatDayMonth(at)}'
          : '${formatDayMonth(at)}${at.year}');
  return '$day, ${formatTime(at)}';
}

/// „Heute" or „Gestern" for [date] by calendar days back from [today];
/// null for any other day.
String? _relativeDayWord(DateTime date, DateTime today) =>
    isSameDay(date, today)
    ? 'Heute'
    : isSameDay(date, addDays(today, -1))
    ? 'Gestern'
    : null;

/// The diary's day switcher label: „Heute", „Gestern" or „Mo., 23. Nov."
/// (by calendar days back from [today]); a day of another year than
/// [today]'s names the year instead of the weekday („24. Nov. 2025"), so
/// the label stays short (a screen reader gets the full date elsewhere).
String formatDiaryDayLabel(DateTime date, DateTime today) =>
    _relativeDayWord(date, today) ??
    (date.year == today.year ? _diaryDayFormat : _diaryDayYearFormat).format(
      date,
    );

final _diaryDayFormat = DateFormat('E, d. MMM', 'de_DE');
final _diaryDayYearFormat = DateFormat('d. MMM y', 'de_DE');

/// Said when an entry's time is later than now.
const futureTimeMessage =
    'Diese Uhrzeit liegt in der Zukunft. Wähl bitte eine Zeit bis jetzt.';

/// [futureTimeMessage] when [trackedAt] is more than
/// [AppConstants.futureEntryTolerance] after [now] (both wall-clock values),
/// else null.
String? futureTimeError(DateTime trackedAt, DateTime now) =>
    trackedAt.isAfter(now.add(AppConstants.futureEntryTolerance))
    ? futureTimeMessage
    : null;

/// [picked] unless it is later than [now]: then [now] to the minute (a
/// picker stops at now).
DateTime clampToNow(DateTime picked, DateTime now) => picked.isAfter(now)
    ? DateTime(now.year, now.month, now.day, now.hour, now.minute)
    : picked;
