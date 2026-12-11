// ignore_for_file: invalid_use_of_internal_member
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';
import 'package:belly_buddy/screens/settings/widgets/quiet_hours_sheet.dart';
import 'package:belly_buddy/screens/settings/widgets/reminder_time_picker.dart';
import 'package:belly_buddy/screens/settings/widgets/settings_notifications_screen.dart';
import 'package:belly_buddy/services/share_service.dart';
import 'package:belly_buddy/widgets/common/weekly_tips_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_lifecycle.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/riverpod_helpers.dart';
import '../../helpers/share_fakes.dart';
import '../../helpers/time_picker.dart';

/// Records every profile written.
class _RecordingProfiles extends FakeProfileRepository {
  final updates = <UserProfile>[];

  /// Every write fails.
  bool fail = false;

  @override
  Future<void> updateProfile(String userId, UserProfile profile) {
    if (fail) throw Exception('offline');
    updates.add(profile);
    return super.updateProfile(userId, profile);
  }
}

/// The spec's defaults: meals 12:30 and 18:30, the evening at 20:00,
/// quiet 22:00 – 07:00, everything on but the Wochenrückblick.
UserProfile _profile() => testUserProfile(
  mealReminderTimes: ['12:30', '18:30'],
  dailyReviewTime: '20:00',
  pushEnabled: true,
);

