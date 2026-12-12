// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/app_config.dart';
import 'package:belly_buddy/models/data_share.dart';
import 'package:belly_buddy/models/plus_status.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/app_config_provider.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/plus_provider.dart';
import 'package:belly_buddy/providers/practice_provider.dart';
import 'package:belly_buddy/screens/me/widgets/practice_card.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/providers/rating_provider.dart';
import 'package:belly_buddy/providers/share_launcher_provider.dart';
import 'package:belly_buddy/services/purchases/purchases_gateway.dart';
import 'package:belly_buddy/services/share_service.dart';
import 'package:belly_buddy/providers/tutorial_provider.dart';
import 'package:belly_buddy/providers/upgrade_gate_provider.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy/streak_goal_picker.dart';
import 'package:belly_buddy/screens/dashboard/widgets/streak_sheet.dart';
import 'package:belly_buddy/screens/me/me_screen.dart';
import 'package:belly_buddy/screens/registration/widgets/step_field_label.dart';
import 'package:belly_buddy/services/app_version_service.dart';
import 'package:belly_buddy/widgets/buddy/animated_buddy.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/purchases_fakes.dart';
import '../../helpers/riverpod_helpers.dart';
import '../../helpers/share_fakes.dart';

Override _plus(PlusStatus status) =>
    plusProvider.overrideWith(() => FakePlusNotifier(() async => status));

Override _switch(bool on) => paywallEnabledProvider.overrideWithValue(on);

const _configOff = AppConfig(
  minimum: '0.0.0',
  latest: '0.0.0',
  paywallEnabled: false,
);

BuddyStatus _status({int streak = 3, int? goal = 14, String name = 'Bruno'}) =>
    buddyStatus(name: name, goal: goal, streak: streak, todayCounted: true);

