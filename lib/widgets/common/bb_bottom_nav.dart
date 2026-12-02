import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/care_log_provider.dart';
import '../../providers/diary_provider.dart';
import '../../providers/discover_news_provider.dart';
import '../../providers/entries_provider.dart';
import '../../services/buddy/daily_care.dart';
import '../../utils/date_format_utils.dart';
import '../../screens/dashboard/widgets/tutorial/tutorial_keys.dart';
import '../../router/widget_link.dart';
import '../../services/haptic_service.dart';
import '../log_sheet/log_sheet.dart';
import 'bb_tap_area.dart';

/// The tabs' frame: [navigationShell] with [BbBottomNav] below it. The body
/// runs on under the bar ([Scaffold.extendBody]), so the page shows through
/// above the wave; its MediaQuery bottom padding is then the bar's height,
/// which the tabs' scroll views add to their bottom padding
/// (`BottomInsetPadding`) to scroll clear of it.
///
/// A [location] carrying [openLogSheetParam] (the home-screen widget's
/// „+") opens the „Eintragen" sheet once and drops the parameter.
class BbTabScaffold extends ConsumerStatefulWidget {
  const BbTabScaffold({
    super.key,
    required this.navigationShell,
    required this.location,
  });

  final StatefulNavigationShell navigationShell;

  /// The shell's current location.
  final Uri location;

  @override
  ConsumerState<BbTabScaffold> createState() => _BbTabScaffoldState();
}

class _BbTabScaffoldState extends ConsumerState<BbTabScaffold> {
  @override
  void initState() {
    super.initState();
    _maybeOpenLogSheet();
  }

  @override
  void didUpdateWidget(BbTabScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.location != oldWidget.location) _maybeOpenLogSheet();
  }

  void _maybeOpenLogSheet() {
    final location = widget.location;
    if (!location.queryParameters.containsKey(openLogSheetParam)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final rest = Map.of(location.queryParameters)..remove(openLogSheetParam);
      GoRouter.of(context).go(
        Uri(
          path: location.path,
          queryParameters: rest.isEmpty ? null : rest,
        ).toString(),
      );
      // Already open (a second tap on the widget's „+"): just the one.
      if (!LogSheet.isOpen) _openLogSheet(context, ref, widget.navigationShell);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      extendBody: true,
      body: widget.navigationShell,
      bottomNavigationBar: BbBottomNav(navigationShell: widget.navigationShell),
    );
  }
}

