import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// In the open system time picker: switches to its input mode, types
/// [hour]:[minute] and taps [confirm]. Needs a phone-sized view (the
/// input mode fits only there).
Future<void> enterTimeInPicker(
  WidgetTester tester,
  int hour,
  int minute, {
  String confirm = 'Speichern',
}) async {
  await tester.tap(find.byIcon(Icons.keyboard_outlined));
  await tester.pumpAndSettle();
  final fields = find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(TextField),
  );
  await tester.enterText(fields.at(0), '$hour'.padLeft(2, '0'));
  await tester.enterText(fields.at(1), '$minute'.padLeft(2, '0'));
  await tester.tap(find.text(confirm));
  await tester.pumpAndSettle();
}
