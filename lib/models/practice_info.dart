import '../utils/json_values.dart';

/// How a client can reach their practice; every part is optional.
class PracticeContact {
  const PracticeContact({this.phone, this.email, this.website});

  /// The contact in [json] (core's `contact`); empty for anything else.
  factory PracticeContact.fromJson(Object? json) {
    if (json is! Map) return const PracticeContact();
    return PracticeContact(
      phone: trimmedOrNull(json['phone']),
      email: trimmedOrNull(json['email']),
      website: trimmedOrNull(json['website']),
    );
  }

  final String? phone;
  final String? email;
  final String? website;

  bool get isEmpty => phone == null && email == null && website == null;
}

/// The practice that accompanies the user (core's `practice`): name, an
/// optional logo, contact and the next appointment. Parsed by hand: every
/// part but the name may be missing, and an unreadable answer is no practice.
class PracticeInfo {
  const PracticeInfo({
    required this.name,
    this.logoUrl,
    this.contact = const PracticeContact(),
    this.nextTermin,
  });

  final String name;
  final String? logoUrl;
  final PracticeContact contact;

  /// The next appointment as wall-clock time (the parts as sent, no zone
  /// conversion); null when none is planned.
  final DateTime? nextTermin;

  /// Whether [nextTermin] carries a time of day (a date alone is midnight).
  bool get terminHasTime =>
      nextTermin != null && (nextTermin!.hour != 0 || nextTermin!.minute != 0);

  /// The practice in [json]; null without a name (nothing to show).
  static PracticeInfo? tryParse(Object? json) {
    if (json is! Map) return null;
    final name = trimmedOrNull(json['name']);
    if (name == null) return null;
    final raw = trimmedOrNull(json['next_termin']);
    final parsed = raw == null ? null : DateTime.tryParse(raw);
    return PracticeInfo(
      name: name,
      logoUrl: trimmedOrNull(json['logo_url']),
      contact: PracticeContact.fromJson(json['contact']),
      nextTermin: parsed == null
          ? null
          : DateTime(
              parsed.year,
              parsed.month,
              parsed.day,
              parsed.hour,
              parsed.minute,
            ),
    );
  }
}