/// The bottom bar: Home · Tagebuch · (+) · Entdecken · Ich. The tabs are the
/// shell's branches (in that order); the plus in the middle opens the
/// „Eintragen" sheet.
class BbBottomNav extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;
  static const navHomeKey = Key('bottom_nav_home');
  static const navDiaryKey = Key('bottom_nav_diary');
  static const navDiscoverKey = Key('bottom_nav_discover');
  static const navMeKey = Key('bottom_nav_me');
  static const discoverBadgeKey = Key('bottom_nav_discover_badge');
  static const centerButtonKey = Key('bottom_nav_center_button');
  static const waveKey = Key('bottom_nav_wave');

  /// The wave's height above the bar.
  static const _waveHeight = 20.0;

  /// What the bar adds to its slots' height when nothing lies below it.
  static const _barExtra = 12.0;

  // The shell's branch indices.
  static const _homeBranch = 0;
  static const _diaryBranch = 1;
  static const _discoverBranch = 2;
  static const _meBranch = 3;

  const BbBottomNav({super.key, required this.navigationShell});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentIndex = navigationShell.currentIndex;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final waveSize = Size(MediaQuery.sizeOf(context).width, _waveHeight);
    // Taller without a home indicator / navigation bar below it.
    final barHeight =
        _CenterButton.slotHeight + (bottomPadding > 0 ? 0 : _barExtra);
    final wave = _WavePainter(
      waveSize,
      // The plus is centred in its slot, the slot in the bar, below the
      // wave; it rises [_CenterButton.rise] above its slot.
      plusCentre: Offset(
        waveSize.width / 2,
        _waveHeight +
            (barHeight - _CenterButton.slotHeight) / 2 -
            _CenterButton.rise +
            _CenterButton.diameter / 2,
      ),
    );

    void goBranch(int index) {
      HapticService.light();
      // Tapping the tab already shown returns to its first screen.
      navigationShell.goBranch(
        index,
        initialLocation: index == navigationShell.currentIndex,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The wave: transparent above its curve, where the page shows and
        // takes the taps; the top of the plus, which rises into it, opens
        // the sheet as the rest of the plus does.
        GestureDetector(
          behavior: HitTestBehavior.deferToChild,
          // A touch shortcut: to assistive tech the plus is the one button.
          excludeFromSemantics: true,
          onTapUp: (details) {
            if (!wave.inPlus(details.localPosition)) return;
            HapticService.light();
            _openLogSheet(context, ref, navigationShell);
          },
          child: CustomPaint(key: waveKey, size: waveSize, painter: wave),
        ),
        // Nav bar
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [AppTheme.navGradientStart, AppTheme.navGradientEnd],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
          ),
          child: SafeArea(
            top: false,
            // A fixed-height bar: its labels follow large text only up to a
            // point, and shrink to fit what is left of their slot.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: AppConstants.bottomNavMaxTextScale,
              child: SizedBox(
                height: barHeight,
                child: Row(
                  children: [
                    Expanded(
                      child: _NavItem(
                        tapKey: navHomeKey,
                        icon: Icons.home_outlined,
                        activeIcon: Icons.home,
                        label: 'Home',
                        isActive: currentIndex == _homeBranch,
                        onTap: () => goBranch(_homeBranch),
                      ),
                    ),
                    Expanded(
                      child: KeyedSubtree(
                        key: TutorialKeys.tagebuch,
                        child: _NavItem(
                          tapKey: navDiaryKey,
                          icon: Icons.menu_book_outlined,
                          activeIcon: Icons.menu_book,
                          label: 'Tagebuch',
                          isActive: currentIndex == _diaryBranch,
                          onTap: () {
                            // The tab always opens on today.
                            ref
                                .read(diaryDateProvider.notifier)
                                .set(
                                  startOfDay(ref.read(buddyClockProvider)()),
                                );
                            goBranch(_diaryBranch);
                          },
                        ),
                      ),
                    ),
                    Expanded(
                      child: _CenterButton(
                        tapKey: centerButtonKey,
                        onTap: () {
                          HapticService.light();
                          _openLogSheet(context, ref, navigationShell);
                        },
                      ),
                    ),
                    Expanded(
                      child: KeyedSubtree(
                        key: TutorialKeys.entdecken,
                        child: _NavItem(
                          tapKey: navDiscoverKey,
                          icon: Icons.explore_outlined,
                          activeIcon: Icons.explore,
                          label: 'Entdecken',
                          badge: ref.watch(discoverBadgeProvider),
                          badgeKey: discoverBadgeKey,
                          isActive: currentIndex == _discoverBranch,
                          onTap: () => goBranch(_discoverBranch),
                        ),
                      ),
                    ),
                    Expanded(
                      child: KeyedSubtree(
                        key: TutorialKeys.ich,
                        child: _NavItem(
                          tapKey: navMeKey,
                          icon: Icons.person_outline,
                          activeIcon: Icons.person,
                          label: 'Ich',
                          isActive: currentIndex == _meBranch,
                          onTap: () => goBranch(_meBranch),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens the „Eintragen" sheet: on the Tagebuch for the day it shows,
/// on the other tabs for now. For today, the need Home suggests next
/// ([nextCareAction]) is highlighted, but only while Home holds today's
/// entries: before its first load, or still on yesterday after midnight,
/// its meters say nothing about today.
void _openLogSheet(
  BuildContext context,
  WidgetRef ref,
  StatefulNavigationShell navigationShell,
) {
  final now = ref.read(buddyClockProvider)();
  final day = navigationShell.currentIndex == BbBottomNav._diaryBranch
      ? ref.read(diaryDateProvider)
      : now;
  final homeDay = ref.read(entriesProvider).day;
  final suggested =
      isSameDay(day, now) && homeDay != null && isSameDay(homeDay, now)
      ? ref.read(careNowProvider).action.need
      : null;
  unawaited(showLogSheet(context, day: day, now: now, suggested: suggested));
}

/// The wave: the nav gradient below a curve that dips to the bar in the
/// middle (under the plus). Nothing is drawn above the curve, and a tap
/// there goes through to the page.
class _WavePainter extends CustomPainter {
  _WavePainter(this.size, {required this.plusCentre}) : _path = _wave(size);

  /// The size it paints at; [hitTest] is not given it.
  final Size size;

  /// The wave at [size].
  final Path _path;

  /// The centre of the plus circle ([_CenterButton]), which rises from the
  /// bar into the wave, in the wave's coordinates.
  final Offset plusCentre;

  /// Whether [p] (in the wave's coordinates) is on the plus circle.
  bool inPlus(Offset p) =>
      (p - plusCentre).distance <= _CenterButton.diameter / 2;

  // Wave: M0,0 C80,0 120,40 200,40 C280,40 320,0 400,0 L400,40 L0,40 Z,
  // scaled to the actual size.
  static Path _wave(Size size) {
    final w = size.width;
    final h = size.height;
    return Path()
      ..moveTo(0, 0)
      ..cubicTo(w * 0.2, 0, w * 0.3, h, w * 0.5, h)
      ..cubicTo(w * 0.7, h, w * 0.8, 0, w, 0)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
  }

  @override
  bool hitTest(Offset position) => _path.contains(position) || inPlus(position);

  @override
  void paint(Canvas canvas, Size size) {
    final wavePaint = Paint()
      ..shader = const LinearGradient(
        colors: [AppTheme.navGradientStart, AppTheme.navGradientEnd],
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
      ).createShader(Offset.zero & size);
    canvas.drawPath(_path, wavePaint);
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) => oldDelegate.size != size;
}

class _NavItem extends StatelessWidget {
  final Key? tapKey;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  /// Whether a dot on the icon says there is something new.
  final bool badge;

  /// The dot's key.
  final Key? badgeKey;

  const _NavItem({
    this.tapKey,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.isActive,
    required this.onTap,
    this.badge = false,
    this.badgeKey,
  });

  @override
  Widget build(BuildContext context) {
    // One node per tab: its name, selected when shown, „neu" with the dot.
    return BbTapArea(
      tapKey: tapKey,
      onTap: onTap,
      selected: isActive,
      label: label,
      value: badge ? 'neu' : null,
      tapTarget: false,
      excludeChild: true,
      child: _content(),
    );
  }

  /// The icon (with the dot) over the label, centred in the bar's full
  /// height, so the whole slot is the tab's tap target.
  Widget _content() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Always a Stack, so the dot coming or going keeps the icon.
        Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              isActive ? activeIcon : icon,
              color: isActive
                  ? AppTheme.foreground
                  : AppTheme.foregroundInactive,
              size: AppConstants.iconSizeLg,
            ),
            if (badge)
              Positioned(
                top: 0,
                right: 0,
                child: SizedBox(
                  key: badgeKey,
                  width: AppConstants.navBadgeSize,
                  height: AppConstants.navBadgeSize,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTheme.navBadge,
                      shape: BoxShape.circle,
                      border: Border.fromBorderSide(
                        BorderSide(
                          color: Colors.white,
                          width: AppConstants.borderWidthLg,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        AppConstants.gap4,
        Flexible(
          child: _BarLabel(
            label,
            style: TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
              color: isActive
                  ? AppTheme.foreground
                  : AppTheme.foregroundInactive,
            ),
          ),
        ),
      ],
    );
  }
}

class _CenterButton extends StatelessWidget {
  final VoidCallback onTap;
  final Key tapKey;

  const _CenterButton({required this.onTap, required this.tapKey});

  /// The slot's height: the bar's, less its extra without a bottom inset.
  static const slotHeight = 64.0;

  /// The plus circle's size …
  static const diameter = 72.0;

  /// … and how far it rises above the bar.
  static const rise = 26.0;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: 'Eintragen',
      child: GestureDetector(
        key: tapKey,
        onTap: onTap,
        child: ExcludeSemantics(child: _content()),
      ),
    );
  }

  /// The plus circle rising above the bar, „Eintragen" at the bottom.
  Widget _content() {
    return SizedBox(
      height: slotHeight,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          // Circle button — positioned to overflow upward
          Positioned(
            top: -rise,
            child: Container(
              key: TutorialKeys.plus,
              width: diameter,
              height: diameter,
              decoration: const BoxDecoration(
                color: AppTheme.primary,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.shadow,
                    blurRadius: 8,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                Icons.add,
                color: AppTheme.primaryForeground,
                size: 36,
              ),
            ),
          ),
          // Label at bottom
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BarLabel(
              'Eintragen',
              style: TextStyle(
                fontSize: AppTheme.fontSizeBody,
                fontWeight: FontWeight.w500,
                color: AppTheme.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A slot's label: one line, shrunk to fit its slot when needed (five slots
/// on a narrow phone with large text, or a short bar above the home
/// indicator).
class _BarLabel extends StatelessWidget {
  const _BarLabel(this.label, {required this.style});

  final String label;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacing2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, maxLines: 1, style: style),
      ),
    );
  }
}
