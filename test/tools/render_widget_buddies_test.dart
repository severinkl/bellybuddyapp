// Dev-only tool: renders the home-screen widget's Buddy pictures from
// BuddyPainter into the iOS asset catalog and Android drawables. Skipped
// unless RENDER_WIDGET_BUDDIES=1:
//   RENDER_WIDGET_BUDDIES=1 flutter test test/tools/render_widget_buddies_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:belly_buddy/widgets/buddy/buddy_controller.dart';
import 'package:belly_buddy/widgets/buddy/buddy_painter.dart';
import 'package:belly_buddy/widgets/buddy/buddy_pose.dart';
import 'package:belly_buddy/widgets/buddy/buddy_shape_data.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// About 3× the Buddy's on-screen height in the 2×2 widget (~120 pt / dp).
const _height = 360.0;
const _pictures = {
  'hungry': BuddyMood.hungry,
  'content': BuddyMood.happy,
  'asleep': BuddyMood.asleep,
};

Future<List<int>> _render(BuddyMood mood) async {
  const size = Size(_height * kBuddyWidth / kBuddyHeight, _height);
  final controller = BuddyController(mood: mood);
  final recorder = ui.PictureRecorder();
  BuddyPainter(controller).paint(Canvas(recorder), size);
  final image = await recorder.endRecording().toImage(
    size.width.ceil(),
    size.height.ceil(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  controller.dispose();
  return bytes!.buffer.asUint8List();
}

void main() {
  final enabled = Platform.environment['RENDER_WIDGET_BUDDIES'] == '1';

  test('render widget Buddies', () async {
    for (final MapEntry(key: name, value: mood) in _pictures.entries) {
      final png = await _render(mood);
      final iosSet = Directory(
        'ios/BellyBuddyWidget/Assets.xcassets/buddy_$name.imageset',
      )..createSync(recursive: true);
      File('${iosSet.path}/buddy_$name.png').writeAsBytesSync(png);
      File('${iosSet.path}/Contents.json').writeAsStringSync('''
{
  "images" : [
    { "filename" : "buddy_$name.png", "idiom" : "universal" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
''');
      final drawables = Directory('android/app/src/main/res/drawable-nodpi')
        ..createSync(recursive: true);
      File('${drawables.path}/widget_buddy_$name.png').writeAsBytesSync(png);
    }
  }, skip: enabled ? false : 'set RENDER_WIDGET_BUDDIES=1 to render');
}
