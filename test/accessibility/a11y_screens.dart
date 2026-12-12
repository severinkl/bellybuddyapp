// ignore_for_file: invalid_use_of_internal_member
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/models/chat/buddy_memory.dart';
import 'package:belly_buddy/models/chat/chat_card.dart';
import 'package:belly_buddy/models/chat/chat_message.dart';
import 'package:belly_buddy/models/chat/chat_quota.dart';
import 'package:belly_buddy/models/feedback.dart';
import 'package:belly_buddy/models/insight_rules.dart';
import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/chat_menu.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/message_actions_sheet.dart';
import 'package:belly_buddy/screens/buddy_chat/widgets/report_sheet.dart';
import 'package:belly_buddy/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart';
import 'package:belly_buddy/providers/buddy_chat_provider.dart';
import 'package:belly_buddy/providers/chat_card_actions.dart';
import 'package:belly_buddy/providers/dictation_provider.dart';
import 'package:belly_buddy/services/buddy_chat_service.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/drink_tracker_provider.dart';
import 'package:belly_buddy/providers/meal_draft_provider.dart';
import 'package:belly_buddy/widgets/common/note_field.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/services/buddy/streak_celebration.dart';
import 'package:belly_buddy/services/meals/recent_meals.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/providers/feedback_context_provider.dart';
import 'package:belly_buddy/providers/plus_provider.dart';
import 'package:belly_buddy/providers/relief_provider.dart';
import 'package:belly_buddy/providers/upgrade_gate_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/settings/widgets/quiet_hours_sheet.dart';
import 'package:belly_buddy/screens/settings/widgets/settings_notifications_screen.dart';
import 'package:belly_buddy/screens/shares/widgets/practice_code_scanner.dart';
import 'package:belly_buddy/services/purchases/purchases_gateway.dart';
import 'package:belly_buddy/services/relief/screen_awake.dart';
import 'package:belly_buddy/services/share_service.dart';
import 'package:belly_buddy/widgets/common/bb_bottom_nav.dart';
import 'package:belly_buddy/widgets/log_sheet/log_sheet.dart';

import '../helpers/app_host.dart';
import '../helpers/buddy_chat_fakes.dart';
import '../helpers/dictation_fakes.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/outbox_fakes.dart';
import '../helpers/purchases_fakes.dart';
import '../helpers/riverpod_helpers.dart';
import '../helpers/share_fakes.dart';
import '../helpers/reduce_motion.dart';

/// The checks the guardrail runs on every screen.
enum A11yCheck {
  androidTapTarget,
  iosTapTarget,
  labeledTapTarget,
  textContrast,
  textScale200,
}

/// The overrides a screen starts from, built fresh for every test.
typedef A11yOverrides = List<Override> Function();

List<Override> _noSeed() => const [];

/// A main screen of the app as the guardrail tests open it: signed in
/// through [base] (by default [baseOverrides]), plus [seed], and routed to
/// [path].
///
/// [base] and [seed] are functions so the list stays `const` and every test
/// gets fresh fakes. [base] exists because Riverpod refuses a provider
/// overridden twice: a screen that needs other repositories than
/// [baseOverrides]' defaults (entries, a profile, the auth state) builds
/// them through [baseOverrides]' parameters there, and [seed] adds the
/// providers [baseOverrides] doesn't touch.
///
/// [pending] lists the checks the screen doesn't pass yet, each with the
/// task that clears it (XA4–XA10). A pending check is removed only together
/// with its fix.
class A11yScreen {
  const A11yScreen(
    this.name,
    this.path, {
    this.base = baseOverrides,
    this.seed = _noSeed,
    this.pending = const {},
    this.reducedMotion = false,
    this.afterOpen,
    this.cue = false,
    this.open,
    this.extra,
  });

  /// German screen name, e.g. 'Tagebuch'.
  final String name;

  /// A [RoutePaths] value with its ids filled in.
  final String path;

  final A11yOverrides base;

  /// Added after [base].
  final A11yOverrides seed;

  /// Check → owning task id, e.g. `{A11yCheck.textContrast: 'XA5'}`.
  final Map<A11yCheck, String> pending;

  /// Opens the screen with reduced motion on, for a screen that animates
  /// for ever and whose resting look is the one reduced motion shows (so
  /// the checks don't read whatever frame the endless animation is at).
  /// Never use it to hide an animated state that fails a check: it only
  /// reads a resting look; a failing frame stays a recorded concern.
  final bool reducedMotion;

  /// Runs once the screen is open, before the checks: puts it in a state
  /// the checks should also see (a row opened, a drink chosen).
  final Future<void> Function(WidgetTester tester, ProviderContainer container)?
  afterOpen;

  /// Waits [a11yCueWait] after the screen settled: the Buddy's cue (its
  /// wave, then its sheet) plays on timers, not frames.
  final bool cue;

  /// Run once the screen settled, e.g. to open a sheet the checks then
  /// read.
  final Future<void> Function(WidgetTester tester)? open;

  /// Builds the route's `extra` (a page that needs one, e.g. the streak
  /// celebration's `StreakCelebration`).
  final Object? Function()? extra;
}

/// How long [A11yScreen.cue] waits.
const a11yCueWait = Duration(seconds: 5);

/// The app's clock in the harness: Friday, 27 Nov 2026, 12:40.
final a11yNow = DateTime(2026, 11, 27, 12, 40);

DateTime _today(int hour) =>
    DateTime(a11yNow.year, a11yNow.month, a11yNow.day, hour);

// -- Seeds ------------------------------------------------------------------

/// Day 5 of a streak, Monday to Thursday already counted.
/// A 12-day streak lost, the record 15 days.
StreakLoss _streakLoss() => const StreakLoss(run: 12, record: 15);

StreakCelebration _celebration() => StreakCelebration(
  day: 5,
  today: DateTime(a11yNow.year, a11yNow.month, a11yNow.day),
  weekBefore: {
    for (var d = 1; d <= 4; d++)
      DateTime(a11yNow.year, a11yNow.month, a11yNow.day - d),
  },
);

