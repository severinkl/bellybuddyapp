import 'dart:io';

import 'package:belly_buddy/widgets/common/bb_bottom_sheet.dart';
import 'package:belly_buddy/widgets/common/intolerance_trigger_modal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The Android navigation bar of an edge-to-edge app, in logical pixels.
const _navBar = 48.0;

/// A phone whose bottom edge lies under a [_navBar]-high system bar (set on
/// the view: the sheet's route reads the app's MediaQuery, not the page's).
Widget _phone(WidgetTester tester, Widget Function(BuildContext) opener) {
  final ratio = tester.view.devicePixelRatio;
  final bars = FakeViewPadding(top: 24 * ratio, bottom: _navBar * ratio);
  tester.view
    ..padding = bars
    ..viewPadding = bars;
  addTearDown(tester.view.reset);
  return MaterialApp(
    home: Scaffold(body: Builder(builder: opener)),
  );
}

void main() {
  group('showBbModalSheet', () {
    testWidgets('a sheet\'s last button ends above the navigation bar', (
      tester,
    ) async {
      await tester.pumpWidget(
        _phone(
          tester,
          (context) => TextButton(
            onPressed: () => showBbModalSheet<void>(
              context: context,
              builder: (_) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton(onPressed: () {}, child: const Text('Fertig')),
                ],
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      final button = tester.getRect(find.byType(ElevatedButton));
      expect(button.bottom, lessThanOrEqualTo(screen.height - _navBar));

      // The keyboard up (the bar's padding then 0): above the keyboard.
      const keyboard = 200.0;
      final ratio = tester.view.devicePixelRatio;
      tester.view
        ..padding = FakeViewPadding(top: 24 * ratio)
        ..viewInsets = FakeViewPadding(bottom: keyboard * ratio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(ElevatedButton)).bottom,
        lessThanOrEqualTo(screen.height - keyboard),
      );
    });

    testWidgets('the Fruktose sheet\'s Fertig sits above the navigation bar', (
      tester,
    ) async {
      await tester.pumpWidget(
        _phone(
          tester,
          (context) => TextButton(
            onPressed: () => showIntoleranceTriggerModal(
              context: context,
              intolerance: 'Fruktose',
              currentTriggers: const [],
              onChanged: (_) {},
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      final fertig = tester.getRect(
        find.widgetWithText(ElevatedButton, 'Fertig'),
      );
      expect(fertig.bottom, lessThanOrEqualTo(screen.height - _navBar));
    });
  });

  testWidgets('the Histamin sheet on a 360×780 phone: Fertig fully shown, '
      'above the navigation bar, no overflow', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _phone(
        tester,
        (context) => TextButton(
          onPressed: () => showIntoleranceTriggerModal(
            context: context,
            intolerance: 'Histamin',
            currentTriggers: const [],
            onChanged: (_) {},
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final fertig = tester.getRect(
      find.widgetWithText(ElevatedButton, 'Fertig'),
    );
    expect(fertig.bottom, lessThanOrEqualTo(780 - _navBar));
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(find.text('Fertig'), findsNothing);
  });

  test('every modal bottom sheet in lib/ opens through showBbModalSheet', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.endsWith('bb_bottom_sheet.dart') &&
            file.readAsStringSync().contains('showModalBottomSheet'))
          file.path,
    ];
    expect(offenders, isEmpty);
  });
}
