import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/screens/health_consent/widgets/health_consent_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/fakes.dart';

void main() {
  late RecordingUrlOpener launches;

  setUp(() => launches = RecordingUrlOpener());

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: HealthConsentContent(
            checked: false,
            onChanged: (_) {},
            openUrl: launches.call,
          ),
        ),
      ),
    ),
  );

  Future<void> tapLink(WidgetTester tester, String label) async {
    final link = find.text(label);
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
  }

  testWidgets('„Datenschutzerklärung lesen" opens the privacy policy', (
    tester,
  ) async {
    await pump(tester);

    await tapLink(tester, HealthConsentPrivacyLink.label);

    expect(launches.urls, [Uri.parse(AppConstants.privacyPolicyUrl)]);
  });

  testWidgets('a privacy policy that fails to open shows a German snackbar', (
    tester,
  ) async {
    launches.result = false;
    await pump(tester);

    await tapLink(tester, HealthConsentPrivacyLink.label);

    expect(
      find.text('Die Datenschutzerklärung konnte nicht geöffnet werden.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'names the safeguards and the AI, but no provider or its country',
    (tester) async {
      await pump(tester);

      expect(find.text('So passen wir darauf auf:'), findsOneWidget);
      expect(find.textContaining('Servern in Deutschland'), findsOneWidget);
      expect(
        find.textContaining('verkaufen deine Daten nicht'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Nur du siehst deine Einträge'),
        findsOneWidget,
      );
      expect(find.textContaining('jederzeit widerrufen'), findsOneWidget);
      expect(find.textContaining('wertet eine KI für uns aus'), findsOneWidget);
      expect(find.textContaining('Chat mit dem Belly Buddy'), findsOneWidget);
      for (final word in ['Anthropic', 'USA', 'Dienstleister']) {
        expect(find.textContaining(word), findsNothing, reason: word);
      }
      expect(find.textContaining('Gesundheitsdaten'), findsNothing);
    },
  );
}
