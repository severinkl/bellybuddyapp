import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../utils/reduced_motion.dart';
import 'bb_tap_area.dart';

/// A collapsible block for something optional („Stimmung (optional)",
/// „Notiz (optional)"): closed it is one 48-high row, tapped it shows
/// [child] below (kept mounted while closed). It starts open with [initiallyOpen], and opens when that
/// turns true later. [onOpened] hears each time the user opens it.
class OptionalRow extends StatefulWidget {
  const OptionalRow({
    super.key,
    required this.label,
    required this.child,
    this.initiallyOpen = false,
    this.onOpened,
  });

  final String label;
  final Widget child;
  final bool initiallyOpen;

  /// Called when the user opens the row (not when [initiallyOpen] does).
  final VoidCallback? onOpened;

  @override
  State<OptionalRow> createState() => _OptionalRowState();
}

class _OptionalRowState extends State<OptionalRow> {
  late bool _open = widget.initiallyOpen;

  @override
  void didUpdateWidget(OptionalRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // What it holds arrived later (an entry seeded after the first frame):
    // it opens. It never closes by itself: the user may be emptying it.
    if (widget.initiallyOpen && !oldWidget.initiallyOpen) _open = true;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BbTapArea(
          label: widget.label,
          expanded: _open,
          excludeChild: true,
          tapTarget: false,
          onTap: () {
            setState(() => _open = !_open);
            if (_open) widget.onOpened?.call();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppConstants.minTapTarget,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeBody,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.foreground,
                    ),
                  ),
                ),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  color: AppTheme.mutedForeground,
                ),
              ],
            ),
          ),
        ),
        _body(context),
      ],
    );
  }

  /// [OptionalRow.child], kept mounted while closed (offstage), so what it
  /// holds (a half-typed note) survives closing and reopening. With motion
  /// reduced it shows and hides at once (no zero-length [AnimatedSize]).
  Widget _body(BuildContext context) {
    // Closed it also gives up the focus: no keyboard for a hidden field.
    final body = Visibility(
      visible: _open,
      maintainState: true,
      child: ExcludeFocus(excluding: !_open, child: widget.child),
    );
    if (ReducedMotion.of(context)) return body;
    return AnimatedSize(
      duration: AppConstants.animFast,
      alignment: Alignment.topCenter,
      child: body,
    );
  }
}
