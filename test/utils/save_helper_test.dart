import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/utils/save_helper.dart';

void main() {
  Future<void> show(WidgetTester tester, WriteResult result) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showEditSaved(ScaffoldMessenger.of(context), result),
              child: const Text('los'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('los'));
    await tester.pump();
  }

  testWidgets('showEditSaved: sent says „Änderung gespeichert."', (
    tester,
  ) async {
    await show(tester, WriteResult.sent);
    expect(find.text('Änderung gespeichert.'), findsOneWidget);
    expect(find.text(ErrorCopy.savedOnPhone), findsNothing);
  });

  testWidgets('showEditSaved: queued says it waits on the phone', (
    tester,
  ) async {
    await show(tester, WriteResult.queued);
    expect(find.text(ErrorCopy.savedOnPhone), findsOneWidget);
    expect(find.text('Änderung gespeichert.'), findsNothing);
  });
}
