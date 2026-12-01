import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';

/// A thin grey curl of smoke, [height] tall, rising from a gone-out ember
/// (the streak-lost page): it climbs, sways and fades, then the next one
/// follows, forever. With animations off it stands still, one curl
/// mid-rise. Its foot is the bottom centre of its box.
class SmokeWisp extends StatefulWidget {
  const SmokeWisp({super.key, this.height = AppConstants.smokeWispHeight});

  final double height;

  @override
  State<SmokeWisp> createState() => _SmokeWispState();
}

class _SmokeWispState extends State<SmokeWisp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rise = AnimationController(
    vsync: this,
    duration: AppConstants.smokeWispRise,
    value: SmokeWispPainter.still,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _rise
        ..stop()
        ..value = SmokeWispPainter.still;
    } else if (!_rise.isAnimating) {
      _rise.repeat();
    }
  }

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(
        widget.height * AppConstants.smokeWispWidthFactor,
        widget.height,
      ),
      painter: SmokeWispPainter(progress: _rise),
    ),
  );
}

/// Paints [SmokeWisp]: two curls half a rise apart, each at its point of
/// [progress] (0 → 1: it starts at the foot, climbs and fades out).
class SmokeWispPainter extends CustomPainter {
  SmokeWispPainter({required this.progress}) : super(repaint: progress);

  /// Where the still wisp stands: one curl mid-rise, the other gone.
  static const double still = 0.5;

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    for (final phase in [progress.value, (progress.value + 0.5) % 1]) {
      _curl(canvas, size, phase);
    }
  }

  void _curl(Canvas canvas, Size size, double t) {
    // In softly, out slowly: fully gone at both ends of its rise.
    final opacity = math.sin(math.pi * t) * AppConstants.smokeWispOpacity;
    if (opacity <= 0) return;
    final w = size.width, h = size.height;
    final lift = t * AppConstants.smokeWispClimb * h;
    final sway = math.sin(2 * math.pi * t) * AppConstants.smokeWispSway * w;
    final x = w / 2;
    final path = Path()
      ..moveTo(x, h - lift)
      ..cubicTo(
        x - w * 0.45 + sway,
        h * 0.78 - lift,
        x + w * 0.45 + sway,
        h * 0.55 - lift,
        x + sway,
        h * 0.4 - lift,
      )
      ..cubicTo(
        x - w * 0.4 + sway,
        h * 0.25 - lift,
        x + w * 0.2 - sway,
        h * 0.1 - lift,
        x - w * 0.1 - sway,
        -lift,
      );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = AppConstants.smokeWispStroke
      // Thick at the ember, thinning into nothing at the top.
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          AppTheme.smoke.withValues(alpha: opacity),
          AppTheme.smoke.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromLTWH(0, -lift, w, h));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(SmokeWispPainter old) => old.progress != progress;
}
