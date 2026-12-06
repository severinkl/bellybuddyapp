// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/health_consent_provider.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/providers/upgrade_gate_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/health_consent/health_consent_screen.dart';
import 'package:belly_buddy/screens/registration/steps/auth_step.dart';
import 'package:belly_buddy/screens/upgrade/upgrade_required_screen.dart';
import 'package:belly_buddy/widgets/common/bb_password_field.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_host.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/registration_driver.dart';
import '../helpers/reduce_motion.dart';

/// A profile repository whose first [getProfile] call blocks until
/// [release] is called, to observe the router while the profile loads.
class _SlowProfileRepository extends FakeProfileRepository {
  final _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<UserProfile?> getProfile(String userId) async {
    await _gate.future;
    return super.getProfile(userId);
  }
}

/// A profile repository whose [createProfile] (the registration's upsert)
/// waits for [release].
class _SlowUpsertProfileRepository extends FakeProfileRepository {
  final _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<void> createProfile(String userId, UserProfile profile) async {
    await _gate.future;
    return super.createProfile(userId, profile);
  }
}

List<Override> _overrides({
  required FakeProfileRepository profiles,
  bool signedIn = true,
  UpgradeDecision decision = UpgradeDecision.ok,
  FakeBuddyRepository? buddies,
}) => baseOverrides(
  auth: FakeAuthRepository(signedIn: signedIn),
  profiles: profiles,
  buddies: buddies,
  decision: decision,
);

String _currentPath(ProviderContainer container) =>
    container.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

Future<ProviderContainer> _pumpHost(
  WidgetTester tester,
  List<Override> overrides, {
  bool followAuth = false,
  bool settle = true,
}) async {
  final container = ProviderContainer.test(overrides: overrides);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: AppTestHost(followAuth: followAuth),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // The app waits on /loading for the profile (its spinner never
    // settles).
    await tester.pump(AppConstants.buddyGateMaxWait * 2);
  }
  return container;
}

FakeProfileRepository _profilesWith(UserProfile profile) =>
    FakeProfileRepository()..seedProfile(profile);

