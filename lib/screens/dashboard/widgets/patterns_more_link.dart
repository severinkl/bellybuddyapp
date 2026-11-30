import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../router/navigation_extensions.dart';
import '../../../services/plus/plus_copy.dart';

/// Under Home's taste while the Muster are locked (variant B): „+ 2 weitere
/// mit Belly Buddy Plus ›", opening the paywall. Nothing for [count] 0.
class PatternsMoreLink extends StatelessWidget {
  const PatternsMoreLink({super.key, required this.count});

  static const tapKey = Key('patterns_more_plus');

  /// The „Fällt mir auf" items beside the taste.
  final int count;

  /// [PatternsMoreLink] for [count], or null without any.
  static Widget? orNull(int? count) =>
      count == null || count == 0 ? null : PatternsMoreLink(count: count);

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacingSm,
        0,
        AppConstants.spacingSm,
        AppConstants.spacingSm,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          key: tapKey,
          onPressed: () => context.openPlus(),
          style: TextButton.styleFrom(
            foregroundColor: AppTheme.foreground,
            minimumSize: AppConstants.minTapSize,
          ),
          child: Text('${PlusCopy.moreFindings(count)} ›'),
        ),
      ),
    );
  }
}
