import 'dart:async';

import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:material_ui/material_ui.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../services/haptic_service.dart';
import 'bb_tap_area.dart';
import 'tap_target.dart';
import 'mascot_image.dart';

class BbSuccessOverlay extends StatefulWidget {
  final String message;
  final String? subMessage;
  final VoidCallback onDismissed;
  final List<Widget>? actions;
  final Widget? bottomCallout;
  final String? mascotAsset;

  /// Shown instead of the mascot image (e.g. an animated Buddy reaction) and
  /// styled like a mascot overlay. It brings its own animation, so the mascot bounce is not applied to it. It gets
  /// the height left over by the text and actions, so it should shrink
  /// gracefully (e.g. cap its height with a max constraint).
  final Widget? illustration;

  /// The calm variant, after a hard moment (a bad Bauchgefühl or Klo
  /// entry): a soft background instead of the bright celebration.
  final bool calm;

  /// Closes itself after [AppConstants.successAutoCloseDuration] (a tap
  /// closes it at once). Never with [actions]: they need time. `false` for a
  /// page with more to see, like the first flame of the day.
  final bool autoClose;

  const BbSuccessOverlay({
    super.key,
    required this.message,
    required this.onDismissed,
    this.subMessage,
    this.actions,
    this.bottomCallout,
    this.mascotAsset,
    this.illustration,
    this.calm = false,
    this.autoClose = true,
  });

  @override
  State<BbSuccessOverlay> createState() => _BbSuccessOverlayState();
}