/// Offline: a Klo entry waiting in the outbox and a kept meal draft.
List<Override> _offlineSeed() => [
  pendingOutboxProvider.overrideWith(
    () => FakePendingOutbox([
      OutboxItem(
        id: 't-pending',
        type: DiaryEntryType.toilet,
        op: OutboxOp.upsert,
        row: testToiletEntry(id: 't-pending', trackedAt: _today(11)).toJson(),
        queuedAt: a11yNow.toUtc(),
      ),
    ]),
  ),
  mealDraftStoreProvider.overrideWith(
    (ref) async => FakeMealDraftStore(
      MealTrackerState(
        title: 'Frühstück',
        ingredients: const ['Hafer'],
        trackedAt: _today(8),
      ),
    ),
  ),
];

List<Override> _signedOut() =>
    baseOverrides(auth: FakeAuthRepository(signedIn: false));

/// Signed in, the account's empty row only: the wizard resumes.
List<Override> _unregisteredBase() => baseOverrides(
  profiles: FakeProfileRepository()..simulateTriggerRow(),
  buddies: FakeBuddyRepository(),
);

/// One meal, drink, Bauchgefühl, Klo entry and note today.
List<Override> _diaryBase() => baseOverrides(
  entries: FakeEntryRepository()
    ..seedResult(
      testEntryQueryResult(
        meals: [testMealEntry(trackedAt: _today(8))],
        drinks: [testDrinkEntry(trackedAt: _today(9))],
        gutFeelings: [testGutFeelingEntry(trackedAt: _today(10))],
        toiletEntries: [testToiletEntry(trackedAt: _today(11))],
        notes: [testNoteEntry(trackedAt: _today(12))],
      ),
    ),
);

/// The first run: the opt-in never answered nor offered on this device
/// (the harness's prefs say it was), so the Buddy offers it.
List<Override> _optInFirstRun() {
  SharedPreferences.setMockInitialValues({});
  return const [];
}

/// A reinstall: the user wants notifications and answered the opt-in, the
/// OS was never asked here and there are entries on 3 days, so the Buddy
/// asks on this device.
List<Override> _deviceOptInBase() {
  SharedPreferences.setMockInitialValues({});
  return baseOverrides(
    profiles: FakeProfileRepository()
      ..seedProfile(
        testUserProfile().enableAll().copyWith(
          notificationOptInAt: DateTime.utc(2026, 11, 1),
        ),
      ),
    notifications: FakeNotificationRepository()
      ..permission = NotificationPermission.notDetermined,
    entries: FakeEntryRepository()
      ..insightSource = insightSourceFor(
        activeDays: 3,
        gutFeelings: 1,
        now: a11yNow,
      ),
  );
}

List<Override> _patternsLockedBase() => baseOverrides(
  entries: FakeEntryRepository()
    ..insightSource = insightSourceFor(
      activeDays: 3,
      gutFeelings: 1,
      now: a11yNow,
    ),
);

StatItem _stat(String kind, String key, String name, StatLevel level) =>
    StatItem(
      kind: kind,
      key: key,
      name: name,
      level: level,
      exposed: 12,
      exposedHard: 7,
      unexposed: 30,
      unexposedHard: 3,
      nestedIn: kind == 'ingredient' && level == StatLevel.strong
          ? 'fructans'
          : null,
    );

/// The Muster page from journey day 14 without Plus (variant B).
List<Override> _patternsTasteBase() => [
  ..._patternsUnlockedBase(),
  ...patternsLockedOverrides,
];

/// „Genauer hingeschaut" with every level and heading.
List<Override> _patternsUnlockedBase() => baseOverrides(
  entries: FakeEntryRepository()
    ..insightSource = insightSourceFor(
      activeDays: InsightRules.daysNeeded,
      gutFeelings: InsightRules.gutFeelingsNeeded,
      now: a11yNow,
    ),
  patternStats: FakePatternStatsService(
    stats: PatternStats(
      windowDays: 90,
      ratedDays: 42,
      hardDays: 10,
      ready: true,
      groups: [_stat('group', 'fructans', 'Fruktane', StatLevel.noticed)],
      ingredients: [
        _stat('ingredient', 'zwiebel', 'Zwiebel', StatLevel.strong),
        _stat('ingredient', 'kaffee', 'Kaffee', StatLevel.unsure),
      ],
      calm: [_stat('ingredient', 'reis', 'Reis', StatLevel.calm)],
    ),
  ),
);

PatternStats _testStats({ToleranceTestView? test, TestSubject? proposal}) =>
    PatternStats(
      windowDays: 90,
      ratedDays: 42,
      hardDays: 10,
      ready: true,
      groups: [_stat('group', 'fructans', 'Fruktane', StatLevel.noticed)],
      ingredients: [
        const StatItem(
          kind: 'ingredient',
          key: 'zwiebel',
          name: 'Zwiebel',
          level: StatLevel.strong,
          exposed: 12,
          exposedHard: 7,
          unexposed: 30,
          unexposedHard: 3,
          groups: ['fructans'],
          nestedIn: 'fructans',
        ),
      ],
      test: test,
      proposal: proposal,
    );

/// A running Verträglichkeits-Test on its third day: a good day, a day not
/// kept, a day without entry, five to come.
List<Override> _toleranceTestRunning({
  FakeNotificationRepository? notifications,
}) => baseOverrides(
  notifications: notifications,
  patternStats: FakePatternStatsService(
    stats: _testStats(
      test: ToleranceTestView(
        id: 't1',
        subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
        origin: 'proposed',
        status: 'active',
        phase: TestPhase.leaveOut,
        startsOn: DateTime(2026, 11, 25),
        leaveOutDays: 5,
        reintroDays: 3,
        dayIndex: 3,
        days: [
          for (final (i, c, exposed) in [
            (0, DayClass.good, false),
            (1, DayClass.hard, true),
            (2, DayClass.none, false),
          ])
            TestDayView(
              day: DateTime(2026, 11, 25 + i),
              phase: TestPhase.leaveOut,
              dayClass: c,
              exposed: exposed,
            ),
        ],
      ),
    ),
  ),
);

