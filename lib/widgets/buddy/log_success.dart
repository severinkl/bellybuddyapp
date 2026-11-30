import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../services/buddy/buddy_mood_logic.dart';
import '../../services/buddy/log_moment.dart';
import '../../utils/success_copy.dart';
import '../common/bb_success_overlay.dart';
import 'log_success_hero.dart';

/// The success page after a new entry of [kind]: its headline and sub-line
/// ([SuccessCopy]), what it did ([moment], shown by [LogSuccessHero]) and
/// whether it closes itself.
class LogSuccess {
  const LogSuccess({
    required this.kind,
    required this.moment,
    this.savedOnPhoneNote,
    this.foodImageBytes,
  });

  final EntryKind kind;

  /// What the entry did; null shows no illustration.
  final LogMoment? moment;

  /// Replaces the kind's sub-line: the entry waits on the phone.
  final String? savedOnPhoneNote;

  /// The meal photo the Buddy eats ([LogSuccessHero.foodImageBytes]).
  final Uint8List? foodImageBytes;

  /// The page, closing through [onDismissed]; with [actions] it never
  /// closes itself ([BbSuccessOverlay.autoClose]).
  BbSuccessOverlay overlay({
    required VoidCallback onDismissed,
    List<Widget>? actions,
    Widget? bottomCallout,
  }) {
    final moment = this.moment;
    // After a hard moment no celebration: calm, without the „!".
    final calm = moment?.sentiment == LogSentiment.bad;
    return BbSuccessOverlay(
      message: SuccessCopy.headline(calm),
      subMessage: savedOnPhoneNote ?? SuccessCopy.sub(kind),
      calm: calm,
      // The first flame of the day has more to show: no auto-close. The
      // calm page lights none (LogSuccessHero), so it closes as usual.
      autoClose: calm || moment?.ignitesDay == null,
      illustration: moment == null
          ? null
          : LogSuccessHero(moment: moment, foodImageBytes: foodImageBytes),
      actions: actions,
      bottomCallout: bottomCallout,
      onDismissed: onDismissed,
    );
  }
}
