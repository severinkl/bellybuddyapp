import 'dart:typed_data';

import 'package:belly_buddy/services/photo_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

/// A picked photo held in memory (a path-less [XFile] has no name here).
class MemoryXFile implements XFile {
  MemoryXFile(this._bytes, this.name);

  final Uint8List _bytes;

  @override
  final String name;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A [PhotoPicker] that answers [result] (or throws [error]) and records
/// what it was asked and which URLs were opened.
class FakePhotoPicker extends PhotoPicker {
  FakePhotoPicker({this.result, this.error});

  final XFile? result;
  final Object? error;
  final picks = <({ImageSource source, double maxWidth})>[];
  final opened = <Uri>[];

  @override
  Future<XFile?> pick(
    ImageSource source, {
    double maxWidth = PhotoPicker.mealMaxWidth,
  }) async {
    picks.add((source: source, maxWidth: maxWidth));
    if (error != null) throw error!;
    return result;
  }

  @override
  Future<bool> openUrl(
    Uri url, {
    LaunchMode mode = LaunchMode.platformDefault,
  }) async {
    opened.add(url);
    return true;
  }
}
