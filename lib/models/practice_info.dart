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

  /// `tel:` link for [phone]: a „(0)" after an international prefix (+ or
  /// 00) is dropped and only digits and a leading + stay. Null (show the
  /// text, no link) without a phone, with letters or with fewer than 6
  /// digits.
  String? get phoneDialUrl {
    var text = phone;
    if (text == null || RegExp('[A-Za-z]').hasMatch(text)) return null;
    if (RegExp(r'^\s*(\+|00)').hasMatch(text)) {
      text = text.replaceFirst(RegExp(r'\(\s*0\s*\)'), '');
    }
    final digits = text.replaceAll(RegExp('[^0-9]'), '');
    if (digits.length < 6) return null;
    return 'tel:${text.trimLeft().startsWith('+') ? '+' : ''}$digits';
  }

  static final _scheme = RegExp(r'^(https?)://', caseSensitive: false);

  /// [website] as a link: an http(s) scheme in any case is lower-cased, none
  /// means https; another scheme is no link (null).
  String? get websiteUrl {
    final site = website;
    if (site == null) return null;
    final m = _scheme.firstMatch(site);
    if (m != null) {
      return '${m.group(1)!.toLowerCase()}://${site.substring(m.end)}';
    }
    if (site.contains(':') &&
        RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:(?!\d)').hasMatch(site)) {
      return null;
    }
    return 'https://$site';
  }

  /// [website] without its scheme.
  String? get websiteDisplay => website?.replaceFirst(_scheme, '');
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
    final termin = _terminFrom(trimmedOrNull(json['next_termin']));
    return PracticeInfo(
      name: name,
      logoUrl: trimmedOrNull(json['logo_url']),
      contact: PracticeContact.fromJson(json['contact']),
      nextTermin: termin,
    );
  }

  static final _terminPattern = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?',
  );

  /// The wall-clock parts of [raw] (`YYYY-MM-DD` or with `THH:MM`), taken as
  /// written: a zone or offset after them is ignored, never converted.
  static DateTime? _terminFrom(String? raw) {
    final m = raw == null ? null : _terminPattern.firstMatch(raw);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i) ?? '0');
    final at = DateTime(g(1), g(2), g(3), g(4), g(5));
    // DateTime rolls impossible dates over; those are no date.
    return at.year == g(1) && at.month == g(2) && at.day == g(3) ? at : null;
  }
}
