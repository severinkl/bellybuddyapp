import 'package:material_ui/material_ui.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../widgets/common/bb_tap_area.dart';

/// The ways into a meal, as equal tiles in a row: „Foto" (camera),
/// „Galerie", „Rezept" (only with [onRecipe], else the row has three) and
/// „Barcode" (the product finder; only with [onBarcode]). While not [enabled] (a photo analysed, a
/// meal saved) none of them reacts.
class EntryWayTiles extends StatelessWidget {
  const EntryWayTiles({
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

  /// Key on the „Barcode" tile's tap area.
  final Key? barcodeKey;

  @override
  Widget build(BuildContext context) {
    VoidCallback? live(VoidCallback action) => enabled ? action : null;
    final tiles = [
      EntryWayTile(
        icon: Icons.camera_alt,
        label: 'Foto',
        semanticLabel: 'Foto aufnehmen',
        color: AppTheme.primary,
        onTap: live(onPhoto),
      ),
      EntryWayTile(
        icon: Icons.photo_library,
        label: 'Galerie',
        semanticLabel: 'Foto aus der Galerie',
        color: AppTheme.secondary,
        onTap: live(onGallery),
      ),
      if (onRecipe case final onRecipe?)
        EntryWayTile(
          icon: Icons.restaurant_menu,
          label: 'Rezept',
          semanticLabel: 'Rezept wählen',
          color: AppTheme.navGradientStart,
          onTap: live(onRecipe),
        ),
      if (onBarcode case final onBarcode?)
        EntryWayTile(
          tapKey: barcodeKey,
          icon: Icons.qr_code_scanner,
          label: 'Barcode',
          semanticLabel: 'Barcode scannen oder suchen',
          color: AppTheme.muted,
          onTap: live(onBarcode),
        ),
    ];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, tile) in tiles.indexed) ...[
            if (i > 0) const SizedBox(width: AppConstants.spacingSm),
            Expanded(child: tile),
          ],
        ],
      ),
    );
  }
}

/// One tile of [EntryWayTiles]: an icon in a coloured circle over its
/// [label]; one button named [semanticLabel] to assistive tech.
class EntryWayTile extends StatelessWidget {
  const EntryWayTile({
    super.key,
    this.tapKey,
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.color,
    required this.onTap,
  });

  final Key? tapKey;
  final IconData icon;
  final String label;
  final String semanticLabel;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return BbTapArea(
      tapKey: tapKey,
      onTap: onTap,
      label: semanticLabel,
      excludeChild: true,
      child: Opacity(
        opacity: onTap == null ? AppConstants.disabledOpacity : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: AppConstants.spacing12,
            horizontal: AppConstants.spacingXs,
          ),
          decoration: BoxDecoration(
            color: AppTheme.card,
            borderRadius: BorderRadius.circular(AppConstants.radiusLg),
            border: Border.all(color: AppTheme.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: AppConstants.minTapTarget,
                height: AppConstants.minTapTarget,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(
                  icon,
                  color: AppTheme.foreground,
                  size: AppConstants.iconSizeMd,
                ),
              ),
              AppConstants.gap8,
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppTheme.fontSizeCaptionLG,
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
