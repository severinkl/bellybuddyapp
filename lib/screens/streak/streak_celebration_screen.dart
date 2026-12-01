import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../models/buddy_state.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/streak_celebration_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../services/buddy/streak_celebration.dart';
import '../../services/buddy/streak_copy.dart';
import '../buddy/streak_goal_picker.dart';
import '../dashboard/widgets/streak_sheet.dart';
import '../../widgets/buddy/buddy_actions.dart';
import '../../widgets/buddy/buddy_controller.dart';
import '../../widgets/buddy/buddy_flame_stage.dart';
import '../../widgets/buddy/buddy_pose.dart';
import '../../widgets/buddy/streak_week_row.dart';
import '../../utils/error_copy.dart';
import '../../widgets/common/bb_button.dart';

/// Today's streak celebration, full screen, after the day's first counting
/// entry: the Buddy as on Home with his flame behind him (no count badge,
/// no share), the headline „n Tage am Stück!", the week row and „Weiter
/// so!", after which the Buddy asks for a streak goal once while none is
/// set.
///
/// Its entrance runs once, about 3.5 s: the ember glows, then the flame
/// ignites while the Buddy jumps ([BuddyAction.celebrate]) and the rays
/// fade in; the headline ticks from n-1 to n; today's day in the week row
/// fills; he says his line (it stays); the button shows. A tap anywhere
/// skips to the end; with animations off the end shows at once. A calm
/// celebration (a hard moment) nods ([BuddyAction.nodYes]) with an
/// empathetic face and a gentle line instead of the jump. He and the rays
/// live on after the entrance.
class StreakCelebrationScreen extends ConsumerStatefulWidget {
  const StreakCelebrationScreen({
    super.key,
    required this.celebration,
    this.onDone,
    this.random,
  });

  final StreakCelebration celebration;

  /// „Weiter so!"; default: back to the page it covers (Home when nothing
  /// is below).
  final VoidCallback? onDone;

  /// Picks the Buddy's line; tests pin it.
  final math.Random? random;

  static const continueKey = Key('streak_celebration_continue');
  static const headlineKey = Key('streak_celebration_headline');

  /// Test seam: while false, the rays don't turn, so `pumpAndSettle`
  /// settles on the page. The test root's `flutter_test_config.dart` sets
  /// it; never change it in app code.
  @visibleForTesting
  static bool raysEnabled = true;

  @override
  ConsumerState<StreakCelebrationScreen> createState() =>
      _StreakCelebrationScreenState();
}

