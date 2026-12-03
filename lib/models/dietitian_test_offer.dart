import '../utils/json_values.dart';
import 'tolerance_test.dart';

/// A tolerance test a dietitian offers the user through Connect (core's
/// `tolerance-test-offers`): the topic, the day it starts and an optional
/// note. Accepting starts the normal test.
///
/// Parsed by hand, not generated: core's answer holds several offers of
/// which an unreadable one is skipped (not the whole list lost), and a
/// missing optional field has a fallback; json_serializable fails on either.
class DietitianTestOffer {
  const DietitianTestOffer({
    required this.id,
    this.dietitianName,
    required this.subject,
    required this.startsOn,
    this.note,
    this.logoUrl,
    this.practiceName,
  });

  final String id;

  /// Core's display name; null when it sends none.
  final String? dietitianName;
  final TestSubject subject;

  /// The offered first day (wall-clock date, local midnight).
  final DateTime startsOn;
  final String? note;

  /// The practice's logo; null when it has none (or core sends none).
  final String? logoUrl;

  /// The practice's name (core's `practice_name`); null when core sends none.
  final String? practiceName;

  /// The offer in [json]; null when it lacks its id, topic (name and key) or a valid
  /// start date (nothing to show or answer).
  static DietitianTestOffer? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = trimmedOrNull(json['id']);
    final name = trimmedOrNull(json['subject_name']);
    final key = trimmedOrNull(json['subject_key']);
    final startsRaw = trimmedOrNull(json['starts_on']);
    final startsOn = startsRaw == null ? null : DateTime.tryParse(startsRaw);
    if (id == null || name == null || key == null || startsOn == null) {
      return null;
    }
    final kind = json['subject_kind'] == 'group' ? 'group' : 'ingredient';
    return DietitianTestOffer(
      id: id,
      dietitianName: trimmedOrNull(json['dietitian_name']),
      subject: TestSubject(kind, key, name),
      startsOn: DateTime(startsOn.year, startsOn.month, startsOn.day),
      note: trimmedOrNull(json['note']),
      logoUrl: trimmedOrNull(json['logo_url']),
      practiceName: trimmedOrNull(json['practice_name']),
    );
  }

  /// The offers in core's answer `{offers: [...]}`; unreadable ones skipped.
  static List<DietitianTestOffer> listFromJson(Map<String, dynamic> json) {
    final raw = json['offers'];
    if (raw is! List) return const [];
    return [for (final o in raw) ?tryParse(o)];
  }
}
