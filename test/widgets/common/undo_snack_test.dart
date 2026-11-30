import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:belly_buddy/widgets/common/undo_snack.dart';

void main() {
  late int undos;
  late int closedWithoutUndo;

  setUp(() {
    undos = 0;
    closedWithoutUndo = 0;
  });

  Future<ScaffoldMessengerState> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    return tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger));
  }

  void show(
    ScaffoldMessengerState messenger, [
    String message = 'Weg.',
    bool accessibleNavigation = false,
  ]) => showUndoSnackOn(
    messenger,
    message: message,
    accessibleNavigation: accessibleNavigation,
    onUndo: () async => undos++,
    onClosedWithoutUndo: () => closedWithoutUndo++,
  );

  testWidgets('goes after five seconds, although it has an action', (
    tester,
  ) async {
    show(await pumpHost(tester));
    await tester.pumpAndSettle();
    expect(find.text('Rückgängig'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.text('Weg.'), findsNothing);
    expect(closedWithoutUndo, 1);
    expect(undos, 0);
  });

  testWidgets('„Rückgängig" undoes and does not count as closed without', (
    tester,
  ) async {
    show(await pumpHost(tester));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));

    expect(undos, 1);
    expect(closedWithoutUndo, 0);
  });

  testWidgets('replaced by another, it is closed without undo', (tester) async {
    final messenger = await pumpHost(tester);
    show(messenger, 'Erster.');
    await tester.pumpAndSettle();

    show(messenger, 'Zweiter.');
    await tester.pumpAndSettle();

    expect(find.text('Erster.'), findsNothing);
    expect(find.text('Zweiter.'), findsOneWidget);
    expect(closedWithoutUndo, 1);
  });

  testWidgets('with a screen reader it stays until „Rückgängig" is reached', (
    tester,
  ) async {
    show(await pumpHost(tester), 'Weg.', true);
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Weg.'), findsOneWidget);
    expect(closedWithoutUndo, 0);

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(undos, 1);
    expect(closedWithoutUndo, 0);
  });

  testWidgets('with a screen reader, swiped away it is closed without undo', (
    tester,
  ) async {
    show(await pumpHost(tester), 'Weg.', true);
    await tester.pumpAndSettle();

    await tester.drag(find.text('Weg.'), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('Weg.'), findsNothing);
    expect(closedWithoutUndo, 1);
    expect(undos, 0);
  });

  for (final (navigation, stays) in [(true, true), (false, false)]) {
    testWidgets('showUndoSnackOn with the context\'s screen reader '
        '(${navigation ? 'on: stays' : 'off: goes after 5 s'})', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(accessibleNavigation: navigation);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showUndoSnackOn(
                  ScaffoldMessenger.of(context),
                  message: 'Eingetragen.',
                  accessibleNavigation: MediaQuery.accessibleNavigationOf(
                    context,
                  ),
                  onUndo: () async => undos++,
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text('Eingetragen.'), stays ? findsOneWidget : findsNothing);
    });
  }
}
