import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/insight_progress.dart';
import '../../models/insight_rules.dart';
import 'dashed_border_painter.dart';

/// The box of today's entry while it is still missing (the next one in the
/// row), else the day's box that the last entry made today; null when no
/// box is today's (all [InsightRules.daysNeeded] days are in, or nothing
/// is entered yet and nothing could be today's).
int? countdownTodayIndex(InsightProgress p, {required bool loggedToday}) {
  if (loggedToday) {
    final i = math.min(p.activeDays, InsightRules.daysNeeded) - 1;
    return i < 0 ? null : i;
  }
  return p.activeDays < InsightRules.daysNeeded ? p.activeDays : null;
}

/// The Muster countdown: a row of [slots] day boxes. The [ticked] first ones
/// are filled green and draw their check one after another, the one at
/// [todayIndex] is dashed and pulses gently, the rest are empty. With
/// reduced motion every check is drawn at once and nothing loops.
///
/// Silent to a screen reader: the countdown's line speaks.
class CountdownBoxes extends StatefulWidget {
  const CountdownBoxes({
    super.key,
    required this.ticked,
    this.todayIndex,
    this.slots = InsightRules.daysNeeded,
    this.boxSize = AppConstants.countdownBoxSize,
  });

  final int ticked;
  final int? todayIndex;
  final int slots;
  final double boxSize;

  static Key boxKey(int i) => Key('countdown_box_$i');
  static Key checkKey(int i) => Key('countdown_check_$i');

  /// Test seam: while false, today's box does not pulse, so `pumpAndSettle`
  /// settles. The test root's `flutter_test_config.dart` sets it (see
  /// `disableAmbientAnimationsForTests`); never change it in app code.
  @visibleForTesting
  static bool pulseEnabled = true;

  @override
  State<CountdownBoxes> createState() => _CountdownBoxesState();
}

class _CountdownBoxesState extends State<CountdownBoxes>
    with TickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(vsync: this);
  AnimationController? _pulse;

  /// The boxes before this one were already drawn when the run started.
  int _from = 0;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced != _reduced || !_draw.isAnimating && _draw.value == 0) {
      _reduced = reduced;
      _startDraw();
    }
    _syncPulse();
  }

  @override
  void didUpdateWidget(CountdownBoxes old) {
    super.didUpdateWidget(old);
    if (widget.ticked > old.ticked) {
      _from = math.min(old.ticked, widget.slots);
      _startDraw();
    } else if (widget.ticked < old.ticked) {
      _from = widget.ticked;
      _draw.value = 1;
    }
    _syncPulse();
  }

  int get _count => widget.ticked.clamp(0, widget.slots);

  void _startDraw() {
    final fresh = math.max(0, _count - _from);
    if (_reduced || fresh == 0) {
      _draw.value = 1;
      return;
    }
    _draw.duration =
        AppConstants.countdownCheckStagger * (fresh - 1) +
        AppConstants.countdownCheckDraw;
    _draw.forward(from: 0);
  }

  void _syncPulse() {
    final on =
        CountdownBoxes.pulseEnabled && !_reduced && widget.todayIndex != null;
    if (on && _pulse == null) {
      _pulse = AnimationController(
        vsync: this,
        duration: AppConstants.countdownPulse,
      )..repeat(reverse: true);
    } else if (!on && _pulse != null) {
      _pulse!.dispose();
      _pulse = null;
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    _pulse?.dispose();
    super.dispose();
  }

  /// Box [i]'s check drawn, 0 to 1.
  double _progress(int i) {
    if (i < _from || _draw.value >= 1) return 1;
    final total = _draw.duration?.inMicroseconds ?? 1;
    final elapsed = _draw.value * total;
    final start =
        (i - _from) * AppConstants.countdownCheckStagger.inMicroseconds;
    return ((elapsed - start) / AppConstants.countdownCheckDraw.inMicroseconds)
        .clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [for (var i = 0; i < widget.slots; i++) _box(i)],
      ),
    );
  }

  Widget _box(int i) {
    final size = widget.boxSize;
    final done = i < _count;
    final today = !done && i == widget.todayIndex;
    final Widget box;
    if (done) {
      box = AnimatedBuilder(
        animation: _draw,
        builder: (context, _) => CustomPaint(
          key: CountdownBoxes.checkKey(i),
          painter: CountdownCheckPainter(_progress(i)),
        ),
      );
    } else {
      box = const SizedBox.shrink();
    }
    Widget decorated = Container(
      key: CountdownBoxes.boxKey(i),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: done ? AppTheme.primary : AppTheme.background,
        borderRadius: BorderRadius.circular(AppConstants.radiusSm),
        border: done || today
            ? null
            : Border.all(
                color: AppTheme.border,
                width: AppConstants.borderWidthLg,
              ),
      ),
      child: today
          ? const CustomPaint(
              painter: DashedBorderPainter(
                color: AppTheme.buddyOutline,
                radius: AppConstants.radiusSm,
                dashLength: AppConstants.dashLengthSm,
                dashGap: AppConstants.dashGapSm,
              ),
            )
          : box,
    );
    final pulse = _pulse;
    if (today && pulse != null) {
      decorated = ScaleTransition(
        scale: Tween(
          begin: 1.0,
          end: AppConstants.countdownPulseScale,
        ).animate(CurvedAnimation(parent: pulse, curve: Curves.easeInOut)),
        child: decorated,
      );
    }
    return decorated;
  }
}

/// A check mark drawn up to [progress] (0 to 1) of its length, in the box.
class CountdownCheckPainter extends CustomPainter {
  const CountdownCheckPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.26, h * 0.52)
      ..lineTo(w * 0.43, h * 0.69)
      ..lineTo(w * 0.74, h * 0.34);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = AppTheme.buddyOutline
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = math.max(2, w * 0.09),
    );
  }

  @override
  bool shouldRepaint(CountdownCheckPainter old) => old.progress != progress;
}
