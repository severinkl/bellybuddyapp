/// Today's streak celebration: the full-screen moment after the day's first
/// counting entry ([day] is the streak it makes).
class StreakCelebration {
  const StreakCelebration({
    required this.day,
    required this.today,
    required this.weekBefore,
    this.calm = false,
  });

  /// The streak today's first entry makes (`LogMoment.ignitesDay`).
  final int day;

  /// Today, local midnight.
  final DateTime today;

  /// The week's counted days before the entry (`BuddyStatus.weekDays`
  /// without today).
  final Set<DateTime> weekBefore;

  /// The entry was a hard moment (`LogSentiment.bad`): no jump, a gentle
  /// line.
  final bool calm;

  /// The week's counted days with today.
  Set<DateTime> get weekAfter => {...weekBefore, today};
}

/// A streak that broke with no saver left: [run] days long, [record] the
/// longest so far.
class StreakLoss {
  const StreakLoss({required this.run, required this.record});

  final int run;
  final int record;
}
