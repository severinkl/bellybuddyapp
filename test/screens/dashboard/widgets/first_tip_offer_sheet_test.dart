import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/providers/plus_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/screens/dashboard/widgets/first_tip_offer_sheet.dart';
import 'package:belly_buddy/widgets/buddy/buddy_speech_bubble.dart';

import '../../../helpers/layout_checks.dart';

const _line =
    'Ich hab genug für deinen ersten Tipp! Soll ich ihn dir machen? ✨';
const _body =
    'Dann schalte ich die wöchentlichen Tipps ein: jeden Montag 2–3 Tipps. '
    'Dafür schicke ich deine Einträge der letzten Wochen, die Muster daraus, '
    'deine Tests, die Alternativen, die nicht zu dir passen, was du gerade '
    'meidest, deine Altersgruppe und dein Geschlecht und deine Bewertungen '
    'meiner Tipps an unseren KI-Dienst. Ausschalten '
    'kannst du sie jederzeit in den Einstellungen.';

// Weekly tips off: core reads only the entries for the first tip.
const _bodyLocked =
    'Den ersten Tipp mach ich dir gratis. Dafür schicke ich deine Einträge '
    'der letzten 3 Tage und deine Angaben zu Ernährung und Unverträglichkeiten '
    'an unseren KI-Dienst. Jeden Montag neue Tipps gibt\'s mit Belly Buddy Plus.';

// Weekly tips already on: core also reads what the weekly tips read.
const _bodyLockedTipsOn =
    'Den ersten Tipp mach ich dir gratis. Dafür schicke ich deine Einträge '
    'der letzten Wochen, die Muster daraus, deine Tests, die Alternativen, '
    'die nicht zu dir passen, was du gerade meidest, deine Altersgruppe und '
    'dein Geschlecht und deine Bewertungen meiner Tipps an unseren '
    'KI-Dienst. Jeden Montag neue Tipps gibt\'s mit Belly Buddy Plus.';

void main() {
  var plusLocked = false;
  bool? weeklyTips;
  setUp(() {
    plusLocked = false;
    weeklyTips = null;
  });

  /// A page whose „open" button opens the sheet; each answer goes to
  /// [results].
  Future<void> pumpOpener(WidgetTester tester, List<FirstTipAnswer?> results) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [
            plusLockedProvider.overrideWithValue(plusLocked),
            weeklyTipsEnabledProvider.overrideWithValue(weeklyTips),
          ],
          child: MaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: Builder(
                builder: (c) => TextButton(
                  onPressed: () async =>
                      results.add(await showFirstTipOfferSheet(c)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

  /// Taps „open" and lets the sheet slide in.
  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Lets the sheet slide out.
  Future<void> close(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('shows the line, the KI-Dienst sentence and both buttons', (
    tester,
  ) async {
    await pumpOpener(tester, []);
    await openSheet(tester);

    expect(FirstTipOfferSheet.line, _line);
    expect(FirstTipOfferSheet.body, _body);
    expect(find.text(glueClosingSymbol(_line)), findsOneWidget);
    expect(find.text(_body), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(FirstTipOfferSheet.yesKey),
        matching: find.text('Ja, gern'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(FirstTipOfferSheet.noKey),
        matching: find.text('Nein, danke'),
      ),
      findsOneWidget,
    );
  });

  for (final (tips, shown, hidden) in [
    (false, _bodyLocked, _bodyLockedTipsOn), // only the entries go out
    (true, _bodyLockedTipsOn, _bodyLocked), // what the weekly tips send
    (null, _bodyLocked, _bodyLockedTipsOn), // unknown (reload): no jump
  ]) {
    testWidgets('Plus locked, weekly tips ${tips ?? 'unknown'}: free first '
        'tip and what it sends', (tester) async {
      plusLocked = true;
      weeklyTips = tips;
      await pumpOpener(tester, []);
      await openSheet(tester);

      expect(find.text(shown), findsOneWidget);
      expect(find.text(hidden), findsNothing);
      expect(find.text(_body), findsNothing);
      expect(find.text(glueClosingSymbol(_line)), findsOneWidget);
    });
  }

  test('the locked texts are the constants the sheet shows', () {
    expect(FirstTipOfferSheet.bodyLocked, _bodyLocked);
    expect(FirstTipOfferSheet.bodyLockedTipsOn, _bodyLockedTipsOn);
  });

  testWidgets('Plus open, weekly tips on: still the original body', (
    tester,
  ) async {
    weeklyTips = true;
    await pumpOpener(tester, []);
    await openSheet(tester);

    expect(find.text(_body), findsOneWidget);
    expect(find.text(_bodyLockedTipsOn), findsNothing);
  });

  testWidgets('Plus locked: „Ja, gern" answers yes', (tester) async {
    plusLocked = true;
    final results = <FirstTipAnswer?>[];
    await pumpOpener(tester, results);
    await openSheet(tester);
    await tester.tap(find.byKey(FirstTipOfferSheet.yesKey));
    await close(tester);

    expect(results, [FirstTipAnswer.yes]);
  });

  testWidgets('Plus open: the original body, not the locked one', (
    tester,
  ) async {
    await pumpOpener(tester, []);
    await openSheet(tester);

    expect(find.text(_body), findsOneWidget);
    expect(find.text(_bodyLocked), findsNothing);
  });

  testWidgets('yes / no / dismissed → yes / no / null', (tester) async {
    final results = <FirstTipAnswer?>[];
    await pumpOpener(tester, results);

    await openSheet(tester);
    await tester.tap(find.byKey(FirstTipOfferSheet.yesKey));
    await close(tester);
    await openSheet(tester);
    await tester.tap(find.byKey(FirstTipOfferSheet.noKey));
    await close(tester);
    await openSheet(tester);
    await tester.tapAt(const Offset(10, 10)); // modal barrier
    await close(tester);

    expect(results, [FirstTipAnswer.yes, FirstTipAnswer.no, null]);
    expect(find.byType(FirstTipOfferSheet), findsNothing);
  });

  testWidgets('both buttons on screen at 375×667, text scale 1.3', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(375, 667)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final errors = await collectFlutterErrors(() async {
      await pumpOpener(tester, []);
      await openSheet(tester);
    });

    expect(verticalOverflows(errors), isEmpty);
    expect(errors.where((e) => !e.contains('overflowed')), isEmpty);
    // Without scrolling: as the sheet opened.
    for (final key in [FirstTipOfferSheet.yesKey, FirstTipOfferSheet.noKey]) {
      final rect = tester.getRect(find.byKey(key));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(667));
    }
  });
}
