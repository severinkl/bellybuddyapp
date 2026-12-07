import 'package:material_ui/material_ui.dart';

import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../utils/error_copy.dart';
import '../../../widgets/common/bb_tap_area.dart';

/// A quiet line above the input: why the last turn failed, with „Nochmal“
/// ([onRetry]), or that the device is offline (no action).
class ChatNotice extends StatelessWidget {
  const ChatNotice({super.key, required this.text, this.onRetry});

  /// The input's hint while the device is offline.
  static const offline =
      'Du bist gerade offline. Sobald du wieder Netz hast, bin ich da.';

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final onRetry = this.onRetry;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacingMd,
        AppConstants.spacingXs,
        AppConstants.spacingSm,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeCaptionLG,
                  color: AppTheme.mutedForeground,
                ),
              ),
            ),
          ),
          if (onRetry != null)
            BbTapArea(
              label: ErrorCopy.retryShort,
              excludeChild: true,
              onTap: onRetry,
              child: const Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingSm,
                ),
                child: Text(
                  ErrorCopy.retryShort,
                  style: TextStyle(
                    fontSize: AppTheme.fontSizeCaptionLG,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryText,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
