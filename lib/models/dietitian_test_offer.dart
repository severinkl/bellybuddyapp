import '../utils/json_values.dart';
import 'tolerance_test.dart';

/// A tolerance test a dietitian offers the user through Connect (core's
/// `tolerance-test-offers`): the topic, the day it starts and an optional
/// note. Accepting starts the normal test.
class DietitianTestOffer {
  const DietitianTestOffer({
    required this.id,
    required this.dietitianName,
    required this.subject,
    required this.startsOn,
    this.note,
  });

  /// Shown when core sends no name.
  static const fallbackDietitianName = 'Deine Ernährungsberatung';

  final String id;
  final String dietitianName;
  final TestSubject subject;

  /// The offered first day (wall-clock date, local midnight).
  final DateTime startsOn;
  final String? note;

  /// The offer in [json]; null when it lacks its id, topic or a valid
  /// start date (nothing to show or answer).
  static DietitianTestOffer? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = trimmedOrNull(json['id']);
    final name = trimmedOrNull(json['subject_name']);
    final startsRaw = trimmedOrNull(json['starts_on']);
    final startsOn = startsRaw == null ? null : DateTime.tryParse(startsRaw);
    if (id == null || name == null || startsOn == null) return null;
    final kind = json['subject_kind'] == 'group' ? 'group' : 'ingredient';
    return DietitianTestOffer(
      id: id,
      dietitianName:
          trimmedOrNull(json['dietitian_name']) ?? fallbackDietitianName,
      subject: TestSubject(
        kind,
        trimmedOrNull(json['subject_key']) ?? name,
        name,
      ),
      startsOn: DateTime(startsOn.year, startsOn.month, startsOn.day),
      note: trimmedOrNull(json['note']),
    );
  }

  /// The offers in core's answer `{offers: [...]}`; unreadable ones skipped.
  static List<DietitianTestOffer> listFromJson(Map<String, dynamic> json) {
    final raw = json['offers'];
    if (raw is! List) return const [];
    return [for (final o in raw) ?tryParse(o)];
  }
}
