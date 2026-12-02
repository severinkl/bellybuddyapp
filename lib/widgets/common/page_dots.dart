import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';

/// One dot per page or step; the current one is a wider pill. Read as a
/// whole by [semanticsLabel], else left out of semantics.
class PageDots extends StatelessWidget {
  const PageDots({
    super.key,
    required this.count,
    required this.index,
    this.activeColor = AppTheme.primary,
    this.color = AppTheme.muted,
    this.fillDone = false,
    this.duration = AppConstants.animNormal,
    this.dotKey,
    this.semanticsLabel,
  });

  final int count;
  final int index;

  /// The current dot, and the done ones while [fillDone].
  final Color activeColor;

  /// The other dots.
  final Color color;

  /// Whether the dots before the current one are filled too.
  final bool fillDone;

  /// The width change's duration; zero holds still.
  final Duration duration;

  /// A dot's key, by its index.
  final Key Function(int i)? dotKey;

  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final dots = ExcludeSemantics(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              key: dotKey?.call(i),
              duration: duration,
              margin: const EdgeInsets.symmetric(
                horizontal: AppConstants.spacing2,
              ),
              width: i == index
                  ? AppConstants.progressDotActiveWidth
                  : AppConstants.progressDotSize,
              height: AppConstants.progressDotSize,
              decoration: BoxDecoration(
                color: (fillDone ? i <= index : i == index)
                    ? activeColor
                    : color,
                borderRadius: BorderRadius.circular(AppConstants.radiusFull),
              ),
            ),
        ],
      ),
    );
    final label = semanticsLabel;
    return label == null ? dots : Semantics(label: label, child: dots);
  }
}
