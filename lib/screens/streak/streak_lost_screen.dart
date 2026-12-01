import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../router/navigation_extensions.dart';
import '../../services/buddy/streak_celebration.dart';
import '../../services/buddy/streak_copy.dart';
import '../../widgets/buddy/buddy_actions.dart';
import '../../widgets/buddy/buddy_controller.dart';
import '../../widgets/buddy/buddy_flame_stage.dart';
import '../../widgets/buddy/buddy_pose.dart';
import '../../widgets/buddy/smoke_wisp.dart';
import '../../widgets/common/bb_button.dart';
import '../dashboard/widgets/care_ring.dart';

/// The streak-lost moment, full screen, on the next Home visit after a run
/// of at least 2 days broke with no saver left: the Buddy as on the
/// celebration, but sad, his flame an ember with a [SmokeWisp] rising
/// beside him, his bubble [StreakCopy.lostLine]; below, the headline
/// „Unser n-Tage-Streak ist weg.", the record that stays and „Neuer
/// Anlauf". The button plays his hug ([BuddyAction.hug]), then the page
/// closes; with animations off it closes at once. No buying back, no
/// offers.
class StreakLostScreen extends StatefulWidget {
  const StreakLostScreen({super.key, required this.loss, this.onDone});

  final StreakLoss loss;

  /// After „Neuer Anlauf"; default: back to the page it covers (Home when
  /// nothing is below).
  final VoidCallback? onDone;

  static const restartKey = Key('streak_lost_restart');
  static const headlineKey = Key('streak_lost_headline');

  @override
  State<StreakLostScreen> createState() => _StreakLostScreenState();
}

class _StreakLostScreenState extends State<StreakLostScreen> {
  final BuddyController _buddy = BuddyController(mood: BuddyMood.sad);
  Timer? _closing;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _buddy.say(StreakCopy.lostLine, duration: null);
  }

  @override
  void dispose() {
    _closing?.cancel();
    _buddy.dispose();
    super.dispose();
  }

  /// „Neuer Anlauf": he hugs, then the page closes.
  void _restart() {
    if (_done) return;
    _done = true;
    if (MediaQuery.disableAnimationsOf(context)) return _close();
    _buddy
      ..mood = BuddyMood.happy
      ..play(BuddyAction.hug);
    _closing = Timer(buddyActionDuration(BuddyAction.hug), _close);
  }

  void _close() {
    if (!mounted) return;
    (widget.onDone ?? context.popOrGoDashboard)();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.screenBackground,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => _content(constraints),
      ),
    ),
  );

  Widget _content(BoxConstraints constraints) {
    final height = constraints.maxHeight;
    final width = constraints.maxWidth - 2 * AppConstants.spacingLg;
    final diameter = math.min(
      width,
      math.min(
        AppConstants.streakCelebrationStageMaxDiameter,
        height * AppConstants.streakCelebrationStageHeightFactor,
      ),
    );
    final topInset = math.min(
      AppConstants.streakCelebrationTopInset,
      height * AppConstants.streakCelebrationTopInsetFactor,
    );
    return SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: IntrinsicHeight(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppConstants.spacingLg,
              topInset,
              AppConstants.spacingLg,
              AppConstants.spacingLg,
            ),
            child: Column(
              children: [
                BuddyFlameStage(
                  controller: _buddy,
                  streak: 0,
                  lit: false,
                  diameter: diameter,
                  headroom: topInset,
                  behindFlame: _WispBesideBuddy(diameter: diameter),
                ),
                AppConstants.gap20,
                Semantics(
                  header: true,
                  child: Text(
                    StreakCopy.lostHeadline(widget.loss.run),
                    key: StreakLostScreen.headlineKey,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeHeadingLG,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.foreground,
                    ),
                  ),
                ),
                AppConstants.gap12,
                Text(
                  StreakCopy.record(widget.loss.record),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeBodyLG,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.mutedForeground,
                  ),
                ),
                AppConstants.gap24,
                const Spacer(),
                BbButton(
                  tapKey: StreakLostScreen.restartKey,
                  label: StreakCopy.restartLabel,
                  onPressed: _restart,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The [SmokeWisp] in the stage's box: its foot beside the Buddy, a
/// little above his foot, so it rises next to him from the ember behind
/// him.
class _WispBesideBuddy extends StatelessWidget {
  const _WispBesideBuddy({required this.diameter});

  final double diameter;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final (:buddy, middle: _) = buddyPlacesIn(
        constraints.biggest,
        CareRing.buddySideFor(diameter),
      );
      final height = diameter * AppConstants.smokeWispPerStage;
      final width = height * AppConstants.smokeWispWidthFactor;
      final foot = Offset(
        buddy.center.dx + AppConstants.smokeWispSideShift * buddy.width,
        buddy.bottom - AppConstants.smokeWispFootRise * buddy.height,
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: foot.dx - width / 2,
            top: foot.dy - height,
            width: width,
            height: height,
            child: SmokeWisp(height: height),
          ),
        ],
      );
    },
  );
}
