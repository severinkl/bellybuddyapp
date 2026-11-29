// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/registration_gate_provider.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/dashboard/dashboard_screen.dart';
import 'package:belly_buddy/screens/health_consent/health_consent_screen.dart';
import 'package:belly_buddy/screens/registration/registration_wizard_screen.dart';
import 'package:belly_buddy/screens/registration/steps/steps.dart';
import 'package:belly_buddy/widgets/common/bb_social_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app_host.dart';
import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/reduce_motion.dart';

const _resume = '${RoutePaths.registration}?resume=1';

Uri _location(ProviderContainer container) =>
    container.read(routerProvider).routerDelegate.currentConfiguration.uri;

Future<ProviderContainer> _pumpHost(
  WidgetTester tester, {
  required FakeAuthRepository auth,
  required FakeProfileRepository profiles,
  FakeBuddyRepository? buddies,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  reduceMotion(tester);
  final container = ProviderContainer.test(
    overrides: baseOverrides(auth: auth, profiles: profiles, buddies: buddies),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const AppTestHost(followAuth: true),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// A profile repository whose reads take [delay] (a slow network), or
/// fail after it while [fail] is set.
class _SlowProfiles extends FakeProfileRepository {
  _SlowProfiles(this.delay);

  final Duration delay;
  bool fail = false;

  @override
  Future<UserProfile?> getProfile(String userId) async {
    await Future<void>.delayed(delay);
    if (fail) throw Exception('profile read failed');
    return super.getProfile(userId);
  }
}

/// A profile repository whose reads never answer.
class _HangingProfiles extends FakeProfileRepository {
  @override
  Future<UserProfile?> getProfile(String userId) =>
      Completer<UserProfile?>().future;
}

/// Signs in with Google from the auth screen („Ich habe schon ein Konto")
/// and pumps frames over [total], expecting no frame of Home.
Future<void> _signInWithGoogleExpectingNoHome(
  WidgetTester tester,
  ProviderContainer container, {
  required Duration total,
}) async {
  container.read(routerProvider).go(RoutePaths.auth);
  await tester.pumpAndSettle();
  await tester.tap(
    find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
  );
  const frame = Duration(milliseconds: 100);
  for (var t = Duration.zero; t < total; t += frame) {
    await tester.pump(frame);
    expect(
      find.byType(DashboardScreen, skipOffstage: false),
      findsNothing,
      reason: 'Home showed after $t',
    );
  }
}

void main() {
  setUp(() {
    // Keep the dashboard's notification opt-in dialog out of the way.
    SharedPreferences.setMockInitialValues({
      AppConstants.keyNotificationModalShown: true,
    });
  });

  group('registrationRedirect', () {
    final unregistered = testUserProfile(registered: false);

    String? redirect({
      bool authenticated = true,
      UserProfile? profile,
      bool profileLoaded = true,
      bool inProgress = false,
      String path = RoutePaths.dashboard,
    }) => registrationRedirect(
      authenticated: authenticated,
      profile: profile,
      profileLoaded: profileLoaded,
      inProgress: inProgress,
      path: path,
    );

    test('an unregistered profile goes to the resumed wizard', () {
      expect(redirect(profile: unregistered), _resume);
      expect(redirect(profile: unregistered, path: RoutePaths.auth), _resume);
      expect(
        redirect(profile: unregistered, path: RoutePaths.healthConsent),
        _resume,
      );
    });

    test('no profile row at all counts as unregistered', () {
      expect(redirect(profile: null), _resume);
    });

    test('a registered profile stays', () {
      expect(redirect(profile: testUserProfile()), isNull);
    });

    test('nothing while signed out, loading, running or on the wizard', () {
      expect(redirect(authenticated: false, profile: unregistered), isNull);
      expect(redirect(profileLoaded: false, profile: unregistered), isNull);
      expect(redirect(inProgress: true, profile: unregistered), isNull);
      expect(
        redirect(profile: unregistered, path: RoutePaths.registration),
        isNull,
      );
    });
  });

  group('Registration gate', () {
    testWidgets('an old complete user (registeredAt set) goes straight to '
        'Home', (tester) async {
      final container = await _pumpHost(
        tester,
        auth: FakeAuthRepository(),
        profiles: FakeProfileRepository()..seedProfile(testUserProfile()),
      );

      expect(_location(container).path, RoutePaths.dashboard);
      expect(find.byType(DashboardScreen), findsOneWidget);
      expect(find.byType(RegistrationWizardScreen), findsNothing);
    });

    testWidgets('a signed-in user who never finished the wizard resumes it, '
        'from anywhere', (tester) async {
      final container = await _pumpHost(
        tester,
        auth: FakeAuthRepository(),
        profiles: FakeProfileRepository()
          ..seedProfile(testUserProfile(registered: false)),
      );

      expect(_location(container).toString(), _resume);
      for (final path in [
        RoutePaths.dashboard,
        RoutePaths.settings,
        RoutePaths.healthConsent,
      ]) {
        container.read(routerProvider).go(path);
        await tester.pumpAndSettle();
        expect(_location(container).toString(), _resume);
      }
      expect(find.byType(RegistrationWizardScreen), findsOneWidget);
    });

    testWidgets('an unregistered user without consent resumes the wizard, '
        'not the consent screen', (tester) async {
      final container = await _pumpHost(
        tester,
        auth: FakeAuthRepository(),
        profiles: FakeProfileRepository()..simulateTriggerRow(),
      );

      expect(_location(container).toString(), _resume);
      expect(find.byType(HealthConsentScreen), findsNothing);
      // The consent is asked inside the wizard.
      await tester.tap(find.byKey(RegistrationWizardScreen.nextButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(HealthConsentStep.titleKey), findsOneWidget);
    });

    testWidgets('new social account from auth screen lands in '
        '/registration?resume=1', (tester) async {
      final profiles = FakeProfileRepository();
      final auth = FakeAuthRepository(
        signedIn: false,
        signInEmail: 'new@example.com',
      )..onSignedIn = (_) => profiles.simulateTriggerRow();
      final container = await _pumpHost(
        tester,
        auth: auth,
        profiles: profiles,
        buddies: FakeBuddyRepository(),
      );
      container.read(routerProvider).go(RoutePaths.auth);
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pumpAndSettle();

      expect(_location(container).toString(), _resume);
      expect(find.byType(RegistrationWizardScreen), findsOneWidget);
      expect(find.byKey(BuddyNameStep.titleKey), findsOneWidget);
      expect(find.byType(DashboardScreen), findsNothing);
    });

    testWidgets('new social account on a slow network (profile read longer '
        'than the Buddy gate\'s wait): never Home, then the resumed wizard', (
      tester,
    ) async {
      final profiles = _SlowProfiles(const Duration(seconds: 5));
      final auth = FakeAuthRepository(
        signedIn: false,
        signInEmail: 'new@example.com',
      )..onSignedIn = (_) => profiles.simulateTriggerRow();
      final container = await _pumpHost(
        tester,
        auth: auth,
        profiles: profiles,
        buddies: FakeBuddyRepository(),
      );

      await _signInWithGoogleExpectingNoHome(
        tester,
        container,
        total: const Duration(seconds: 6),
      );
      await tester.pumpAndSettle();

      expect(_location(container).toString(), _resume);
      expect(find.byType(RegistrationWizardScreen), findsOneWidget);
    });

    testWidgets('a profile read that never answers holds the app only up to '
        'the profile wait, then releases', (tester) async {
      final container = await _pumpHost(
        tester,
        auth: FakeAuthRepository(signedIn: false),
        profiles: _HangingProfiles(),
        buddies: FakeBuddyRepository(),
      );

      await _signInWithGoogleExpectingNoHome(
        tester,
        container,
        total:
            AppConstants.profileGateMaxWait - const Duration(milliseconds: 500),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 100));

      expect(_location(container).path, RoutePaths.dashboard);
    });

    testWidgets('a failed profile read after sign-in never blocks the app', (
      tester,
    ) async {
      final profiles = _SlowProfiles(const Duration(seconds: 1))
        ..seedProfile(testUserProfile())
        ..fail = true;
      final container = await _pumpHost(
        tester,
        auth: FakeAuthRepository(signedIn: false),
        profiles: profiles,
        buddies: FakeBuddyRepository(),
      );
      container.read(routerProvider).go(RoutePaths.auth);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(_location(container).path, RoutePaths.dashboard);
      // Let Home's own (slow) profile read finish.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });
  });
}
