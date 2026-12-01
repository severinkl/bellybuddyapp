import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../config/constants.dart';
import '../../services/buddy/daily_care.dart';
import '../../services/buddy/log_moment.dart';
import '../../utils/gut_feeling_rating.dart';
import 'buddy_reaction_view.dart';
import 'need_icon.dart';
import 'need_meter.dart';

/// A need's circle charging from [from] to [to] in about
/// [AppConstants.careChargeDuration] (about 2 s), easing out
/// ([AppConstants.careChargeCurve]), then calling [onCharged]. Under
/// reduced motion (also when it turns on mid-charge) it shows [to] at once;
/// then, and with nothing to charge ([from] == [to]), [onCharged] is never
/// called. Once full it stays full: reduced motion turning off charges it
/// no second time. Its icon is [need]'s (for Bauchgefühl, the belly with
/// [gutFeeling]'s mouth, [NeedIcon.gutFeeling]). It adds no semantics.
class ChargingMeter extends StatefulWidget {
  const ChargingMeter({
    super.key,
    required this.need,
    required this.from,
    required this.to,
    required this.size,
    this.gutFeeling,
    this.onCharged,
  });

  final CareNeed need;
  final double from;
  final double to;
  final double size;
  final GutFeelingRatingLevel? gutFeeling;
  final VoidCallback? onCharged;

  @override
  State<ChargingMeter> createState() => _ChargingMeterState();
}

class _ChargingMeterState extends State<ChargingMeter> {
  /// Charged, or shown full under reduced motion: it starts full from then
  /// on.
  bool _full = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _full = true;
  }

  void _onEnd() {
    _full = true;
    widget.onCharged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      // A charge reduced motion cuts short starts over, full at once.
      key: ValueKey(calm),
      tween: Tween(begin: _full ? widget.to : widget.from, end: widget.to),
      duration: calm ? Duration.zero : AppConstants.careChargeDuration,
      curve: AppConstants.careChargeCurve,
      onEnd: _onEnd,
      builder: (_, level, child) => NeedMeter(
        need: widget.need,
        level: level,
        size: widget.size,
        child: child!,
      ),
      child: NeedIcon(widget.need, gutFeeling: widget.gutFeeling),
    );
  }
}

/// The tracker success page's hero: the logged need's circle charging in
/// about 2 s (none for Klo) and the Buddy reacting ([BuddyReactionView]),
/// who gets the height left over. Today's first entry lights no flame here:
/// the streak celebration after the page owns that moment
/// (`StreakCelebrationScreen`). Nothing is scaled: the circle takes a share
/// of the slot.
class LogSuccessHero extends StatelessWidget {
  const LogSuccessHero({super.key, required this.moment, this.foodImageBytes});

  /// What was logged and what it did.
  final LogMoment moment;

  /// The meal photo the Buddy eats ([BuddyReactionView.foodImageBytes]).
  final Uint8List? foodImageBytes;

  @override
  Widget build(BuildContext context) {
    final from = moment.from;
    final to = moment.to;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (from != null && to != null)
              ChargingMeter(
                need: moment.need,
                from: from,
                to: to,
                size: math.min(
                  AppConstants.careChargeSize,
                  height * AppConstants.careChargeHeightShare,
                ),
                gutFeeling: moment.gutFeeling,
              ),
            AppConstants.gap8,
            Flexible(
              child: BuddyReactionView(
                kind: moment.kind,
                sentiment: moment.sentiment,
                foodImageBytes: foodImageBytes,
                line: moment.buddyLine,
              ),
            ),
          ],
        );
      },
    );
  }
}