/// A finished test (completed, „deutlich schlechter") with a day not kept.
List<Override> _toleranceTestResult() => baseOverrides(
  patternStats: FakePatternStatsService(
    stats: _testStats(
      test: ToleranceTestView(
        id: 't1',
        subject: const TestSubject('ingredient', 'zwiebel', 'Zwiebel'),
        origin: 'proposed',
        status: 'completed',
        phase: TestPhase.done,
        startsOn: DateTime(2026, 11, 17),
        leaveOutDays: 5,
        reintroDays: 3,
        dayIndex: 9,
        days: [
          for (var i = 0; i < 8; i++)
            TestDayView(
              day: DateTime(2026, 11, 17 + i),
              phase: i < 5 ? TestPhase.leaveOut : TestPhase.reintro,
              dayClass: i < 5 ? DayClass.good : DayClass.hard,
              exposed: i == 1 || i >= 5,
            ),
        ],
        result: const TestResult(
          goodWithout: 4,
          countedWithout: 4,
          goodWith: 0,
          countedWith: 3,
          outcome: TestOutcome.worse,
          notKept: 1,
        ),
      ),
    ),
  ),
);

/// The proposal's intro (a group, so the foods line shows).
List<Override> _toleranceTestProposal() => baseOverrides(
  patternStats: FakePatternStatsService(
    stats: _testStats(
      proposal: const TestSubject('group', 'fructans', 'Fruktane'),
    ),
  ),
);

/// No test, no proposal: the six groups.
List<Override> _toleranceTestPicker() =>
    baseOverrides(patternStats: FakePatternStatsService(stats: _testStats()));

/// One own recipe, `rec-1` (the collection's `recipe-1` is
/// [FakeRecipeRepository]'s default).
List<Override> _ownRecipeBase() => baseOverrides(
  userRecipes: FakeUserRecipeRepository(
    seed: [testUserRecipe(userId: testUserId)],
  ),
);

/// The gender as the app stores it („männlich"; the fixture's `male` is
/// no option of the profile's dropdown).
List<Override> _profileBase() => baseOverrides(
  profiles: FakeProfileRepository()
    ..seedProfile(testUserProfile(gender: 'männlich')),
);

List<Override> _consentBase() => baseOverrides(
  profiles: FakeProfileRepository()
    ..seedProfile(testUserProfile(hasHealthConsent: false)),
);

/// A Buddy whose onboarding isn't done, so the gate opens it.
List<Override> _onboardingBase() => baseOverrides(
  buddies: FakeBuddyRepository()
    ..store[testUserId] = const BuddyState(userId: testUserId),
);

List<Override> _upgradeBase() =>
    baseOverrides(decision: UpgradeDecision.hardGate);

List<Override> _oneShare() => [
  shareServiceProvider.overrideWithValue(FakeShareService([testShare()])),
];

/// One link share and one dietitian connection (`d1`).
List<Override> _dietitianShare() => [
  shareServiceProvider.overrideWithValue(
    FakeShareService([testShare(), testDietitianShare()]),
  ),
];

/// This device never asked for notifications; a dietitian connection, so
/// „Tipps von deiner Berater:in" shows.
List<Override> _notificationsOffOnDevice() => baseOverrides(
  notifications: FakeNotificationRepository()
    ..permission = NotificationPermission.notDetermined,
);

/// A running test on a device without notification permission: the line
/// „Erinnerungen für deinen Test sind auf diesem Handy aus.".
List<Override> _toleranceTestNotificationsOff() => _toleranceTestRunning(
  notifications: FakeNotificationRepository()
    ..permission = NotificationPermission.notDetermined,
);

/// Opens the „Ruhezeiten" sheet from its row.
Future<void> _openQuietHours(WidgetTester tester) async {
  final row = find.byKey(SettingsNotificationsScreen.quietHoursKey);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(find.byType(QuietHoursSheet), findsOneWidget);
}

/// Opens „Eintragen" from the bottom bar's centre button: today, so the
/// Bauchgefühl option carries its „Alles gut" chip (a button in a button).
Future<void> _openLogSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(BbBottomNav.centerButtonKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.byType(LogSheet), findsOneWidget);
  expect(find.byKey(LogSheet.allGoodChipKey), findsOneWidget);
}

/// The connect screen; its camera scan finds nothing.
List<Override> _connect() => [
  ..._oneShare(),
  practiceCodeScanProvider.overrideWithValue((_) async => null),
];

/// „Ruhe für den Bauch" on, the screen kept awake by a fake.
List<Override> _reliefOn() => [
  reliefEnabledProvider.overrideWithValue(true),
  screenAwakeProvider.overrideWithValue(const _NoScreenAwake()),
];

/// The Plus switch on, the store answering „no Plus yet".
List<Override> _plusOn() => [
  paywallEnabledProvider.overrideWithValue(true),
  purchasesGatewayProvider.overrideWithValue(FakePurchasesGateway()),
];

/// The Buddy chat switched on, showing [state] (no service called).
List<Override> _chatSeed(BuddyChatState state) => [
  buddyChatEnabledProvider.overrideWithValue(true),
  buddyChatProvider.overrideWith(() => FakeBuddyChatNotifier(state)),
];

/// Only the chat switch on (the entry points on Home and in „Eintragen").
List<Override> _chatOn() => [buddyChatEnabledProvider.overrideWithValue(true)];

