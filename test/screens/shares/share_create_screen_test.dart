// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/models/data_share.dart';
import 'package:belly_buddy/models/drink_entry.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/toilet_entry.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/plus_provider.dart';
import 'package:belly_buddy/providers/share_launcher_provider.dart';
import 'package:belly_buddy/providers/share_preview_provider.dart';
import 'package:belly_buddy/providers/shares_provider.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/shares/share_create_screen.dart';
import 'package:belly_buddy/screens/shares/shares_screen.dart';
import 'package:belly_buddy/widgets/common/bb_button.dart';
import 'package:belly_buddy/services/share_secrets_store.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/share_service.dart';
import 'package:belly_buddy/utils/diary_helpers.dart';

import '../../helpers/app_host.dart';
import '../../helpers/share_fakes.dart';

class _RecordingService extends FakeShareService {
  final List<NewShare> created = [];
  Object? failWith;

  /// While set, a create waits for it.
  Completer<void>? gate;

  @override
  Future<CreatedShare> create(NewShare share) async {
    await gate?.future;
    if (failWith != null) throw failWith!;
    created.add(share);
    return super.create(share);
  }
}

void main() {
  late _RecordingService service;
  late GoRouter router;
  late ProviderContainer container;

  setUpAll(() => initializeDateFormatting('de_DE', null));

  Future<void> pump(
    WidgetTester tester, {
    String? savedName,
    bool openCreate = true,
    bool paywallOn = true,
    SharePreviewDay? previewDay,
    int activeDietitians = 0,
  }) async {
    SharedPreferences.setMockInitialValues({});
    if (savedName != null) {
      await ShareSecretsStore(
        userId: () => 'u1',
      ).rememberDisplayName(savedName);
    }
    tester.view.physicalSize = const Size(393, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    service = _RecordingService();
    container = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue('u1'),
        paywallEnabledProvider.overrideWithValue(paywallOn),
        shareServiceProvider.overrideWithValue(service),
        buddyClockProvider.overrideWithValue(() => DateTime(2026, 11, 26, 12)),
        shareLauncherProvider.overrideWithValue((_, _) async {}),
        sharePreviewDayProvider.overrideWith((_) async => previewDay),
        activeDietitianCountProvider.overrideWithValue(activeDietitians),
      ],
    );
    router = GoRouter(
      initialLocation: RoutePaths.shares,
      routes: [
        GoRoute(
          path: RoutePaths.shares,
          builder: (_, _) => const SharesScreen(),
          routes: [
            GoRoute(path: 'new', builder: (_, _) => const ShareCreateScreen()),
            GoRoute(
              path: 'connect',
              builder: (_, _) => const Scaffold(body: Text('page:connect')),
            ),
          ],
        ),
        GoRoute(
          path: RoutePaths.plus,
          builder: (_, _) => const Scaffold(body: Text('page:/plus')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: germanRouterApp(router),
      ),
    );
    await tester.pumpAndSettle();
    if (!openCreate) return;
    unawaited(router.push(RoutePaths.shareCreate));
    await tester.pumpAndSettle();
  }

  bool switchOn(WidgetTester tester, String label) => tester
      .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, label))
      .value;

  bool switchEnabled(WidgetTester tester, String label) =>
      tester
          .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, label))
          .onChanged !=
      null;

  Finder button() => find.widgetWithText(ElevatedButton, 'Link erstellen');

  bool buttonEnabled(WidgetTester tester) =>
      tester.widget<ElevatedButton>(button()).onPressed != null;

  Future<void> tapSwitch(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(SwitchListTile, label));
    await tester.pump();
  }

  Future<void> typeName(WidgetTester tester, String name) async {
    await tester.enterText(find.byType(TextField), name);
    await tester.pump();
  }

  testWidgets('the empty name says why „Link erstellen" is off', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(ShareCreateScreen.nameHintKey), findsOneWidget);
    expect(find.text('Gib zuerst deinen Namen ein.'), findsOneWidget);
    // Read out once, as the text: the button does not repeat it.
    expect(
      tester
          .widget<BbButton>(find.widgetWithText(BbButton, 'Link erstellen'))
          .semanticHint,
      isNull,
    );

    await typeName(tester, 'Anna');
    expect(find.byKey(ShareCreateScreen.nameHintKey), findsNothing);
  });

  testWidgets('defaults and the fixed texts', (tester) async {
    await pump(tester);
    for (final t in [
      'Mit Berater:in teilen',
      'Wer deinen Link und Code hat, kann dein Tagebuch ansehen, aber nichts '
          'ändern.',
      'Dein Name in der Ansicht',
      'Zeitraum',
      '14 Tage',
      'Alles',
      'Was wird geteilt?',
      'Link läuft ab nach',
      '7 Tage',
      '90 Tage',
      'Nutzt deine Berater:in Belly Buddy Connect? Dann verbinde dich '
          'lieber mit ihrem Praxis-Code, das ist sicherer und bequemer.',
      'Letzte 30 Tage',
      'heute',
      'wandert mit: neue Tage kommen dazu, ältere als 30 Tage fallen raus',
      'Bis 26. Dez. sieht deine Berater:in immer deine letzten 30 Tage: '
          'Mahlzeiten, Getränke, Bauchgefühl, Klo-Einträge, Muster und deine '
          'Angaben zu Ernährung, Unverträglichkeiten und Symptomen. Ältere '
          'Einträge fallen raus. Du kannst die Freigabe jederzeit beenden.',
      'So sieht es deine Berater:in',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('30 Tage'), findsNWidgets(2));
    for (final l in [
      'Mahlzeiten und Zutaten',
      'Getränke',
      'Bauchgefühl und Symptome',
      'Klo-Einträge',
      'Muster und Unverträglichkeiten',
    ]) {
      expect(switchOn(tester, l), isTrue, reason: l);
    }
    expect(switchOn(tester, 'Fotos der Mahlzeiten'), isFalse);
    expect(find.text('Braucht Bauchgefühl'), findsNothing);
    expect(find.textContaining('Gesundheitsdaten'), findsNothing);
    expect(find.byTooltip('Link endet am 26. Dez.'), findsOneWidget);
    expect(find.text('Link endet am 26. Dez.'), findsNothing);
    expect(buttonEnabled(tester), isFalse);
  });

  testWidgets('each switch says what it shares', (tester) async {
    await pump(tester);
    for (final t in [
      'Name, Zutaten, Uhrzeit und Notizen',
      'Art, Menge und Notizen',
      'Bauchgefühl, Beschwerden, Stimmung und Notizen',
      'Konsistenz, Uhrzeit und Notizen',
      'Häufige Auslöser, immer aus den letzten 30 Tagen berechnet, und '
          'deine Angaben zu Ernährung, Unverträglichkeiten und Symptomen',
      'Deine Mahlzeitfotos',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tapSwitch(tester, 'Mahlzeiten und Zutaten');
    expect(find.text('Braucht Mahlzeiten'), findsOneWidget);
    expect(
      find.text(
        'Ohne Mahlzeiten nur deine Angaben zu Ernährung, '
        'Unverträglichkeiten und Symptomen',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the timeline and the summary follow period, validity and '
      'switches', (tester) async {
    await pump(tester);
    await tester.tap(find.widgetWithText(FilterChip, '14 Tage'));
    await tester.pump();
    expect(find.text('Letzte 14 Tage'), findsOneWidget);
    expect(
      find.text(
        'wandert mit: neue Tage kommen dazu, ältere als 14 Tage fallen raus',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilterChip, '7 Tage'));
    await tester.pump();
    expect(find.byTooltip('Link endet am 3. Dez.'), findsOneWidget);
    await tapSwitch(tester, 'Getränke');
    expect(
      find.text(
        'Bis 3. Dez. sieht deine Berater:in immer deine letzten 14 Tage: '
        'Mahlzeiten, Bauchgefühl, Klo-Einträge, Muster und deine Angaben zu '
        'Ernährung, Unverträglichkeiten und Symptomen. Ältere Einträge '
        'fallen raus. Muster kommen immer aus den letzten 30 Tagen. Du '
        'kannst die Freigabe jederzeit beenden.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilterChip, 'Alles'));
    await tester.pump();
    expect(find.text('Alle Einträge'), findsOneWidget);
    expect(find.text('alle Einträge seit deinem Start'), findsOneWidget);
    expect(find.text('dein Start'), findsOneWidget);
  });

  testWidgets('the practice-code hint replaces the screen with the connect '
      'flow', (tester) async {
    await pump(tester);
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'Mit Praxis-Code verbinden'),
    );
    await tester.pumpAndSettle();
    expect(find.text('page:connect'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(SharesScreen), findsOneWidget);
    expect(find.byType(ShareCreateScreen), findsNothing);
  });

  Finder hintButton() =>
      find.widgetWithText(OutlinedButton, 'Mit Praxis-Code verbinden');

  testWidgets('no practice-code hint while the dietitians are full', (
    tester,
  ) async {
    await pump(tester, activeDietitians: 3);
    expect(hintButton(), findsNothing);
    expect(find.textContaining('Belly Buddy Connect'), findsNothing);
  });

  testWidgets('the practice-code hint is off while the link is created', (
    tester,
  ) async {
    await pump(tester);
    service.gate = Completer<void>();
    await typeName(tester, 'Dr. A');
    expect(tester.widget<OutlinedButton>(hintButton()).onPressed, isNotNull);
    await tester.tap(button());
    await tester.pump();
    expect(tester.widget<OutlinedButton>(hintButton()).onPressed, isNull);
    service.gate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('the timeline bar grows with the text', (tester) async {
    await pump(tester);
    final bar = find.ancestor(
      of: find.text('Letzte 30 Tage'),
      matching: find.byType(FractionallySizedBox),
    );
    final normal = tester.getSize(bar).height;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.getSize(bar).height, greaterThan(normal));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the preview shows the latest day as the switches share it', (
    tester,
  ) async {
    final day = DateTime(2026, 11, 25);
    await pump(
      tester,
      previewDay: (
        day: day,
        entries: DiaryHelpers.buildEntries(
          EntryQueryResult(
            meals: [
              MealEntry(
                id: 'm1',
                trackedAt: DateTime(2026, 11, 25, 8, 15),
                title: 'Haferbrei',
                ingredients: const ['Hafer', 'Banane'],
                notes: 'lecker',
              ),
            ],
            toiletEntries: [
              ToiletEntry(
                id: 't1',
                trackedAt: DateTime(2026, 11, 25, 9),
                stoolType: 4,
              ),
            ],
            gutFeelings: const [],
            drinks: [
              DrinkEntry(
                id: 'd1',
                trackedAt: DateTime(2026, 11, 25, 8, 30),
                drinkId: 'x',
                drinkName: 'Kaffee',
                amountMl: 200,
              ),
            ],
          ),
        ),
      ),
    );
    await tapSwitch(tester, 'Getränke');
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'So sieht es deine Berater:in'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mittwoch, 25. November 2026'), findsOneWidget);
    expect(
      find.text(
        'Letzte 30 Tage · wandert mit: neue Tage kommen dazu, ältere als 30 '
        'Tage fallen raus',
      ),
      findsOneWidget,
    );
    expect(find.text('Haferbrei\nHafer, Banane'), findsOneWidget);
    expect(find.text('Notiz: lecker'), findsOneWidget);
    expect(find.text('Weich'), findsOneWidget);
    expect(find.text('Kaffee, 200 ml'), findsNothing);
    expect(find.text('nicht geteilt: Getränke, Fotos'), findsOneWidget);
    expect(
      find.text(
        'Dazu: Muster aus den letzten 30 Tagen und deine Angaben zu '
        'Ernährung, Unverträglichkeiten und Symptomen.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the name is prefilled from the last one', (tester) async {
    await pump(tester, savedName: 'Dr. Muster');
    expect(find.text('Dr. Muster'), findsOneWidget);
    expect(buttonEnabled(tester), isTrue);
  });

  testWidgets('Fotos follows Mahlzeiten, and does not come back by itself', (
    tester,
  ) async {
    await pump(tester);
    await tapSwitch(tester, 'Fotos der Mahlzeiten');
    expect(switchOn(tester, 'Fotos der Mahlzeiten'), isTrue);
    await tapSwitch(tester, 'Mahlzeiten und Zutaten');
    expect(switchOn(tester, 'Fotos der Mahlzeiten'), isFalse);
    expect(switchEnabled(tester, 'Fotos der Mahlzeiten'), isFalse);
    await tapSwitch(tester, 'Mahlzeiten und Zutaten');
    expect(switchEnabled(tester, 'Fotos der Mahlzeiten'), isTrue);
    expect(switchOn(tester, 'Fotos der Mahlzeiten'), isFalse);
  });

  testWidgets('Muster follows Bauchgefühl, with its line', (tester) async {
    await pump(tester);
    await tapSwitch(tester, 'Bauchgefühl und Symptome');
    expect(switchOn(tester, 'Muster und Unverträglichkeiten'), isFalse);
    expect(switchEnabled(tester, 'Muster und Unverträglichkeiten'), isFalse);
    expect(find.text('Braucht Bauchgefühl'), findsOneWidget);
    await tapSwitch(tester, 'Bauchgefühl und Symptome');
    expect(switchEnabled(tester, 'Muster und Unverträglichkeiten'), isTrue);
    expect(switchOn(tester, 'Muster und Unverträglichkeiten'), isFalse);
    expect(find.text('Braucht Bauchgefühl'), findsNothing);
  });

  testWidgets('the button needs a trimmed name and one data switch', (
    tester,
  ) async {
    await pump(tester);
    await typeName(tester, '   ');
    expect(buttonEnabled(tester), isFalse);
    await typeName(tester, ' Dr. A ');
    expect(buttonEnabled(tester), isTrue);
    for (final l in [
      'Mahlzeiten und Zutaten',
      'Getränke',
      'Bauchgefühl und Symptome',
      'Klo-Einträge',
    ]) {
      await tapSwitch(tester, l);
    }
    // Muster went off with Bauchgefühl: all five are off now.
    expect(buttonEnabled(tester), isFalse);
    await tapSwitch(tester, 'Getränke');
    expect(buttonEnabled(tester), isTrue);
  });

  testWidgets('submits the form and opens the sheet over the list', (
    tester,
  ) async {
    await pump(tester);
    await typeName(tester, ' Dr. A ');
    await tester.tap(find.text('14 Tage'));
    await tester.tap(find.text('90 Tage'));
    await tester.tap(find.text('Alles').first);
    await tapSwitch(tester, 'Fotos der Mahlzeiten');
    await tapSwitch(tester, 'Klo-Einträge');
    await tester.tap(button());
    await tester.pumpAndSettle();

    final s = service.created.single;
    expect(s.displayName, 'Dr. A');
    expect(s.period, SharePeriod.all);
    expect(s.validDays, 90);
    expect(
      [s.meals, s.drinks, s.gut, s.toilet, s.patterns, s.photos],
      [true, true, true, false, true, true],
    );
    expect(find.text('Deine Freigaben'), findsOneWidget);
    expect(find.text('Dein Link ist bereit'), findsOneWidget);
    expect(find.text('https://example.test/s/abc'), findsOneWidget);
    expect(find.text('482 913'), findsOneWidget);

    // Closing the sheet leaves the list.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Dein Link ist bereit'), findsNothing);
    expect(find.text('Deine Freigaben'), findsOneWidget);
    expect(find.byType(ShareCreateScreen), findsNothing);
    // Exactly one list is in the stack.
    expect(find.byType(SharesScreen, skipOffstage: false), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('the name holds at most 40 code points, as core counts', (
    tester,
  ) async {
    await pump(tester);
    // One grapheme, five code points: 44 for core, 40 for Flutter's
    // maxLength.
    const family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}';
    await typeName(tester, '${'x' * 39}$family');
    final text = tester
        .widget<TextField>(find.byType(TextField))
        .controller!
        .text;
    expect(text.runes.length, lessThanOrEqualTo(40));
    await typeName(tester, 'x' * 45);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'x' * 40,
    );
  });

  testWidgets('a 409 message is shown and the form is kept', (tester) async {
    await pump(tester);
    service.failWith = const ShareException(
      status: 409,
      message: 'Du hast schon zu viele Freigaben.',
    );
    await typeName(tester, 'Dr. A');
    await tapSwitch(tester, 'Getränke');
    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(find.text('Du hast schon zu viele Freigaben.'), findsOneWidget);
    expect(find.byType(ShareCreateScreen), findsOneWidget);
    expect(find.text('Dr. A'), findsOneWidget);
    expect(switchOn(tester, 'Getränke'), isFalse);
    expect(service.created, isEmpty);
    expect(buttonEnabled(tester), isTrue);
  });

  testWidgets('a 402 plus_required replaces the form with /plus', (
    tester,
  ) async {
    await pump(tester);
    service.failWith = const ShareException(
      status: 402,
      message: 'Dafür brauchst du Belly Buddy Plus.',
      code: 'plus_required',
    );
    await typeName(tester, 'Dr. A');
    await tester.tap(button());
    await tester.pumpAndSettle();

    expect(find.text('page:/plus'), findsOneWidget);
    expect(find.byType(ShareCreateScreen), findsNothing);
    expect(service.created, isEmpty);
    // Back from the paywall lands on the list, not the form.
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(SharesScreen), findsOneWidget);
    expect(find.byType(ShareCreateScreen), findsNothing);
  });

  testWidgets('a 402 plus_required with the switch off keeps the form and '
      'says Plus is needed', (tester) async {
    await pump(tester, paywallOn: false);
    service.failWith = const ShareException(
      status: 402,
      message: 'Dafür brauchst du Belly Buddy Plus.',
      code: 'plus_required',
    );
    await typeName(tester, 'Dr. A');
    await tester.tap(button());
    await tester.pumpAndSettle();

    expect(find.text('page:/plus'), findsNothing);
    expect(find.byType(ShareCreateScreen), findsOneWidget);
    expect(find.text('Dr. A'), findsOneWidget);
    expect(find.text('Dafür brauchst du Belly Buddy Plus.'), findsOneWidget);
    expect(buttonEnabled(tester), isTrue);
  });

  testWidgets('a 402 without the code is a failure like any other', (
    tester,
  ) async {
    await pump(tester);
    service.failWith = const ShareException(status: 402);
    await typeName(tester, 'Dr. A');
    await tester.tap(button());
    await tester.pumpAndSettle();

    expect(find.text('page:/plus'), findsNothing);
    expect(find.byType(ShareCreateScreen), findsOneWidget);
    expect(
      find.text('Das hat nicht geklappt. Versuch es bitte nochmal.'),
      findsOneWidget,
    );
  });

  testWidgets('a generic failure shows the usual text', (tester) async {
    await pump(tester);
    service.failWith = Exception('offline');
    await typeName(tester, 'Dr. A');
    await tester.tap(button());
    await tester.pumpAndSettle();
    expect(
      find.text('Das hat nicht geklappt. Versuch es bitte nochmal.'),
      findsOneWidget,
    );
    expect(find.byType(ShareCreateScreen), findsOneWidget);
    expect(find.text('Dr. A'), findsOneWidget);
  });

  testWidgets('the name field carries its heading as semantic label', (
    tester,
  ) async {
    await pump(tester);
    expect(find.bySemanticsLabel('Dein Name in der Ansicht'), findsWidgets);
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.byType(TextField)).label,
      contains('Dein Name in der Ansicht'),
    );
    handle.dispose();
  });

  testWidgets('leaving while the create is on its way: the list shows the '
      'sheet once and nothing throws', (tester) async {
    await pump(tester);
    service.gate = Completer<void>();
    await typeName(tester, 'Dr. A');
    await tester.tap(button());
    await tester.pump();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ShareCreateScreen), findsNothing);
    expect(find.text('Dein Link ist bereit'), findsNothing);

    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Deine Freigaben'), findsOneWidget);
    expect(find.text('Dein Link ist bereit'), findsOneWidget);
    expect(find.text('482 913'), findsOneWidget);
    expect(find.byType(SharesScreen, skipOffstage: false), findsOneWidget);
  });

  testWidgets('an answer during the way back does not close the list too', (
    tester,
  ) async {
    await pump(tester);
    service.gate = Completer<void>();
    await typeName(tester, 'Dr. A');
    await tester.tap(button());
    await tester.pump();
    router.pop();
    // The create screen is still mounted while it slides away.
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(ShareCreateScreen), findsOneWidget);

    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Deine Freigaben'), findsOneWidget);
    expect(find.text('Dein Link ist bereit'), findsOneWidget);
  });

  group('hand-off to the list', () {
    testWidgets('nothing pending: no sheet', (tester) async {
      await pump(tester, openCreate: false);
      expect(find.byType(BottomSheet), findsNothing);
      expect(container.read(justCreatedShareProvider), isNull);
    });

    testWidgets('a pending share opens the sheet once; a rebuild does not '
        'reopen it; the provider is empty', (tester) async {
      await pump(tester, openCreate: false);
      container
          .read(justCreatedShareProvider.notifier)
          .set(const ShareSecret(link: 'https://x.test/s/1', code: '111222'));
      await tester.pumpAndSettle();
      expect(find.text('Dein Link ist bereit'), findsOneWidget);
      expect(find.text('111 222'), findsOneWidget);
      expect(container.read(justCreatedShareProvider), isNull);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);

      container.invalidate(sharesProvider);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(container.read(justCreatedShareProvider), isNull);
    });
  });
}
