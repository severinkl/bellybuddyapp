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

/// The opt-in (notification model, spec §6): a device without OS
/// permission never writes a switch off; the first answer records
/// `notification_opt_in_at`; the first one with permission turns „Neue
/// Tipps" on.
void main() {
  late FakeNotificationRepository os;
  late FakeProfileRepository profiles;
  late WidgetRef widgetRef;
  late ProviderContainer container;

  UserProfile profile() => container.read(profileProvider).value!;

  /// The switches as the user wants them: every one but „Neue Tipps".
  final wishes = testUserProfile(
    remindersEnabled: true,
    dailySummaryEnabled: true,
    pushEnabled: false,
  ).copyWith(dietitianTipPush: true, testReminders: true);

  Future<void> pump(
    WidgetTester tester, {
    UserProfile? withProfile,
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final seeded = withProfile ?? wishes;
    profiles = FakeProfileRepository()..seedProfile(seeded);
    container = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue(testUserId),
        buddyClockProvider.overrideWithValue(() => DateTime(2026, 11, 29, 9)),
        notificationRepositoryProvider.overrideWithValue(os),
        profileRepositoryProvider.overrideWithValue(profiles),
        profileProviderSeededWith(seeded),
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

  setUp(() => os = FakeNotificationRepository());

  group('enableReminders', () {
    testWidgets('declined: no switch written off; the answer is recorded', (
      tester,
    ) async {
      os
        ..permission = NotificationPermission.notDetermined
        ..grantOnRequest = false;
      await pump(tester);

      expect(await enableReminders(widgetRef), isFalse);

      expect(profiles.updateWrites, 0);
      expect(profiles.storedProfile!.remindersEnabled, isTrue);
      expect(profiles.storedProfile!.dailySummaryEnabled, isTrue);
      expect(profiles.optInWrites, 1);
      expect(profiles.storedProfile!.notificationOptInAt, isNotNull);
      expect(profile().notificationOptInAt, isNotNull);
      expect(profile().remindersEnabled, isTrue);
    });

    testWidgets('the first answer with permission turns „Neue Tipps" on and '
        'records it', (tester) async {
      os.permission = NotificationPermission.notDetermined;
      await pump(tester);

      expect(await enableReminders(widgetRef), isTrue);

      expect(profile().pushEnabled, isTrue);
      expect(profiles.storedProfile!.pushEnabled, isTrue);
      expect(profiles.storedProfile!.notificationOptInAt, isNotNull);
      expect(profile().notificationOptInAt, isNotNull);
      // The other wishes stay as they were.
      expect(profile().remindersEnabled, isTrue);
      expect(profile().weeklyRecapReminder, isFalse);
    });

    testWidgets('answered before (another device): permission here turns '
        'nothing on', (tester) async {
      await pump(
        tester,
        withProfile: wishes.copyWith(
          notificationOptInAt: DateTime.utc(2026, 11, 1),
        ),
      );

      expect(await enableReminders(widgetRef), isTrue);

      expect(profiles.updateWrites, 0);
      expect(profile().pushEnabled, isFalse);
      expect(profile().notificationOptInAt, DateTime.utc(2026, 11, 1));
    });

    testWidgets('answered before, allowed now: the OS permission is read '
        'again (the plan follows it)', (tester) async {
      os.permission = NotificationPermission.notDetermined;
      await pump(
        tester,
        withProfile: wishes.copyWith(
          notificationOptInAt: DateTime.utc(2026, 11, 1),
        ),
      );
      final sub = container.listen(notificationPermissionProvider, (_, _) {});
      addTearDown(sub.close);
      await tester.pump();
      expect(
        container.read(notificationPermissionProvider).value,
        NotificationPermission.notDetermined,
      );

      expect(await enableReminders(widgetRef), isTrue);
      await tester.pump();

      expect(
        container.read(notificationPermissionProvider).value,
        NotificationPermission.granted,
      );
    });

    testWidgets('the first answer with permission while meals and evening '
        'are off turns them on with „Neue Tipps"', (tester) async {
      os.permission = NotificationPermission.notDetermined;
      await pump(
        tester,
        withProfile: wishes.copyWith(
          remindersEnabled: false,
          dailySummaryEnabled: false,
        ),
      );

      expect(await enableReminders(widgetRef), isTrue);

      expect(profile().remindersEnabled, isTrue);
      expect(profile().dailySummaryEnabled, isTrue);
      expect(profile().pushEnabled, isTrue);
      expect(profiles.storedProfile!.remindersEnabled, isTrue);
      expect(profiles.storedProfile!.dailySummaryEnabled, isTrue);
    });

    testWidgets('the first answer with permission while one of meals and '
        'evening is on: only „Neue Tipps" turns on', (tester) async {
      os.permission = NotificationPermission.notDetermined;
      await pump(
        tester,
        withProfile: wishes.copyWith(dailySummaryEnabled: false),
      );

      expect(await enableReminders(widgetRef), isTrue);

      expect(profile().remindersEnabled, isTrue);
      expect(profile().dailySummaryEnabled, isFalse);
      expect(profile().pushEnabled, isTrue);
    });

    testWidgets('a later answer with permission turns nothing on, also '
        'with meals and evening off', (tester) async {
      await pump(
        tester,
        withProfile: wishes.copyWith(
          remindersEnabled: false,
          dailySummaryEnabled: false,
          notificationOptInAt: DateTime.utc(2026, 11, 1),
        ),
      );

      expect(await enableReminders(widgetRef), isTrue);

      expect(profiles.updateWrites, 0);
      expect(profile().remindersEnabled, isFalse);
      expect(profile().dailySummaryEnabled, isFalse);
    });

    testWidgets('remembers the offer on this device', (tester) async {
      await pump(tester);
      await enableReminders(widgetRef);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AppConstants.keyNotificationModalShown), isTrue);
    });
  });

  group('markNotificationOptInOffered („Später")', () {
    for (final permission in NotificationPermission.values) {
      testWidgets('writes nothing on the server ($permission)', (tester) async {
        os.permission = permission;
        await pump(tester);

        await markNotificationOptInOffered(widgetRef);

        expect(profiles.updateWrites, 0);
        expect(profiles.optInWrites, 0);
        expect(profile(), wishes);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(AppConstants.keyNotificationModalShown), isTrue);
      });
    }
  });

  group('back from the system settings', () {
    testWidgets('allowed there: the answer is recorded; the first one turns '
        '„Neue Tipps" on, nothing else changes', (tester) async {
      os.permission = NotificationPermission.denied;
      await pump(
        tester,
        withProfile: wishes.copyWith(
          dailySummaryEnabled: false,
          testReminders: false,
        ),
      );
      expect(await turnOnReminders(widgetRef), RemindersTurnOn.settingsOpened);

      os.permission = NotificationPermission.granted;
      returnFromBackground();
      await tester.pump();
      await tester.pump();

      expect(profile().notificationOptInAt, isNotNull);
      expect(profile().pushEnabled, isTrue);
      expect(profile().remindersEnabled, isTrue);
      expect(profile().dailySummaryEnabled, isFalse);
      expect(profile().testReminders, isFalse);
    });

    testWidgets('allowed there, meals and evening off: the first answer '
        'turns them on with „Neue Tipps"', (tester) async {
      os.permission = NotificationPermission.denied;
      await pump(tester, withProfile: wishes.withEveryTypeOff());
      await turnOnReminders(widgetRef);

      os.permission = NotificationPermission.granted;
      returnFromBackground();
      await tester.pump();
      await tester.pump();

      expect(profile().pushEnabled, isTrue);
      expect(profile().remindersEnabled, isTrue);
      expect(profile().dailySummaryEnabled, isTrue);
    });

    testWidgets('not allowed there: nothing written', (tester) async {
      os.permission = NotificationPermission.denied;
      await pump(tester);
      await turnOnReminders(widgetRef);

      returnFromBackground();
      await tester.pump();
      await tester.pump();

      expect(profiles.updateWrites, 0);
      expect(profiles.optInWrites, 0);
    });
  });

  group('notificationOptInMarkerProvider (first start of this build)', () {
    Future<void> listen(WidgetTester tester) async {
      final sub = container.listen(notificationOptInMarkerProvider, (_, _) {});
      addTearDown(sub.close);
      await tester.pump();
      await tester.pump();
    }

    /// The old build offered the opt-in on this device.
    const offered = {AppConstants.keyNotificationModalShown: true};

    testWidgets('an existing user (offered on this device by the old build) '
        'whose device allows them: recorded once, no switch written', (
      tester,
    ) async {
      await pump(tester, prefs: offered);
      await listen(tester);

      expect(profiles.optInWrites, 1);
      expect(profiles.updateWrites, 0);
      expect(profile().notificationOptInAt, isNotNull);
      expect(profile().pushEnabled, isFalse);

      // A later profile change does not record it again.
      await container
          .read(profileProvider.notifier)
          .updateProfile(profile().copyWith(remindersEnabled: false));
      await tester.pump();
      await tester.pump();
      expect(profiles.optInWrites, 1);
    });

    testWidgets('the OS does not allow them: nothing', (tester) async {
      for (final permission in [
        NotificationPermission.notDetermined,
        NotificationPermission.denied,
      ]) {
        os.permission = permission;
        await pump(tester, prefs: offered);
        await listen(tester);
        expect(profiles.optInWrites, 0, reason: '$permission');
      }
    });

    testWidgets('never offered on this device (a new user whose OS allows '
        'them by default): left to the opt-in', (tester) async {
      await pump(tester);
      await listen(tester);
      expect(profiles.optInWrites, 0);
    });

    testWidgets('„Später" on this build, then a restart with the OS allowing '
        'them: still not answered', (tester) async {
      await pump(tester);
      await listen(tester); // first start: not an existing user
      await markNotificationOptInOffered(widgetRef);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AppConstants.keyNotificationModalShown), isTrue);

      // The next cold start, with the prefs as they are now.
      final kept = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
      await pump(tester, prefs: kept);
      await listen(tester);

      expect(profiles.optInWrites, 0);
      expect(profile().notificationOptInAt, isNull);
    });

    testWidgets('another account signing in on this device later is not the '
        'existing user', (tester) async {
      await pump(tester, prefs: offered);
      await listen(tester);
      expect(profiles.optInWrites, 1);
      final prefs = await SharedPreferences.getInstance();
      final kept = {for (final k in prefs.getKeys()) k: prefs.get(k)!};

      final other = wishes.copyWith(userId: 'other-user');
      SharedPreferences.setMockInitialValues(kept);
      profiles = FakeProfileRepository()..seedProfile(other);
      container = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue('other-user'),
          notificationRepositoryProvider.overrideWithValue(os),
          profileRepositoryProvider.overrideWithValue(profiles),
          profileProviderSeededWith(other),
        ],
      );
      addTearDown(container.dispose);
      await listen(tester);

      expect(profiles.optInWrites, 0);
    });

    testWidgets('an account with the marker loads first, then „Später", then '
        'another account without it: not the existing user', (tester) async {
      // A (answered on another phone) on this build: the snapshot is taken.
      await pump(
        tester,
        withProfile: wishes.copyWith(
          notificationOptInAt: DateTime.utc(2026, 11, 1),
        ),
      );
      await listen(tester);
      await markNotificationOptInOffered(widgetRef);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AppConstants.keyNotificationModalShown), isTrue);
      final kept = {for (final k in prefs.getKeys()) k: prefs.get(k)!};

      // B, without the marker, whose device allows them.
      final other = wishes.copyWith(userId: 'other-user');
      SharedPreferences.setMockInitialValues(kept);
      profiles = FakeProfileRepository()..seedProfile(other);
      container = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue('other-user'),
          notificationRepositoryProvider.overrideWithValue(os),
          profileRepositoryProvider.overrideWithValue(profiles),
          profileProviderSeededWith(other),
        ],
      );
      addTearDown(container.dispose);
      await listen(tester);

      expect(profiles.optInWrites, 0);
    });

    testWidgets('already answered: nothing', (tester) async {
      await pump(
        tester,
        prefs: offered,
        withProfile: wishes.copyWith(
          notificationOptInAt: DateTime.utc(2026, 11, 1),
        ),
      );
      await listen(tester);
      expect(profiles.optInWrites, 0);
    });
  });

  group('„Neue Tipps" at the first grant (R-T5-26)', () {
    /// The follow-ups app.dart keeps running.
    Future<void> listen(WidgetTester tester) async {
      final sub = container.listen(notificationOptInMarkerProvider, (_, _) {});
      addTearDown(sub.close);
      await tester.pump();
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
    }

    Future<void> declineFirst(WidgetTester tester, {UserProfile? with_}) async {
      os
        ..permission = NotificationPermission.notDetermined
        ..grantOnRequest = false;
      await pump(tester, withProfile: with_);
      await listen(tester);
      expect(await enableReminders(widgetRef), isFalse);
      await settle(tester);
      // A decline writes no switch.
      expect(profile().pushEnabled, (with_ ?? wishes).pushEnabled);
    }

    testWidgets('declined, then allowed in the system settings: „Neue Tipps" '
        'turns on once', (tester) async {
      await declineFirst(tester);

      os.permission = NotificationPermission.granted;
      returnFromBackground();
      await settle(tester);

      expect(profile().pushEnabled, isTrue);
      expect(profiles.storedProfile!.pushEnabled, isTrue);
      expect(profile().remindersEnabled, isTrue);

      // Once: switched off again, a later grant leaves it off.
      await container
          .read(profileProvider.notifier)
          .updateWith((p) => p.copyWith(pushEnabled: false));
      os.permission = NotificationPermission.denied;
      returnFromBackground();
      await settle(tester);
      os.permission = NotificationPermission.granted;
      returnFromBackground();
      await settle(tester);
      expect(profile().pushEnabled, isFalse);
    });

    testWidgets('declined with meals and evening off, allowed later: every '
        'type turns on (R-T5-16)', (tester) async {
      await declineFirst(tester, with_: wishes.withEveryTypeOff());

      os.permission = NotificationPermission.granted;
      returnFromBackground();
      await settle(tester);

      expect(profile().pushEnabled, isTrue);
      expect(profile().remindersEnabled, isTrue);
      expect(profile().dailySummaryEnabled, isTrue);
    });

    testWidgets('declined, „Neue Tipps" switched off in the centre, allowed '
        'later: it stays off', (tester) async {
      await declineFirst(tester, with_: wishes.copyWith(pushEnabled: true));
      await clearPushOnAtGrant(widgetRef);
      await container
          .read(profileProvider.notifier)
          .updateWith((p) => p.copyWith(pushEnabled: false));

      os.permission = NotificationPermission.granted;
      returnFromBackground();
      await settle(tester);

      expect(profile().pushEnabled, isFalse);
    });

    testWidgets('allowed on the first answer: nothing left for a later grant', (
      tester,
    ) async {
      os.permission = NotificationPermission.notDetermined;
      await pump(tester);
      await listen(tester);
      expect(await enableReminders(widgetRef), isTrue);
      await settle(tester);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where(
          (k) => k.startsWith(AppConstants.keyPushOnAtGrantPrefix),
        ),
        isEmpty,
      );
    });

    testWidgets('„Später": no pending prefs at all', (tester) async {
      os.permission = NotificationPermission.notDetermined;
      await pump(tester);
      await listen(tester);
      await markNotificationOptInOffered(widgetRef);
      os.permission = NotificationPermission.granted;
      returnFromBackground();
      await settle(tester);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where(
          (k) =>
              k.startsWith(AppConstants.keyPushOnAtGrantPrefix) ||
              k.startsWith(AppConstants.keyOptInPendingPrefix),
        ),
        isEmpty,
      );
      expect(profiles.optInWrites, 0);
      expect(profiles.updateWrites, 0);
    });
  });

  group('a failed opt-in marker write', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
    }

    testWidgets('is kept on this device and retried once the app is back; '
        'dropped once written', (tester) async {
      os
        ..permission = NotificationPermission.notDetermined
        ..grantOnRequest = false;
      await pump(tester);
      final sub = container.listen(notificationOptInMarkerProvider, (_, _) {});
      addTearDown(sub.close);
      await settle(tester);
      profiles.optInError = Exception('offline');

      expect(await enableReminders(widgetRef), isFalse);
      expect(profile().notificationOptInAt, isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool('${AppConstants.keyOptInPendingPrefix}$testUserId'),
        isTrue,
      );

      profiles.optInError = null;
      returnFromBackground();
      await settle(tester);

      expect(profiles.storedProfile!.notificationOptInAt, isNotNull);
      expect(profile().notificationOptInAt, isNotNull);
      expect(
        prefs.getBool('${AppConstants.keyOptInPendingPrefix}$testUserId'),
        isNull,
      );
    });

    testWidgets('is retried on the next load, also without the old build\'s '
        'snapshot', (tester) async {
      os
        ..permission = NotificationPermission.notDetermined
        ..grantOnRequest = false;
      await pump(tester);
      profiles.optInError = Exception('offline');
      expect(await enableReminders(widgetRef), isFalse);
      final prefs = await SharedPreferences.getInstance();
      final kept = {for (final k in prefs.getKeys()) k: prefs.get(k)!}
        ..remove(AppConstants.keyNotificationOptInExistingUser);

      // The next cold start, the server reachable again.
      await pump(tester, prefs: kept);
      final sub = container.listen(notificationOptInMarkerProvider, (_, _) {});
      addTearDown(sub.close);
      await settle(tester);

      expect(profiles.optInWrites, 1);
      expect(profiles.storedProfile!.notificationOptInAt, isNotNull);
    });
  });

  group('pushTokenRegistrationProvider', () {
    test('signed in, allowed later (the system settings or the app): '
        'registered once', () async {
      os.permission = NotificationPermission.notDetermined;
      final c = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue(testUserId),
          notificationRepositoryProvider.overrideWithValue(os),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(pushTokenRegistrationProvider, (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 0);

      os.permission = NotificationPermission.granted;
      c.invalidate(notificationPermissionProvider);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 1);

      // Read again (back in the foreground), still allowed: no second one.
      c.invalidate(notificationPermissionProvider);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 1);
    });

    test('a failed registration is retried at the next foreground, once '
        'it succeeds no more', () async {
      os.permission = NotificationPermission.granted;
      os.tokenRegistrationOk = false;
      final c = ProviderContainer.test(
        overrides: [
          currentUserIdProvider.overrideWithValue(testUserId),
          notificationRepositoryProvider.overrideWithValue(os),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(pushTokenRegistrationProvider, (_, _) {});
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 1);

      os.tokenRegistrationOk = true;
      c.invalidate(notificationPermissionProvider);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 2);

      c.invalidate(notificationPermissionProvider);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 2);
    });

    test('a sign-in registers the token; a sign-out does not', () async {
      final user = SwitchableUserId(null);
      final c = ProviderContainer.test(
        overrides: [
          user.override,
          notificationRepositoryProvider.overrideWithValue(os),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(pushTokenRegistrationProvider, (_, _) {});
      addTearDown(sub.close);
      expect(os.tokenRegistrations, 0);

      user.set(c, testUserId);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 1);

      user.set(c, null);
      await pumpEventQueue();
      expect(os.tokenRegistrations, 1);

      user.set(c, 'other-user');
      await pumpEventQueue();
      expect(os.tokenRegistrations, 2);
    });
  });
}