/// The memory page with three facts, or none.
List<Override> _memorySeed([bool empty = false]) => [
  buddyChatEnabledProvider.overrideWithValue(true),
  buddyChatServiceProvider.overrideWithValue(
    FakeBuddyMemoryService(
      empty
          ? const []
          : [
              testMemory('m1', 'Mag keinen Knoblauch'),
              testMemory('m2', 'Trinkt morgens Kaffee'),
              testMemory('m3', 'Isst abends meist spät'),
            ],
    ),
  ),
  buddyChatProvider.overrideWith(
    () => FakeBuddyChatNotifier(const BuddyChatState()),
  ),
];
List<Override> _memoryEmptySeed() => _memorySeed(true);

/// A reply with three reminder cards: proposed, saved and one whose time
/// had passed (dismissed).
List<Override> _chatReminderSeed() {
  Map<String, dynamic> at(int hours, String text) => {
    'remind_at': a11yNow.add(Duration(hours: hours)).toUtc().toIso8601String(),
    'text': text,
  };
  return [
    ..._chatSeed(
      BuddyChatState(
        messages: [
          testChatMessage(
            'b1',
            text: 'Soll ich dich daran erinnern?',
            cards: [
              testChatCard(
                'c1',
                ChatCardKind.reminder,
                at(20, 'Wasser trinken'),
              ),
              testChatCard(
                'c2',
                ChatCardKind.reminder,
                at(3, 'Fencheltee kochen'),
                state: ChatCardState.saved,
              ),
              testChatCard(
                'c3',
                ChatCardKind.reminder,
                at(-1, 'Bauchgefühl eintragen'),
                state: ChatCardState.dismissed,
              ),
            ],
          ),
        ],
      ),
    ),
    buddyChatServiceProvider.overrideWithValue(FakeBuddyChatService()),
  ];
}

/// The reminders page with three open reminders, or none.
List<Override> _remindersSeed([bool empty = false]) => [
  buddyChatEnabledProvider.overrideWithValue(true),
  buddyChatServiceProvider.overrideWithValue(
    FakeBuddyChatService()
      ..reminderList.addAll(
        empty
            ? const []
            : [
                testReminder(
                  'r1',
                  'Wasser trinken',
                  a11yNow.add(const Duration(hours: 3)).toUtc(),
                ),
                testReminder(
                  'r2',
                  'Fencheltee kochen',
                  a11yNow.add(const Duration(hours: 20)).toUtc(),
                ),
                testReminder(
                  'r3',
                  'Schau, ob das Ziehen im Bauch nach dem Frühstück besser '
                      'geworden ist, und erzähl mir davon',
                  a11yNow.add(const Duration(days: 3)).toUtc(),
                ),
              ],
      ),
  ),
  buddyChatProvider.overrideWith(
    () => FakeBuddyChatNotifier(const BuddyChatState()),
  ),
];
List<Override> _remindersEmptySeed() => _remindersSeed(true);

/// The chat with the memory and report routes behind it.
List<Override> _chatMenuSeed() => [
  ..._chatSeed(
    BuddyChatState(
      messages: [
        testChatMessage(
          'u1',
          role: ChatRole.user,
          text: 'Ich mag keinen Knoblauch.',
        ),
        testChatMessage('b1', text: 'Gut zu wissen. Das merke ich mir.'),
      ],
    ),
  ),
  buddyChatServiceProvider.overrideWithValue(FakeBuddyMemoryService()),
];

Future<void> _openChatMenu(WidgetTester tester, ProviderContainer _) async {
  await tester.tap(find.byKey(ChatMenu.menuKey));
  await tester.pumpAndSettle();
}

Future<void> _openMessageActions(
  WidgetTester tester,
  ProviderContainer _,
) async {
  await tester.longPress(find.text('Gut zu wissen. Das merke ich mir.'));
  await tester.pumpAndSettle();
}

Future<void> _openReportSheet(WidgetTester tester, ProviderContainer c) async {
  await _openMessageActions(tester, c);
  await tester.tap(find.byKey(MessageActionsCopy.reportKey));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(ReportSheet.commentKey), 'Das war falsch.');
  await tester.pumpAndSettle();
}

List<Override> _meChatSeed() => [
  buddyChatEnabledProvider.overrideWithValue(true),
];

List<Override> _chatOpenerSeed() => _chatSeed(_chatOpener());
List<Override> _chatTalkSeed() => _chatSeed(_chatTalk());

Object _dictationExtra() => const BuddyChatDictation();

/// The chat opened for dictation (the pill's microphone): listening (a recogniser that is there) or
/// the denied line (one whose permission is missing).
List<Override> _chatListeningSeed() => [
  ..._chatOpenerSeed(),
  dictationServiceProvider.overrideWithValue(FakeDictationService()),
];
List<Override> _chatDeniedSeed() => [
  ..._chatOpenerSeed(),
  dictationServiceProvider.overrideWithValue(
    FakeDictationService(isAvailable: false, isPermitted: false),
  ),
];

/// The chat with the quota in [quota]: the taster line, the Plus card or
/// the day-limit line.
List<Override> _chatQuotaSeed(ChatQuota quota) => _chatSeed(
  BuddyChatState(
    quota: quota,
    messages: [
      testChatMessage('b1', text: 'Gut zu wissen. Das merke ich mir.'),
    ],
  ),
);
List<Override> _chatTasterSeed() =>
    _chatQuotaSeed(const ChatQuota(plus: false, tasterLeft: 3, dayLeft: 60));
List<Override> _chatPlusCardSeed() =>
    _chatQuotaSeed(const ChatQuota(plus: false, tasterLeft: 0, dayLeft: 60));
List<Override> _chatDayLimitSeed() =>
    _chatQuotaSeed(const ChatQuota(plus: true, dayLeft: 0));
List<Override> _chatConsentSeed() =>
    _chatSeed(const BuddyChatState(needsConsent: true));
