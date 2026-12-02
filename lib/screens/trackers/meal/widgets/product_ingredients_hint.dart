import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../config/app_theme.dart';
import '../../../../config/constants.dart';
import '../../../../models/product.dart';
import '../../../../services/photo_picker.dart';
import '../../../../widgets/common/bb_button.dart';
import '../../../../widgets/common/bb_card.dart';
import 'meal_photo_picker.dart';

/// Shown above the ingredients while a scanned product's ingredients are a
/// guess ([ProductIngredientSource.similar] / [ProductIngredientSource.none]):
/// asks to check them, and offers a photo of the label's ingredient list
/// ([onPhoto]; the camera, the gallery as fallback), which replaces them.
/// While [busy] (the photo is being read) it shows a spinner and rests.
class ProductIngredientsHint extends ConsumerWidget {
  const ProductIngredientsHint({
    super.key,
    required this.source,
    required this.busy,
    this.enabled = true,
    required this.onPhoto,
  });

  final ProductIngredientSource source;
  final bool busy;

  /// False while the form rests (a save): the buttons do not react.
  final bool enabled;

  /// Gets the picked label photo.
  final Future<void> Function(Uint8List bytes, String name) onPhoto;

  static const typicalText = 'Typische Zutaten – bitte prüfen';
  static const noneText = 'Zutaten bitte ergänzen';
  static const photoLabel = 'Zutatenliste fotografieren';
  static const galleryLabel = 'Aus der Galerie';
  static const hintKey = Key('product_ingredients_hint');

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    ImageSource from,
  ) async {
    final photo = await pickMealPhoto(
      context,
      ref.read(photoPickerProvider),
      from,
      maxWidth: PhotoPicker.labelMaxWidth,
      purpose: PhotoPurpose.label,
    );
    if (photo != null) await onPhoto(photo.bytes, photo.name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return BbCard(
      key: hintKey,
      color: AppTheme.primarySoft,
      padding: const EdgeInsets.all(AppConstants.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            source == ProductIngredientSource.none ? noneText : typicalText,
            style: const TextStyle(
              fontSize: AppTheme.fontSizeBody,
              fontWeight: FontWeight.w600,
            ),
          ),
          AppConstants.gap8,
          if (busy)
            const Center(
              child: SizedBox(
                width: AppConstants.iconSizeLg,
                height: AppConstants.iconSizeLg,
                child: CircularProgressIndicator(
                  strokeWidth: AppConstants.borderWidthMd,
                  color: AppTheme.primary,
                ),
              ),
            )
          else ...[
            BbButton(
              label: photoLabel,
              icon: Icons.camera_alt,
              isOutlined: true,
              onPressed: enabled
                  ? () => _pick(context, ref, ImageSource.camera)
                  : null,
            ),
            TextButton(
              onPressed: enabled
                  ? () => _pick(context, ref, ImageSource.gallery)
                  : null,
              child: const Text(galleryLabel),
            ),
          ],
        ],
      ),
    );
  }
}
