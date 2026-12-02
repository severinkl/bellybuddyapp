import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../utils/reduced_motion.dart';
import '../../../../utils/url_utils.dart';
import '../../../../widgets/common/bb_card.dart';
import '../../../../widgets/common/circle_icon_button.dart';
import '../../../../widgets/common/signed_path_image.dart';
import 'entry_way_options.dart';
import 'meal_photo_picker.dart';

export 'meal_photo_picker.dart' show MealImagePicker;

class MealImageSection extends StatelessWidget {
  final Uint8List? imageBytes;
  final bool isAnalyzing;

  /// Optional existing remote image URL (edit mode). Shown when [imageBytes]
  /// is null so the user can see the currently saved image and clear it.
  final String? initialImageUrl;

  final Future<void> Function(Uint8List bytes, String name) onImagePicked;
  final VoidCallback onClearImage;

  /// When non-null, adds the „Rezept" option (the user has saved recipes).
  final VoidCallback? onPickRecipe;

  /// When non-null, adds the „Barcode" option (opens the product finder).
  final VoidCallback? onScanBarcode;

  /// Key on the „Barcode" option.
  final Key? barcodeKey;

  /// False while a photo is analysed or the meal is saved: no option reacts.
  final bool enabled;

  /// Picks the photo (default: the system camera / photo picker).
  final MealImagePicker pickImage;

  /// Opens the Settings app when photo access was denied.
  final UrlOpener openUrl;

  const MealImageSection({
    super.key,
    required this.imageBytes,
    required this.isAnalyzing,
    required this.onImagePicked,
    required this.onClearImage,
    this.initialImageUrl,
    this.onScanBarcode,
    this.onPickRecipe,
    this.barcodeKey,
    this.enabled = true,
    this.pickImage = pickWithImagePicker,
    this.openUrl = launchUrl,
  });

  Future<void> _pick(BuildContext context, ImageSource source) async {
    final photo = await pickMealPhoto(
      context,
      source,
      pick: pickImage,
      openUrl: openUrl,
    );
    if (photo != null) await onImagePicked(photo.bytes, photo.name);
  }

  /// A compact white card: the photo on top once there is one, then the
  /// row of ways into a meal ([EntryWayOptions]; a new photo replaces it).
  @override
  Widget build(BuildContext context) {
    final bytes = imageBytes;
    final url = initialImageUrl;
    final Widget? image = bytes != null
        ? Image.memory(bytes, fit: BoxFit.cover)
        : url != null
        ? SignedPathImage(
            pathOrUrl: url,
            placeholder: ReducedMotion.shimmer(
              context,
              baseColor: AppTheme.muted,
              highlightColor: AppTheme.background,
              child: Container(color: AppTheme.muted),
            ),
            errorWidget: Container(color: AppTheme.muted),
          )
        : null;
    return BbCard(
      color: Colors.white,
      radius: AppConstants.radiusXl,
      padding: const EdgeInsets.all(AppConstants.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (image != null) ...[
            _PhotoPreview(
              image: image,
              // Only a newly picked photo is analysed.
              isAnalyzing: bytes != null && isAnalyzing,
              onClearImage: onClearImage,
            ),
            AppConstants.gap12,
          ],
          EntryWayOptions(
            onPhoto: () => _pick(context, ImageSource.camera),
            onGallery: () => _pick(context, ImageSource.gallery),
            onRecipe: onPickRecipe,
            onBarcode: onScanBarcode,
            barcodeKey: barcodeKey,
            enabled: enabled && !isAnalyzing,
          ),
        ],
      ),
    );
  }
}

/// The meal's photo ([image], picked or saved) with its ✕, and the
/// analysis overlay while [isAnalyzing].
class _PhotoPreview extends StatelessWidget {
  final Widget image;
  final bool isAnalyzing;
  final VoidCallback onClearImage;

  const _PhotoPreview({
    required this.image,
    required this.isAnalyzing,
    required this.onClearImage,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        child: Stack(
          fit: StackFit.expand,
          children: [
            image,
            Positioned(
              top: AppConstants.spacing12,
              right: AppConstants.spacing12,
              child: _ClearPhotoButton(onTap: onClearImage),
            ),
            if (isAnalyzing) const Positioned.fill(child: _AnalysisOverlay()),
          ],
        ),
      ),
    );
  }
}

/// „Analysiere...": blurs the photo while its ingredients are read.
class _AnalysisOverlay extends StatelessWidget {
  const _AnalysisOverlay();

  @override
  Widget build(BuildContext context) {
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
      child: Container(
        color: Colors.black.withValues(alpha: 0.3),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppConstants.spacingXl,
              vertical: AppConstants.spacingLg,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppConstants.radiusRound),
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: AppTheme.primary),
                AppConstants.gap16,
                Text(
                  'Analysiere...',
                  style: TextStyle(
                    fontSize: AppTheme.fontSizeSubtitle,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                AppConstants.gap4,
                Text(
                  'KI erkennt Zutaten',
                  style: TextStyle(
                    fontSize: AppTheme.fontSizeCaptionLG,
                    color: AppTheme.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The ✕ over a photo: removes it (the picked one or the saved one).
class _ClearPhotoButton extends StatelessWidget {
  final VoidCallback onTap;

  const _ClearPhotoButton({required this.onTap});

  @override
  Widget build(BuildContext context) => CircleIconButton(
    icon: Icons.close,
    semanticLabel: 'Foto entfernen',
    size: AppConstants.minTapTarget,
    iconSize: AppConstants.iconSizeClose,
    backgroundColor: AppTheme.card,
    raised: true,
    onPressed: onTap,
  );
}
