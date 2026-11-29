import 'package:belly_buddy/widgets/common/note_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(ValueChanged<String?> onChanged, {String? initial}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: NoteField(initial: initial, onChanged: onChanged),
    ),
  ),
);

void main() {
  testWidgets('shows the hint', (tester) async {
    await tester.pumpWidget(_app((_) {}));
    expect(
      find.text(
        'Was dir sonst auffällt, z. B. Stress oder ein Restaurantbesuch',
      ),
      findsOneWidget,
    );
  });

  testWidgets('gives the trimmed text, null for empty or whitespace', (
    tester,
  ) async {
    final seen = <String?>[];
    await tester.pumpWidget(_app(seen.add));
    await tester.enterText(find.byKey(NoteField.fieldKey), '  Stress  ');
    await tester.enterText(find.byKey(NoteField.fieldKey), '   ');
    await tester.enterText(find.byKey(NoteField.fieldKey), '');
    expect(seen, ['Stress', null, null]);
  });

  testWidgets('refuses a 501st character', (tester) async {
    String? last;
    await tester.pumpWidget(_app((v) => last = v));
    await tester.enterText(find.byKey(NoteField.fieldKey), 'a' * 500);
    await tester.enterText(find.byKey(NoteField.fieldKey), 'a' * 501);
    expect(last, 'a' * 500);
    expect(
      tester.widget<TextField>(find.byKey(NoteField.fieldKey)).controller!.text,
      hasLength(500),
    );
  });

  testWidgets('the counter shows from 450 characters on', (tester) async {
    await tester.pumpWidget(_app((_) {}));
    await tester.enterText(find.byKey(NoteField.fieldKey), 'a' * 449);
    await tester.pump();
    expect(find.textContaining(' / 500'), findsNothing);
    await tester.enterText(find.byKey(NoteField.fieldKey), 'a' * 450);
    await tester.pump();
    expect(find.text('450 / 500'), findsOneWidget);
  });

  testWidgets('NoteRow is closed without a note, open with one', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NoteRow(onChanged: (_) {})),
      ),
    );
    expect(find.text('Notiz (optional)'), findsOneWidget);
    expect(find.byKey(NoteField.fieldKey), findsNothing);
    await tester.tap(find.text('Notiz (optional)'));
    await tester.pumpAndSettle();
    expect(find.byKey(NoteField.fieldKey), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NoteRow(
            key: const ValueKey('b'),
            initial: 'Pizza',
            onChanged: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Pizza'), findsOneWidget);
  });
}
