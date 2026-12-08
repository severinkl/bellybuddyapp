import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../widgets/common/bb_tap_area.dart';

/// The frame of a card under the Belly Buddy's reply: white, a thin
/// border, the list's full width.
class ChatCardFrame extends StatelessWidget {
  const ChatCardFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacing12,
        vertical: AppConstants.spacing10,
      ),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(AppConstants.radiusPill),
        border: Border.all(color: AppTheme.border),
      ),
      child: child,
    );
  }
}

/// A card's small heading: what it is and when („Mahlzeit · heute 12:30").
class ChatCardHeading extends StatelessWidget {
  const ChatCardHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: AppTheme.fontSizeCaption,
        fontWeight: FontWeight.w700,
        color: AppTheme.primaryText,
      ),
    );
  }
}

/// A card's main line.
class ChatCardTitle extends StatelessWidget {
  const ChatCardTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: AppTheme.fontSizeBody,
        fontWeight: FontWeight.w600,
        color: AppTheme.foreground,
      ),
    );
  }
}

/// A card's quiet line under the title.
class ChatCardDetail extends StatelessWidget {
  const ChatCardDetail(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: AppTheme.fontSizeCaption,
        color: AppTheme.mutedForeground,
      ),
    );
  }
}

/// The buttons at the bottom of a card, side by side, equally wide.
class ChatCardButtons extends StatelessWidget {
  const ChatCardButtons({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppConstants.spacingSm),
      child: Row(
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(width: AppConstants.spacingSm),
            Expanded(child: child),
          ],
        ],
      ),
    );
  }
}

/// A card's pill button: [primary] on the primary colour, [destructive] in
/// the app's destructive style (outlined, destructive colour), else on the
/// secondary one. Disabled while [onTap] is null; [busy] shows a spinner.
/// [semanticLabel] names it to assistive tech (default: [label]).
class ChatCardButton extends StatelessWidget {
  const ChatCardButton({
    super.key,
    required this.label,
    required this.onTap,
    this.semanticLabel,
    this.primary = false,
    this.destructive = false,
    this.busy = false,
  });

  final String label;
  final String? semanticLabel;
  final VoidCallback? onTap;
  final bool primary;
  final bool destructive;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final foreground = destructive ? AppTheme.destructive : AppTheme.foreground;
    return BbTapArea(
      label: semanticLabel ?? label,
      excludeChild: true,
      onTap: busy ? null : onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(
          horizontal: AppConstants.spacingSm,
          vertical: AppConstants.spacingSm,
        ),
        decoration: BoxDecoration(
          color: destructive
              ? AppTheme.background
              : primary
              ? AppTheme.primary
              : AppTheme.secondary,
          borderRadius: BorderRadius.circular(AppConstants.radiusFull),
          border: destructive ? Border.all(color: AppTheme.destructive) : null,
        ),
        child: busy
            ? SizedBox.square(
                dimension: AppConstants.iconSizeXs,
                child: CircularProgressIndicator(
                  strokeWidth: AppConstants.borderWidthLg,
                  color: foreground,
                ),
              )
            : Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeCaptionLG,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
      ),
    );
  }
}
