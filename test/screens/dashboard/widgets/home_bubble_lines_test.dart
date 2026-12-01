import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/buddy_welcome_provider.dart';
import 'package:belly_buddy/screens/streak/streak_lost_screen.dart';
import 'package:belly_buddy/services/buddy/buddy_copy.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';
import 'package:belly_buddy/services/buddy/streak_copy.dart';
import 'package:belly_buddy/services/journey/journey_copy.dart';
import 'package:belly_buddy/widgets/buddy/buddy.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/log_moment.dart';
import 'package:belly_buddy/widgets/buddy/log_success.dart';
import 'package:belly_buddy/widgets/common/bb_button.dart';
import 'package:belly_buddy/widgets/common/bb_success_overlay.dart';
import 'package:belly_buddy/widgets/common/flagged_ingredients_line.dart';

import '../../../helpers/ambient_animations.dart';
import '../../../helpers/app_host.dart';
import '../../../helpers/layout_checks.dart';
import '../../../helpers/test_fonts.dart';

/// [font] with every glyph's advance [factor] times as wide.
Uint8List _widened(Uint8List font, double factor) {
  final data = ByteData.sublistView(font);
  final hmtx = sfntTable(font, 'hmtx');
  final advances = data.getUint16(sfntTable(font, 'hhea') + 34);
  for (var i = 0; i < advances; i++) {
    final at = hmtx + 4 * i;
    data.setUint16(at, (data.getUint16(at) * factor).round());
  }
  return font;
}

/// How much wider SF Pro Text's semibold sets the Home lines than Roboto's
/// bold (by about 6 % at 15 pt, measured with CoreText), plus a margin.
const _sfWidth = 1.07;

/// Every line the dashboard's Buddy says, at its longest: a name of
/// [AppConstants.buddyNameMaxLength] characters and a four-digit streak.
List<String> _homeLines() {
  const name = 'Maximilian Bauchwohl';
  const streak = 1000;
  String fill(String line) => BuddyCopy.fill(line, name: name, streak: streak);
  return {
    // His resting lines: what he needs next, else his mood's.
    for (final pool in BuddyCopy.care.values) ...pool.map(fill),
    for (final pool in BuddyCopy.careAfterLog.values) ...pool.map(fill),
    for (final pool in BuddyCopy.mood.values) ...pool.map(fill),
    ...BuddyCopy.sleepyNight.map(fill),
    // The streak celebration's lines (its Buddy stands as on Home).
    for (final pool in StreakCopy.pools) ...pool.map(fill),
    // A log's follow-up, the onboarding's welcome, the first tip on its
    // way, the reminders and the announcements.
    BuddyCopy.streakThanks(streak),
    BuddyWelcomeNotifier.line,
    JourneyCopy.firstTipStarted,
    // His device ask (its sheet's line) and his thanks once on.
    BuddyCopy.deviceOptInAsk,
    BuddyCopy.remindersOn,
    for (final announcement in BuddyAnnouncement.values)
      for (final weeklyTipsOn in [true, false])
        ?BuddyCopy.announcementLine(announcement, weeklyTipsOn: weeklyTipsOn),
  }.toList();
}