void main() {
  late ProviderContainer container;
  late FakeNotificationRepository os;
  late _RecordingProfiles repo;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(
    WidgetTester tester, {
    NotificationPermission permission = NotificationPermission.granted,
    UserProfile? profile,
    List<dynamic> shares = const [],
  }) async {
    // A phone in portrait: the whole list and the picker's input mode fit.
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    os = FakeNotificationRepository()..permission = permission;
    final seeded = profile ?? _profile();
    repo = _RecordingProfiles()..seedProfile(seeded);
    container = ProviderContainer.test(
      overrides: [
        profileRepositoryProvider.overrideWithValue(repo),
        notificationRepositoryProvider.overrideWithValue(os),
        currentUserIdProvider.overrideWithValue(testUserId),
        buddyClockProvider.overrideWithValue(() => DateTime(2026, 11, 26, 9)),
        shareServiceProvider.overrideWithValue(FakeShareService(shares.cast())),
        profileProviderSeededWith(seeded),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsNotificationsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  UserProfile stored() => container.read(profileProvider).value!;

  Finder switchTile(String title) => find.widgetWithText(SwitchListTile, title);

  SwitchListTile tile(WidgetTester tester, String title) =>
      tester.widget<SwitchListTile>(switchTile(title));

  Future<void> tapScrolled(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  const typeRows = [
    'Mahlzeiten',
    'Abend-Check',
    'Verträglichkeits-Test',
    'Neue Tipps',
    'Wochenrückblick',
  ];

  testWidgets('one list: the master switch, every type with its times, '
      'Ruhezeiten and the footer (spec §10a)', (tester) async {
    await pump(tester);

    expect(switchTile('Benachrichtigungen'), findsOneWidget);
    expect(find.text('Auf diesem Handy erlaubt'), findsOneWidget);
    expect(find.text('Einschalten'), findsNothing);
    for (final row in typeRows) {
      expect(switchTile(row), findsOneWidget, reason: row);
    }
    expect(find.text('12:30'), findsOneWidget);
    expect(find.text('18:30'), findsOneWidget);
    expect(find.text('+ Zeit'), findsOneWidget);
    expect(find.text('20:00'), findsOneWidget);
    expect(find.text('09:00 an Test-Tagen'), findsOneWidget);
    expect(
      find.text(
        'Erinnert dich ans Eintragen, wenn du kurz davor noch nichts '
        'eingetragen hast',
      ),
      findsOneWidget,
    );
    expect(find.text('Fragt nach deinem Bauchgefühl'), findsOneWidget);
    expect(find.text('Wenn deine Wochen-Tipps da sind'), findsOneWidget);
    expect(find.text('Montag 09:00 · deine Woche in Zahlen'), findsOneWidget);
    expect(switchTile('Ruhezeiten'), findsOneWidget);
    expect(find.text('22:00 – 07:00'), findsOneWidget);
    expect(
      find.text('Wir erinnern dich nicht, wenn du schon eingetragen hast.'),
      findsOneWidget,
    );
    // The weekly AI tips keep their own section.
    expect(find.byKey(WeeklyTipsSwitch.switchKey), findsOneWidget);
    // Gone: the old split and the dead evening notice.
    expect(find.text('Bauchgefühl'), findsNothing);
    expect(find.text('Erinnerung am Abend'), findsNothing);
    expect(find.text('Tipps per Push'), findsNothing);
  });

  testWidgets('the rows show the profile\'s wishes, whatever the OS says', (
    tester,
  ) async {
    await pump(
      tester,
      permission: NotificationPermission.notDetermined,
      profile: _profile().copyWith(testReminders: false),
    );

    expect(find.text('Auf diesem Handy aus'), findsOneWidget);
    expect(find.text('Einschalten'), findsOneWidget);
    expect(tile(tester, 'Benachrichtigungen').value, isTrue);
    expect(tile(tester, 'Mahlzeiten').value, isTrue);
    expect(tile(tester, 'Mahlzeiten').onChanged, isNotNull);
    expect(tile(tester, 'Verträglichkeits-Test').value, isFalse);
    expect(tile(tester, 'Neue Tipps').value, isTrue);
    expect(find.text('18:30'), findsOneWidget);
    // Nothing is written because of the missing permission.
    expect(repo.updates, isEmpty);
    expect(os.requests, 0);
  });

  testWidgets('Einschalten without permission: the opt-in path (the OS '
      'dialog, the answer recorded), no switch written off', (tester) async {
    await pump(
      tester,
      permission: NotificationPermission.notDetermined,
      profile: _profile().copyWith(pushEnabled: false),
    );

    await tester.tap(find.text('Einschalten'));
    await tester.pumpAndSettle();

    expect(os.requests, 1);
    expect(repo.optInWrites, 1);
    expect(stored().notificationOptInAt, isNotNull);
    // The first answer with permission turns „Neue Tipps" on.
    expect(stored().pushEnabled, isTrue);
    expect(stored().remindersEnabled, isTrue);
    expect(find.text('Auf diesem Handy erlaubt'), findsOneWidget);
  });

  testWidgets('Einschalten when the OS won\'t ask any more: the system '
      'settings; allowed there, back in the app it reads allowed', (
    tester,
  ) async {
    await pump(tester, permission: NotificationPermission.denied);

    await tester.tap(find.text('Einschalten'));
    await tester.pumpAndSettle();
    expect(os.settingsOpened, 1);
    expect(os.requests, 0);

    os.permission = NotificationPermission.granted;
    returnFromBackground();
    await tester.pumpAndSettle();
    expect(find.text('Auf diesem Handy erlaubt'), findsOneWidget);
    expect(stored().notificationOptInAt, isNotNull);
  });

  testWidgets('each switch writes its own column', (tester) async {
    await pump(tester);
    final fields = <String, bool Function(UserProfile)>{
      'Mahlzeiten': (p) => p.remindersEnabled,
      'Abend-Check': (p) => p.dailySummaryEnabled,
      'Verträglichkeits-Test': (p) => p.testReminders,
      'Neue Tipps': (p) => p.pushEnabled,
      'Wochenrückblick': (p) => p.weeklyRecapReminder,
      'Ruhezeiten': (p) => p.quietHoursEnabled,
    };
    for (final MapEntry(key: title, value: field) in fields.entries) {
      final before = field(stored());
      await tapScrolled(tester, switchTile(title));
      expect(field(stored()), !before, reason: title);
    }
  });

  testWidgets('master off: the rows grey out with their values kept, only '
      'notifications_enabled is written; on again restores them', (
    tester,
  ) async {
    await pump(tester);
    final before = stored();

    await tapScrolled(tester, switchTile('Benachrichtigungen'));

    expect(repo.updates, hasLength(1));
    expect(repo.updates.single, before.copyWith(notificationsEnabled: false));
    for (final row in [...typeRows, 'Ruhezeiten']) {
      final t = tile(tester, row);
      expect(t.onChanged, isNull, reason: '$row is not editable');
    }
    expect(tile(tester, 'Mahlzeiten').value, isTrue);
    expect(tile(tester, 'Ruhezeiten').value, isTrue);
    expect(find.text('18:30'), findsOneWidget);
    expect(find.text('22:00 – 07:00'), findsOneWidget);
    // Greyed: the meal chips don't open a picker.
    await tester.tap(find.text('18:30'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    // Switched off on purpose: the Buddy holds his ask off for a week.
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('${AppConstants.keyReminderAskedOnPrefix}$testUserId'),
      '2026-11-26',
    );

    await tapScrolled(tester, switchTile('Benachrichtigungen'));
    expect(repo.updates.last, before);
    expect(tile(tester, 'Mahlzeiten').onChanged, isNotNull);
  });

  testWidgets('a meal time inside the quiet hours is refused and not '
      'saved', (tester) async {
    await pump(tester);

    await tapScrolled(tester, find.byKey(ReminderTimePicker.addKey));
    await enterTimeInPicker(tester, 23, 0, confirm: 'Hinzufügen');
    await tester.pump(AppConstants.debounceDuration);
    await tester.pumpAndSettle();

    expect(
      find.text('Das liegt in deinen Ruhezeiten (22:00–07:00).'),
      findsOneWidget,
    );
    expect(stored().mealReminderTimes, ['12:30', '18:30']);
    expect(repo.updates, isEmpty);
  });

  testWidgets('the refusal names the user\'s quiet hours; with them off the '
      'same time is saved', (tester) async {
    await pump(
      tester,
      profile: _profile().copyWith(quietStart: '21:00', quietEnd: '06:30'),
    );
    await tapScrolled(tester, find.byKey(ReminderTimePicker.addKey));
    await enterTimeInPicker(tester, 6, 0, confirm: 'Hinzufügen');
    expect(
      find.text('Das liegt in deinen Ruhezeiten (21:00–06:30).'),
      findsOneWidget,
    );

    await tapScrolled(tester, switchTile('Ruhezeiten'));
    await tapScrolled(tester, find.byKey(ReminderTimePicker.addKey));
    await enterTimeInPicker(tester, 6, 0, confirm: 'Hinzufügen');
    await tester.pump(AppConstants.debounceDuration);
    await tester.pumpAndSettle();
    expect(stored().mealReminderTimes, ['06:00', '12:30', '18:30']);
  });

  testWidgets('the evening time: 21:15 is stored; 23:00 inside the quiet '
      'hours is refused', (tester) async {
    await pump(tester);

    await tapScrolled(
      tester,
      find.byKey(SettingsNotificationsScreen.eveningTimeKey),
    );
    await enterTimeInPicker(tester, 21, 15);
    expect(stored().dailyReviewTime, '21:15');
    expect(find.text('21:15'), findsOneWidget);

    await tapScrolled(
      tester,
      find.byKey(SettingsNotificationsScreen.eveningTimeKey),
    );
    await enterTimeInPicker(tester, 23, 0);
    expect(
      find.text('Das liegt in deinen Ruhezeiten (22:00–07:00).'),
      findsOneWidget,
    );
    expect(stored().dailyReviewTime, '21:15');
  });

  testWidgets('master off: the evening time stays editable (it also sets '
      'when Home shows the daily review); its switch stays greyed', (
    tester,
  ) async {
    await pump(
      tester,
      profile: _profile().copyWith(notificationsEnabled: false),
    );

    expect(tile(tester, 'Abend-Check').onChanged, isNull);
    await tapScrolled(
      tester,
      find.byKey(SettingsNotificationsScreen.eveningTimeKey),
    );
    await enterTimeInPicker(tester, 21, 15);
    expect(stored().dailyReviewTime, '21:15');
    expect(stored().notificationsEnabled, isFalse);
  });

  testWidgets('saved times inside quiet hours widened over them are marked, '
      'not refused or changed', (tester) async {
    await pump(
      tester,
      profile: _profile().copyWith(
        mealReminderTimes: ['12:30', '21:30'],
        dailyReviewTime: '22:30',
        quietStart: '21:00',
      ),
    );

    expect(
      find.text(SettingsNotificationsScreen.quietHoursHint('22:30')),
      findsOneWidget,
    );
    expect(
      find.text(SettingsNotificationsScreen.quietHoursHint('21:30')),
      findsOneWidget,
    );
    expect(
      find.text(SettingsNotificationsScreen.quietHoursHint('12:30')),
      findsNothing,
    );
    expect(stored().dailyReviewTime, '22:30');
    expect(repo.updates, isEmpty);

    // Quiet hours off: no hint.
    await tapScrolled(tester, switchTile('Ruhezeiten'));
    expect(
      find.text(SettingsNotificationsScreen.quietHoursHint('22:30')),
      findsNothing,
    );
  });

  testWidgets('up to 4 meal times: „+ Zeit" goes at four', (tester) async {
    await pump(
      tester,
      profile: _profile().copyWith(
        mealReminderTimes: ['08:00', '12:30', '15:00'],
      ),
    );
    await tapScrolled(tester, find.byKey(ReminderTimePicker.addKey));
    await enterTimeInPicker(tester, 18, 30, confirm: 'Hinzufügen');
    await tester.pump(AppConstants.debounceDuration);
    await tester.pumpAndSettle();

    expect(stored().mealReminderTimes, ['08:00', '12:30', '15:00', '18:30']);
    expect(find.byKey(ReminderTimePicker.addKey), findsNothing);
    expect(find.text('+ Zeit'), findsNothing);
  });

  testWidgets('saved meal times past the fourth are marked: they never come '
      '(no data change)', (tester) async {
    final times = ['08:00', '10:00', '12:30', '15:00', '18:30', '21:00'];
    await pump(tester, profile: _profile().copyWith(mealReminderTimes: times));

    expect(
      SettingsNotificationsScreen.pastMaxMealTimesHint('21:00'),
      'Wir erinnern dich nur an 4 Zeiten – an 21:00 nicht.',
    );
    for (final time in times.take(4)) {
      expect(
        find.text(SettingsNotificationsScreen.pastMaxMealTimesHint(time)),
        findsNothing,
        reason: time,
      );
    }
    for (final time in times.skip(4)) {
      expect(
        find.text(SettingsNotificationsScreen.pastMaxMealTimesHint(time)),
        findsOneWidget,
        reason: time,
      );
    }
    expect(stored().mealReminderTimes, times);
    expect(repo.updates, isEmpty);
  });

  testWidgets('switching „Neue Tipps" drops the turn-on at a later grant', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      '${AppConstants.keyPushOnAtGrantPrefix}$testUserId': true,
    });
    await pump(tester, permission: NotificationPermission.denied);

    await tapScrolled(tester, switchTile('Neue Tipps'));
    await tester.pump(AppConstants.debounceDuration);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getBool('${AppConstants.keyPushOnAtGrantPrefix}$testUserId'),
      isNull,
    );
  });

  testWidgets('a meal time is removed with its ✕; a switch within the '
      'debounce keeps both', (tester) async {
    await pump(tester);

    await tester.tap(find.bySemanticsLabel('Uhrzeit 12:30 entfernen'));
    await tester.pump();
    await tapScrolled(tester, switchTile('Wochenrückblick'));
    await tester.pump(AppConstants.debounceDuration);
    await tester.pumpAndSettle();

    expect(repo.updates.last.mealReminderTimes, ['18:30']);
    expect(repo.updates.last.weeklyRecapReminder, isTrue);
  });

  testWidgets('„Tipps von deiner Berater:in" is hidden without a dietitian', (
    tester,
  ) async {
    await pump(tester, shares: [testShare()]);
    expect(switchTile('Tipps von deiner Berater:in'), findsNothing);
  });

  testWidgets('„Tipps von deiner Berater:in" shows with a connection, also '
      'an ended one, and writes dietitian_tip_push', (tester) async {
    await pump(
      tester,
      shares: [testDietitianShare(revokedAt: DateTime(2026, 11, 20))],
    );

    expect(tile(tester, 'Tipps von deiner Berater:in').value, isTrue);
    await tapScrolled(tester, switchTile('Tipps von deiner Berater:in'));
    expect(stored().dietitianTipPush, isFalse);
  });

  testWidgets('Ruhezeiten: tapping the times opens the sheet; its pick is '
      'saved', (tester) async {
    await pump(tester);

    await tapScrolled(
      tester,
      find.byKey(SettingsNotificationsScreen.quietHoursKey),
    );
    expect(find.byType(QuietHoursSheet), findsOneWidget);
    await tester.tap(find.byKey(QuietHoursSheet.startKey));
    await tester.pumpAndSettle();
    await enterTimeInPicker(tester, 21, 30, confirm: 'OK');
    await tester.tap(find.byKey(QuietHoursSheet.saveKey));
    await tester.pumpAndSettle();

    expect(stored().quietStart, '21:30');
    expect(stored().quietEnd, '07:00');
    expect(find.text('21:30 – 07:00'), findsOneWidget);
  });

  testWidgets('the weekly tips switch works without notification '
      'permission', (tester) async {
    await pump(tester, permission: NotificationPermission.notDetermined);

    await tapScrolled(tester, find.byKey(WeeklyTipsSwitch.switchKey));
    expect(stored().weeklyTipsEnabled, isTrue);
  });

  testWidgets('a failed save says so', (tester) async {
    await pump(tester);
    repo.fail = true;

    await tapScrolled(tester, switchTile('Neue Tipps'));

    expect(
      find.text('Speichern hat nicht geklappt. Versuch es bitte nochmal.'),
      findsOneWidget,
    );
  });

  testWidgets('switches and chips are labelled, at least 48 high', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(tester);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(
      tester.getSemantics(
        find.byKey(SettingsNotificationsScreen.quietHoursKey),
      ),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        label: 'Ruhezeiten ändern',
        value: '22:00 – 07:00',
      ),
    );
    handle.dispose();
  });
}
