import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../utils/reduced_motion.dart';
import 'bb_tap_area.dart';

/// A collapsible block for something optional („Stimmung (optional)",
/// „Notiz (optional)"): closed it is one 48-high row, tapped it shows
/// [child] below. It starts open with [initiallyOpen], and opens when that
/// turns true later.
class OptionalRow extends StatefulWidget {
  const OptionalRow({
    super.key,
    required this.label,
    required this.child,
    this.initiallyOpen = false,
  });

  final String label;
  final Widget child;
  final bool initiallyOpen;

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
          onTap: () => setState(() => _open = !_open),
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
        AnimatedSize(
          duration: ReducedMotion.duration(context, AppConstants.animFast),
          alignment: Alignment.topCenter,
          child: _open ? widget.child : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}
