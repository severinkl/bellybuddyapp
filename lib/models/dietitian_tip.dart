import 'package:freezed_annotation/freezed_annotation.dart';

import '../utils/json_values.dart';
import 'dietitian_card.dart';

part 'dietitian_tip.freezed.dart';
part 'dietitian_tip.g.dart';

/// A „Tipp von deiner Berater:in": a `dietitian_recommendations` row.
/// [senderName] and [senderProfession] (an unknown key reads „Andere")
/// are copied at sending, so a tip keeps its sender
/// after the connection ends. [body] is the dietitian's text as typed: shown
/// as plain text, never logged.
@freezed
abstract class DietitianTip with _$DietitianTip {
  const DietitianTip._();

  const factory DietitianTip({
    required String id,
    @JsonKey(name: 'sender_name') required String senderName,
    @JsonKey(
      name: 'sender_profession',
      unknownEnumValue: DietitianProfession.andere,
    )
    required DietitianProfession senderProfession,
    required String body,
    @JsonKey(name: 'created_at') required DateTime createdAt,
    @JsonKey(name: 'seen_at') DateTime? seenAt,
    @JsonKey(name: 'trying_at') DateTime? tryingAt,
    @JsonKey(name: 'logo_url') String? logoUrl,
  }) = _DietitianTip;

  factory DietitianTip.fromJson(Map<String, dynamic> json) =>
      _$DietitianTipFromJson(json);

  /// A row of PostgREST's `dietitian_recommendations` with its embedded
  /// `dietitian` (`dietitians(logo_url)`; null once the dietitian's account
  /// is gone): the logo moves up to [logoUrl].
  factory DietitianTip.fromRow(Map<String, dynamic> row) {
    final dietitian = row['dietitian'];
    final logo = dietitian is Map ? trimmedOrNull(dietitian['logo_url']) : null;
    return DietitianTip.fromJson({...row, 'logo_url': logo});
  }

  bool get isNew => seenAt == null;
}