class _BbSuccessOverlayState extends State<BbSuccessOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;

  late final AnimationController _mascotController;
  late final Animation<double> _mascotScaleAnimation;

  late final AnimationController _textController;
  late final Animation<double> _textOpacityAnimation;
  late final Animation<Offset> _textSlideAnimation;

  bool _introStarted = false;
  Timer? _autoCloseTimer;

  /// A mascot image or an illustration is shown.
  bool get _hasHero =>
      widget.mascotAsset != null || widget.illustration != null;

  @override
  void initState() {
    super.initState();
    HapticService.medium();

    // Container: fade only (0.3s)
    _fadeController = AnimationController(
      vsync: this,
      duration: AppConstants.animMedium,
    );
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _fadeController, curve: Curves.easeOut));

    // Mascot: bounce-overshoot scale 0.8 → 1.05 → 1.0 (0.6s)
    _mascotController = AnimationController(
      vsync: this,
      duration: AppConstants.animSlower,
    );
    _mascotScaleAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.8,
          end: 1.05,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 60,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.05,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 40,
      ),
    ]).animate(_mascotController);

    // Text: slide-up + fade (0.4s, staggered start)
    _textController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _textOpacityAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _textController, curve: Curves.easeOut));
    _textSlideAnimation = Tween<Offset>(
      begin: const Offset(0.0, 0.5), // ~20px down
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _textController, curve: Curves.easeOut));
  }

  /// A tap: closes now; the timer must not close again.
  void _dismiss() {
    _autoCloseTimer?.cancel();
    widget.onDismissed();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_introStarted) return;
    _introStarted = true;

    // Closes itself, unless there are actions to take or more to see, or a
    // screen reader is on when the time is up
    // ([MediaQuery.accessibleNavigationOf]): its user needs the time to hear
    // it and reaches „Schließen" themselves.
    final hasActions = widget.actions != null && widget.actions!.isNotEmpty;
    if (widget.autoClose && !hasActions) {
      _autoCloseTimer = Timer(AppConstants.successAutoCloseDuration, () {
        // A back gesture may already be popping the page's route: closing
        // again would pop the route below it.
        if (mounted &&
            ModalRoute.of(context)?.isCurrent != false &&
            !MediaQuery.accessibleNavigationOf(context)) {
          widget.onDismissed();
        }
      });
    }

    // Reduced motion: show everything at once, no fade, bounce or slide.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _fadeController.value = 1;
      _mascotController.value = 1;
      _textController.value = 1;
      return;
    }

    // Start animations in sequence
    _fadeController.forward();
    Future.delayed(AppConstants.pressScaleDuration, () {
      if (mounted) _mascotController.forward();
    });
    Future.delayed(const Duration(milliseconds: 250), () {
      if (mounted) _textController.forward();
    });
  }

  @override
  void deactivate() {
    // Leaving the tree (or moved within it): no late close.
    _autoCloseTimer?.cancel();
    super.deactivate();
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    _fadeController.dispose();
    _mascotController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasHero = _hasHero;
    final illustration = widget.illustration;
    final bgColor = hasHero && !widget.calm
        ? AppTheme.primary.withValues(alpha: 0.95)
        : widget.calm
        ? AppTheme.beige.withValues(alpha: 0.95)
        : AppTheme.background.withValues(alpha: 0.95);
    final textColor = hasHero && !widget.calm
        ? AppTheme.primaryForeground
        : AppTheme.foreground;

    Widget content = AnimatedBuilder(
      animation: _fadeController,
      builder: (context, child) {
        return Opacity(opacity: _fadeAnimation.value, child: child);
      },
      child: Container(
        color: bgColor,
        // The page covers the whole screen; its content keeps clear of the
        // status bar and the home indicator.
        child: SafeArea(
          // At large text the page scrolls; otherwise the illustration
          // takes the height the texts and actions leave.
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spacingXl,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Illustration, mascot or checkmark
                        if (illustration != null)
                          Flexible(child: _HeroSlot(child: illustration))
                        else if (widget.mascotAsset != null)
                          AnimatedBuilder(
                            animation: _mascotController,
                            builder: (context, child) {
                              return Transform.scale(
                                scale: _mascotScaleAnimation.value,
                                child: child,
                              );
                            },
                            child: MascotImage(
                              assetPath: widget.mascotAsset!,
                              width: 160,
                              height: 160,
                            ),
                          )
                        else
                          Container(
                            width: 80,
                            height: 80,
                            decoration: const BoxDecoration(
                              color: AppTheme.success,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.check,
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                        AppConstants.gap24,

                        // Message + sub-message with slide-up animation
                        SlideTransition(
                          position: _textSlideAnimation,
                          child: FadeTransition(
                            opacity: _textOpacityAnimation,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Semantics(
                                  container: true,
                                  header: true,
                                  child: Text(
                                    widget.message,
                                    style: TextStyle(
                                      fontSize: AppTheme.fontSizeHeadingLG,
                                      fontWeight: FontWeight.w600,
                                      color: textColor,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                if (widget.subMessage != null) ...[
                                  AppConstants.gap8,
                                  Text(
                                    widget.subMessage!,
                                    style: TextStyle(
                                      fontSize: AppTheme.fontSizeSubtitle,
                                      color: textColor.withValues(alpha: 0.8),
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),

                        // Action buttons
                        if (widget.actions != null &&
                            widget.actions!.isNotEmpty) ...[
                          AppConstants.gap24,
                          if (hasHero)
                            _PillActionButton(children: widget.actions!)
                          else
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (
                                  int i = 0;
                                  i < widget.actions!.length;
                                  i++
                                ) ...[
                                  if (i > 0) AppConstants.gap8,
                                  widget.actions![i],
                                ],
                              ],
                            ),
                        ],

                        if (widget.bottomCallout != null) ...[
                          AppConstants.gap16,
                          widget.bottomCallout!,
                        ],

                        // Tap hint. For screen readers the page's one way out:
                        // the tap-anywhere layer below has no node of its own.
                        if (hasHero) ...[
                          const SizedBox(height: AppConstants.spacingXl),
                          BbTapArea(
                            onTap: _dismiss,
                            label: 'Schließen',
                            excludeChild: true,
                            child: FadeTransition(
                              opacity: _textOpacityAnimation,
                              child: const Text(
                                'Tippen zum Fortfahren',
                                style: TextStyle(
                                  fontSize: AppTheme.fontSizeBody,
                                  color: AppTheme.primaryForegroundMuted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (hasHero) {
      // A tap anywhere dismisses; screen readers get the „Schließen"
      // button above instead of a nameless full-screen node.
      content = GestureDetector(
        onTap: _dismiss,
        excludeFromSemantics: true,
        child: content,
      );
    }

    return Material(type: MaterialType.transparency, child: content);
  }
}

/// An action for [BbSuccessOverlay.actions] whose whole pill is the tap
/// target (and a button to assistive tech), not only its [child].
class BbPillAction extends StatelessWidget {
  const BbPillAction({
    super.key,
    required this.child,
    required this.onTap,
    this.shrinkWrap = false,
  });

  final Widget child;
  final VoidCallback onTap;

  /// The pill is only as wide as its [child] instead of the full width.
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      // Without a pill around it (no hero) the area is still 48 px tall.
      child: TapTarget(child: child),
    ),
  );
}

/// Pill-shaped action button container — absorbs taps to prevent dismiss.
/// Renders each child in its own pill, separated by [AppConstants.gap8].
class _PillActionButton extends StatelessWidget {
  final List<Widget> children;

  const _PillActionButton({required this.children});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {}, // absorb tap to prevent dismiss
      // Not a control of its own: the actions inside are.
      excludeFromSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i > 0) AppConstants.gap8,
            _pill(children[i]),
          ],
        ],
      ),
    );
  }

  Widget _pill(Widget action) {
    final whole = action is BbPillAction;
    final pill = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacingLg,
        vertical: AppConstants.spacing12,
      ),
      constraints: whole
          ? const BoxConstraints(minHeight: AppConstants.minTapTarget)
          : null,
      alignment: whole && !action.shrinkWrap ? Alignment.center : null,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(AppConstants.radiusFull),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: AppTheme.fontSizeBody,
          decoration: TextDecoration.none,
        ),
        child: whole ? action.child : action,
      ),
    );
    if (!whole) return pill;
    final button = Semantics(
      // The action's key (what tests tap) names the whole pill.
      key: action.key,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: action.onTap,
        child: pill,
      ),
    );
    return action.shrinkWrap ? Center(child: button) : button;
  }
}

/// The illustration's slot: it takes the height the page leaves, and to the
/// page's large-text layout ([IntrinsicHeight]) it claims
/// [AppConstants.successHeroMinHeight] — an illustration sized by its slot
/// (a [LayoutBuilder]) can't answer intrinsic sizes itself.
class _HeroSlot extends SingleChildRenderObjectWidget {
  const _HeroSlot({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHeroSlot();
}

class _RenderHeroSlot extends RenderProxyBox {
  @override
  double computeMinIntrinsicHeight(double width) =>
      AppConstants.successHeroMinHeight;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      AppConstants.successHeroMinHeight;
}