List<Override> _chatPhotoSeed() => _chatSeed(
  BuddyChatState(
    messages: [
      testChatMessage(
        'u1',
        role: ChatRole.user,
        text: 'Mein Teller',
      ).copyWith(hadImage: true),
      testChatMessage(
        'b1',
        text: 'Das sieht nach Porridge aus.',
        cards: [
          testChatCard('c1', ChatCardKind.meal, {
            'title': 'Porridge',
            'ingredients': [
              {'name': 'Haferflocken', 'fodmaps': <String>[]},
            ],
            'tracked_at': '2026-03-25T08:00:00+00:00',
            'has_photo': true,
          }),
        ],
      ),
    ],
  ),
);
List<Override> _chatGroupSeed() => _chatSeed(_chatCards(group: true));
List<Override> _chatCardsSeed() => _chatSeed(_chatCards(group: false));
List<Override> _chatChangeSeed() => [
  ..._chatSeed(_chatChanges()),
  reliefEnabledProvider.overrideWithValue(true),
  buddyChatServiceProvider.overrideWithValue(FakeBuddyChatService()),
];

/// A reply with a change, a delete (of the base fake's entries, so both
/// keep their buttons), a change already applied and a relief link.
BuddyChatState _chatChanges() {
  Map<String, dynamic> toilet(int stoolType) => {
    'stool_type': stoolType,
    'notes': null,
    'tracked_at': '2026-03-25T14:00:00+00:00',
  };
  return BuddyChatState(
    messages: [
      testChatMessage(
        'b1',
        text: 'Ich habe das für dich angepasst.',
        cards: [
          testChatCard('c1', ChatCardKind.change, {
            'entry_kind': 'toilet',
            'entry_id': 'toilet-1',
            'before': toilet(3),
            'after': toilet(4),
          }),
          testChatCard('c2', ChatCardKind.delete, {
            'entry_kind': 'toilet',
            'entry_id': 'toilet-1',
            'before': toilet(3),
          }),
          testChatCard('c3', ChatCardKind.change, {
            'entry_kind': 'toilet',
            'entry_id': 'toilet-1',
            'before': toilet(2),
            'after': toilet(3),
          }, state: ChatCardState.saved),
          testChatCard('c4', ChatCardKind.relief, {
            'exercise_id': 'bauchatmung',
          }),
        ],
      ),
    ],
  );
}

/// A reply with the five entry cards of the contract fixture: as one group,
/// or one by one (a proposed, a saved and a dismissed among them).
BuddyChatState _chatCards({required bool group}) {
  final cards = fixtureEntryCards();
  return BuddyChatState(
    messages: [
      testChatMessage(
        'b1',
        text: 'Danke! Daraus habe ich fünf Einträge gemacht.',
        cards: group
            ? cards
            : [
                for (final (i, c) in cards.indexed)
                  c.copyWith(
                    groupId: c.id,
                    state: switch (i) {
                      1 => ChatCardState.saved,
                      2 => ChatCardState.dismissed,
                      _ => ChatCardState.proposed,
                    },
                    entryId: i == 1 ? 'e1' : null,
                  ),
              ],
      ),
    ],
  );
}

/// An empty chat: the opener with its chips.
BuddyChatState _chatOpener() => BuddyChatState(
  messages: [
    testChatMessage(
      'o1',
      role: ChatRole.opener,
      text:
          'Hallo! Gestern Abend hat dein Bauch gezwickt. Geht es dir heute '
          'besser?',
    ),
  ],
  chips: const ['Tag erzählen', 'Mir geht es nicht gut', 'Kann ich das essen?'],
);

/// A conversation: a reply, a remembered fact and a failed turn.
BuddyChatState _chatTalk() => BuddyChatState(
  messages: [
    testChatMessage(
      'u1',
      role: ChatRole.user,
      text: 'Ich mag keinen Knoblauch.',
    ),
    testChatMessage('b1', text: 'Gut zu wissen. Das merke ich mir.'),
  ],
  hasMore: true,
  remembered: [
    (
      memory: BuddyMemory(
        id: 'm1',
        fact: 'Mag keinen Knoblauch',
        createdAt: DateTime.utc(2026, 11, 27),
      ),
      replyId: null,
    ),
  ],
  failure: BuddyChatCopy.connectionLost,
  unsentText: 'Und Zwiebeln?',
);

class _NoScreenAwake implements ScreenAwake {
  const _NoScreenAwake();

  @override
  Future<void> set(bool on) async {}
}

/// No drink yet and no recent ones: the screen without „Wie zuletzt".
List<Override> _drinkNoHistoryBase() => baseOverrides(
  drinks: FakeDrinkRepository()
    ..recentDrinkIds = []
    ..lastEntry = null,
);

/// An account with an address (so „Antwort erwünscht" shows) and the
/// context read.
List<Override> _feedbackBase() =>
    baseOverrides(auth: FakeAuthRepository(signInEmail: 'mia@example.com'));

List<Override> _feedbackContext() => [
  feedbackContextProvider.overrideWith(
    (_) async => const FeedbackContext(
      appVersion: '1.3.0',
      platform: 'ios',
      osVersion: '18.1',
    ),
  ),
];

List<Override> _mealToEdit() => [
  entriesProviderSeededWith([testMealEntry()]),
];

/// „Zuletzt gegessen" with two meals, one of them usual at this time.
List<Override> _recentMeals() => [
  recentMealsProvider.overrideWith(
    (_) async => const [
      RecentMeal(
        title: 'Haferbrei mit Banane',
        ingredients: ['Haferflocken', 'Banane', 'Hafermilch', 'Zimt'],
        slotCount: 4,
      ),
      RecentMeal(title: 'Reis mit Gemüse', ingredients: ['Reis'], slotCount: 1),
    ],
  ),
];

/// Opens the ingredient field („+ Hinzufügen"): the search with „Fertig".
Future<void> _openIngredientField(
  WidgetTester tester,
  ProviderContainer _,
) async {
  await tester.ensureVisible(find.text('+ Hinzufügen'));
  await tester.tap(find.text('+ Hinzufügen'));
  await tester.pump();
  // Past the delayed scroll to the field (it waits for the keyboard).
  await tester.pump(AppConstants.animSlow);
  await tester.pumpAndSettle();
  expect(find.text('Fertig'), findsOneWidget);
  await Scrollable.ensureVisible(
    tester.element(find.text('Fertig')),
    alignment: 0.5,
  );
  await tester.pumpAndSettle();
}

