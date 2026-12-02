import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../utils/error_copy.dart';
import '../../../../utils/logger.dart';
import '../../../../utils/url_utils.dart';

/// Picks a photo from [source]; null when the user cancels.
typedef MealImagePicker = Future<XFile?> Function(ImageSource source);

/// The system camera / photo picker, scaled and compressed the way every
/// photo the app sends to the server is.
Future<XFile?> pickWithImagePicker(ImageSource source) =>
    ImagePicker().pickImage(source: source, maxWidth: 1024, imageQuality: 85);

const _log = AppLogger('MealPhotoPicker');

/// Picks a photo from [source] with [pick]; null when the user cancels or
/// the picker failed. A denied camera / photo access explains itself and
/// offers the Settings app (via [openUrl]); any other failure shows a
/// snack bar.
Future<({Uint8List bytes, String name})?> pickMealPhoto(
  BuildContext context,
  ImageSource source, {
  MealImagePicker pick = pickWithImagePicker,
  UrlOpener openUrl = launchUrl,
}) async {
  final XFile? file;
  try {
    file = await pick(source);
  } on PlatformException catch (e, st) {
    if (!context.mounted) return null;
    // image_picker: camera_access_denied / photo_access_denied.
    if (e.code.endsWith('_access_denied')) {
      await _showAccessDenied(
        context,
        camera: source == ImageSource.camera,
        openUrl: openUrl,
      );
    } else {
      _log.error('picking an image failed', e, st);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(ErrorCopy.loadFailed('Das Bild'))),
      );
    }
    return null;
  }
  if (file == null) return null;
  return (bytes: await file.readAsBytes(), name: file.name);
}

/// Explains that the app may not use the camera ([camera]) or the photos,
/// and offers the Settings app, where the user can allow it.
Future<void> _showAccessDenied(
  BuildContext context, {
  required bool camera,
  required UrlOpener openUrl,
}) async {
  final openSettings = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        camera ? 'Kein Zugriff auf die Kamera' : 'Kein Zugriff auf deine Fotos',
      ),
      content: Text(
        camera
            ? 'Erlaube Belly Buddy in den Einstellungen den Zugriff auf die '
                  'Kamera, um deine Mahlzeit zu fotografieren.'
            : 'Erlaube Belly Buddy in den Einstellungen den Zugriff auf '
                  'deine Fotos, um ein Bild deiner Mahlzeit auszuwählen.',
      ),
      // Too wide for one row on a phone: stacked, centered, the way out
      // („Einstellungen öffnen") on top.
      actionsOverflowAlignment: OverflowBarAlignment.center,
      actionsOverflowDirection: VerticalDirection.up,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Einstellungen öffnen'),
        ),
      ],
    ),
  );
  if (openSettings != true || !context.mounted) return;
  await openAppSettings(context, open: openUrl);
}
