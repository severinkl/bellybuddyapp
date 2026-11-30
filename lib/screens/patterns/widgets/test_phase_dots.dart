import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';
import '../../../models/tolerance_test.dart';
import '../../../services/insights/test_copy.dart';
import '../../../utils/date_format_utils.dart';
import 'day_class_look.dart';

/// A test's days as dots in two groups, leave-out then reintroduction, each
/// with its caption („5 Tage weglassen", „25. Nov – 29. Nov"): the days
/// before today filled, today ringed, the days to come an outline.
///
/// With [days] (the running test screen) a day so far shows its gut
/// feeling as the Muster calendar does (an icon on a tint; a day without
/// one grey), a leave-out day with the subject („nicht eingehalten") or a
/// rated reintroduction day without it („nicht gegessen") carries a small
/// marker, and each dot is read as „26. Nov: schwer, nicht eingehalten"
/// (today's with „, heute"). Without (Home), the days so far are plainly
/// filled and the dots are silent: the caller reads them as one node.
class TestPhaseDots extends StatelessWidget {
  const TestPhaseDots({
    super.key,
    required this.startsOn,
    required this.leaveOutDays,
    required this.reintroDays,
    required this.today,
    this.days,
    this.dotKey,
    this.markerKey,
    this.dotSize = AppConstants.testDayDotSize,
  });

  final DateTime startsOn;
  final int leaveOutDays;
  final int reintroDays;

  /// Today's dot (0-based): below 0 before the first day, at or past the
  /// last dot once the test is over (then all are filled, none ringed).
  final int today;

  /// The test's days so far, by day; null for the plain look.
  final List<TestDayView>? days;

  /// The [i]-th dot's key.
  final Key Function(int i)? dotKey;

  /// The key of a not-kept day's marker.
  final Key? markerKey;
  final double dotSize;

  @override
  Widget build(BuildContext context) {
    final days = this.days;
    final byDay = days == null ? null : {for (final d in days) d.day: d};
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppConstants.spacingMd,
      children: [
        if (leaveOutDays > 0)
          Expanded(
            flex: leaveOutDays,
            child: _group(
              0,
              leaveOutDays,
              TestCopy.leaveOutGroup(leaveOutDays),
              byDay,
            ),
          ),
        if (reintroDays > 0)
          Expanded(
            flex: reintroDays,
            child: _group(
              leaveOutDays,
              reintroDays,
              TestCopy.reintroGroup(reintroDays),
              byDay,
            ),
          ),
      ],
    );
    return byDay == null ? ExcludeSemantics(child: row) : row;
  }

  Widget _group(
    int first,
    int n,
    String caption,
    Map<DateTime, TestDayView>? byDay,
  ) {
    final range = TestCopy.groupRange(
      addDays(startsOn, first),
      addDays(startsOn, first + n - 1),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppConstants.spacingXs,
      children: [
        Row(
          children: [
            for (var i = first; i < first + n; i++)
              Expanded(child: Center(child: _dot(i, byDay))),
          ],
        ),
        // The dots carry the dates to a screen reader.
        ExcludeSemantics(
          child: Text('$caption\n$range', style: AppTheme.captionMutedStyle),
        ),
      ],
    );
  }

  Widget _dot(int i, Map<DateTime, TestDayView>? byDay) {
    final day = addDays(startsOn, i);
    final isToday = i == today;
    final past = i < today;
    final ring = Border.all(
      color: AppTheme.primary,
      width: AppConstants.borderWidthLg,
    );
    if (byDay == null) {
      return Container(
        key: dotKey?.call(i),
        width: dotSize,
        height: dotSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: past
              ? AppTheme.primary
              : isToday
              ? AppTheme.primarySoft
              : null,
          border: isToday
              ? ring
              : past
              ? null
              : dayNoneBorder,
        ),
      );
    }
    final d = (past || isToday) ? byDay[day] : null;
    final look = d == null ? null : dayClassLook(d.dayClass);
    final marked =
        d != null &&
        switch (d.phase) {
          TestPhase.leaveOut => d.exposed,
          TestPhase.reintro => !d.exposed && d.dayClass != DayClass.none,
          TestPhase.done => false,
        };
    final label = d == null
        ? TestCopy.openDaySemantics(day)
        : TestCopy.daySemantics(d);
    return Semantics(
      key: dotKey?.call(i),
      container: true,
      label: isToday ? TestCopy.todaySemantics(label) : label,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: dotSize,
        child: Stack(
          children: [
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: d == null ? null : look?.fill ?? AppTheme.muted,
                  border: isToday
                      ? ring
                      : d == null || look == null
                      ? dayNoneBorder
                      : null,
                ),
                child: look == null
                    ? null
                    : Icon(
                        look.icon,
                        size: AppConstants.iconSizeXs,
                        color: look.color,
                      ),
              ),
            ),
            if (marked)
              PositionedDirectional(
                end: 0,
                bottom: 0,
                child: TestDayMarker(key: markerKey),
              ),
          ],
        ),
      ),
    );
  }
}

/// The small dot of a day that was not kept („nicht eingehalten" / „nicht
/// gegessen").
class TestDayMarker extends StatelessWidget {
  const TestDayMarker({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: AppConstants.testDayMarkerSize,
    height: AppConstants.testDayMarkerSize,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: AppTheme.foreground,
      border: Border.all(color: AppTheme.background),
    ),
  );
}
