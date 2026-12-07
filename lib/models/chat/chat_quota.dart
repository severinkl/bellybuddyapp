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

  /// Today's messages are used up. Checked after [tasterUsedUp]: a user
  /// without Plus whose taster is gone gets the Plus card, whatever the day
  /// says; everyone else (Plus, paywall off, taster user) gets the line.
  bool get dayLimitReached => !tasterUsedUp && dayLeft <= 0;

  /// A card or a line stands where the input was.
  ///
  /// | plus | tasterLeft | dayLeft | shows                         |
  /// |------|------------|---------|-------------------------------|
  /// | no   | 0          | any     | Plus card                     |
  /// | any  | any other  | 0       | daily-limit line              |
  /// | no   | 1 to 5     | 1 up    | input, taster line            |
  /// | any  | any other  | 1 up    | input                         |
  bool get inputReplaced => tasterUsedUp || dayLimitReached;

  factory ChatQuota.fromJson(Map<String, dynamic> json) =>
      _$ChatQuotaFromJson(json);

  /// [json] as a quota; null when it is not one.
  static ChatQuota? tryParse(Object? json) =>
      tryParseJson(json, ChatQuota.fromJson);
}
