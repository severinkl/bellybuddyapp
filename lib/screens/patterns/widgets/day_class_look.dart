import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/insights.dart';

/// How a day class looks: its cell's fill and the colour of what is drawn
/// on it (the day number).
typedef DayClassLook = ({Color fill, Color onFill});

/// The look of [c] in the calendar, its legend and the good and hard days'
/// columns; `null` for a day without a gut-feeling entry.
DayClassLook? dayClassLook(DayClass c) => switch (c) {
  DayClass.good => (fill: AppTheme.dayGood, onFill: Colors.white),
  DayClass.medium => (fill: AppTheme.dayMedium, onFill: AppTheme.foreground),
  DayClass.hard => (fill: AppTheme.dayHard, onFill: AppTheme.foreground),
  DayClass.none => null,
};

/// The outline of a day without a gut-feeling entry.
final dayNoneBorder = Border.all(
  color: AppTheme.border,
  width: AppConstants.borderWidthMd,
);

/// A small rounded square in a day class's fill.
///
/// Without a class (null or [DayClass.none]) it shows the logged fill (a day
/// with entries but no gut feeling) when [logged], else the outline (no
/// entry). Used by the legends and the day cards' headers.
class DayClassSwatch extends StatelessWidget {
  const DayClassSwatch({
    super.key,
    required this.dayClass,
    this.logged = false,
    this.size = AppConstants.daySwatchSize,
  });

  final DayClass? dayClass;
  final bool logged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final look = dayClass == null ? null : dayClassLook(dayClass!);
    // One rule: a class's fill, else the logged fill when [logged], else
    // the outline.
    final fill = look?.fill ?? (logged ? AppTheme.dayLoggedNoFeeling : null);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(AppConstants.radiusXs),
        border: fill == null ? dayNoneBorder : null,
      ),
    );
  }
}
