import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/practice_info.dart';
import 'package:belly_buddy/providers/practice_provider.dart';
import 'package:belly_buddy/screens/me/widgets/practice_card.dart';
import 'package:belly_buddy/widgets/common/practice_logo.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';

Future<List<Uri>> _pump(WidgetTester tester, PracticeInfo? practice) async {
  final opened = <Uri>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        practiceProvider.overrideWith(() => FakePracticeNotifier(practice)),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        localizationsDelegates: germanLocalizations,
        supportedLocales: const [germanLocale],
        locale: germanLocale,
        home: Scaffold(
          body: PracticeCardSlot(
            openUrl: (url, {mode = LaunchMode.platformDefault}) async {
              opened.add(url);
              return true;
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return opened;
}

void main() {
  testWidgets('nothing without a practice', (tester) async {
    await _pump(tester, null);
    expect(find.text('BEGLEITET VON'), findsNothing);
    expect(find.byType(PracticeLogo), findsNothing);
  });

  testWidgets('name only: initials, no Termin, no contact', (tester) async {
    await _pump(tester, const PracticeInfo(name: 'Praxis Berger'));
    expect(find.text('BEGLEITET VON'), findsOneWidget);
    expect(find.text('Praxis Berger'), findsOneWidget);
    expect(find.text('PB'), findsOneWidget);
    expect(find.byKey(PracticeCard.terminKey), findsNothing);
    expect(find.byKey(PracticeCard.phoneKey), findsNothing);
    expect(find.byKey(PracticeCard.emailKey), findsNothing);
    expect(find.byKey(PracticeCard.websiteKey), findsNothing);
  });

  testWidgets('with a logo url: the placeholder shows, not the initials', (
    tester,
  ) async {
    await _pump(
      tester,
      const PracticeInfo(
        name: 'Praxis Berger',
        logoUrl: 'https://x.test/l.png',
      ),
    );
    expect(find.text('PB'), findsNothing);
    expect(find.byType(PracticeLogo), findsOneWidget);
  });

  testWidgets('a logo that is no http link falls back to initials', (
    tester,
  ) async {
    await _pump(
      tester,
      const PracticeInfo(name: 'Praxis Berger', logoUrl: 'javascript:1'),
    );
    expect(find.text('PB'), findsOneWidget);
  });

  testWidgets('Termin with time', (tester) async {
    await _pump(
      tester,
      PracticeInfo(name: 'P', nextTermin: DateTime(2026, 12, 4, 10)),
    );
    expect(find.text('Nächster Termin: Fr., 4. Dez. · 10:00'), findsOneWidget);
  });

  testWidgets('Termin as a date alone has no time', (tester) async {
    await _pump(
      tester,
      PracticeInfo(name: 'P', nextTermin: DateTime(2026, 12, 4)),
    );
    expect(find.text('Nächster Termin: Fr., 4. Dez.'), findsOneWidget);
  });

  testWidgets('only the contact parts that exist show; taps open them', (
    tester,
  ) async {
    final opened = await _pump(
      tester,
      const PracticeInfo(
        name: 'P',
        contact: PracticeContact(
          phone: '0316 123 45 67',
          website: 'https://praxis.test',
        ),
      ),
    );
    expect(find.byKey(PracticeCard.emailKey), findsNothing);
    await tester.tap(find.byKey(PracticeCard.phoneKey));
    await tester.tap(find.byKey(PracticeCard.websiteKey));
    await tester.pump();
    expect(opened.map((u) => u.toString()), [
      'tel:03161234567',
      'https://praxis.test',
    ]);
    expect(find.text('praxis.test'), findsOneWidget);
  });

  testWidgets('mail link and a website without scheme', (tester) async {
    final opened = await _pump(
      tester,
      const PracticeInfo(
        name: 'P',
        contact: PracticeContact(email: 'a@b.test', website: 'praxis.test'),
      ),
    );
    await tester.tap(find.byKey(PracticeCard.emailKey));
    await tester.tap(find.byKey(PracticeCard.websiteKey));
    await tester.pump();
    expect(opened.map((u) => u.toString()), [
      'mailto:a@b.test',
      'https://praxis.test',
    ]);
  });
}