/// Opens the „Notiz (optional)" row and types a five-line note.
/// The chat's delete card deleted, its „Rückgängig" open (the card's own
/// link; the SnackBar is the Verlauf's, offered by the tap only).
Future<void> _deleteFromChat(
  WidgetTester tester,
  ProviderContainer container,
) async {
  final card = [
    for (final m in container.read(buddyChatProvider).requireValue.messages)
      ...m.cards,
  ].firstWhere((c) => c.id == 'c2');
  await container.read(chatCardActionsProvider).applyDelete(card);
  await tester.pumpAndSettle();
}

Future<void> _openNote(WidgetTester tester, ProviderContainer _) async {
  await tester.ensureVisible(find.text('Notiz (optional)'));
  await tester.tap(find.text('Notiz (optional)'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(NoteField.fieldKey), 'a\nb\nc\nd\ne');
}

/// Types a five-line note into „Wie geht's dir?"'s always-open note field.
Future<void> _typeGutFeelingNote(
  WidgetTester tester,
  ProviderContainer _,
) async {
  await tester.ensureVisible(find.byKey(NoteField.fieldKey));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(NoteField.fieldKey), 'a\nb\nc\nd\ne');
}

/// Opens „Wie geht's dir?"'s „Stimmung (optional)" section and scrolls down
/// to it: the five mood sliders at their preset best value.
Future<void> _scrollToStimmung(WidgetTester tester, ProviderContainer _) async {
  final toggle = find.byKey(GutFeelingTrackerScreen.moodToggleKey);
  await tester.ensureVisible(toggle);
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
  // The row just below the top of the viewport: what is above it is
  // scrolled out whole, not left as a clipped sliver the tap-size checks
  // would read.
  await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.1);
  await tester.pumpAndSettle();
}

/// The drink tracker with a drink and its amount chosen, then the note.
Future<void> _chooseDrinkAndNote(
  WidgetTester tester,
  ProviderContainer container,
) async {
  container.read(drinkTrackerProvider.notifier)
    ..toggleDrink(testDrink())
    ..selectAmount(250);
  await tester.pumpAndSettle();
  await _openNote(tester, container);
}

/// The drink tracker with a drink but no valid amount: Speichern is off and
/// the line under it says why.
Future<void> _chooseDrinkWithoutAmount(
  WidgetTester tester,
  ProviderContainer container,
) async {
  container.read(drinkTrackerProvider.notifier)
    ..toggleDrink(testDrink())
    ..setCustomAmount('');
  await tester.pumpAndSettle();
}

// -- The screens --------------------------------------------------------------

