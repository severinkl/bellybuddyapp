import 'package:freezed_annotation/freezed_annotation.dart';

import 'chat_json.dart';

part 'chat_quota.freezed.dart';
part 'chat_quota.g.dart';

/// What the user has left of the Buddy chat (contract `Quota`).
@freezed
abstract class ChatQuota with _$ChatQuota {
  const ChatQuota._();

  const factory ChatQuota({
    required bool plus,

    /// Messages left of the free taster; null when the paywall is off for
    /// the user or they have Plus.
    @JsonKey(name: 'taster_left') int? tasterLeft,

    /// Messages left today.
    @JsonKey(name: 'day_left') required int dayLeft,
  }) = _ChatQuota;

  factory ChatQuota.fromJson(Map<String, dynamic> json) =>
      _$ChatQuotaFromJson(json);

  /// [json] as a quota; null when it is not one.
  static ChatQuota? tryParse(Object? json) =>
      tryParseJson(json, ChatQuota.fromJson);
}
