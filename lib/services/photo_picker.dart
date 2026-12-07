import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

/// The system camera / photo picker and the Settings opener, in one place
/// so every photo the app sends to the server is picked, scaled and
/// compressed alike (and tests can stand in for it).
class PhotoPicker {
  const PhotoPicker();

  /// A meal photo is scaled down to this width.
  static const mealMaxWidth = 1024.0;

  /// A label photo keeps more, so small print stays readable (still far
  /// under core's 5 MB cap at [_quality]).
  static const labelMaxWidth = 2048.0;

  /// What core's photo calls take at most (5 MB); a larger photo is not
  /// sent.
  static const maxBytes = 5 * 1024 * 1024;

  static const _quality = 85;

  /// Picks a photo from [source]; null when the user cancels.
  Future<XFile?> pick(ImageSource source, {double maxWidth = mealMaxWidth}) =>
      ImagePicker().pickImage(
        source: source,
        maxWidth: maxWidth,
        imageQuality: _quality,
      );

  /// Opens [url] (the Settings app when access was denied).
  Future<bool> openUrl(
    Uri url, {
    LaunchMode mode = LaunchMode.platformDefault,
  }) => launchUrl(url, mode: mode);
}

final photoPickerProvider = Provider<PhotoPicker>((ref) => const PhotoPicker());
