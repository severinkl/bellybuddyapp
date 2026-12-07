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

  /// The taster counts down quietly from here ([tasterHint]).
  static const tasterHintFrom = 5;

  /// The quota before the first answer: nothing is refused.
  static const open = ChatQuota(plus: false, dayLeft: 1);

  /// No Plus and the taster is used up: the chat asks for Plus instead of
  /// taking a message.
  bool get tasterUsedUp => !plus && tasterLeft == 0;

  /// The messages left of the taster while they run low (1 to
  /// [tasterHintFrom], no Plus); null otherwise.
  int? get tasterHint {
    final left = tasterLeft;
    return !plus && left != null && left >= 1 && left <= tasterHintFrom
        ? left
        : null;
  }

  /// Today's messages are used up. Only counts where the day is the limit:
  /// with Plus, or with the paywall off ([tasterLeft] null). A user in the
  /// taster is limited by the taster alone.
  bool get dayLimitReached => (plus || tasterLeft == null) && dayLeft <= 0;

  /// A card or a line stands where the input was.
  bool get inputReplaced => tasterUsedUp || dayLimitReached;

  factory ChatQuota.fromJson(Map<String, dynamic> json) =>
      _$ChatQuotaFromJson(json);

  /// [json] as a quota; null when it is not one.
  static ChatQuota? tryParse(Object? json) =>
      tryParseJson(json, ChatQuota.fromJson);
}
