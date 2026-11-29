import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/utils/error_copy.dart';

void main() {
  test('the copy is exact', () {
    expect(
      ErrorCopy.actionFailed('Löschen'),
      'Löschen hat nicht geklappt. Versuch es bitte nochmal.',
    );
    expect(
      ErrorCopy.loadFailed('Der Tipp'),
      'Der Tipp konnte gerade nicht geladen werden.',
    );
    expect(
      ErrorCopy.loadFailed('Die Tipps', plural: true),
      'Die Tipps konnten gerade nicht geladen werden.',
    );
    expect(ErrorCopy.retry, 'Nochmal versuchen');
    expect(
      ErrorCopy.busy,
      'Gerade ist viel los. Versuch es in ein paar Minuten nochmal.',
    );
    expect(
      ErrorCopy.offline,
      'Du bist gerade offline. Ich speichere das und schick es, sobald du '
      'wieder online bist.',
    );
    expect(
      ErrorCopy.signedOut,
      'Du wurdest abgemeldet. Melde dich wieder an – deine Einträge sind '
      'sicher.',
    );
  });

  Widget host(VoidCallback? onRetry) => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showErrorSnack(context, 'Mist.', onRetry: onRetry),
          child: const Text('go'),
        ),
      ),
    ),
  );

  testWidgets('showErrorSnack shows the message, no action without onRetry', (
    tester,
  ) async {
    await tester.pumpWidget(host(null));
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(find.text('Mist.'), findsOneWidget);
    expect(find.text('Nochmal'), findsNothing);
  });

  testWidgets('showErrorSnack\'s „Nochmal" calls onRetry', (tester) async {
    var retried = 0;
    await tester.pumpWidget(host(() => retried++));
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    await tester.tap(find.text('Nochmal'));
    expect(retried, 1);
  });
}