void main() {
  setUp(() {
    // Keep the dashboard's notification opt-in dialog out of the way.
    SharedPreferences.setMockInitialValues({
      AppConstants.keyNotificationModalShown: true,
    });
  });

  group('Health consent gate', () {
    testWidgets('signed-in user without consent lands on the consent screen '
        'and cannot navigate away', (tester) async {
      final container = await _pumpHost(
        tester,
        _overrides(
          profiles: _profilesWith(testUserProfile(hasHealthConsent: false)),
        ),
      );

      expect(container.read(healthConsentRequiredProvider), isTrue);
      expect(_currentPath(container), RoutePaths.healthConsent);
      expect(find.byType(HealthConsentScreen), findsOneWidget);
      // A first consent: no word of an update.
      expect(find.textContaining('aktualisiert'), findsNothing);

      final router = container.read(routerProvider);
      for (final route in [
        RoutePaths.dashboard,
        RoutePaths.recommendations,
        RoutePaths.settings,
        RoutePaths.welcome,
      ]) {
        router.go(route);
        await tester.pumpAndSettle();
        expect(_currentPath(container), RoutePaths.healthConsent);
      }
      expect(find.byType(HealthConsentScreen), findsOneWidget);
    });

    testWidgets('an outdated privacy policy version triggers the gate', (
      tester,
    ) async {
      final container = await _pumpHost(
        tester,
        _overrides(
          profiles: _profilesWith(
            testUserProfile(privacyPolicyVersion: '2020-01-01'),
          ),
        ),
      );

      expect(_currentPath(container), RoutePaths.healthConsent);
      expect(find.byType(HealthConsentScreen), findsOneWidget);
    });

    testWidgets('a consent to the policy of 22.11.2026 is asked again, with '
        'the update line; accepting stores 2027-01-15 and lifts the gate', (
      tester,
    ) async {
      final profiles = _profilesWith(
        testUserProfile(privacyPolicyVersion: '2026-11-22'),
      );
      final container = await _pumpHost(tester, _overrides(profiles: profiles));

      expect(container.read(healthConsentRequiredProvider), isTrue);
      expect(_currentPath(container), RoutePaths.healthConsent);
      expect(
        find.text(
          'Wir haben unsere Datenschutzerklärung aktualisiert '
          '(Stand 15.01.2027).',
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(HealthConsentScreen.consentCheckboxKey),
      );
      await tester.tap(find.byKey(HealthConsentScreen.consentCheckboxKey));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(HealthConsentScreen.acceptButtonKey),
      );
      await tester.tap(find.byKey(HealthConsentScreen.acceptButtonKey));
      // While the screen leaves, the line stays: the text does not jump.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(HealthConsentScreen), findsOneWidget);
      expect(find.text(HealthConsentScreen.policyUpdated), findsOneWidget);
      await tester.pumpAndSettle();

      expect(profiles.acceptHealthConsentCount, 1);
      expect(profiles.storedProfile!.privacyPolicyVersion, '2027-01-15');
      expect(container.read(healthConsentRequiredProvider), isFalse);
      expect(_currentPath(container), RoutePaths.dashboard);

      container.read(routerProvider).go(RoutePaths.diary);
      await tester.pumpAndSettle();
      expect(_currentPath(container), RoutePaths.diary);
    });

    testWidgets('a current consent passes and /health-consent is '
        'unreachable', (tester) async {
      final container = await _pumpHost(
        tester,
        _overrides(profiles: _profilesWith(testUserProfile())),
      );

      expect(container.read(healthConsentRequiredProvider), isFalse);
      expect(_currentPath(container), RoutePaths.dashboard);

      container.read(routerProvider).go(RoutePaths.healthConsent);
      await tester.pumpAndSettle();
      expect(_currentPath(container), RoutePaths.dashboard);
    });

    testWidgets('accepting writes both fields and leaves the gate', (
      tester,
    ) async {
      final profiles = _profilesWith(testUserProfile(hasHealthConsent: false));
      final container = await _pumpHost(tester, _overrides(profiles: profiles));
      expect(_currentPath(container), RoutePaths.healthConsent);

      await tester.ensureVisible(
        find.byKey(HealthConsentScreen.consentCheckboxKey),
      );
      await tester.tap(find.byKey(HealthConsentScreen.consentCheckboxKey));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(HealthConsentScreen.acceptButtonKey),
      );
      await tester.tap(find.byKey(HealthConsentScreen.acceptButtonKey));
      await tester.pumpAndSettle();

      expect(profiles.acceptHealthConsentCount, 1);
      final stored = profiles.storedProfile!;
      expect(stored.healthConsentAt, isNotNull);
      expect(stored.healthConsentAt!.isUtc, isTrue);
      expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);

      final loaded = container.read(profileProvider).value!;
      expect(loaded.healthConsentAt, isNotNull);
      expect(loaded.privacyPolicyVersion, AppConstants.privacyPolicyVersion);

      expect(container.read(healthConsentRequiredProvider), isFalse);
      expect(_currentPath(container), RoutePaths.dashboard);
      expect(find.byType(HealthConsentScreen), findsNothing);

      // The gate stays lifted when the dashboard reloads the profile.
      container.read(routerProvider).go(RoutePaths.diary);
      await tester.pumpAndSettle();
      expect(_currentPath(container), RoutePaths.diary);
    });

    testWidgets('signed-out users are not gated', (tester) async {
      reduceMotion(tester);
      final container = await _pumpHost(
        tester,
        _overrides(
          signedIn: false,
          profiles: _profilesWith(testUserProfile(hasHealthConsent: false)),
        ),
      );

      expect(container.read(healthConsentRequiredProvider), isFalse);
      expect(_currentPath(container), RoutePaths.welcome);

      final router = container.read(routerProvider);
      for (final route in [RoutePaths.auth, RoutePaths.registration]) {
        router.go(route);
        await tester.pumpAndSettle();
        expect(_currentPath(container), route);
      }

      router.go(RoutePaths.healthConsent);
      await tester.pumpAndSettle();
      expect(_currentPath(container), RoutePaths.welcome);
    });

    testWidgets('a user who just registered is not gated', (tester) async {
      // The wizard's chip steps need more room than the 800x600 default.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      reduceMotion(tester);

      final profiles = FakeProfileRepository();
      final container = await _pumpHost(
        tester,
        _overrides(
          signedIn: false,
          profiles: profiles,
          // A new user: no Buddy yet.
          buddies: FakeBuddyRepository(),
        ),
      );
      container.read(routerProvider).go(RoutePaths.registration);
      await tester.pumpAndSettle();

      await advanceToAuthStep(tester);
      await tester.enterText(
        find.byKey(AuthStep.emailFieldKey),
        'new@example.com',
      );
      await tester.enterText(
        find.byKey(BbPasswordField.passwordFieldKey),
        'TestPassword123',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AuthStep.submitButtonKey));
      await tester.pumpAndSettle();

      final stored = profiles.storedProfile!;
      expect(stored.healthConsentAt, isNotNull);
      expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
      expect(container.read(healthConsentRequiredProvider), isFalse);
      // The wizard hands over to the Buddy onboarding, not the consent gate.
      expect(_currentPath(container), RoutePaths.buddyOnboarding);
      expect(find.byType(HealthConsentScreen), findsNothing);
    });

    testWidgets('trigger row arriving mid-wizard does not redirect to '
        'consent', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      reduceMotion(tester);

      // Core creates an empty row (no consent) as the account is created;
      // the sign-in's fetch loads it while the wizard's upsert still runs.
      final profiles = _SlowUpsertProfileRepository();
      final auth = FakeAuthRepository(signedIn: false)
        ..onSignedIn = ((_) => profiles.simulateTriggerRow())
        ..signUpDelay = const Duration(milliseconds: 50);
      final container = await _pumpHost(
        tester,
        baseOverrides(
          auth: auth,
          profiles: profiles,
          buddies: FakeBuddyRepository(),
        ),
        followAuth: true,
      );
      container.read(routerProvider).go(RoutePaths.registration);
      await tester.pumpAndSettle();

      await advanceToAuthStep(tester);
      await tester.enterText(
        find.byKey(AuthStep.emailFieldKey),
        'new@example.com',
      );
      await tester.enterText(
        find.byKey(BbPasswordField.passwordFieldKey),
        'TestPassword123',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AuthStep.submitButtonKey));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // The empty row is loaded and lacks a consent: still the wizard.
      final loaded = container.read(profileProvider).value;
      expect(loaded, isNotNull);
      expect(loaded!.healthConsentAt, isNull);
      expect(_currentPath(container), RoutePaths.registration);
      expect(find.byType(HealthConsentScreen), findsNothing);

      profiles.release();
      await tester.pumpAndSettle();

      expect(_currentPath(container), RoutePaths.buddyOnboarding);
      expect(find.byType(HealthConsentScreen), findsNothing);
      final stored = profiles.storedProfile!;
      expect(stored.registeredAt, isNotNull);
      expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
    });

    testWidgets('signing out from the consent screen reaches sign-in', (
      tester,
    ) async {
      final container = await _pumpHost(
        tester,
        _overrides(
          profiles: _profilesWith(testUserProfile(hasHealthConsent: false)),
        ),
      );
      expect(_currentPath(container), RoutePaths.healthConsent);

      await tester.ensureVisible(find.text('Abmelden'));
      await tester.tap(find.text('Abmelden'));
      await tester.pumpAndSettle();

      expect(_currentPath(container), RoutePaths.auth);
      expect(find.byType(HealthConsentScreen), findsNothing);
    });

    testWidgets('the gate waits for the profile instead of flashing', (
      tester,
    ) async {
      final profiles = _SlowProfileRepository()
        ..seedProfile(testUserProfile(hasHealthConsent: false));
      final container = await _pumpHost(
        tester,
        _overrides(profiles: profiles),
        settle: false,
      );

      // Profile still loading: no consent screen yet.
      expect(container.read(profileProvider).isLoading, isTrue);
      expect(container.read(healthConsentRequiredProvider), isFalse);
      expect(find.byType(HealthConsentScreen), findsNothing);

      profiles.release();
      await tester.pumpAndSettle();

      expect(_currentPath(container), RoutePaths.healthConsent);
      expect(find.byType(HealthConsentScreen), findsOneWidget);
    });

    testWidgets('the upgrade hard gate wins over the consent gate', (
      tester,
    ) async {
      final container = await _pumpHost(
        tester,
        _overrides(
          decision: UpgradeDecision.hardGate,
          profiles: _profilesWith(testUserProfile(hasHealthConsent: false)),
        ),
      );

      expect(container.read(healthConsentRequiredProvider), isTrue);
      expect(container.read(hardGateActiveProvider), isTrue);
      expect(_currentPath(container), RoutePaths.upgradeRequired);
      expect(find.byType(UpgradeRequiredScreen), findsOneWidget);

      final router = container.read(routerProvider);
      for (final route in [RoutePaths.healthConsent, RoutePaths.dashboard]) {
        router.go(route);
        await tester.pumpAndSettle();
        expect(_currentPath(container), RoutePaths.upgradeRequired);
      }
      expect(find.byType(HealthConsentScreen), findsNothing);
    });
  });
}
