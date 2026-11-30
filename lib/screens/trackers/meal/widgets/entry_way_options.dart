import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../widgets/common/bb_tap_area.dart';

/// The ways into a meal, as one row of equal round options: „Kamera" (the
/// main way, in the primary green), „Galerie", „Barcode" (the product
/// finder; only with [onBarcode]) and „Rezept" (only with [onRecipe], the
/// user has saved recipes); the others share the neutral fill. A hidden
/// option leaves the rest spread evenly. While not [enabled] (a photo
/// analysed, a meal saved) none of them reacts.
class EntryWayOptions extends StatelessWidget {
  const EntryWayOptions({
    super.key,
    required this.onPhoto,
    required this.onGallery,
    this.onBarcode,
    this.onRecipe,
    this.enabled = true,
    this.barcodeKey,
  });

  final VoidCallback onPhoto;
  final VoidCallback onGallery;

  /// Null hides „Barcode" (the recipe editor).
  final VoidCallback? onBarcode;

  /// Null hides „Rezept" (no saved recipes).
  final VoidCallback? onRecipe;
  final bool enabled;

  /// Key on the „Barcode" option's tap area.
  final Key? barcodeKey;

  @override
  Widget build(BuildContext context) {
    VoidCallback? live(VoidCallback action) => enabled ? action : null;
    final options = [
      _EntryWayOption(
        icon: Icons.camera_alt,
        label: 'Kamera',
        semanticLabel: 'Foto aufnehmen',
        primary: true,
        onTap: live(onPhoto),
      ),
      _EntryWayOption(
        icon: Icons.photo_library_outlined,
        label: 'Galerie',
        semanticLabel: 'Foto aus der Galerie',
        onTap: live(onGallery),
      ),
      if (onBarcode case final onBarcode?)
        _EntryWayOption(
          tapKey: barcodeKey,
          icon: Icons.qr_code_scanner,
          label: 'Barcode',
          semanticLabel: 'Barcode scannen oder suchen',
          onTap: live(onBarcode),
        ),
      if (onRecipe case final onRecipe?)
        _EntryWayOption(
          icon: Icons.restaurant_menu,
          label: 'Rezept',
          semanticLabel: 'Rezept wählen',
          onTap: live(onRecipe),
        ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final option in options) Expanded(child: option)],
    );
  }
}

/// One option of [EntryWayOptions]: an icon in a round fill over its
/// [label]; one button named [semanticLabel] to assistive tech.
class _EntryWayOption extends StatelessWidget {
  const _EntryWayOption({
    this.tapKey,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.primary = false,
  });

  final Key? tapKey;
  final IconData icon;
  final String label;
  final String semanticLabel;
  final VoidCallback? onTap;

  /// The main way: primary green instead of the neutral fill.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return BbTapArea(
      tapKey: tapKey,
      onTap: onTap,
      label: semanticLabel,
      excludeChild: true,
      child: Opacity(
        opacity: onTap == null ? AppConstants.disabledOpacity : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppConstants.spacingXs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: AppConstants.iconBadgeXl,
                height: AppConstants.iconBadgeXl,
                decoration: BoxDecoration(
                  color: primary ? AppTheme.primary : AppTheme.muted,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  color: primary
                      ? AppTheme.primaryForeground
                      : AppTheme.foreground,
                  size: AppConstants.iconSizeMd,
                ),
              ),
              AppConstants.gap6,
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTheme.fontSizeCaptionLG,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: AppTheme.foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