void main() {
  final today = DateTime(2026, 11, 23, 13);
  late GoRouter router;
  late ProviderContainer container;
  late FakeShareService shareService;

  setUp(() {
    shareService = FakeShareService();
    SharedPreferences.setMockInitialValues({});
  });

  Future<FakeBuddyNotifier> pump(
    WidgetTester tester, {
    FutureOr<BuddyStatus?> Function()? status,
    Size size = const Size(393, 852),
    double textScale = 1,
    FakeViewPadding padding = FakeViewPadding.zero,
    bool paywall = false,
    bool sdk = true,
    bool? preview,
    List<Override> extra = const [],
  }) async {
    final gateway = FakePurchasesGateway(available: sdk);
    addTearDown(gateway.dispose);
    tester.view.physicalSize = size;
    tester.view.padding = padding;
    addTearDown(tester.view.resetPadding);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final buddy = FakeBuddyNotifier(status ?? _status);
    container = ProviderContainer.test(
      overrides: [
        buddyProvider.overrideWith(() => buddy),
        buddyClockProvider.overrideWithValue(() => today),
        currentUserIdProvider.overrideWithValue('u1'),
        currentVersionProvider.overrideWith((_) async => '1.2.3'),
        shareServiceProvider.overrideWithValue(shareService),
        practiceProvider.overrideWith(() => FakePracticeNotifier(null)),
        // [preview] set: the real switch (global off) with that preview.
        if (preview == null)
          _switch(paywall)
        else ...[
          appConfigProvider.overrideWith((_) async => _configOff),
          profileProviderSeededWith(
            testUserProfile(userId: 'u1', paywallPreview: preview),
          ),
        ],
        purchasesGatewayProvider.overrideWithValue(gateway),
        ...extra,
      ],
    );
    router = GoRouter(
      initialLocation: RoutePaths.me,
      routes: [
        GoRoute(path: RoutePaths.me, builder: (_, _) => const MeScreen()),
        ...stubRoutes([
          RoutePaths.settings,
          RoutePaths.dashboard,
          RoutePaths.progress,
          RoutePaths.shares,
          RoutePaths.shareCreate,
          RoutePaths.plus,
          RoutePaths.feedback,
          RoutePaths.buddyMemory,
          RoutePaths.settingsNotifications,
        ]),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: germanRouterApp(router, textScale: textScale),
      ),
    );
    await tester.pumpAndSettle();
    return buddy;
  }

  Future<void> tapRow(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'no „Ich" header: the Buddy card starts at the top, below the status bar',
    (tester) async {
      await pump(tester);
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Ich'), findsNothing);
      expect(
        tester.getRect(find.byType(AnimatedBuddy)).top,
        lessThan(kToolbarHeight),
      );

      await pump(tester, padding: const FakeViewPadding(top: 59));
      expect(
        tester.getRect(find.byType(AnimatedBuddy)).top,
        greaterThanOrEqualTo(59),
      );
    },
  );

  testWidgets('header shows the Buddy and his name', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);

    expect(find.byType(AnimatedBuddy), findsOneWidget);
    expect(find.text('Bruno'), findsOneWidget);
    // His name is the screen's heading, now that there is no app bar.
    expect(
      tester.getSemantics(find.text('Bruno')),
      isSemantics(label: 'Bruno', isHeader: true),
    );
    handle.dispose();
    // Renaming is in Einstellungen.
    expect(find.text('Umbenennen'), findsNothing);
    // The name is centred against the Buddy.
    expect(
      tester.getCenter(find.text('Bruno')).dy,
      moreOrLessEquals(tester.getCenter(find.byType(AnimatedBuddy)).dy),
    );
  });

  testWidgets('the rows sit in their groups under small headers; the empty '
      '„Dein Belly Buddy" group shows none', (tester) async {
    await pump(tester, size: const Size(393, 3000));

    double top(Finder f) => tester.getTopLeft(f).dy;
    Finder header(String title) => find.text(StepFieldLabel.capitals(title));
    final titles = ['Dein Fortschritt', 'Dein Belly Buddy', 'Teilen', 'App'];
    // Without reminders off or the chat there is no row under „Dein Belly
    // Buddy": no header either.
    expect(header('Dein Belly Buddy'), findsNothing);
    final shown = [
      for (final t in titles)
        if (t != 'Dein Belly Buddy') t,
    ];
    final tops = [for (final t in shown) top(header(t))];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(
      top(find.byKey(MeScreen.progressKey)),
      inInclusiveRange(tops[0], tops[1]),
    );
    expect(
      top(find.byKey(MeScreen.inviteKey)),
      inInclusiveRange(tops[1], tops[2]),
    );
    expect(top(find.byKey(MeScreen.shareKey)), greaterThan(tops[1]));
    expect(top(find.byKey(MeScreen.feedbackKey)), greaterThan(tops[2]));
  });

  testWidgets('without a practice: a single 24 between the Buddy and the '
      'first group', (tester) async {
    await pump(tester, size: const Size(393, 3000));

    final slot = tester.getRect(find.byType(PracticeCardSlot));
    expect(slot.height, 0);
    expect(
      tester
          .getTopLeft(find.text(StepFieldLabel.capitals('Dein Fortschritt')))
          .dy,
      slot.bottom,
    );
  });

  testWidgets('with the chat on, „Dein Belly Buddy" shows between the others', (
    tester,
  ) async {
    await pump(
      tester,
      size: const Size(393, 3000),
      extra: [buddyChatEnabledProvider.overrideWithValue(true)],
    );
    Finder header(String title) => find.text(StepFieldLabel.capitals(title));
    double top(Finder f) => tester.getTopLeft(f).dy;
    expect(
      [
        top(header('Dein Fortschritt')),
        top(header('Dein Belly Buddy')),
        top(header('Teilen')),
        top(header('App')),
      ],
      orderedEquals([
        ...[
          top(header('Dein Fortschritt')),
          top(header('Dein Belly Buddy')),
          top(header('Teilen')),
          top(header('App')),
        ]..sort(),
      ]),
    );
    expect(
      top(find.byKey(MeScreen.memoryKey)),
      greaterThan(top(header('Dein Belly Buddy'))),
    );
  });

  testWidgets('rows', (tester) async {
    await pump(tester);

    expect(find.text('Streak & Ziel'), findsOneWidget);
    expect(find.text('🔥 3 Tage · Ziel: 14 Tage'), findsOneWidget);
    expect(find.text('Einstellungen'), findsOneWidget);
    expect(find.text('Profil, Benachrichtigungen, Konto'), findsOneWidget);
    expect(find.text('Tutorial wiederholen'), findsOneWidget);
    expect(find.text('Die Tour durch Home nochmal ansehen'), findsOneWidget);
    expect(find.text('Feedback geben'), findsOneWidget);
    expect(find.text('Teile uns deine Ideen und Wünsche mit'), findsOneWidget);
    expect(find.text('Version 1.2.3'), findsOneWidget);
    for (final key in [
      MeScreen.streakKey,
      MeScreen.progressKey,
      MeScreen.shareKey,
      MeScreen.settingsKey,
      MeScreen.tutorialKey,
      MeScreen.rateKey,
      MeScreen.feedbackKey,
    ]) {
      expect(find.byKey(key), findsOneWidget);
    }
  });

  testWidgets('every Ich row is a button named by its title', (tester) async {
    await pump(tester);
    final handle = tester.ensureSemantics();

    for (final (key, title) in [
      (MeScreen.streakKey, 'Streak & Ziel'),
      (MeScreen.progressKey, 'Dein Verlauf'),
      (MeScreen.shareKey, 'Mit Berater:in teilen'),
      (MeScreen.settingsKey, 'Einstellungen'),
      (MeScreen.tutorialKey, 'Tutorial wiederholen'),
      (MeScreen.rateKey, 'Belly Buddy bewerten'),
      (MeScreen.feedbackKey, 'Feedback geben'),
    ]) {
      final row = tester.getSemantics(find.byKey(key));
      expect(
        row,
        isSemantics(isButton: true, hasTapAction: true),
        reason: title,
      );
      expect(row.getSemanticsData().label, startsWith(title), reason: title);
    }
    handle.dispose();
  });

  group('„Belly Buddy Plus"', () {
    Finder rowText(String t) => find.descendant(
      of: find.byKey(MeScreen.plusKey),
      matching: find.text(t),
    );

    testWidgets('switch off: no row', (tester) async {
      await pump(tester);
      expect(find.byKey(MeScreen.plusKey), findsNothing);
    });

    testWidgets('switch and preview off: no row', (tester) async {
      await pump(tester, preview: false, extra: [_plus(PlusStatus.none)]);
      expect(find.byKey(MeScreen.plusKey), findsNothing);
    });

    testWidgets('switch off, preview on: the row opens the paywall', (
      tester,
    ) async {
      await pump(tester, preview: true, extra: [_plus(PlusStatus.none)]);
      expect(rowText('Belly Buddy Plus'), findsOneWidget);
      await tapRow(tester, MeScreen.plusKey);
      expect(find.text('page:${RoutePaths.plus}'), findsOneWidget);
    });

    testWidgets('no SDK key in this build: no row (nothing can be bought)', (
      tester,
    ) async {
      await pump(
        tester,
        paywall: true,
        sdk: false,
        extra: [_plus(PlusStatus.none)],
      );
      expect(find.byKey(MeScreen.plusKey), findsNothing);
      expect(find.byKey(MeScreen.shareKey), findsOneWidget);
    });

    testWidgets('sits in „App", below „Einstellungen"', (tester) async {
      await pump(tester, paywall: true, extra: [_plus(PlusStatus.none)]);
      expect(find.byIcon(Icons.workspace_premium_outlined), findsOneWidget);
      expect(rowText('Belly Buddy Plus'), findsOneWidget);
      final share = tester.getTopLeft(find.byKey(MeScreen.shareKey)).dy;
      final plus = tester.getTopLeft(find.byKey(MeScreen.plusKey)).dy;
      final settings = tester.getTopLeft(find.byKey(MeScreen.settingsKey)).dy;
      final tutorial = tester.getTopLeft(find.byKey(MeScreen.tutorialKey)).dy;
      expect(share, lessThan(settings));
      expect(settings, lessThan(plus));
      expect(plus, lessThan(tutorial));
    });

    testWidgets('none: „Alle Funktionen freischalten"', (tester) async {
      await pump(tester, paywall: true, extra: [_plus(PlusStatus.none)]);
      expect(rowText('Alle Funktionen freischalten'), findsOneWidget);
    });

    testWidgets('trial ending 10.12., renewal off', (tester) async {
      await pump(
        tester,
        paywall: true,
        extra: [
          _plus(
            PlusStatus(
              state: PlusState.trial,
              expiresAt: DateTime(2026, 12, 10, 12).toUtc(),
            ),
          ),
        ],
      );
      expect(rowText('Gratis-Zeitraum endet am 10.12.'), findsOneWidget);
    });

    testWidgets('lapsed', (tester) async {
      await pump(
        tester,
        paywall: true,
        extra: [_plus(const PlusStatus(state: PlusState.lapsed))],
      );
      expect(rowText('Abgelaufen · Wieder abonnieren'), findsOneWidget);
    });

    testWidgets('loading: the row shows, with no subtitle', (tester) async {
      final never = Completer<PlusStatus>();
      final sdkGateway = FakePurchasesGateway();
      addTearDown(sdkGateway.dispose);
      await tester.runAsync(() async {});
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final c = ProviderContainer.test(
        overrides: [
          buddyProvider.overrideWith(() => FakeBuddyNotifier(_status)),
          buddyClockProvider.overrideWithValue(() => today),
          currentUserIdProvider.overrideWithValue('u1'),
          currentVersionProvider.overrideWith((_) async => '1.2.3'),
          shareServiceProvider.overrideWithValue(shareService),
          _switch(true),
          purchasesGatewayProvider.overrideWithValue(sdkGateway),
          plusProvider.overrideWith(() => FakePlusNotifier(() => never.future)),
        ],
      );
      final r = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const MeScreen())],
      );
      addTearDown(r.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: germanRouterApp(r)),
      );
      await tester.pump();
      expect(find.byKey(MeScreen.plusKey), findsOneWidget);
      for (final t in [
        'Alle Funktionen freischalten',
        'Abgelaufen · Wieder abonnieren',
      ]) {
        expect(rowText(t), findsNothing);
      }
    });

    testWidgets('account switch: no line while the next user loads, then '
        'theirs', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = FakePurchasesGateway(
        statusAnswer: PlusStatus(
          state: PlusState.trial,
          expiresAt: DateTime(2026, 12, 10, 12).toUtc(),
        ),
      );
      addTearDown(gateway.dispose);
      final user = SwitchableUserId('a');
      final c = ProviderContainer.test(
        overrides: [
          buddyProvider.overrideWith(() => FakeBuddyNotifier(_status)),
          buddyClockProvider.overrideWithValue(() => today),
          user.override,
          currentVersionProvider.overrideWith((_) async => '1.2.3'),
          shareServiceProvider.overrideWithValue(shareService),
          _switch(true),
          purchasesGatewayProvider.overrideWithValue(gateway),
        ],
      );
      final r = GoRouter(
        routes: [GoRoute(path: '/', builder: (_, _) => const MeScreen())],
      );
      addTearDown(r.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: germanRouterApp(r)),
      );
      await tester.pumpAndSettle();
      expect(rowText('Gratis-Zeitraum endet am 10.12.'), findsOneWidget);

      final bStatus = gateway.holdNextStatus();
      user.set(c, 'b');
      await tester.pump();
      await tester.pump();
      expect(c.read(plusProvider).isLoading, isTrue);
      expect(find.byKey(MeScreen.plusKey), findsOneWidget);
      for (final t in [
        'Alle Funktionen freischalten',
        'Gratis-Zeitraum endet am 10.12.',
      ]) {
        expect(rowText(t), findsNothing);
      }

      bStatus.complete(const PlusStatus(state: PlusState.lapsed));
      await tester.pumpAndSettle();
      expect(rowText('Abgelaufen · Wieder abonnieren'), findsOneWidget);
    });

    testWidgets('tap pushes /plus', (tester) async {
      await pump(tester, paywall: true, extra: [_plus(PlusStatus.none)]);
      await tapRow(tester, MeScreen.plusKey);
      expect(find.text('page:/plus'), findsOneWidget);
    });
  });

  group('„Mit Berater:in teilen"', () {
    testWidgets('sits between Streak & Ziel and Einstellungen', (tester) async {
      await pump(tester);

      expect(find.text('Mit Berater:in teilen'), findsOneWidget);
      expect(
        find.text('Tagebuch freigeben, z. B. für Diätolog:in oder Ärzt:in'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.person_add_alt_1_outlined), findsOneWidget);
      final streak = tester.getTopLeft(find.byKey(MeScreen.streakKey)).dy;
      final share = tester.getTopLeft(find.byKey(MeScreen.shareKey)).dy;
      final settings = tester.getTopLeft(find.byKey(MeScreen.settingsKey)).dy;
      expect(streak, lessThan(share));
      expect(share, lessThan(settings));
    });

    testWidgets('„Neu" until the row was tapped once', (tester) async {
      await pump(tester);
      expect(find.text('Neu'), findsOneWidget);

      await tapRow(tester, MeScreen.shareKey);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Neu'), findsNothing);

      // Remembered on the device: a fresh screen has no badge either.
      await pump(tester);
      expect(find.text('Neu'), findsNothing);
    });

    testWidgets('no shares: opens the create screen', (tester) async {
      await pump(tester);
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares/new'), findsOneWidget);
      // The list lies beneath the create screen.
      expect(find.text('page:/shares', skipOffstage: false), findsOneWidget);
    });

    testWidgets('with shares: opens the list', (tester) async {
      shareService.shares = [testShare()];
      await pump(tester);
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares'), findsOneWidget);
    });

    testWidgets('Plus locked, no shares: the list alone (connecting is '
        'free), no paywall, no create screen', (tester) async {
      await pump(tester, extra: plusLockedOverrides);
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares'), findsOneWidget);
      expect(find.text('page:/plus', skipOffstage: false), findsNothing);
      expect(find.text('page:/shares/new', skipOffstage: false), findsNothing);
    });

    testWidgets('Plus locked, with shares: opens the list', (tester) async {
      shareService.shares = [testShare()];
      await pump(tester, extra: plusLockedOverrides);
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares'), findsOneWidget);
      expect(find.text('page:/plus', skipOffstage: false), findsNothing);
    });

    testWidgets('a double tap opens the list once', (tester) async {
      shareService.shares = [testShare()];
      await pump(tester);
      await tester.ensureVisible(find.byKey(MeScreen.shareKey));
      await tester.tap(find.byKey(MeScreen.shareKey));
      await tester.tap(find.byKey(MeScreen.shareKey));
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('page:/shares'), findsNothing);
      expect(find.byKey(MeScreen.shareKey), findsOneWidget);
    });

    testWidgets('after leaving the list by go, the row opens it again', (
      tester,
    ) async {
      shareService.shares = [testShare()];
      await pump(tester);
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares'), findsOneWidget);
      // A deep link or a tab switch replaces the stack: the push never
      // completes.
      router.go(RoutePaths.me);
      await tester.pumpAndSettle();
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares'), findsOneWidget);
    });

    testWidgets('failed list: opens the create screen', (tester) async {
      shareService.failList = true;
      await pump(tester);
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares/new'), findsOneWidget);
      expect(find.text('page:/shares', skipOffstage: false), findsOneWidget);
    });

    testWidgets('while the list loads: shown and tappable', (tester) async {
      shareService = _NeverLoads();
      await pump(tester);
      expect(find.byKey(MeScreen.shareKey), findsOneWidget);
      await tapRow(tester, MeScreen.shareKey);
      expect(find.text('page:/shares/new'), findsOneWidget);
      expect(find.text('page:/shares', skipOffstage: false), findsOneWidget);
    });
  });

  testWidgets('rows: no goal yet, a 1-day streak', (tester) async {
    await pump(tester, status: () => _status(streak: 1, goal: null));

    expect(find.text('🔥 1 Tag · Noch kein Ziel'), findsOneWidget);
  });

  testWidgets('rows: no goal yet', (tester) async {
    await pump(tester, status: () => _status(goal: null));

    expect(find.text('🔥 3 Tage · Noch kein Ziel'), findsOneWidget);
  });

  testWidgets('while the Buddy loads: „Buddy", no streak', (tester) async {
    await pump(tester, status: () => Completer<BuddyStatus?>().future);

    expect(find.byType(AnimatedBuddy), findsOneWidget);
    expect(find.text('Buddy'), findsOneWidget);
    expect(find.byKey(MeScreen.streakKey), findsNothing);
    // „Dein Verlauf" does not need a Buddy status.
    expect(find.byKey(MeScreen.progressKey), findsOneWidget);
    expect(find.byKey(MeScreen.settingsKey), findsOneWidget);
    expect(find.byKey(MeScreen.feedbackKey), findsOneWidget);
  });

  testWidgets('Einstellungen pushes /settings', (tester) async {
    await pump(tester);

    await tapRow(tester, MeScreen.settingsKey);

    expect(find.text('page:${RoutePaths.settings}'), findsOneWidget);
    expect(router.canPop(), isTrue);
  });

  testWidgets('„Dein Verlauf" after „Streak & Ziel" pushes /progress', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Dein Verlauf'), findsOneWidget);
    expect(find.text('Wie es dir über die Wochen geht'), findsOneWidget);
    double top(Key key) => tester.getTopLeft(find.byKey(key)).dy;
    expect(top(MeScreen.progressKey), greaterThan(top(MeScreen.streakKey)));
    expect(top(MeScreen.progressKey), lessThan(top(MeScreen.settingsKey)));

    await tapRow(tester, MeScreen.progressKey);

    expect(find.text('page:${RoutePaths.progress}'), findsOneWidget);
    expect(router.canPop(), isTrue);
  });

  testWidgets('Streak & Ziel opens „Dein Streak"', (tester) async {
    final buddy = await pump(tester);

    await tapRow(tester, MeScreen.streakKey);

    expect(find.text('Dein Streak'), findsOneWidget);
    expect(find.text('Ziel: 14 Tage'), findsOneWidget);
    expect(buddy.goals, isEmpty);
  });

  testWidgets('while a chosen goal saves, „Dein Streak" does not open '
      'again', (tester) async {
    final buddy = await pump(tester);
    final save = Completer<void>();
    buddy.goalSave = save.future;

    await tapRow(tester, MeScreen.streakKey);
    await tester.ensureVisible(find.byKey(StreakSheet.changeGoalKey));
    await tester.tap(find.byKey(StreakSheet.changeGoalKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 Tage'));
    await tester.pump();
    await tester.tap(find.byKey(StreakGoalChooser.confirmKey));
    await tester.pumpAndSettle();
    expect(find.byType(StreakSheet), findsNothing);

    await tapRow(tester, MeScreen.streakKey);
    expect(find.byType(StreakSheet), findsNothing);

    save.complete();
    await tester.pumpAndSettle();
    await tapRow(tester, MeScreen.streakKey);
    expect(find.byType(StreakSheet), findsOneWidget);
    expect(buddy.goals, [30]);
  });

  testWidgets('Tutorial wiederholen requests a replay and goes Home', (
    tester,
  ) async {
    await pump(tester);
    expect(container.read(tutorialProvider), isFalse);

    await tapRow(tester, MeScreen.tutorialKey);

    expect(container.read(tutorialProvider), isTrue);
    expect(find.text('page:${RoutePaths.dashboard}'), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('„Was Buddy über mich weiß“ shows only while the chat is on', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(MeScreen.memoryKey), findsNothing);
  });

  testWidgets('„Was Buddy über mich weiß“ opens the memory page', (
    tester,
  ) async {
    await pump(
      tester,
      extra: [buddyChatEnabledProvider.overrideWithValue(true)],
    );

    await tapRow(tester, MeScreen.memoryKey);

    expect(find.text('page:${RoutePaths.buddyMemory}'), findsOneWidget);
  });

  testWidgets('Feedback geben opens the in-app form', (tester) async {
    await pump(tester);

    await tapRow(tester, MeScreen.feedbackKey);

    expect(find.text('page:${RoutePaths.feedback}'), findsOneWidget);
    expect(router.canPop(), isTrue);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a double tap on „Feedback geben" opens one form', (
    tester,
  ) async {
    await pump(tester);
    await tester.ensureVisible(find.byKey(MeScreen.feedbackKey));
    await tester.tap(find.byKey(MeScreen.feedbackKey));
    await tester.tap(find.byKey(MeScreen.feedbackKey));
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.feedback}'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('page:${RoutePaths.feedback}'), findsNothing);
    expect(find.byKey(MeScreen.feedbackKey), findsOneWidget);
  });

  group('Freund:innen einladen', () {
    testWidgets('two quick taps start one share request', (tester) async {
      final hold = Completer<void>();
      var calls = 0;
      await pump(
        tester,
        extra: [
          shareLauncherProvider.overrideWithValue((text, origin) {
            calls++;
            return hold.future;
          }),
        ],
      );
      await tester.ensureVisible(find.byKey(MeScreen.inviteKey));
      await tester.tap(find.byKey(MeScreen.inviteKey));
      await tester.pump();
      await tester.tap(find.byKey(MeScreen.inviteKey));
      await tester.pump();
      expect(calls, 1);

      hold.complete();
      await tester.pumpAndSettle();
      await tapRow(tester, MeScreen.inviteKey);
      expect(calls, 2);
    });

    testWidgets('is the last row of „Teilen", below „Mit Berater:in teilen"', (
      tester,
    ) async {
      await pump(tester, size: const Size(393, 3000));

      expect(find.text('Freund:innen einladen'), findsOneWidget);
      expect(find.text('Erzähl anderen von Belly Buddy'), findsOneWidget);
      final invite = tester.getRect(find.byKey(MeScreen.inviteKey));
      final share = tester.getRect(find.byKey(MeScreen.shareKey));
      expect(invite.top, greaterThan(share.bottom));
      expect(invite.top - share.bottom, lessThan(AppConstants.spacingLg));
    });

    testWidgets('a tap shares the invite text once, anchored at the row', (
      tester,
    ) async {
      final calls = <(String, Rect)>[];
      await pump(
        tester,
        extra: [
          shareLauncherProvider.overrideWithValue((text, origin) async {
            calls.add((text, origin));
          }),
        ],
      );

      await tapRow(tester, MeScreen.inviteKey);

      expect(calls, hasLength(1));
      expect(calls.single.$1, AppConstants.inviteShareText);
      final origin = calls.single.$2;
      expect(origin, isNot(Rect.zero));
      expect(origin, tester.getRect(find.byKey(MeScreen.inviteKey)));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a failing launcher says so and the screen stays usable', (
      tester,
    ) async {
      await pump(
        tester,
        extra: [
          shareLauncherProvider.overrideWithValue(
            (text, origin) async => throw StateError('no share sheet'),
          ),
        ],
      );

      await tapRow(tester, MeScreen.inviteKey);

      expect(
        find.text('Teilen hat nicht geklappt. Versuch es bitte nochmal.'),
        findsOneWidget,
      );
      await tapRow(tester, MeScreen.feedbackKey);
      expect(find.text('page:${RoutePaths.feedback}'), findsOneWidget);
    });
  });

  group('Belly Buddy bewerten', () {
    testWidgets('the row sits directly above „Feedback geben" with its title '
        'and subtitle', (tester) async {
      await pump(tester);

      expect(find.text('Belly Buddy bewerten'), findsOneWidget);
      expect(find.text('Sag anderen, wie dir die App gefällt'), findsOneWidget);
      final rate = tester.getRect(find.byKey(MeScreen.rateKey));
      final feedback = tester.getRect(find.byKey(MeScreen.feedbackKey));
      final tutorial = tester.getRect(find.byKey(MeScreen.tutorialKey));
      expect(rate.top, greaterThan(tutorial.bottom));
      expect(rate.bottom, lessThan(feedback.top));
      expect(feedback.top - rate.bottom, lessThan(AppConstants.spacingLg));
    });

    testWidgets('two quick taps open the store listing once', (tester) async {
      final launcher = FakeRatingLauncher()..listingHold = Completer();
      await pump(
        tester,
        extra: [
          ratingLauncherProvider.overrideWithValue(launcher),
          appVersionServiceProvider.overrideWithValue(FakeAppVersionService()),
        ],
      );
      await tester.ensureVisible(find.byKey(MeScreen.rateKey));
      await tester.tap(find.byKey(MeScreen.rateKey));
      await tester.pump();
      await tester.tap(find.byKey(MeScreen.rateKey));
      await tester.pump();
      launcher.listingHold!.complete();
      await tester.pumpAndSettle();

      expect(launcher.listings, 1);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('tap opens the store listing through the launcher', (
      tester,
    ) async {
      final launcher = FakeRatingLauncher();
      final version = FakeAppVersionService();
      await pump(
        tester,
        extra: [
          ratingLauncherProvider.overrideWithValue(launcher),
          appVersionServiceProvider.overrideWithValue(version),
        ],
      );

      await tapRow(tester, MeScreen.rateKey);

      expect(launcher.listings, 1);
      expect(version.opened, 0);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('listing fails: the store page opens through '
        'AppVersionService', (tester) async {
      final launcher = FakeRatingLauncher(listingThrows: true);
      final version = FakeAppVersionService();
      await pump(
        tester,
        extra: [
          ratingLauncherProvider.overrideWithValue(launcher),
          appVersionServiceProvider.overrideWithValue(version),
        ],
      );

      await tapRow(tester, MeScreen.rateKey);

      expect(launcher.listings, 1);
      expect(version.opened, 1);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('both fail: „Der Store konnte nicht geöffnet werden." is '
        'shown', (tester) async {
      await pump(
        tester,
        extra: [
          ratingLauncherProvider.overrideWithValue(
            FakeRatingLauncher(listingThrows: true),
          ),
          appVersionServiceProvider.overrideWithValue(
            FakeAppVersionService(openStoreThrows: true),
          ),
        ],
      );

      await tapRow(tester, MeScreen.rateKey);

      expect(
        find.text('Der Store konnte nicht geöffnet werden.'),
        findsOneWidget,
      );
    });

    testWidgets('listing fails and the store page does not launch (false): '
        'the message is shown', (tester) async {
      await pump(
        tester,
        extra: [
          ratingLauncherProvider.overrideWithValue(
            FakeRatingLauncher(listingThrows: true),
          ),
          appVersionServiceProvider.overrideWithValue(
            FakeAppVersionService(openStoreResult: false),
          ),
        ],
      );

      await tapRow(tester, MeScreen.rateKey);

      expect(
        find.text('Der Store konnte nicht geöffnet werden.'),
        findsOneWidget,
      );
    });

    testWidgets('tapping does not record a rating request', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(
        tester,
        extra: [
          ratingLauncherProvider.overrideWithValue(FakeRatingLauncher()),
          appVersionServiceProvider.overrideWithValue(FakeAppVersionService()),
        ],
      );

      await tapRow(tester, MeScreen.rateKey);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((k) => k.startsWith('rating_asked_')),
        isEmpty,
      );
    });
  });

  testWidgets('text scale 1.3 on a small phone: no overflow', (tester) async {
    await pump(
      tester,
      status: () => _status(name: 'Wolfgang-Amadeus Bub'),
      size: const Size(375, 667),
      textScale: 1.3,
    );

    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Version 1.2.3'), findsOneWidget);
  });

  group('„Erinnerungen sind aus"', () {
    late FakeNotificationRepository os;

    setUp(() {
      os = FakeNotificationRepository();
      SharedPreferences.setMockInitialValues({});
    });

    /// Ich with [profile] loaded and the OS as [os] reports it.
    Future<void> pumpWith(WidgetTester tester, UserProfile profile) => pump(
      tester,
      extra: [
        notificationRepositoryProvider.overrideWithValue(os),
        profileRepositoryProvider.overrideWithValue(
          FakeProfileRepository()..seedProfile(profile),
        ),
        profileProviderSeededWith(profile),
      ],
    );

    Finder row() => find.byKey(MeScreen.remindersKey);

    for (final (name, off) in [
      ('every type', (UserProfile p) => p.withEveryTypeOff()),
      (
        "every type but the dietitian's (R-T5-25)",
        (UserProfile p) =>
            p.withEveryTypeOff().copyWith(dietitianTipPush: true),
      ),
      (
        'the master',
        (UserProfile p) => p.copyWith(notificationsEnabled: false),
      ),
    ]) {
      testWidgets('$name off in the app: „Einschalten" opens the notification '
          'centre, the OS is not asked', (tester) async {
        os.permission = NotificationPermission.notDetermined;
        await pumpWith(tester, off(testUserProfile().enableAll()));

        expect(row(), findsOneWidget);
        await tapRow(tester, MeScreen.remindersKey);

        expect(
          find.text('page:${RoutePaths.settingsNotifications}'),
          findsOneWidget,
        );
        expect(os.requests, 0);
        expect(os.settingsOpened, 0);
      });
    }

    testWidgets('on in the app, the OS not asked yet: „Einschalten" asks the '
        'OS and the row goes once they are allowed', (tester) async {
      os.permission = NotificationPermission.notDetermined;
      await pumpWith(tester, testUserProfile().enableAll());

      expect(row(), findsOneWidget);
      expect(
        find.descendant(
          of: row(),
          matching: find.text('Erinnerungen sind aus'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row(), matching: find.text('Einschalten')),
        findsOneWidget,
      );

      await tapRow(tester, MeScreen.remindersKey);
      expect(os.requests, 1);
      expect(container.read(profileProvider).value!.anyNotificationOn, isTrue);
      expect(row(), findsNothing);
    });

    testWidgets('shows while the OS doesn\'t allow them; denied for good, '
        '„Einschalten" opens the system settings', (tester) async {
      os.permission = NotificationPermission.denied;
      await pumpWith(tester, testUserProfile().enableAll());

      expect(row(), findsOneWidget);
      await tapRow(tester, MeScreen.remindersKey);
      expect(os.settingsOpened, 1);
      expect(os.requests, 0);
    });

    testWidgets('hidden while they are on', (tester) async {
      await pumpWith(tester, testUserProfile().enableAll());
      expect(row(), findsNothing);
      expect(find.text('Erinnerungen sind aus'), findsNothing);
    });

    testWidgets('hidden while no profile is loaded', (tester) async {
      await pump(tester);
      expect(row(), findsNothing);
    });
  });
}

class _NeverLoads extends FakeShareService {
  @override
  Future<List<DataShare>> list() => Completer<List<DataShare>>().future;
}
