import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/screens/health_consent/widgets/health_consent_content.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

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

  testWidgets('„Wer das ist: Dienstleister" opens the Dienstleister page in '
      'the browser', (tester) async {
    await pump(tester);

    await tapLink(tester, HealthConsentProvidersLink.label);

    expect(launches.urls, [Uri.parse(AppConstants.serviceProvidersUrl)]);
    expect(
      AppConstants.serviceProvidersUrl,
      'https://app.bellybuddy.at/dienstleister',
    );
    expect(launches.modes, [LaunchMode.externalApplication]);
  });

  testWidgets('„Datenschutzerklärung lesen" opens the privacy policy', (
    tester,
  ) async {
    await pump(tester);

    await tapLink(tester, HealthConsentPrivacyLink.label);

    expect(launches.urls, [Uri.parse(AppConstants.privacyPolicyUrl)]);
  });

  testWidgets('a Dienstleister page that fails to open shows a German '
      'snackbar', (tester) async {
    launches.result = false;
    await pump(tester);

    await tapLink(tester, HealthConsentProvidersLink.label);

    expect(
      find.text('Die Dienstleister-Seite konnte nicht geöffnet werden.'),
      findsOneWidget,
    );
  });

  testWidgets('the Dienstleister link follows the KI-Dienstleister copy, '
      'before the patterns line', (tester) async {
    await pump(tester);

    final ai = tester.getRect(find.textContaining('KI-Dienstleister'));
    final link = tester.getRect(find.text(HealthConsentProvidersLink.label));
    final patterns = tester.getRect(find.textContaining('Muster rechnen'));
    expect(ai.bottom, lessThanOrEqualTo(link.top));
    expect(link.bottom, lessThanOrEqualTo(patterns.top));
  });
}
