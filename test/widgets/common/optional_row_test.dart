import 'package:belly_buddy/widgets/common/optional_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app({bool initiallyOpen = false}) => MaterialApp(
  home: Scaffold(
    body: OptionalRow(
      label: 'Stimmung (optional)',
      initiallyOpen: initiallyOpen,
      child: const Text('inhalt'),
    ),
  ),
);

void main() {
  testWidgets('starts closed and opens on tap', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.text('inhalt'), findsNothing);
    await tester.tap(find.text('Stimmung (optional)'));
    await tester.pumpAndSettle();
    expect(find.text('inhalt'), findsOneWidget);
    await tester.tap(find.text('Stimmung (optional)'));
    await tester.pumpAndSettle();
    expect(find.text('inhalt'), findsNothing);
  });

  testWidgets('initiallyOpen shows the child at once', (tester) async {
    await tester.pumpWidget(_app(initiallyOpen: true));
    expect(find.text('inhalt'), findsOneWidget);
  });
}
