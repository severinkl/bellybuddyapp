import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../models/chat/chat_photo.dart';
import '../../../services/photo_picker.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/logger.dart';
import '../../../utils/mime_utils.dart';
import '../../../widgets/common/bb_bottom_sheet.dart';

const _log = AppLogger('ChatPhotoPicking');

/// The German lines of the chat's photo.
abstract final class ChatPhotoCopy {
  static const add = 'Foto hinzufügen';
  static const remove = 'Foto entfernen';
  static const attached = 'Dein Foto';
  static const tag = 'Foto';
  static const camera = 'Foto aufnehmen';
  static const gallery = 'Aus Galerie wählen';
  static const cameraDenied =
      'Ich darf gerade nicht auf deine Kamera zugreifen. '
      'Du kannst das in den Einstellungen ändern.';
  static const galleryDenied =
      'Ich darf gerade nicht auf deine Fotos zugreifen. '
      'Du kannst das in den Einstellungen ändern.';
  static const unusable =
      'Dieses Foto konnte ich nicht verwenden. Versuch es mit einem anderen.';
  static const withoutPhoto = 'Ohne Foto';
}

/// The outcome of [pickChatPhoto]: a [photo] to attach, or the [notice]
/// that says why none is.
typedef ChatPhotoPick = ({ChatPhoto? photo, String? notice});

/// Asks where the photo comes from (camera or gallery) and picks it with
/// [picker], scaled as a meal photo is. Null when the user cancels
/// (nothing to change, nothing to say); else the photo, or the German
/// notice for a denied access, a failed pick or a photo the backend does
/// not take (another type than JPEG, PNG or WebP, or a data URL longer
/// than [ChatPhoto.maxDataUrlLength]).
Future<ChatPhotoPick?> pickChatPhoto(
  BuildContext context,
  PhotoPicker picker,
) async {
  final source = await showBbModalSheet<ImageSource>(
    context: context,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.camera_alt_outlined),
          title: const Text(ChatPhotoCopy.camera),
          onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: const Text(ChatPhotoCopy.gallery),
          onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
        ),
      ],
    ),
  );
  if (source == null) return null;
  final XFile? file;
  try {
    file = await picker.pick(source);
  } on PlatformException catch (e, st) {
    // image_picker: camera_access_denied / photo_access_denied.
    if (e.code.endsWith('_access_denied')) {
      return (
        photo: null,
        notice: source == ImageSource.camera
            ? ChatPhotoCopy.cameraDenied
            : ChatPhotoCopy.galleryDenied,
      );
    }
    _log.error('picking an image failed', e, st);
    return (photo: null, notice: ErrorCopy.loadFailed('Das Bild'));
  }
  if (file == null) return null;
  final Uint8List bytes;
  try {
    bytes = await file.readAsBytes();
  } catch (e) {
    // Only the outcome: the error could name the file.
    _log.warn('reading the picked image failed (${e.runtimeType})');
    return (photo: null, notice: ErrorCopy.loadFailed('Das Bild'));
  }
  final mime = mimeTypeForExtension(file.name.split('.').last);
  if (!ChatPhoto.fits(bytes.length, mime)) {
    return (photo: null, notice: ChatPhotoCopy.unusable);
  }
  return (photo: ChatPhoto(bytes: bytes, mime: mime), notice: null);
}