/// Every [RoutePaths] route except loading (and the not-found page, which
/// has no route): spec §4.4.
const a11yScreens = <A11yScreen>[
  // Signed out.
  A11yScreen(
    'Willkommen',
    RoutePaths.welcome,
    base: _signedOut,
    // „Tippe, um ihn zu wecken" breathes (opacity 0.9–1, never below
    // 4.5:1) until the Buddy wakes; the checks read its steady look under
    // reduced motion instead of whatever frame the pulse is at.
    reducedMotion: true,
  ),
  A11yScreen('Anmelden', RoutePaths.auth, base: _signedOut),
  A11yScreen('Registrierung', RoutePaths.registration, base: _signedOut),
  A11yScreen(
    'Registrierung fortsetzen',
    '${RoutePaths.registration}?resume=1',
    base: _unregisteredBase,
  ),

  // Gates.
  A11yScreen('Update nötig', RoutePaths.upgradeRequired, base: _upgradeBase),
  A11yScreen('Einwilligung', RoutePaths.healthConsent, base: _consentBase),
  A11yScreen(
    'Buddy-Onboarding',
    RoutePaths.buddyOnboarding,
    base: _onboardingBase,
  ),

  // The four tabs.
  A11yScreen('Home', RoutePaths.dashboard),
  // The Buddy's cue for notifications: its sheet over Home.
  A11yScreen(
    'Home: Benachrichtigungen (erster Start)',
    RoutePaths.dashboard,
    seed: _optInFirstRun,
    cue: true,
  ),
  A11yScreen(
    'Home: Benachrichtigungen (dieses Handy)',
    RoutePaths.dashboard,
    base: _deviceOptInBase,
    cue: true,
  ),
  A11yScreen(
    'Eintragen (heute, mit „Alles gut“)',
    RoutePaths.dashboard,
    open: _openLogSheet,
  ),
  A11yScreen('Home (mit Buddy-Eingabe)', RoutePaths.dashboard, seed: _chatOn),
  A11yScreen(
    'Eintragen (mit „Buddy erzählen“)',
    RoutePaths.dashboard,
    seed: _chatOn,
    open: _openLogSheet,
  ),
  A11yScreen(
    'Home (offline: ein Eintrag wartet, ein Entwurf)',
    RoutePaths.dashboard,
    seed: _offlineSeed,
  ),
  // On today: the day switcher with „Heute" and the next arrow disabled.
  A11yScreen('Tagebuch', RoutePaths.diary, base: _diaryBase),
  A11yScreen('Entdecken', RoutePaths.discover),
  A11yScreen(
    'Entdecken (Ruhe für den Bauch)',
    RoutePaths.discover,
    seed: _reliefOn,
  ),
  A11yScreen('Wissen', RoutePaths.knowledge),
  A11yScreen('Rezeptsammlung', RoutePaths.discoverRecipes),
  A11yScreen('Rezeptsammlung (über der Leiste)', RoutePaths.collection),
  A11yScreen('Ich', RoutePaths.me),

  // Trackers.
  A11yScreen('Mahlzeit', RoutePaths.mealTracker),
  A11yScreen(
    'Mahlzeit (Zuletzt gegessen)',
    RoutePaths.mealTracker,
    seed: _recentMeals,
  ),
  A11yScreen(
    'Mahlzeit (Zutat-Feld offen)',
    RoutePaths.mealTracker,
    afterOpen: _openIngredientField,
  ),
  A11yScreen('Mahlzeit bearbeiten', '/meal-tracker/meal-1', seed: _mealToEdit),
  A11yScreen(
    'Mahlzeit nochmal eintragen',
    '/meal-tracker/meal-1/repeat',
    seed: _mealToEdit,
  ),
  A11yScreen('Klo', RoutePaths.toiletTracker),
  A11yScreen(
    'Klo (Notiz offen)',
    RoutePaths.toiletTracker,
    afterOpen: _openNote,
  ),
  A11yScreen('Bauchgefühl', RoutePaths.gutFeelingTracker),
  A11yScreen(
    'Bauchgefühl (Notiz getippt)',
    RoutePaths.gutFeelingTracker,
    afterOpen: _typeGutFeelingNote,
  ),
  A11yScreen(
    'Bauchgefühl (bei Stimmung)',
    RoutePaths.gutFeelingTracker,
    afterOpen: _scrollToStimmung,
  ),
  A11yScreen('Notiz', RoutePaths.noteTracker),

  // The Buddy chat.
  A11yScreen('Buddy-Chat', RoutePaths.buddyChat, seed: _chatOpenerSeed),
  A11yScreen(
    'Buddy-Chat (Ausprobieren, noch 3)',
    RoutePaths.buddyChat,
    seed: _chatTasterSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Plus-Karte)',
    RoutePaths.buddyChat,
    seed: _chatPlusCardSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Tageslimit)',
    RoutePaths.buddyChat,
    seed: _chatDayLimitSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Gespräch, Gemerkt, Fehler)',
    RoutePaths.buddyChat,
    seed: _chatTalkSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Zustimmung fehlt)',
    RoutePaths.buddyChat,
    seed: _chatConsentSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Einträge als Liste)',
    RoutePaths.buddyChat,
    seed: _chatGroupSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Ändern, Löschen, Akuthilfe)',
    RoutePaths.buddyChat,
    seed: _chatChangeSeed,
  ),
  A11yScreen(
    'Buddy-Chat (gelöscht, Rückgängig offen)',
    RoutePaths.buddyChat,
    seed: _chatChangeSeed,
    afterOpen: _deleteFromChat,
  ),
  A11yScreen(
    'Buddy-Chat (Diktat hört zu)',
    RoutePaths.buddyChat,
    extra: _dictationExtra,
    seed: _chatListeningSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Diktat: Mikrofon verweigert)',
    RoutePaths.buddyChat,
    extra: _dictationExtra,
    seed: _chatDeniedSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Foto, Ohne Foto)',
    RoutePaths.buddyChat,
    seed: _chatPhotoSeed,
  ),
  A11yScreen(
    'Buddy-Chat (Menü offen)',
    RoutePaths.buddyChat,
    seed: _chatMenuSeed,
    afterOpen: _openChatMenu,
  ),
  A11yScreen(
    'Buddy-Chat (Nachrichtenaktionen)',
    RoutePaths.buddyChat,
    seed: _chatMenuSeed,
    afterOpen: _openMessageActions,
  ),
  A11yScreen(
    'Buddy-Chat (Antwort melden)',
    RoutePaths.buddyChat,
    seed: _chatMenuSeed,
    afterOpen: _openReportSheet,
  ),
  A11yScreen(
    'Was Buddy über mich weiß',
    RoutePaths.buddyMemory,
    seed: _memorySeed,
  ),
  A11yScreen(
    'Was Buddy über mich weiß (leer)',
    RoutePaths.buddyMemory,
    seed: _memoryEmptySeed,
  ),
  A11yScreen(
    'Buddy-Chat (Erinnerungen)',
    RoutePaths.buddyChat,
    seed: _chatReminderSeed,
  ),
  A11yScreen('Erinnerungen', RoutePaths.buddyReminders, seed: _remindersSeed),
  A11yScreen(
    'Erinnerungen (leer)',
    RoutePaths.buddyReminders,
    seed: _remindersEmptySeed,
  ),
  A11yScreen('Ich (mit Buddy-Chat)', RoutePaths.me, seed: _meChatSeed),
  A11yScreen(
    'Buddy-Chat (Eintrag-Karten)',
    RoutePaths.buddyChat,
    seed: _chatCardsSeed,
  ),
  A11yScreen('Getränk', RoutePaths.drinkTracker),
  A11yScreen(
    'Getränk (ohne Verlauf)',
    RoutePaths.drinkTracker,
    base: _drinkNoHistoryBase,
  ),
  A11yScreen(
    'Getränk (Speichern aus, mit Hinweis)',
    RoutePaths.drinkTracker,
    afterOpen: _chooseDrinkWithoutAmount,
  ),
  A11yScreen(
    'Getränk (Notiz offen)',
    RoutePaths.drinkTracker,
    afterOpen: _chooseDrinkAndNote,
  ),

  // Entdecken.
  A11yScreen('Tipps', RoutePaths.recommendations),
  A11yScreen('Alternativen', RoutePaths.ingredientSuggestions),
  A11yScreen('Meine Rezepte', RoutePaths.recipes, base: _ownRecipeBase),
  A11yScreen('Neues Rezept', RoutePaths.recipeNew),
  A11yScreen('Eigenes Rezept', '/recipe/rec-1', base: _ownRecipeBase),
  A11yScreen('Rezept bearbeiten', '/recipe/rec-1/edit', base: _ownRecipeBase),
  A11yScreen('Sammlungsrezept', '/collection/recipe-1'),
  A11yScreen('Rezept anpassen', '/collection/recipe-1/adapt'),

  // Muster.
  A11yScreen(
    'Muster (gesperrt)',
    RoutePaths.patterns,
    base: _patternsLockedBase,
  ),
  A11yScreen('Muster (frei)', RoutePaths.patterns, base: _patternsUnlockedBase),
  A11yScreen(
    'Muster (ab Tag 14 ohne Plus)',
    RoutePaths.patterns,
    base: _patternsTasteBase,
  ),
  A11yScreen('Muster frei!', RoutePaths.patternsUnlocked),
  // Its end state: the entrance only plays with animations on.
  A11yScreen(
    'Streak-Feier',
    RoutePaths.streakCelebration,
    reducedMotion: true,
    extra: _celebration,
  ),
  // Still: the smoke wisp only rises with animations on.
  A11yScreen(
    'Streak weg',
    RoutePaths.streakLost,
    reducedMotion: true,
    extra: _streakLoss,
  ),
  A11yScreen(
    'Verträglichkeits-Test',
    RoutePaths.toleranceTest,
    base: _toleranceTestRunning,
  ),
  A11yScreen(
    'Verträglichkeits-Test (Handy aus)',
    RoutePaths.toleranceTest,
    base: _toleranceTestNotificationsOff,
  ),
  A11yScreen(
    'Verträglichkeits-Test (Ergebnis)',
    RoutePaths.toleranceTest,
    base: _toleranceTestResult,
  ),
  A11yScreen(
    'Verträglichkeits-Test (Vorschlag)',
    RoutePaths.toleranceTest,
    base: _toleranceTestProposal,
  ),
  A11yScreen(
    'Verträglichkeits-Test (Auswahl)',
    RoutePaths.toleranceTest,
    base: _toleranceTestPicker,
  ),
  A11yScreen('Dein Verlauf', RoutePaths.progress),
  A11yScreen(
    'Dein Verlauf (mit Einträgen)',
    RoutePaths.progress,
    base: _diaryBase,
  ),

  // Ruhe für den Bauch.
  A11yScreen('Ruhe für den Bauch', RoutePaths.relief, seed: _reliefOn),
  A11yScreen('Übung: Bauchatmung', '/relief/bauchatmung', seed: _reliefOn),
  A11yScreen('Übung: Bauchmassage', '/relief/bauchmassage', seed: _reliefOn),

  // Ich.
  A11yScreen('Einstellungen', RoutePaths.settings),
  A11yScreen('Profil', RoutePaths.settingsProfile, base: _profileBase),
  A11yScreen('Benachrichtigungen', RoutePaths.settingsNotifications),
  A11yScreen(
    'Benachrichtigungen (Handy aus, mit Berater:in)',
    RoutePaths.settingsNotifications,
    base: _notificationsOffOnDevice,
    seed: _dietitianShare,
  ),
  A11yScreen(
    'Ruhezeiten',
    RoutePaths.settingsNotifications,
    open: _openQuietHours,
  ),
  A11yScreen('Konto', RoutePaths.settingsAccount),
  A11yScreen('Freigaben', RoutePaths.shares, seed: _oneShare),
  A11yScreen(
    'Freigaben (mit Berater:in)',
    RoutePaths.shares,
    seed: _dietitianShare,
  ),
  A11yScreen('Neue Freigabe', RoutePaths.shareCreate, seed: _oneShare),
  A11yScreen(
    'Berater:in verbinden',
    RoutePaths.dietitianConnect,
    seed: _connect,
  ),
  A11yScreen('Verbindung bearbeiten', '/shares/d1/edit', seed: _dietitianShare),
  A11yScreen('Belly Buddy Plus', RoutePaths.plus, seed: _plusOn),
  A11yScreen(
    'Feedback geben',
    RoutePaths.feedback,
    base: _feedbackBase,
    seed: _feedbackContext,
  ),
];

