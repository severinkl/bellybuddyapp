import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/constants.dart';
import '../../screens/dashboard/widgets/care_ring.dart';
import '../../screens/dashboard/widgets/home_flame.dart';
import 'animated_buddy.dart';
import 'buddy_controller.dart';
import 'buddy_geometry.dart';
import 'buddy_stage.dart';

/// The Buddy's square and the middle he stands in, in a box of [size] with
/// a column of [sideColumn] on each side (Home's need bubbles): he is
/// centred in the middle, narrower where it leaves less room than
/// [buddySide].
({Rect buddy, Rect middle}) buddyPlacesIn(
  Size size,
  double buddySide, {
  double sideColumn = 0,
}) {
  final middle = Rect.fromLTRB(
    sideColumn,
    0,
    math.max(sideColumn, size.width - sideColumn),
    size.height,
  );
  final buddy = Rect.fromCenter(
    center: middle.center,
    width: math.min(buddySide, middle.width),
    height: math.min(buddySide, middle.height),
  );
  return (buddy: buddy, middle: middle);
}

/// Lays out what sits over the Buddy (his speech bubble) in its box: at
/// most the box's width and the height down to his [head] plus [room],
/// centred on the box, its bottom on his head.
class OverBuddyLayout extends SingleChildLayoutDelegate {
  const OverBuddyLayout({required this.head, required this.room});

  /// The top of his head in the box.
  final double head;

  /// How far it may rise above the box.
  final double room;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: constraints.maxWidth,
        maxHeight: math.max(0, head + room),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset((size.width - childSize.width) / 2, head - childSize.height);

  @override
  bool shouldRelayout(OverBuddyLayout old) =>
      old.head != head || old.room != room;
}

/// The Buddy as on Home, without his needs: a [diameter] tall box at full
/// width, his [HomeFlame] for [streak] ([lit] once today counts) behind
/// him, him centred in a [CareRing.buddySideFor] square (not tappable) and
/// his speech bubble on his head, rising up to [headroom] above the box.
/// [behindFlame] is drawn under the flame (the lost page's smoke wisp).
class BuddyFlameStage extends StatelessWidget {
  const BuddyFlameStage({
    super.key,
    required this.controller,
    required this.streak,
    required this.lit,
    required this.diameter,
    this.headroom = AppConstants.homeHeadroom,
    this.behindFlame,
  });

  final BuddyController controller;
  final int streak;
  final bool lit;
  final double diameter;
  final double headroom;
  final Widget? behindFlame;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: diameter,
    width: double.infinity,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final (:buddy, :middle) = buddyPlacesIn(
          constraints.biggest,
          CareRing.buddySideFor(diameter),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (behindFlame case final behind?)
              Positioned.fill(child: IgnorePointer(child: behind)),
            Positioned.fill(
              child: IgnorePointer(
                child: HomeFlame(
                  streak: streak,
                  lit: lit,
                  buddy: buddy,
                  middle: middle,
                  headroom: headroom,
                ),
              ),
            ),
            Positioned.fromRect(
              rect: buddy,
              child: AnimatedBuddy(controller: controller, interactive: false),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomSingleChildLayout(
                  delegate: OverBuddyLayout(
                    head: buddy.top + BuddyLayout(buddy.size).headTop,
                    room: headroom,
                  ),
                  child: BuddyBubbleSlot(
                    controller: controller,
                    width: constraints.maxWidth,
                    buddyArea: buddy.size,
                    height: null,
                    maxWidth: AppConstants.buddyBubbleOverlayMaxWidth,
                    scaleWidthWithText: true,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