class _StreakCelebrationScreenState
    extends ConsumerState<StreakCelebrationScreen>
    with SingleTickerProviderStateMixin {
  late final StreakCelebration _c = widget.celebration;
  late final BuddyController _buddy = BuddyController(
    mood: _c.calm ? BuddyMood.empathetic : BuddyMood.happy,
  );
  late final AnimationController _rays = AnimationController(
    vsync: this,
    duration: AppConstants.streakCelebrationRaysTurn,
  );
  final _timers = <Timer>[];

  bool _started = false;
  bool _lit = false;
  bool _counted = false;
  bool _weekFilled = false;
  bool _spoke = false;
  bool _buttonShown = false;
  bool _done = false;

  bool get _finished => _buttonShown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still || !StreakCelebrationScreen.raysEnabled) {
      _rays.stop();
    } else if (!_rays.isAnimating) {
      _rays.repeat();
    }
    if (_started) return;
    _started = true;
    if (still) {
      _finish(animate: false);
      return;
    }
    _at(AppConstants.streakCelebrationIgniteAt, _ignite);
    _at(AppConstants.streakCelebrationCountAt, () => _counted = true);
    _at(AppConstants.streakCelebrationWeekAt, () => _weekFilled = true);
    _at(AppConstants.streakCelebrationLineAt, _speak);
    _at(AppConstants.streakCelebrationButtonAt, () => _buttonShown = true);
  }

  void _at(Duration at, VoidCallback step) => _timers.add(
    Timer(at, () {
      if (mounted) setState(step);
    }),
  );

  /// The flame ignites; the Buddy jumps, or nods when calm.
  void _ignite({bool animate = true}) {
    if (_lit) return;
    _lit = true;
    if (animate) {
      _buddy.play(_c.calm ? BuddyAction.nodYes : BuddyAction.celebrate);
    }
  }

  /// He says his line; it stays up.
  void _speak() {
    if (_spoke) return;
    _spoke = true;
    final name =
        ref.read(buddyProvider).value?.state.name ?? const BuddyState().name;
    _buddy.say(
      StreakCopy.celebrationLine(
        _c.day,
        name: name,
        rnd: widget.random ?? math.Random(),
        calm: _c.calm,
      ),
      duration: null,
    );
  }

  /// Jumps to the end state: what has not happened yet happens now.
  void _finish({bool animate = true}) {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _ignite(animate: animate);
    _counted = true;
    _weekFilled = true;
    _speak();
    _buttonShown = true;
  }

  void _skip() {
    if (_finished) return;
    setState(_finish);
  }

  /// „Weiter so!": while no goal is set and it was never asked
  /// ([StreakCelebrationNotifier.goalAskDue]), the Buddy asks for one first
  /// (once: „Später" and a dismissal count as asked) and a pick is saved;
  /// then the page closes. Not after a calm celebration, nor once its
  /// entry was undone: then it waits for the next celebration.
  Future<void> _continue() async {
    if (_done) return;
    _done = true;
    final celebrations = ref.read(streakCelebrationProvider.notifier);
    final status = ref.read(buddyProvider).value;
    // After a hard moment (calm) the question waits for the next
    // celebration: an in-love ask would jar with his empathy.
    final ask = !_c.calm && await celebrations.goalAskDue(status, _c.day);
    if (!mounted) return;
    // Its entry was undone meanwhile: no question for it.
    if (ask &&
        !identical(
          ref.read(streakCelebrationRevokedProvider),
          widget.celebration,
        )) {
      unawaited(celebrations.markGoalAsked());
      final goal = await showStreakGoalSheet(
        context,
        currentStreak: _c.day,
        title: StreakCopy.goalAskTitle,
        laterLabel: StreakCopy.goalAskLater,
      );
      if (!mounted) return;
      if (goal != null) _saveGoal(goal);
    }
    (widget.onDone ?? context.popOrGoDashboard)();
  }

  /// Saves the picked [goal] while the page closes; a failing save shows
  /// the same SnackBar as „Dein Streak" (on the app's messenger, kept from
  /// before the page goes).
  void _saveGoal(int goal) {
    final messenger = ScaffoldMessenger.of(context);
    unawaited(
      saveStreakGoal(ref, goal).then((saved) {
        if (!saved) {
          showErrorSnackOn(messenger, ErrorCopy.actionFailed('Speichern'));
        }
      }),
    );
  }

  /// Its entry was undone (`StreakCelebrationNotifier.revoke`): the page
  /// closes, with nothing after it (no goal ask).
  void _revoked(StreakCelebration? revoked) {
    if (_done || !identical(revoked, widget.celebration)) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _done = true;
    context.popOrGoDashboard();
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _rays.dispose();
    _buddy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(streakCelebrationRevokedProvider, (_, r) => _revoked(r));
    final still = MediaQuery.disableAnimationsOf(context);
    // Day 1 has nothing to count up from: „Tag 1!" from the start.
    final count = _counted || _c.day <= 1 ? _c.day : _c.day - 1;
    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // A shortcut through the entrance, not a control: the button
        // follows on its own.
        excludeFromSemantics: true,
        onTap: _skip,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, AppConstants.streakCelebrationGlowY),
              radius: AppConstants.streakCelebrationGlowRadius,
              colors: [
                AppTheme.celebrationGlowWarm,
                AppTheme.celebrationGlowPink,
                AppTheme.screenBackground,
              ],
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                left: -AppConstants.streakCelebrationRaysOverhang,
                right: -AppConstants.streakCelebrationRaysOverhang,
                top: -AppConstants.streakCelebrationRaysRise,
                height: AppConstants.streakCelebrationRaysSize,
                child: ExcludeSemantics(
                  child: AnimatedOpacity(
                    opacity: _lit
                        ? AppConstants.streakCelebrationRaysOpacity
                        : 0,
                    duration: still
                        ? Duration.zero
                        : AppConstants.streakCelebrationRaysFade,
                    child: RotationTransition(
                      turns: _rays,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: SweepGradient(
                            colors: [
                              AppTheme.celebrationRay,
                              Colors.transparent,
                            ],
                            stops: [0.5, 0.5],
                            tileMode: TileMode.repeated,
                            endAngle: AppConstants.streakCelebrationRayAngle,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) =>
                      _content(context, constraints, count, still),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    BoxConstraints constraints,
    int count,
    bool still,
  ) {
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
    final fade = still
        ? Duration.zero
        : AppConstants.streakCelebrationButtonFade;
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
                  streak: _c.day,
                  lit: _lit,
                  diameter: diameter,
                  headroom: topInset,
                ),
                AppConstants.gap20,
                AnimatedSwitcher(
                  duration: still
                      ? Duration.zero
                      : AppConstants.streakCelebrationCountSwitch,
                  child: Semantics(
                    key: ValueKey(count),
                    header: true,
                    child: Text(
                      StreakCopy.headline(count),
                      key: StreakCelebrationScreen.headlineKey,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: AppTheme.fontSizeDisplay,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.foreground,
                      ),
                    ),
                  ),
                ),
                AppConstants.gap24,
                StreakWeekRow(
                  activeDays: _weekFilled ? _c.weekAfter : _c.weekBefore,
                  today: _c.today,
                ),
                AppConstants.gap24,
                const Spacer(),
                ExcludeSemantics(
                  excluding: !_buttonShown,
                  child: IgnorePointer(
                    ignoring: !_buttonShown,
                    child: AnimatedOpacity(
                      opacity: _buttonShown ? 1 : 0,
                      duration: fade,
                      child: BbButton(
                        tapKey: StreakCelebrationScreen.continueKey,
                        label: StreakCopy.continueLabel,
                        onPressed: () => unawaited(_continue()),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
