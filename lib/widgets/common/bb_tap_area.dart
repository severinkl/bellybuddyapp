import 'package:material_ui/material_ui.dart';

import 'tap_target.dart';

/// Something you tap that is one button to assistive tech: a single node
/// (named by [label], or by the text in [child] unless [excludeChild]),
/// disabled while [onTap] is null, with [selected], [value], [hint] and [expanded]
/// as given and, with [exclusive], part of a one-of group. [tapTarget] pads
/// the hit area to 48×48 ([TapTarget]); the whole area takes taps, and a
/// [child] smaller than the area sits at [tapAlignment] in it.
class BbTapArea extends StatelessWidget {
  const BbTapArea({
    super.key,
    this.tapKey,
    required this.onTap,
    required this.child,
    this.label,
    this.value,
    this.hint,
    this.selected,
    this.exclusive = false,
    this.expanded,
    this.tapTarget = true,
    this.tapAlignment = Alignment.center,
    this.excludeChild = false,
  });

  /// Key on the gesture detector (what tests tap).
  final Key? tapKey;
  final VoidCallback? onTap;
  final Widget child;
  final String? label;
  final String? value;

  /// Read after the name, e.g. why the area is disabled.
  final String? hint;
  final bool? selected;

  /// One choice of several (a radio-like group).
  final bool exclusive;
  final bool? expanded;
  final bool tapTarget;

  /// Where a [child] smaller than the padded hit area sits: the centre for
  /// an icon or a chip, the start for a row of text that fills a line.
  final AlignmentGeometry tapAlignment;

  /// Hides [child]'s own semantics: [label]/[value] say it all.
  final bool excludeChild;

  @override
  Widget build(BuildContext context) {
    Widget content = excludeChild ? ExcludeSemantics(child: child) : child;
    if (tapTarget) {
      content = TapTarget(alignment: tapAlignment, child: content);
    }
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      selected: selected,
      inMutuallyExclusiveGroup: exclusive ? true : null,
      expanded: expanded,
      label: label,
      value: value,
      hint: hint,
      child: GestureDetector(
        key: tapKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      ),
    );
  }
}