/// Its own file: the fonts it loads stay loaded for the whole file.
void main() {
  final fonts = [
    robotoFile('Regular'),
    robotoFile('Medium'),
    robotoFile('Bold'),
  ];
  final available = fonts.every((f) => f.existsSync());

  setUpAll(() async {
    if (!available) return;
    // The theme's family, so lines wrap as words, not as the test font's
    // squares. The bubble's semibold (w600) draws with the bold face, set
    // as wide as SF Pro's: a line wraps here as on an iPhone.
    final loader = FontLoader('.SF Pro Text');
    for (final font in fonts) {
      final wide = _widened(font.readAsBytesSync(), _sfWidth);
      loader.addFont(Future.value(ByteData.sublistView(wide)));
    }
    await loader.load();
  });
  setUp(
    () => SharedPreferences.setMockInitialValues({
      AppConstants.keyNotificationModalShown: true,
    }),
  );
  tickBuddiesInTests();

  for (final phone in [
    (
      name: '375×667 at text scale 1.3',
      size: const Size(375, 667),
      dpr: 2.0,
      top: 20.0,
      bottom: 0.0,
      textScale: 1.3,
    ),
    (
      name: '402×874 at text scale 1.0',
      size: const Size(402, 874),
      dpr: 3.0,
      top: 62.0,
      bottom: 34.0,
      textScale: 1.0,
    ),
  ]) {
    testWidgets('${phone.name}: every Home line shows whole, never drawn '
        'below the base text size', (tester) async {
      tester.view
        ..physicalSize = phone.size * phone.dpr
        ..devicePixelRatio = phone.dpr
        ..padding = FakeViewPadding(
          top: phone.top * phone.dpr,
          bottom: phone.bottom * phone.dpr,
        );
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = phone.textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final container = ProviderContainer.test(overrides: baseOverrides());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AppTestHost(),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final buddy = tester
          .widget<AnimatedBuddy>(find.byType(AnimatedBuddy))
          .controller;

      final failures = <String>[];
      for (final line in _homeLines()) {
        buddy.say(line, duration: null);
        // It reaches the bubble on the Buddy's next tick, then pops in.
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(AppConstants.animNormal);
        await tester.pump(const Duration(milliseconds: 16));
        expect(buddy.bubble, line);

        final text = find.descendant(
          of: find.byType(BuddySpeechBubble),
          matching: find.byType(RichText),
        );
        final paragraph = tester.renderObject<RenderParagraph>(text);
        final lines =
            (paragraph.size.height /
                    phone.textScale /
                    (AppTheme.fontSizeBodyLG * AppTheme.lineHeightSnug))
                .round();
        final shown = drawnScale(tester.element(text)) * phone.textScale;
        if (paragraph.didExceedMaxLines || shown < 1 - 1e-6) {
          failures.add(
            '„$line" (${line.length} chars): $lines lines, '
            '${paragraph.didExceedMaxLines ? 'cut, ' : ''}'
            'drawn at ${shown.toStringAsFixed(3)}× the base size',
          );
        }
      }
      expect(failures, isEmpty, reason: failures.join('\n'));
      expect(tester.takeException(), isNull);
    }, skip: !available);

    // The spec's exact words are longer than Home's three lines: the page's
    // stage has the room (the bubble may rise into the page's top inset).
    testWidgets('${phone.name}: the streak-lost line shows whole on its '
        'page, never drawn below the base text size', (tester) async {
      tester.view
        ..physicalSize = phone.size * phone.dpr
        ..devicePixelRatio = phone.dpr
        ..padding = FakeViewPadding(
          top: phone.top * phone.dpr,
          bottom: phone.bottom * phone.dpr,
        );
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = phone.textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: const StreakLostScreen(
            loss: StreakLoss(run: 1000, record: 1000),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(AppConstants.animNormal);
      await tester.pump(const Duration(milliseconds: 16));
      final text = find.descendant(
        of: find.byType(BuddySpeechBubble),
        matching: find.byType(RichText),
      );
      final paragraph = tester.renderObject<RenderParagraph>(text);
      expect(paragraph.text.toPlainText(), StreakCopy.lostLine);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        drawnScale(tester.element(text)) * phone.textScale,
        greaterThanOrEqualTo(1 - 1e-6),
      );
      expect(tester.takeException(), isNull);
    }, skip: !available);
  }

  // The meal analysis' own line may be 90 characters (core caps it there):
  // the meal page's Buddy says it whole, never cut, with the page at its
  // fullest (flagged ingredients, „Trinken eintragen", the recipe callout).
  // With room (402×874) his slot holds three lines: at the base text
  // size. On the smallest phone the page leaves his stage about 108 pt:
  // the slot keeps its two-line height (the Buddy keeps a body), so a
  // three-line bubble is scaled down to fit it (BuddyBubbleSlot's
  // FittedBox, by design; the reaction pools' longer lines take three
  // lines there too), never below minScale.
  for (final phone in [
    (
      name: '402×874',
      size: const Size(402, 874),
      dpr: 3.0,
      top: 62.0,
      bottom: 34.0,
      minScale: 1.0,
    ),
    (
      name: '375×667',
      size: const Size(375, 667),
      dpr: 2.0,
      top: 20.0,
      bottom: 0.0,
      minScale: 0.75,
    ),
  ]) {
    testWidgets('${phone.name}: a 90-character meal line shows whole on the '
        'fullest meal page, drawn at ${phone.minScale}× or more', (
      tester,
    ) async {
      tester.view
        ..physicalSize = phone.size * phone.dpr
        ..devicePixelRatio = phone.dpr
        ..padding = FakeViewPadding(
          top: phone.top * phone.dpr,
          bottom: phone.bottom * phone.dpr,
        );
      addTearDown(tester.view.reset);
      const line =
          'Pizza mit extra Käse? Du weißt echt, was ich mag. Ich hab extra '
          'Platz gelassen, wirklich!!';
      expect(line.length, AppConstants.mealBuddyLineMaxLength);
      final container = ProviderContainer.test(overrides: baseOverrides());
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.theme,
            home:
                const LogSuccess(
                  kind: EntryKind.meal,
                  moment: LogMoment(
                    kind: EntryKind.meal,
                    from: 0.2,
                    to: 1,
                    buddyLine: line,
                  ),
                ).overlay(
                  onDismissed: () {},
                  actions: [
                    FlaggedIngredientsLine(
                      names: const ['Knoblauch', 'Zwiebel'],
                      onOpen: () {},
                      centered: true,
                    ),
                    BbPillAction(
                      shrinkWrap: true,
                      onTap: () {},
                      child: const Text('Trinken eintragen'),
                    ),
                  ],
                  bottomCallout: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Speichere diese Mahlzeit als Rezept, um sie später '
                        'schneller wieder einzutragen.',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                      ),
                      AppConstants.gap8,
                      BbButton(
                        label: 'Als Rezept speichern',
                        onSuccessScreen: true,
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final text = find.descendant(
        of: find.byType(BuddySpeechBubble),
        matching: find.byType(RichText),
      );
      final paragraph = tester.renderObject<RenderParagraph>(text);
      expect(paragraph.text.toPlainText(), line);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        drawnScale(tester.element(text)),
        greaterThanOrEqualTo(phone.minScale - 1e-6),
      );
      expect(
        tester.getSize(find.byType(AnimatedBuddy)).height,
        greaterThanOrEqualTo(minBuddyHeight),
      );
      expect(tester.takeException(), isNull);
    }, skip: !available);
  }
}
