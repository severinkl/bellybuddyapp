import '../../config/constants.dart';
import '../../models/diary_entry.dart';
import '../../models/gut_feeling_entry.dart';
import '../../utils/date_format_utils.dart';
import '../../utils/gut_feeling_rating.dart';
import 'share_terms_copy.dart';

/// One row of a day as the dietitian's view shows it (Connect's
/// `DayList`): time, kind, what it says, the note, a meal's photo. A toilet
/// entry's kind is the app's „Klo" (Connect says „Stuhlgang", a word the
/// app does not use).
class SharePreviewLine {
  const SharePreviewLine({
    required this.time,
    required this.kind,
    required this.detail,
    this.notes,
    this.imageUrl,
  });

  final String time;
  final String kind;
  final String detail;
  final String? notes;

  /// Only while photos are shared.
  final String? imageUrl;
}

/// Core's mood fields in its order, with Connect's words.
const _moodWords = ['Stress', 'Glück', 'Energie', 'Fokus', 'Körpergefühl'];

/// [entries] of one day as the share [c] shows them, by time: switched-off
/// categories are left out, a meal's photo only with photos shared.
List<SharePreviewLine> sharePreviewLines(
  List<DiaryEntry> entries,
  ShareCategories c,
) {
  final sorted = [...entries]
    ..sort((a, b) {
      final t = a.trackedAt.compareTo(b.trackedAt);
      return t != 0 ? t : _order(a.type).compareTo(_order(b.type));
    });
  return [for (final e in sorted) ?_line(e, c)];
}

int _order(DiaryEntryType t) => switch (t) {
  DiaryEntryType.meal => 0,
  DiaryEntryType.drink => 1,
  DiaryEntryType.gutFeeling => 2,
  DiaryEntryType.toilet => 3,
};

String? _note(String? notes) =>
    (notes == null || notes.trim().isEmpty) ? null : notes.trim();

SharePreviewLine? _line(DiaryEntry e, ShareCategories c) {
  final time = formatTime(e.trackedAt);
  switch (e.data) {
    case MealDiaryData(:final meal) when c.meals:
      final ingredients = [
        for (final i in meal.ingredients)
          if (i.trim().isNotEmpty) i.trim(),
      ];
      final image = meal.imageUrl;
      return SharePreviewLine(
        time: time,
        kind: 'Mahlzeit',
        detail: [
          meal.title,
          if (ingredients.isNotEmpty) ingredients.join(', '),
        ].join('\n'),
        notes: _note(meal.notes),
        imageUrl: c.photos && image != null && image.trim().isNotEmpty
            ? image
            : null,
      );
    case DrinkDiaryData(:final drink) when c.drinks:
      return SharePreviewLine(
        time: time,
        kind: 'Getränk',
        detail: '${drink.drinkName}, ${drink.amountMl} ml',
        notes: _note(drink.notes),
      );
    case GutFeelingDiaryData(:final gutFeeling) when c.gut:
      return SharePreviewLine(
        time: time,
        kind: 'Bauchgefühl',
        detail: _gutDetail(gutFeeling),
        notes: _note(gutFeeling.notes),
      );
    case ToiletDiaryData(:final toilet) when c.toilet:
      return SharePreviewLine(
        time: time,
        kind: 'Klo',
        detail:
            AppConstants.stoolTypeDescriptions[toilet.stoolType] ??
            'Stufe ${toilet.stoolType}',
        notes: _note(toilet.notes),
      );
    default:
      return null;
  }
}

/// „Mittel · Blähungen (3/5) · Stimmung: Stress 2/5", like core's level,
/// symptoms above 1 and the mood values given.
String _gutDetail(GutFeelingEntry g) {
  final level = gutFeelingLevelFor(gutFeelingScore(g)).label;
  final symptoms = [
    for (final (i, v) in gutSymptomValues(g).indexed)
      if (v > 1) '${AppConstants.gutFeelingSymptoms[i]} ($v/5)',
  ];
  final mood = [
    for (final (i, v) in [
      g.stress,
      g.happiness,
      g.energy,
      g.focus,
      g.bodyFeel,
    ].indexed)
      if (v != null) '${_moodWords[i]} $v/5',
  ];
  return [
    level,
    ...symptoms,
    if (mood.isNotEmpty) 'Stimmung: ${mood.join(', ')}',
  ].join(' · ');
}
