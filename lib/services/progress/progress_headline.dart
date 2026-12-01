import '../../models/progress.dart';
import '../../models/progress_rules.dart';

const _firstWeeks = 'Deine ersten Wochen';
const _better = 'Mehr gute Tage als vorher';
const _worse = 'Gerade holpert\'s – das wird wieder';
const _relaxed = 'Dein Bauch ist eher entspannt';
const _mixed = 'Mal so, mal so – ich bleib dran';

/// Rated days in the complete weeks needed for any statement.
const _minRatedTotal = 7;

/// Complete weeks needed to compare two with two.
const _minCompleteWeeks = 4;

/// How much the good share must move to count as better / worse.
const _trendDelta = 0.15;

/// Slack for the exact-threshold case against double rounding.
const _eps = 1e-9;

/// The good share from which the belly counts as relaxed.
const _relaxedShare = 0.6;

/// The trend sentence of „Dein Verlauf", from fixed rules: the last two
/// complete weeks against the two before (the current week is left out),
/// else the plain good share. Fewer than 7 rated days in the complete weeks
/// (a brand-new user included) is still „Deine ersten Wochen".
String progressHeadline(Progress p) {
  final weeks = p.weeks;
  final complete = weeks.isEmpty ? weeks : weeks.sublist(0, weeks.length - 1);
  if (_sum(complete).rated < _minRatedTotal) {
    return _firstWeeks;
  }
  if (complete.length >= _minCompleteWeeks) {
    final recent = _sum(complete.sublist(complete.length - 2));
    final before = _sum(
      complete.sublist(complete.length - 4, complete.length - 2),
    );
    if (recent.rated >= ProgressRules.minRatedForComparison &&
        before.rated >= ProgressRules.minRatedForComparison) {
      if (recent.share >= before.share + _trendDelta - _eps) return _better;
      if (recent.share <= before.share - _trendDelta + _eps) return _worse;
      return recent.share >= _relaxedShare ? _relaxed : _mixed;
    }
  }
  // No valid comparison: the plain share over all complete weeks.
  final basis = _sum(complete);
  return basis.share >= _relaxedShare ? _relaxed : _mixed;
}

({int good, int rated, double share}) _sum(List<ProgressWeek> weeks) {
  final good = weeks.fold(0, (n, w) => n + w.good);
  final rated = weeks.fold(0, (n, w) => n + w.rated);
  return (good: good, rated: rated, share: rated == 0 ? 0 : good / rated);
}
