import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/models/dietitian_test_offer.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/current_test_provider.dart';
import 'package:belly_buddy/providers/tolerance_test_provider.dart';
import 'package:belly_buddy/widgets/common/dietitian_test_offer_card.dart';
import 'package:belly_buddy/widgets/common/practice_logo.dart';
import 'package:belly_buddy/services/dietitian_test_offer_service.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fake_dietitian_test_offer_service.dart';

DietitianTestOffer _offer({
  String? note,
  String id = 'o1',
  String? logoUrl,
  String? practiceName,
  String? dietitian = 'Julia Berger',
}) => DietitianTestOffer(
  id: id,
  dietitianName: dietitian,
  subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
  startsOn: DateTime(2026, 12, 5),
  note: note,
  logoUrl: logoUrl,
  practiceName: practiceName,
);

final class _Actions extends ToleranceTestActions {
  _Actions(super.ref);
  int refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;
}

Future<_Actions> _pump(
  WidgetTester tester,
  FakeDietitianTestOfferService service,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserIdProvider.overrideWithValue('u1'),
        dietitianTestOfferServiceProvider.overrideWithValue(service),
        toleranceTestActionsProvider.overrideWith(_Actions.new),
        currentTestProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        localizationsDelegates: germanLocalizations,
        supportedLocales: const [germanLocale],
        locale: germanLocale,
        home: const Scaffold(body: DietitianTestOfferCard()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
        tester.element(find.byType(Scaffold)),
      ).read(toleranceTestActionsProvider)
      as _Actions;
}

void main() {
  testWidgets('no logo url: the initials of the dietitian', (tester) async {
    await _pump(tester, FakeDietitianTestOfferService(offers: [_offer()]));
    expect(find.text('JB'), findsOneWidget);
  });

  testWidgets('the badge shows the practice name\'s initials', (tester) async {
    await _pump(
      tester,
      FakeDietitianTestOfferService(
        offers: [_offer(practiceName: 'Praxis Berger')],
      ),
    );
    expect(find.text('PB'), findsOneWidget);
  });

  testWidgets('no badge without a name and without a logo', (tester) async {
    await _pump(
      tester,
      FakeDietitianTestOfferService(offers: [_offer(dietitian: null)]),
    );
    expect(find.byType(PracticeLogo), findsNothing);
    expect(find.textContaining('Test von'), findsOneWidget);
  });

  testWidgets('shows the practice logo when the offer has one', (tester) async {
    // The logo's shimmer would run forever: reduced motion keeps it still.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(
      tester,
      FakeDietitianTestOfferService(
        offers: [_offer(logoUrl: 'https://x.test/l.png')],
      ),
    );
    expect(find.byKey(DietitianTestOfferCard.logoKey), findsOneWidget);
  });

  testWidgets('nothing without an offer', (tester) async {
    await _pump(tester, FakeDietitianTestOfferService());
    expect(find.byKey(DietitianTestOfferCard.acceptKey), findsNothing);
    expect(find.textContaining('Test von'), findsNothing);
  });

  testWidgets('shows name, topic, date and note', (tester) async {
    await _pump(
      tester,
      FakeDietitianTestOfferService(offers: [_offer(note: 'Bis zum Termin.')]),
    );
    expect(
      find.text('Test von Julia Berger: Zwiebel ab 5. Dezember 2026'),
      findsOneWidget,
    );
    expect(find.text('Bis zum Termin.'), findsOneWidget);
    expect(find.text('Annehmen'), findsOneWidget);
    expect(find.text('Ablehnen'), findsOneWidget);
  });

  testWidgets('no note, no note line', (tester) async {
    await _pump(tester, FakeDietitianTestOfferService(offers: [_offer()]));
    expect(find.byKey(DietitianTestOfferCard.noteKey), findsNothing);
  });

  testWidgets('Annehmen answers, refreshes the test and hides the card', (
    tester,
  ) async {
    final service = FakeDietitianTestOfferService(offers: [_offer()]);
    final actions = await _pump(tester, service);
    await tester.tap(find.byKey(DietitianTestOfferCard.acceptKey));
    await tester.pumpAndSettle();
    expect(service.answers, [('o1', true)]);
    expect(actions.refreshes, 1);
    expect(find.byKey(DietitianTestOfferCard.acceptKey), findsNothing);
  });

  testWidgets('Ablehnen hides the card without a test refresh', (tester) async {
    final service = FakeDietitianTestOfferService(offers: [_offer()]);
    final actions = await _pump(tester, service);
    await tester.tap(find.byKey(DietitianTestOfferCard.declineKey));
    await tester.pumpAndSettle();
    expect(service.answers, [('o1', false)]);
    expect(actions.refreshes, 0);
    expect(find.byKey(DietitianTestOfferCard.declineKey), findsNothing);
  });

  testWidgets('a refusal shows core\'s message in a SnackBar', (tester) async {
    final service = FakeDietitianTestOfferService(offers: [_offer()])
      ..answerError = const FunctionException(
        status: 409,
        details: {'error': 'Es läuft schon ein Test.'},
      );
    await _pump(tester, service);
    await tester.tap(find.byKey(DietitianTestOfferCard.acceptKey));
    await tester.pumpAndSettle();
    expect(find.text('Es läuft schon ein Test.'), findsOneWidget);
  });

  testWidgets('after an answer the next open offer shows', (tester) async {
    final service = FakeDietitianTestOfferService(
      offers: [
        _offer(),
        _offer(id: 'o2', note: 'Zweites Angebot.'),
      ],
    );
    await _pump(tester, service);
    expect(find.text('Zweites Angebot.'), findsNothing);
    await tester.tap(find.byKey(DietitianTestOfferCard.declineKey));
    await tester.pumpAndSettle();
    expect(find.text('Zweites Angebot.'), findsOneWidget);
  });

  testWidgets('without a name core\'s fallback wording shows', (tester) async {
    await _pump(
      tester,
      FakeDietitianTestOfferService(
        offers: [
          DietitianTestOffer(
            id: 'o1',
            subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
            startsOn: DateTime(2026, 12, 5),
          ),
        ],
      ),
    );
    expect(
      find.text(
        'Test von Deine Ernährungsberatung: Zwiebel ab 5. Dezember 2026',
      ),
      findsOneWidget,
    );
  });
}