/// Once per test file: the German date symbols the screens format with.
void setUpA11yScreens() {
  setUpAll(() => initializeDateFormatting('de_DE'));
  setUp(
    () => SharedPreferences.setMockInitialValues({
      AppConstants.keyNotificationModalShown: true,
    }),
  );
}

/// Pumps frames until nothing is scheduled, for at most [_settleLimit] of
/// fake time. Unlike `pumpAndSettle` it doesn't fail on a screen that
/// animates for ever: the checks then run on the frame shown after
/// [_settleLimit] (the welcome hint, which breathes until the Buddy wakes,
/// is opened with [A11yScreen.reducedMotion] instead).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (
    var waited = Duration.zero;
    tester.binding.hasScheduledFrame && waited < _settleLimit;
    waited += _settleStep
  ) {
    await tester.pump(_settleStep);
  }
}

const _settleStep = Duration(milliseconds: 100);
const _settleLimit = Duration(seconds: 10);

/// Opens [s] on a 402×874 phone (dpr 1, a notch and a home bar) with text
/// scaled by [textScale]: the real router in [AppTestHost], the clock pinned
/// to [a11yNow], then `go` to its path. Fails when a gate sent it elsewhere.
Future<void> pumpA11yScreen(
  WidgetTester tester,
  A11yScreen s, {
  double textScale = 1,
}) async {
  tester.view
    ..physicalSize = const Size(402, 874)
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 62, bottom: 34);
  addTearDown(tester.view.reset);
  if (s.reducedMotion) reduceMotion(tester);
  final container = ProviderContainer.test(
    overrides: [
      ...s.base(),
      ...s.seed(),
      buddyTodayProvider.overrideWithValue(() => a11yNow),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: AppTestHost(textScale: textScale),
    ),
  );
  await tester.pump();
  final router = container.read(routerProvider)
    ..go(s.path, extra: s.extra?.call());
  await _settle(tester);
  if (s.cue) {
    for (var t = Duration.zero; t < a11yCueWait; t += _settleStep) {
      await tester.pump(_settleStep);
    }
  }
  final open = s.open;
  if (open != null) {
    await open(tester);
    await _settle(tester);
  }
  expect(
    router.routerDelegate.currentConfiguration.uri,
    Uri.parse(s.path),
    reason: '${s.name} opens on its own path',
  );
  final afterOpen = s.afterOpen;
  if (afterOpen != null) {
    await afterOpen(tester, container);
    await _settle(tester);
  }
}
