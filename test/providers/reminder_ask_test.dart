import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/notification_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';

import '../helpers/app_lifecycle.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/riverpod_helpers.dart';

/// Android 13+, denied for good after the local-notifications plugin's
/// request: firebase_messaging never recorded a request, so it reports
/// never asked, and a request shows nothing.
class _AndroidDeniedForGood extends FakeNotificationRepository {
  _AndroidDeniedForGood() {
    permission = NotificationPermission.notDetermined;
  }

  @override
  Future<bool> requestAllPermissions() async {
    requests++;
    return false;
  }
}

void main() {
  final today = DateTime(2026, 11, 26);

  group('reminderAskScheduled', () {
    bool due({
      int asks = 0,
      DateTime? lastAsk,
      int activeDays = 2,
      DateTime? on,
    }) => reminderAskScheduled(
      asks: asks,
      lastAsk: lastAsk,
      activeDays: activeDays,
      today: on ?? today,
    );

    test('the first ask comes with the 2nd active day', () {
      expect(due(activeDays: 0), isFalse);
      expect(due(activeDays: 1), isFalse);
      expect(due(activeDays: 2), isTrue);
      expect(due(activeDays: 5), isTrue);
    });

    test('the second with the 7th active day, a week after the first at '
        'the earliest', () {
      final weekAgo = DateTime(2026, 11, 19);
      expect(due(asks: 1, lastAsk: weekAgo, activeDays: 6), isFalse);
      expect(due(asks: 1, lastAsk: weekAgo, activeDays: 7), isTrue);
      // Past the 7th active day already (an existing user): not the next
      // day, a week later.
      expect(
        due(asks: 1, lastAsk: DateTime(2026, 11, 25), activeDays: 30),
        isFalse,
      );
      expect(
        due(asks: 1, lastAsk: DateTime(2026, 11, 20), activeDays: 30),
        isFalse,
      );
      expect(due(asks: 1, lastAsk: today, activeDays: 7), isFalse);
    });

    test('the first, too, not within a week of the first offer or a '
        'switch-off (the day stored as the last ask)', () {
      expect(due(lastAsk: DateTime(2026, 11, 20), activeDays: 5), isFalse);
      expect(due(lastAsk: DateTime(2026, 11, 19), activeDays: 5), isTrue);
      expect(due(lastAsk: DateTime(2026, 11, 19), activeDays: 1), isFalse);
    });

    test('then every 30 days after the last ask', () {
      final last = DateTime(2026, 10, 28);
      expect(due(asks: 2, lastAsk: last, on: DateTime(2026, 11, 26)), isFalse);
      expect(due(asks: 2, lastAsk: last, on: DateTime(2026, 11, 27)), isTrue);
      expect(due(asks: 3, lastAsk: last, on: DateTime(2026, 11, 27)), isTrue);
    });

    test('30 days count as calendar days, across a DST change', () {
      // Vienna leaves summer time on 2026-10-25.
      final last = DateTime(2026, 10, 1);
      expect(due(asks: 2, lastAsk: last, on: DateTime(2026, 10, 30)), isFalse);
      expect(due(asks: 2, lastAsk: last, on: DateTime(2026, 10, 31)), isTrue);
    });

    test('never after the 4th ask, never twice a day or within a week', () {
      final longAgo = DateTime(2025, 1, 1);
      expect(due(asks: 4, lastAsk: longAgo, activeDays: 30), isFalse);
      expect(due(asks: 0, lastAsk: today, activeDays: 30), isFalse);
      expect(due(asks: 2, lastAsk: today), isFalse);
      expect(due(asks: 3, lastAsk: DateTime(2026, 11, 20)), isFalse);
    });
  });

  group('asking again', () {
    late FakeNotificationRepository os;
    late FakeProfileRepository profiles;
    late WidgetRef widgetRef;
    late ProviderContainer container;

    UserProfile? profile() => container.read(profileProvider).value;

    /// Pumps a widget whose ref the helpers take, with [profile] loaded,
    /// [activeDays] in the insights and the prefs in [prefs].
    Future<void> pump(
      WidgetTester tester, {
      UserProfile? withProfile,
      bool remindersOn = false,
      int activeDays = 2,
      Map<String, Object> prefs = const {
        AppConstants.keyNotificationModalShown: true,
      },
    }) async {
      SharedPreferences.setMockInitialValues(prefs);
      final seeded =
          withProfile ??
          (remindersOn
              ? testUserProfile().enableAll()
              : testUserProfile().withEveryTypeOff());
      profiles = FakeProfileRepository()..seedProfile(seeded);
      container = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue('u1'),
          buddyClockProvider.overrideWithValue(() => DateTime(2026, 11, 26, 9)),
          notificationRepositoryProvider.overrideWithValue(os),
          profileRepositoryProvider.overrideWithValue(profiles),
          profileProviderSeededWith(seeded),
          insightsProviderSeededWith(lockedInsights(activeDays: activeDays)),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (_, ref, _) {
              widgetRef = ref;
              return const SizedBox();
            },
          ),
        ),
      );
    }

    Future<bool> off() => container.read(remindersOffProvider.future);

    Future<bool> due() async {
      // Closed right away: a test may pump another container.
      final sub = container.listen(reminderAskDueProvider, (_, _) {});
      try {
        return await container.read(reminderAskDueProvider.future);
      } finally {
        sub.close();
      }
    }

    setUp(() => os = FakeNotificationRepository());

    group('remindersOffProvider', () {
      testWidgets('off while every notification is off in the profile', (
        tester,
      ) async {
        await pump(tester);
        expect(await off(), isTrue);
      });

      testWidgets('off while the OS does not allow them, even with the '
          'profile on', (tester) async {
        for (final permission in [
          NotificationPermission.notDetermined,
          NotificationPermission.denied,
        ]) {
          os.permission = permission;
          await pump(tester, remindersOn: true);
          expect(await off(), isTrue, reason: '$permission');
        }
      });

      testWidgets('on with the profile on and the OS allowing them', (
        tester,
      ) async {
        await pump(tester, remindersOn: true);
        expect(await off(), isFalse);
      });

      testWidgets('one flag on is on', (tester) async {
        await pump(
          tester,
          withProfile: testUserProfile(
            remindersEnabled: false,
            dailySummaryEnabled: false,
            pushEnabled: true,
          ),
        );
        expect(await off(), isFalse);
      });

      testWidgets('no profile loaded: nothing to offer', (tester) async {
        await pump(tester);
        container.read(profileProvider.notifier).reset();
        expect(await off(), isFalse);
      });

      testWidgets('read again when the app is back from the background (the '
          'Settings app)', (tester) async {
        os.permission = NotificationPermission.denied;
        await pump(tester, remindersOn: true);
        final sub = container.listen(remindersOffProvider, (_, _) {});
        addTearDown(sub.close);
        expect(await off(), isTrue);

        os.permission = NotificationPermission.granted;
        returnFromBackground();
        await tester.pump();
        expect(await off(), isFalse);
      });
    });

    group('reminderAskProvider', () {
      /// The user wants notifications and answered the opt-in (on another
      /// device, or before a reinstall).
      final known = testUserProfile().enableAll().copyWith(
        notificationOptInAt: DateTime.utc(2026, 11, 1),
      );

      Future<ReminderAsk?> ask() async {
        final sub = container.listen(reminderAskProvider, (_, _) {});
        try {
          return await container.read(reminderAskProvider.future);
        } finally {
          sub.close();
        }
      }

      setUp(() => os.permission = NotificationPermission.notDetermined);

      testWidgets('first run (no answer, never offered here): the opt-in, '
          'right away, whatever the switches and the OS say', (tester) async {
        for (final permission in NotificationPermission.values) {
          os.permission = permission;
          await pump(tester, activeDays: 0, prefs: const {});
          expect(await ask(), ReminderAsk.optIn, reason: '$permission');
          expect(await due(), isTrue);
        }
      });

      testWidgets('reinstall: answered, wanted, the OS not asked yet → the '
          'device ask, from the 2nd active day', (tester) async {
        await pump(tester, withProfile: known, prefs: const {});
        expect(await ask(), ReminderAsk.device);
        expect(await due(), isTrue);

        await pump(tester, withProfile: known, activeDays: 1, prefs: const {});
        expect(await ask(), isNull);
      });

      testWidgets('denied on this device: the device ask, too', (tester) async {
        os.permission = NotificationPermission.denied;
        await pump(tester, withProfile: known, prefs: const {});
        expect(await ask(), ReminderAsk.device);
      });

      testWidgets('allowed on this device: no ask', (tester) async {
        os.permission = NotificationPermission.granted;
        await pump(tester, withProfile: known, activeDays: 30);
        expect(await ask(), isNull);
        expect(await due(), isFalse);
      });

      testWidgets('every type switched off, or the master off: no ask', (
        tester,
      ) async {
        await pump(
          tester,
          withProfile: known.withEveryTypeOff(),
          activeDays: 30,
        );
        expect(await ask(), isNull);

        await pump(
          tester,
          withProfile: known.copyWith(notificationsEnabled: false),
          activeDays: 30,
        );
        expect(await ask(), isNull);

        // Only the dietitian's tips (R-T5-25): reads as all off.
        await pump(
          tester,
          withProfile: known.withEveryTypeOff().copyWith(
            dietitianTipPush: true,
          ),
          activeDays: 30,
        );
        expect(await ask(), isNull);
      });

      testWidgets('„Später" on the first run: no device ask for a week', (
        tester,
      ) async {
        await pump(tester, activeDays: 30, prefs: const {});
        expect(await ask(), ReminderAsk.optIn);

        await markNotificationOptInOffered(widgetRef);
        expect(await ask(), isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(AppConstants.keyNotificationModalShown), isTrue);
        expect(
          prefs.getString('${AppConstants.keyReminderAskedOnPrefix}u1'),
          '2026-11-26',
        );
        expect(prefs.getInt('${AppConstants.keyReminderAsksPrefix}u1'), isNull);
        // Nothing on the server: no switch, no marker.
        expect(profiles.updateWrites, 0);
        expect(profiles.optInWrites, 0);
      });

      testWidgets('a week after „Später" (still unanswered): the device ask', (
        tester,
      ) async {
        await pump(
          tester,
          activeDays: 30,
          withProfile: testUserProfile().enableAll(),
          prefs: {
            AppConstants.keyNotificationModalShown: true,
            '${AppConstants.keyReminderAskedOnPrefix}u1': '2026-11-19',
          },
        );
        expect(await ask(), ReminderAsk.device);
      });

      testWidgets('„Nicht auf diesem Handy": never again on this device, '
          'nothing on the server', (tester) async {
        await pump(tester, withProfile: known, activeDays: 30);
        expect(await ask(), ReminderAsk.device);

        await declineRemindersOnDevice(widgetRef);
        expect(await ask(), isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(AppConstants.keyDeviceOptInDeclined), isTrue);
        expect(profiles.updateWrites, 0);
        expect(profiles.optInWrites, 0);
        expect(profile(), known);

        // Months later: still not.
        await pump(
          tester,
          withProfile: known,
          activeDays: 300,
          prefs: {
            AppConstants.keyNotificationModalShown: true,
            AppConstants.keyDeviceOptInDeclined: true,
          },
        );
        expect(await ask(), isNull);
      });

      testWidgets('an ask counts (in the prefs): not again the same day', (
        tester,
      ) async {
        await pump(tester, withProfile: known, activeDays: 7);
        expect(await due(), isTrue);

        await recordReminderAsk(widgetRef);
        expect(await due(), isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt('${AppConstants.keyReminderAsksPrefix}u1'), 1);
        expect(
          prefs.getString('${AppConstants.keyReminderAskedOnPrefix}u1'),
          '2026-11-26',
        );
      });

      testWidgets('the opt-in declined in the OS dialog holds him off', (
        tester,
      ) async {
        os.grantOnRequest = false;
        await pump(tester, activeDays: 30, prefs: const {});

        expect(await enableReminders(widgetRef), isFalse);
        expect(await ask(), isNull);
      });

      testWidgets('so does a switch-off in Einstellungen (without counting)', (
        tester,
      ) async {
        await pump(tester, withProfile: known, activeDays: 30);
        expect(await due(), isTrue);

        await holdOffReminderAsks(widgetRef);
        expect(await due(), isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt('${AppConstants.keyReminderAsksPrefix}u1'), isNull);
      });

      testWidgets('after the 4th ask, never again', (tester) async {
        await pump(
          tester,
          withProfile: known,
          activeDays: 30,
          prefs: {
            '${AppConstants.keyReminderAsksPrefix}u1': 4,
            '${AppConstants.keyReminderAskedOnPrefix}u1': '2025-01-01',
          },
        );
        expect(await due(), isFalse);
      });

      testWidgets('the asks are counted per user', (tester) async {
        await pump(
          tester,
          withProfile: known,
          prefs: {
            '${AppConstants.keyReminderAsksPrefix}other': 4,
            '${AppConstants.keyReminderAskedOnPrefix}other': '2026-11-26',
          },
        );
        expect(await due(), isTrue);
      });

      testWidgets('allowed in the Settings app meanwhile: no ask once back', (
        tester,
      ) async {
        await pump(tester, withProfile: known, activeDays: 30);
        final sub = container.listen(reminderAskProvider, (_, _) {});
        addTearDown(sub.close);
        expect(await ask(), ReminderAsk.device);

        os.permission = NotificationPermission.granted;
        returnFromBackground();
        await tester.pump();
        expect(await ask(), isNull);
      });
    });

    group('turnOnReminders', () {
      testWidgets('never asked: the OS dialog, allowed → the first answer '
          'turns „Neue Tipps" on', (tester) async {
        os.permission = NotificationPermission.notDetermined;
        await pump(tester);

        expect(await turnOnReminders(widgetRef), RemindersTurnOn.on);
        expect(os.requests, 1);
        expect(os.settingsOpened, 0);
        expect(profile()!.pushEnabled, isTrue);
        expect(profile()!.anyNotificationOn, isTrue);
      });

      testWidgets('the OS allows them, the profile has them off: no dialog; '
          'the first answer turns them on, meals and evening being off '
          '(R-T5-16)', (tester) async {
        await pump(tester);
        expect(await turnOnReminders(widgetRef), RemindersTurnOn.on);
        expect(os.requests, 1);
        expect(profile()!.pushEnabled, isTrue);
        expect(profile()!.remindersEnabled, isTrue);
        expect(profile()!.dailySummaryEnabled, isTrue);
      });

      testWidgets('the dialog declined: stays off, no settings', (
        tester,
      ) async {
        os
          ..permission = NotificationPermission.notDetermined
          ..grantOnRequest = false;
        await pump(tester);

        expect(await turnOnReminders(widgetRef), RemindersTurnOn.declined);
        expect(os.settingsOpened, 0);
        expect(profile()!.anyNotificationOn, isFalse);
      });

      testWidgets('denied for good: opens the system settings instead of '
          'asking', (tester) async {
        os.permission = NotificationPermission.denied;
        await pump(tester);

        expect(
          await turnOnReminders(widgetRef),
          RemindersTurnOn.settingsOpened,
        );
        expect(os.requests, 0);
        expect(os.settingsOpened, 1);
      });

      testWidgets('Android, denied for good but reported as never asked: '
          'the request shows nothing, so the settings open', (tester) async {
        os = _AndroidDeniedForGood();
        await pump(tester);

        expect(
          await turnOnReminders(widgetRef),
          RemindersTurnOn.settingsOpened,
        );
        expect(os.requests, 1);
        expect(os.settingsOpened, 1);
      });

      testWidgets('the settings do not open: failed', (tester) async {
        os
          ..permission = NotificationPermission.denied
          ..settingsOpen = false;
        await pump(tester);
        expect(await turnOnReminders(widgetRef), RemindersTurnOn.failed);
      });

      testWidgets('no profile loaded: failed, nothing asked', (tester) async {
        await pump(tester);
        container.read(profileProvider.notifier).reset();
        expect(await turnOnReminders(widgetRef), RemindersTurnOn.failed);
        expect(os.requests, 0);
      });

      testWidgets('allowed in the settings: back in the app, the first '
          'answer turns „Neue Tipps" on', (tester) async {
        os.permission = NotificationPermission.denied;
        await pump(tester);
        await turnOnReminders(widgetRef);

        os.permission = NotificationPermission.granted;
        returnFromBackground();
        await tester.pump();
        await tester.pump();
        expect(profile()!.anyNotificationOn, isTrue);
      });

      testWidgets('not allowed there: they stay off', (tester) async {
        os.permission = NotificationPermission.denied;
        await pump(tester);
        await turnOnReminders(widgetRef);

        returnFromBackground();
        await tester.pump();
        expect(profile()!.anyNotificationOn, isFalse);
      });

      testWidgets('a later return without the settings changes nothing', (
        tester,
      ) async {
        os.permission = NotificationPermission.denied;
        await pump(tester);
        await turnOnReminders(widgetRef);
        returnFromBackground();
        await tester.pump();

        // Allowed later, by other means: the profile stays as the user set it.
        os.permission = NotificationPermission.granted;
        returnFromBackground();
        await tester.pump();
        expect(profile()!.anyNotificationOn, isFalse);
      });
    });
  });
}
