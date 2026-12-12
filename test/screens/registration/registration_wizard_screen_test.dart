// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:belly_buddy/config/buddy_reactions.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/config/symptom_options.dart';
import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/router/app_router.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/buddy/buddy_onboarding_screen.dart';
import 'package:belly_buddy/screens/health_consent/widgets/health_consent_content.dart';
import 'package:belly_buddy/screens/registration/registration_wizard_screen.dart';
import 'package:belly_buddy/screens/registration/steps/steps.dart';
import 'package:belly_buddy/screens/registration/steps/email_capture_step.dart';
import 'package:belly_buddy/screens/registration/widgets/buddy_step_host.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/auth_repository.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';
import 'package:belly_buddy/widgets/buddy/buddy.dart';
import 'package:belly_buddy/widgets/common/bb_password_field.dart';
import 'package:belly_buddy/widgets/common/bb_scroll_picker.dart';
import 'package:belly_buddy/widgets/common/bb_social_button.dart';
import 'package:belly_buddy/widgets/common/mascot_image.dart';
import 'package:belly_buddy/utils/error_copy.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/registration_driver.dart';
import '../../helpers/riverpod_helpers.dart';
import '../../helpers/reduce_motion.dart';

List<Override> _overrides() => [
  authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
  profileRepositoryProvider.overrideWithValue(FakeProfileRepository()),
  currentUserIdProvider.overrideWithValue(null),
];

/// The Gender and Diet steps use column layouts with chips that need more
/// vertical room than the default 800x600 test viewport provides.
void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// A phone of [size] logical pixels (device pixel ratio 1).
void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Opens a keyboard of [height] (the field must already have focus).
Future<void> _openKeyboard(WidgetTester tester, double height) async {
  tester.view.viewInsets = FakeViewPadding(bottom: height);
  addTearDown(tester.view.resetViewInsets);
  await tester.pumpAndSettle();
}

/// Runs [body] while ignoring the horizontal overflow of the social
/// buttons' and password hints' rows: the test font is much wider than the
/// app's, so at phone widths those rows overflow in tests only.
Future<void> _withTestFontRows(Future<void> Function() body) async {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.toString();
    final testFontRow =
        text.contains('overflowed by') &&
        text.contains('on the right') &&
        (text.contains('bb_social_button.dart') ||
            text.contains('bb_password_hint.dart'));
    if (!testFontRow) original?.call(details);
  };
  try {
    await body();
  } finally {
    FlutterError.onError = original;
  }
}

/// The header above the steps (the Buddy and his bubble).
double _headerHeight(WidgetTester tester) =>
    tester.getSize(find.byKey(BuddyStepHost.headerKey)).height;

/// The full header's height: the Buddy's, at his header width.
const _fullHeader = AppConstants.buddyWizardBuddyWidth / kBuddyStageAspect;

Future<void> _pumpWizard(WidgetTester tester) async {
  _tallView(tester);
  await tester.pumpWithProviders(
    const RegistrationWizardScreen(),
    overrides: _overrides(),
  );
  await tester.pumpAndSettle();
}

/// The wizard's Buddy (one header hosts every step).
BuddyController _buddy(WidgetTester tester) =>
    tester.widget<AnimatedBuddy>(find.byType(AnimatedBuddy)).controller;

BuddyLine _line(String key) => kWizardReactions[key]!;

/// The catalog lines of [key] with `{name}` filled in.
List<String> _lines(String key, {String name = 'Buddy'}) => [
  for (final line in _line(key).lines) line.replaceAll('{name}', name),
];

Future<void> _tapNext(WidgetTester tester) async {
  await tester.tap(find.byKey(RegistrationWizardScreen.nextButtonKey));
  await tester.pumpAndSettle();
}

/// From the name step to the step titled [titleKey], picking the default
/// chip on gated steps.
Future<void> _walkTo(WidgetTester tester, Key titleKey) async {
  await confirmRegistrationBuddyName(tester);
  await acceptRegistrationHealthConsent(tester);
  final picks = <Key, Key>{
    GenderStep.genderTitleKey: GenderStep.genderMaennlichKey,
    DietStep.dietTitleKey: DietStep.dietAllesKey,
  };
  for (final title in [
    BirthYearStep.birthYearTitleKey,
    GenderStep.genderTitleKey,
    HeightWeightStep.heightWeightTitleKey,
    DietStep.dietTitleKey,
    SymptomsStep.symptomsTitleKey,
    IntolerancesStep.intolerancesTitleKey,
  ]) {
    expect(find.byKey(title), findsOneWidget);
    if (title == titleKey) return;
    final pick = picks[title];
    if (pick != null) {
      await tester.tap(find.byKey(pick));
      await tester.pumpAndSettle();
    }
    await _tapNext(tester);
  }
}

/// A Buddy repository whose saves fail.
class _FailingBuddyRepository extends FakeBuddyRepository {
  @override
  Future<void> save(String userId, BuddyState state) async {
    saveCount++;
    throw Exception('save failed');
  }
}

/// A Buddy repository whose fetches never answer.
class _HangingBuddyRepository extends FakeBuddyRepository {
  @override
  Future<BuddyState?> fetch(String userId, {bool retry = true}) {
    fetchCount++;
    fetchRetries.add(retry);
    return Completer<BuddyState?>().future;
  }
}

/// A Buddy repository whose saves wait for [release].
class _SlowSaveBuddyRepository extends FakeBuddyRepository {
  final _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<void> save(String userId, BuddyState state) async {
    await _gate.future;
    return super.save(userId, state);
  }
}

class _RoutedWizard {
  _RoutedWizard(this.router, this.buddyRepo, this.profileRepo);

  final GoRouter router;
  final FakeBuddyRepository buddyRepo;
  final FakeProfileRepository profileRepo;

  String get path => router.routerDelegate.currentConfiguration.uri.path;
  String? get buddyName => buddyRepo.store[testUserId]?.name;
}

/// The wizard on `/registration` with stub routes for where it leads, a
/// signed-out [authRepo] and a Buddy repository to check the saved name.
Future<_RoutedWizard> _pumpRoutedWizard(
  WidgetTester tester, {
  FakeAuthRepository? authRepo,
  FakeBuddyRepository? buddyRepo,
  FakeProfileRepository? profileRepo,
}) async {
  _tallView(tester);
  final buddies = buddyRepo ?? FakeBuddyRepository();
  final profiles = profileRepo ?? FakeProfileRepository();
  final container = ProviderContainer.test(
    overrides: [
      authRepositoryProvider.overrideWithValue(
        authRepo ??
            FakeAuthRepository(signedIn: false, signInEmail: 'new@example.com'),
      ),
      profileRepositoryProvider.overrideWithValue(profiles),
      currentUserIdProvider.overrideWithValue(testUserId),
      buddyRepositoryProvider.overrideWithValue(buddies),
      entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
    ],
  );
  final router = GoRouter(
    initialLocation: RoutePaths.registration,
    routes: [
      GoRoute(
        path: RoutePaths.registration,
        builder: (_, _) => const RegistrationWizardScreen(),
      ),
      GoRoute(
        path: RoutePaths.buddyOnboarding,
        builder: (_, state) {
          final extra = state.extra;
          final entry = extra is BuddyOnboardingEntry ? extra.name : '-';
          return Scaffold(body: Text('onboarding:$entry'));
        },
      ),
      GoRoute(
        path: RoutePaths.dashboard,
        builder: (_, _) => const Scaffold(body: Text('dashboard-stub')),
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
  return _RoutedWizard(router, buddies, profiles);
}

Future<void> _signUpWithEmail(WidgetTester tester) async {
  await tester.enterText(find.byKey(AuthStep.emailFieldKey), 'new@example.com');
  await tester.enterText(
    find.byKey(BbPasswordField.passwordFieldKey),
    'TestPassword123',
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(AuthStep.submitButtonKey));
  await tester.pumpAndSettle();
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

/// A profile repository whose first [createProfile] (the registration's
/// upsert) fails.
class _FailOnceUpsertProfileRepository extends FakeProfileRepository {
  int createCount = 0;

  @override
  Future<void> createProfile(String userId, UserProfile profile) async {
    createCount++;
    if (createCount == 1) throw Exception('upsert failed');
    return super.createProfile(userId, profile);
  }
}

/// The app's own router and gates over [profiles] and [buddies], signed in
/// through [auth].
Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required FakeAuthRepository auth,
  required FakeProfileRepository profiles,
  required FakeBuddyRepository buddies,
}) async {
  _tallView(tester);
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

Uri _appLocation(ProviderContainer container) =>
    container.read(routerProvider).routerDelegate.currentConfiguration.uri;

/// From the resumed wizard's name step through its last profile step,
/// ticking the consent on the way when [consent] is asked; ends by tapping
/// the last step's button.
Future<void> _walkResumed(WidgetTester tester, {required bool consent}) async {
  await confirmRegistrationBuddyName(tester);
  if (consent) await acceptRegistrationHealthConsent(tester);
  expect(find.byKey(HealthConsentStep.titleKey), findsNothing);
  final picks = <Key, Key>{
    GenderStep.genderTitleKey: GenderStep.genderMaennlichKey,
    DietStep.dietTitleKey: DietStep.dietAllesKey,
  };
  for (final title in [
    BirthYearStep.birthYearTitleKey,
    GenderStep.genderTitleKey,
    HeightWeightStep.heightWeightTitleKey,
    DietStep.dietTitleKey,
    SymptomsStep.symptomsTitleKey,
    IntolerancesStep.intolerancesTitleKey,
  ]) {
    expect(find.byKey(title), findsOneWidget);
    final pick = picks[title];
    if (pick != null) {
      await tester.tap(find.byKey(pick));
      await tester.pumpAndSettle();
    }
    await _tapNext(tester);
  }
}

void main() {
  group('RegistrationWizardScreen', () {
    testWidgets('renders linear progress indicator', (tester) async {
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('renders Weiter button on first step', (tester) async {
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text('Weiter'), findsOneWidget);
    });

    testWidgets('renders Zur Anmeldung button', (tester) async {
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text('Zur Anmeldung'), findsOneWidget);
    });

    testWidgets('Weiter button is present and tappable', (tester) async {
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pump();

      expect(find.text('Weiter'), findsOneWidget);
      await tester.tap(find.text('Weiter'));
      await tester.pump(const Duration(milliseconds: 500));

      // After advancing, PageView moves to next step
      expect(find.byType(PageView), findsOneWidget);
    });
  });

  group('Health consent step', () {
    testWidgets('comes after the name and blocks "Weiter" until ticked', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();
      await confirmRegistrationBuddyName(tester);

      expect(find.byKey(HealthConsentStep.titleKey), findsOneWidget);
      // The host shows the Buddy; the step has no mascot of its own.
      expect(find.byType(MascotImage), findsNothing);
      expect(find.text(HealthConsentContent.consentText), findsOneWidget);
      expect(find.text('Datenschutzerklärung lesen'), findsOneWidget);
      expect(registrationNextEnabled(tester), isFalse);

      // Tapping the disabled button does not advance.
      await tester.tap(find.byKey(RegistrationWizardScreen.nextButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(HealthConsentStep.titleKey), findsOneWidget);
      expect(find.byKey(BirthYearStep.birthYearTitleKey), findsNothing);

      // Ticking and unticking toggles the button.
      final checkbox = find.byKey(HealthConsentContent.checkboxKey);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pump();
      expect(registrationNextEnabled(tester), isTrue);
      await tester.tap(checkbox);
      await tester.pump();
      expect(registrationNextEnabled(tester), isFalse);

      await tester.tap(checkbox);
      await tester.pump();
      await tester.tap(find.byKey(RegistrationWizardScreen.nextButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(BirthYearStep.birthYearTitleKey), findsOneWidget);
    });
  });

  group('Buddy name step', () {
    testWidgets('comes first, prefilled „Buddy", under the Buddy', (
      tester,
    ) async {
      await _pumpWizard(tester);

      expect(find.byKey(BuddyNameStep.titleKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(BuddyNameStep.fieldKey),
          matching: find.text('Buddy'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(BuddyStepHost.headerKey), findsOneWidget);
      expect(find.byType(AnimatedBuddy), findsOneWidget);
      expect(registrationNextEnabled(tester), isTrue);
      // He asks for his name right away.
      expect(_lines('name:intro'), contains(_buddy(tester).bubble));
    });

    testWidgets('a blank name disables „Weiter"', (tester) async {
      await _pumpWizard(tester);
      final field = find.byKey(BuddyNameStep.fieldKey);

      await tester.enterText(field, '');
      await tester.pump();
      expect(registrationNextEnabled(tester), isFalse);

      await tester.enterText(field, '   ');
      await tester.pump();
      expect(registrationNextEnabled(tester), isFalse);

      // Tapping the disabled button does not advance.
      await _tapNext(tester);
      expect(find.byKey(BuddyNameStep.titleKey), findsOneWidget);

      await tester.enterText(field, 'Bauchi');
      await tester.pump();
      expect(registrationNextEnabled(tester), isTrue);
    });

    testWidgets('confirming makes the Buddy cheer with his new name', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), ' Bauchi ');
      await tester.pump();
      await _tapNext(tester);

      final buddy = _buddy(tester);
      final confirmed = _line('name:confirmed');
      expect(find.byKey(HealthConsentStep.titleKey), findsOneWidget);
      expect(_lines('name:confirmed', name: 'Bauchi'), contains(buddy.bubble));
      expect(buddy.mood, confirmed.mood);
      expect(buddy.currentAction, confirmed.action);
      // The Buddy is called by his new name.
      expect(
        tester.widget<AnimatedBuddy>(find.byType(AnimatedBuddy)).name,
        'Bauchi',
      );
    });

    testWidgets(
      'the consent step then shows the Buddy\'s quiet line above it',
      (tester) async {
        // Ticking so the speech bubble renders what the Buddy says.
        AnimatedBuddy.tickerEnabled = true;
        addTearDown(() => AnimatedBuddy.tickerEnabled = false);
        _tallView(tester);
        await tester.pumpWithProviders(
          const RegistrationWizardScreen(),
          overrides: _overrides(),
        );
        await tester.pump();

        await tester.tap(find.byKey(RegistrationWizardScreen.nextButtonKey));
        await tester.pump();
        await tester.pump(AppConstants.animMedium);
        expect(find.byKey(HealthConsentStep.titleKey), findsOneWidget);

        await tester.pump(RegistrationWizardScreen.buddyFollowUpDelay);
        await tester.pump(AppConstants.animMedium);

        final consentLine = _line('consent:intro').lines.single;
        expect(consentLine, startsWith('Bevor du mir von deinem Bauch'));
        expect(_buddy(tester).bubble, consentLine);
        expect(find.text(consentLine), findsOneWidget);
      },
    );

    testWidgets('stays usable with the keyboard open on a small phone', (
      tester,
    ) async {
      _phone(tester, const Size(375, 667));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      final field = find.byKey(BuddyNameStep.fieldKey);
      await tester.showKeyboard(field);
      await _openKeyboard(tester, 260);

      // No overflow; the field scrolled above the keyboard and „Weiter"
      // is still reachable.
      expect(tester.takeException(), isNull);
      expect(field.hitTestable(), findsOneWidget);
      expect(tester.getRect(field).bottom, lessThanOrEqualTo(667 - 260));
      final next = find.byKey(RegistrationWizardScreen.nextButtonKey);
      expect(next.hitTestable(), findsOneWidget);
      expect(tester.getRect(next).bottom, lessThanOrEqualTo(667 - 260));

      await tester.enterText(field, 'Bauchi');
      await tester.pump();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.byKey(HealthConsentStep.titleKey), findsOneWidget);
    });
  });

  group('Header', () {
    testWidgets('the Buddy stands left of his bubble, right under the '
        'progress bar, and no headline repeats his question', (tester) async {
      _phone(tester, const Size(393, 852));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();
      await confirmRegistrationBuddyName(tester);
      await acceptRegistrationHealthConsent(tester);
      await tester.pump(RegistrationWizardScreen.buddyFollowUpDelay);
      await tester.pumpAndSettle();

      expect(_headerHeight(tester), closeTo(_fullHeader, 0.5));
      final buddy = tester.getRect(find.byType(AnimatedBuddy));
      final bubble = tester.getRect(find.byType(BuddySpeechBubble));
      final header = tester.getRect(find.byKey(BuddyStepHost.headerKey));
      expect(buddy.width, AppConstants.buddyWizardBuddyWidth);
      expect(buddy.top, header.top);
      expect(bubble.left, greaterThanOrEqualTo(buddy.right));
      expect(bubble.top, greaterThanOrEqualTo(header.top));
      expect(bubble.bottom, lessThanOrEqualTo(header.bottom));
      // Right under the progress bar.
      final progress = tester.getRect(find.byType(LinearProgressIndicator));
      expect(header.top - progress.bottom, lessThanOrEqualTo(8));

      // The bubble asks; the step only labels its input.
      final question = _line('step:birthYear').lines.single;
      expect(_buddy(tester).bubble, question);
      expect(find.text(question), findsOneWidget);
      expect(find.text('Wann wurdest du geboren?'), findsNothing);
      expect(find.text('GEBURTSJAHR'), findsOneWidget);
    });

    testWidgets('a short screen keeps the full header and scrolls', (
      tester,
    ) async {
      _phone(tester, const Size(320, 480));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      expect(_headerHeight(tester), closeTo(_fullHeader, 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('with the keyboard open the header shrinks to a smaller '
        'Buddy who keeps his bubble', (tester) async {
      _phone(tester, const Size(402, 874));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      await tester.showKeyboard(find.byKey(BuddyNameStep.fieldKey));
      await _openKeyboard(tester, 336);

      expect(
        _headerHeight(tester),
        AppConstants.buddyWizardCompactHeaderHeight,
      );
      expect(
        tester.getSize(find.byType(AnimatedBuddy)).height,
        AppConstants.buddyWizardCompactSize,
      );
      expect(tester.getSize(find.byType(BuddySpeechBubble)).height, isNonZero);
      final field = find.byKey(BuddyNameStep.fieldKey);
      expect(field.hitTestable(), findsOneWidget);
      expect(tester.getRect(field).bottom, lessThanOrEqualTo(874 - 336));

      // Closing the keyboard brings the full header back.
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(_headerHeight(tester), closeTo(_fullHeader, 0.5));
    });

    testWidgets('on a 393×852 phone all nine intolerances and „Weiter" show '
        'without scrolling', (tester) async {
      _phone(tester, const Size(393, 852));
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.resetPadding);
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();
      await _walkTo(tester, IntolerancesStep.intolerancesTitleKey);

      final next = find.byKey(RegistrationWizardScreen.nextButtonKey);
      expect(next.hitTestable(), findsOneWidget);
      final nextTop = tester.getRect(next).top;
      expect(AppConstants.intoleranceOptions, hasLength(9));
      for (final option in AppConstants.intoleranceOptions) {
        final chip = find.text(option);
        expect(chip.hitTestable(), findsOneWidget, reason: option);
        expect(tester.getRect(chip).bottom, lessThan(nextTop), reason: option);
      }
    });

    testWidgets('on a 393×852 phone the consent checkbox and the privacy '
        'policy show without scrolling, above „Weiter"', (tester) async {
      _phone(tester, const Size(393, 852));
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.resetPadding);
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();
      await confirmRegistrationBuddyName(tester);

      expect(find.byKey(HealthConsentStep.titleKey), findsOneWidget);
      final checkbox = find.byKey(HealthConsentContent.checkboxKey);
      expect(checkbox.hitTestable(), findsOneWidget);
      final next = find.byKey(RegistrationWizardScreen.nextButtonKey);
      expect(
        tester.getRect(checkbox).bottom,
        lessThanOrEqualTo(tester.getRect(next).top),
      );
      // The privacy policy is right there too, above the checkbox, not
      // under the scrolling text.
      final policy = find.text('Datenschutzerklärung lesen');
      expect(policy, findsOneWidget);
      expect(policy.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(policy).bottom,
        lessThanOrEqualTo(tester.getRect(checkbox).top),
      );

      // Ticking it right there enables „Weiter".
      await tester.tap(checkbox);
      await tester.pump();
      expect(registrationNextEnabled(tester), isTrue);
    });
  });

  group('Reduced motion', () {
    testWidgets('the stage resizes instantly and the walk still works', (
      tester,
    ) async {
      reduceMotion(tester);
      _phone(tester, const Size(402, 874));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      await tester.showKeyboard(find.byKey(BuddyNameStep.fieldKey));
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      expect(
        _headerHeight(tester),
        AppConstants.buddyWizardCompactHeaderHeight,
      );

      tester.view.resetViewInsets();
      await tester.pump();
      expect(_headerHeight(tester), closeTo(_fullHeader, 0.5));

      await confirmRegistrationBuddyName(tester);
      await acceptRegistrationHealthConsent(tester);
      await _tapNext(tester);
      expect(find.byKey(GenderStep.genderTitleKey), findsOneWidget);
      expect(_lines('step:gender'), contains(_buddy(tester).bubble));
    });
  });

  group('Small phone', () {
    testWidgets('every profile step fits 375×667 under the Buddy', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      Future<void> tapVisible(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await confirmRegistrationBuddyName(tester);
      await acceptRegistrationHealthConsent(tester);
      await _tapNext(tester); // birth year
      await tapVisible(find.byKey(GenderStep.genderAndereKey));
      await _tapNext(tester);
      await _tapNext(tester); // height & weight
      await tapVisible(find.text('Vegan'));
      await _tapNext(tester);
      await tapVisible(find.text(kRegistrationSymptomOptions.last.label));
      await _tapNext(tester);
      await tapVisible(find.text('Gluten'));

      // Overflows would have failed the test on the way. (The auth step's
      // social buttons are too wide for 375 px in the test font, as before.)
      expect(find.byKey(IntolerancesStep.intolerancesTitleKey), findsOneWidget);
      expect(find.byType(AnimatedBuddy), findsOneWidget);
    });
  });

  group('Buddy reactions', () {
    testWidgets('a reaction stays up until the next line (no headline to '
        'fall back on)', (tester) async {
      _phone(tester, const Size(402, 874));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();
      await _walkTo(tester, GenderStep.genderTitleKey);
      await tester.pump(RegistrationWizardScreen.buddyFollowUpDelay);
      await tester.pumpAndSettle();

      // Ticking, so the Buddy's clock (and any bubble timeout) runs.
      AnimatedBuddy.tickerEnabled = true;
      addTearDown(() => AnimatedBuddy.tickerEnabled = false);
      await tester.tap(find.byKey(GenderStep.genderWeiblichKey));
      await tester.pump();
      final reaction = _buddy(tester).bubble;
      expect(_lines('gender:weiblich'), contains(reaction));

      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(_buddy(tester).bubble, reaction);
      expect(find.text(reaction!), findsOneWidget);
      // Unmount while ticking, so no ticker outlives the test.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('every step introduces itself, the auth step too', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await confirmRegistrationBuddyName(tester);
      await acceptRegistrationHealthConsent(tester);

      final buddy = _buddy(tester);
      expect(_lines('step:birthYear'), contains(buddy.bubble));
      await _tapNext(tester);
      expect(_lines('step:gender'), contains(buddy.bubble));
      expect(buddy.mood, _line('step:gender').mood);

      await tester.tap(find.byKey(GenderStep.genderMaennlichKey));
      await tester.pumpAndSettle();
      await _tapNext(tester);
      expect(_lines('step:heightWeight'), contains(buddy.bubble));
      await _tapNext(tester);
      expect(_lines('step:diet'), contains(buddy.bubble));
      expect(buddy.mood, _line('step:diet').mood);

      await tester.tap(find.byKey(DietStep.dietAllesKey));
      await tester.pumpAndSettle();
      await _tapNext(tester);
      expect(_lines('step:symptoms'), contains(buddy.bubble));

      await tester.tap(find.text(kRegistrationSymptomOptions.first.label));
      await tester.pumpAndSettle();
      await _tapNext(tester);
      expect(_lines('step:intolerances'), contains(buddy.bubble));

      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      await _tapNext(tester);
      expect(find.byType(AuthStep), findsOneWidget);
      expect(_lines('auth:intro'), contains(buddy.bubble));
    });

    testWidgets('going back introduces the previous step again', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, GenderStep.genderTitleKey);

      await tester.tap(find.text('Zurück'));
      await tester.pumpAndSettle();

      expect(find.byKey(BirthYearStep.birthYearTitleKey), findsOneWidget);
      expect(_lines('step:birthYear'), contains(_buddy(tester).bubble));
    });

    testWidgets('back on the name step he asks for his name again', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await confirmRegistrationBuddyName(tester);

      await tester.tap(find.text('Zurück'));
      await tester.pumpAndSettle();

      expect(find.byKey(BuddyNameStep.titleKey), findsOneWidget);
      expect(_lines('name:intro'), contains(_buddy(tester).bubble));
    });

    testWidgets('choosing „weiblich" gets the catalog line', (tester) async {
      await _pumpWizard(tester);
      await _walkTo(tester, GenderStep.genderTitleKey);

      await tester.tap(find.byKey(GenderStep.genderWeiblichKey));
      await tester.pumpAndSettle();

      final buddy = _buddy(tester);
      expect(_lines('gender:weiblich'), contains(buddy.bubble));
      expect(buddy.mood, _line('gender:weiblich').mood);
    });

    testWidgets('deselecting an intolerance takes back its reaction', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, IntolerancesStep.intolerancesTitleKey);
      await tester.pump(RegistrationWizardScreen.buddyFollowUpDelay);
      await tester.pumpAndSettle();
      final question = _line('step:intolerances').lines.single;
      expect(_buddy(tester).bubble, question);

      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      expect(_lines('intolerance:Gluten'), contains(_buddy(tester).bubble));

      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      expect(_buddy(tester).bubble, question);
    });

    testWidgets('deselecting an older pick keeps the newer one\'s reaction', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, IntolerancesStep.intolerancesTitleKey);

      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Soja'));
      await tester.pumpAndSettle();
      final soja = _buddy(tester).bubble;
      expect(_lines('intolerance:Soja'), contains(soja));

      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      expect(_buddy(tester).bubble, soja);
    });

    testWidgets('deselecting a symptom takes back its reaction', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, SymptomsStep.symptomsTitleKey);
      final question = _line('step:symptoms').lines.single;
      const symptom = 'Verstopfung';

      await tester.tap(find.text(symptom));
      await tester.pumpAndSettle();
      expect(_lines('symptom:$symptom'), contains(_buddy(tester).bubble));

      await tester.tap(find.text(symptom));
      await tester.pumpAndSettle();
      expect(_buddy(tester).bubble, question);
    });

    testWidgets('choosing „vegan" makes the Buddy fall in love', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, DietStep.dietTitleKey);

      await tester.tap(find.text('Vegan'));
      await tester.pumpAndSettle();

      final buddy = _buddy(tester);
      expect(buddy.mood, BuddyMood.inLove);
      expect(_lines('diet:vegan'), contains(buddy.bubble));
    });

    testWidgets('a settled birth year gets a nod, not every scroll tick', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, BirthYearStep.birthYearTitleKey);
      final buddy = _buddy(tester);
      expect(_lines('step:birthYear'), contains(buddy.bubble));
      final id = buddy.bubbleId;

      await tester.drag(find.byType(BbScrollPicker), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(buddy.bubbleId, id);

      await tester.pump(RegistrationWizardScreen.buddyPickerSettle);
      expect(_lines('birthYear:any'), contains(buddy.bubble));
      expect(buddy.currentAction, BuddyAction.nodYes);
    });

    testWidgets('symptoms: Blähungen and Blähbauch carry a short hint', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, SymptomsStep.symptomsTitleKey);

      expect(find.text('Gase'), findsOneWidget);
      expect(find.text('aufgeblähter Bauch'), findsOneWidget);
    });

    testWidgets('symptoms: the newest pick gets a reaction, a deselect not', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, SymptomsStep.symptomsTitleKey);
      final buddy = _buddy(tester);

      await tester.tap(find.text('Verstopfung'));
      await tester.pumpAndSettle();
      expect(_lines('symptom:Verstopfung'), contains(buddy.bubble));

      await tester.tap(find.text('Blähungen'));
      await tester.pumpAndSettle();
      expect(_lines('symptom:Blähungen'), contains(buddy.bubble));
      expect(buddy.mood, BuddyMood.empathetic);

      final id = buddy.bubbleId;
      await tester.tap(find.text('Verstopfung'));
      await tester.pumpAndSettle();
      expect(buddy.bubbleId, id);
    });

    testWidgets('no symptoms: the Buddy cheers on „Weiter", then asks on', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, SymptomsStep.symptomsTitleKey);
      final buddy = _buddy(tester);

      await _tapNext(tester);
      expect(find.byKey(IntolerancesStep.intolerancesTitleKey), findsOneWidget);
      expect(_lines('symptom:none'), contains(buddy.bubble));
      expect(buddy.currentAction, BuddyAction.celebrate);

      await tester.pump(RegistrationWizardScreen.buddyFollowUpDelay);
      expect(_lines('step:intolerances'), contains(buddy.bubble));
    });

    testWidgets('intolerances: a pick makes him think; none gets a cheer', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await _walkTo(tester, IntolerancesStep.intolerancesTitleKey);
      final buddy = _buddy(tester);

      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      expect(_lines('intolerance:Gluten'), contains(buddy.bubble));
      expect(buddy.currentAction, BuddyAction.think);

      // Deselecting takes the reaction back (he asks again); leaving with
      // none selected cheers.
      await tester.tap(find.text('Gluten'));
      await tester.pumpAndSettle();
      expect(buddy.bubble, _line('step:intolerances').lines.single);

      await _tapNext(tester);
      expect(find.byType(AuthStep), findsOneWidget);
      expect(_lines('intolerance:none'), contains(buddy.bubble));
      expect(buddy.currentAction, BuddyAction.celebrate);

      await tester.pump(RegistrationWizardScreen.buddyFollowUpDelay);
      expect(_lines('auth:intro'), contains(buddy.bubble));
    });

    testWidgets('the profile steps show no mascot of their own', (
      tester,
    ) async {
      await _pumpWizard(tester);
      await confirmRegistrationBuddyName(tester);
      await acceptRegistrationHealthConsent(tester);
      for (final pick in <Key?>[
        null,
        GenderStep.genderMaennlichKey,
        null,
        DietStep.dietAllesKey,
        null,
        null,
      ]) {
        expect(find.byType(MascotImage), findsNothing);
        if (pick != null) {
          await tester.tap(find.byKey(pick));
          await tester.pumpAndSettle();
        }
        await _tapNext(tester);
      }
      expect(find.byType(AuthStep), findsOneWidget);
      expect(find.byType(AnimatedBuddy), findsOneWidget);
    });
  });

  group('After sign-up', () {
    testWidgets('on the auth step the Buddy is compact from the start, '
        'so opening the keyboard moves nothing', (tester) async {
      _phone(tester, const Size(402, 874));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      await _withTestFontRows(() async {
        await advanceToAuthStep(tester);
        expect(
          _headerHeight(tester),
          AppConstants.buddyWizardCompactHeaderHeight,
        );
        final email = find.byKey(AuthStep.emailFieldKey);
        final password = find.byKey(BbPasswordField.passwordFieldKey);
        final emailTop = tester.getRect(email).top;
        final passwordTop = tester.getRect(password).top;

        await tester.showKeyboard(email);
        await _openKeyboard(tester, 336);

        expect(
          _headerHeight(tester),
          AppConstants.buddyWizardCompactHeaderHeight,
        );
        expect(tester.getRect(email).top, closeTo(emailTop, 0.5));
        expect(tester.getRect(password).top, closeTo(passwordTop, 0.5));
        expect(password.hitTestable(), findsOneWidget);
      });
    });

    testWidgets('„Ungültige E-Mail" goes away once the address is valid', (
      tester,
    ) async {
      _phone(tester, const Size(402, 874));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      await _withTestFontRows(() async {
        await advanceToAuthStep(tester);
        final email = find.byKey(AuthStep.emailFieldKey);
        await tester.enterText(email, 'abc123');
        await tester.enterText(
          find.byKey(BbPasswordField.passwordFieldKey),
          'TestPassword123',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(AuthStep.submitButtonKey));
        await tester.tap(find.byKey(AuthStep.submitButtonKey));
        await tester.pumpAndSettle();
        expect(find.text('Ungültige E-Mail'), findsOneWidget);

        await tester.enterText(email, 'abc123@example.com');
        await tester.pump();
        expect(find.text('Ungültige E-Mail'), findsNothing);
      });
    });

    testWidgets('with the keyboard open on the auth step „Registrieren" '
        'stays reachable', (tester) async {
      _phone(tester, const Size(402, 874));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      await _withTestFontRows(() async {
        await advanceToAuthStep(tester);
        expect(find.byType(AnimatedBuddy), findsOneWidget);

        await tester.enterText(
          find.byKey(AuthStep.emailFieldKey),
          'new@example.com',
        );
        await tester.showKeyboard(find.byKey(BbPasswordField.passwordFieldKey));
        await _openKeyboard(tester, 336);

        expect(find.byType(AnimatedBuddy), findsOneWidget);
        final submit = find.byKey(AuthStep.submitButtonKey);
        expect(submit.hitTestable(), findsOneWidget);
        expect(tester.getRect(submit).bottom, lessThanOrEqualTo(874 - 336));

        // Typing the password (hints appear above the button) keeps it
        // there.
        await tester.enterText(
          find.byKey(BbPasswordField.passwordFieldKey),
          'TestPassword123',
        );
        await tester.pumpAndSettle();
        expect(submit.hitTestable(), findsOneWidget);
        expect(tester.getRect(submit).bottom, lessThanOrEqualTo(874 - 336));
      });
    });

    testWidgets('on a 393×852 phone with the keyboard open the header stays '
        'put, no field slips under it, and „Registrieren" shows in full', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(393, 852)
        ..devicePixelRatio = 1
        ..padding = const FakeViewPadding(top: 59, bottom: 34)
        ..viewPadding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      await _withTestFontRows(() async {
        await advanceToAuthStep(tester);
        final email = find.byKey(AuthStep.emailFieldKey);
        final password = find.byKey(BbPasswordField.passwordFieldKey);
        final submit = find.byKey(AuthStep.submitButtonKey);
        final header = find.byKey(BuddyStepHost.headerKey);
        Rect stepViewport() => tester.getRect(
          find.ancestor(of: email, matching: find.byType(Scrollable)).first,
        );
        double hostScroll() => tester
            .state<ScrollableState>(
              find
                  .ancestor(of: header, matching: find.byType(Scrollable))
                  .first,
            )
            .position
            .pixels;
        void expectInStep(Finder f, String what) {
          final rect = tester.getRect(f);
          final viewport = stepViewport();
          expect(rect.top, greaterThanOrEqualTo(viewport.top), reason: what);
          expect(rect.bottom, lessThanOrEqualTo(viewport.bottom), reason: what);
          expect(rect.bottom, lessThanOrEqualTo(852 - 336), reason: what);
        }

        // A typo in the address, then the password with the keyboard open.
        // (The keyboard covers the bottom safe area: no padding there.)
        await tester.showKeyboard(email);
        tester.view.padding = const FakeViewPadding(top: 59);
        await _openKeyboard(tester, 336);
        await tester.enterText(email, 'abc');
        await tester.showKeyboard(password);
        await tester.enterText(password, 'TestPassword123');
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(find.text('Ungültige E-Mail'), findsOneWidget);

        expect(hostScroll(), 0, reason: 'the header scrolled away');
        expect(
          stepViewport().top,
          greaterThanOrEqualTo(tester.getRect(header).bottom),
        );
        expectInStep(email, 'E-Mail');
        expectInStep(find.text('Ungültige E-Mail'), 'the error');
        expectInStep(submit, 'Registrieren');

        // The address fixed: still all in view.
        await tester.showKeyboard(email);
        await tester.enterText(email, 'abc@example.com');
        await tester.pumpAndSettle();
        expect(hostScroll(), 0, reason: 'the header scrolled away');
        expectInStep(email, 'E-Mail');
        expectInStep(password, 'Passwort');
        expectInStep(submit, 'Registrieren');
        expect(submit.hitTestable(), findsOneWidget);
      });
    });

    testWidgets('on a small phone „Registrieren" stays above the keyboard '
        'while the password is typed', (tester) async {
      _phone(tester, const Size(375, 667));
      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: _overrides(),
      );
      await tester.pumpAndSettle();

      await _withTestFontRows(() async {
        await advanceToAuthStep(tester);
        await tester.showKeyboard(find.byKey(AuthStep.emailFieldKey));
        await _openKeyboard(tester, 260);
        await tester.enterText(
          find.byKey(AuthStep.emailFieldKey),
          'new@example.com',
        );

        // Typing the password grows the hints above the button; it stays
        // in view above the keyboard.
        await tester.showKeyboard(find.byKey(BbPasswordField.passwordFieldKey));
        await tester.enterText(
          find.byKey(BbPasswordField.passwordFieldKey),
          'TestPassword123',
        );
        await tester.pumpAndSettle();

        final submit = find.byKey(AuthStep.submitButtonKey);
        expect(submit.hitTestable(), findsOneWidget);
        expect(tester.getRect(submit).bottom, lessThanOrEqualTo(667 - 260));
      });
    });

    testWidgets('email sign-up saves the profile and the typed name, then '
        'opens the Buddy onboarding', (tester) async {
      final app = await _pumpRoutedWizard(tester);

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await _signUpWithEmail(tester);

      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:afterRegistration'), findsOneWidget);
      expect(app.buddyName, 'Bauchi');
      final stored = app.profileRepo.storedProfile!;
      expect(stored.healthConsentAt, isNotNull);
      expect(stored.healthConsentAt!.isUtc, isTrue);
      expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
    });

    testWidgets('a failed save after the e-mail sign-up: the retry only '
        'saves, it does not sign up again', (tester) async {
      final auth = FakeAuthRepository(
        signedIn: false,
        signInEmail: 'new@example.com',
      );
      final profiles = _FailOnceUpsertProfileRepository();
      final app = await _pumpRoutedWizard(
        tester,
        authRepo: auth,
        profileRepo: profiles,
      );

      await advanceToAuthStep(tester);
      await _signUpWithEmail(tester);

      expect(app.path, RoutePaths.registration);
      expect(find.text(ErrorCopy.actionFailed('Speichern')), findsOneWidget);
      expect(auth.signUpCount, 1);

      await tester.tap(find.byKey(AuthStep.submitButtonKey));
      await tester.pumpAndSettle();

      expect(auth.signUpCount, 1);
      expect(profiles.createCount, 2);
      expect(app.path, RoutePaths.buddyOnboarding);
      expect(profiles.storedProfile!.registeredAt, isNotNull);
    });

    testWidgets('Google with a real email saves the default name', (
      tester,
    ) async {
      final app = await _pumpRoutedWizard(tester);

      await advanceToAuthStep(tester);
      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pumpAndSettle();

      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:afterRegistration'), findsOneWidget);
      expect(app.buddyName, 'Buddy');
      expect(app.profileRepo.lastWrittenEmail, 'new@example.com');
    });

    testWidgets('a failed save after the Google sign-in: the retry only '
        'saves, it does not sign in again', (tester) async {
      final auth = FakeAuthRepository(
        signedIn: false,
        signInEmail: 'new@example.com',
      );
      final profiles = _FailOnceUpsertProfileRepository();
      final app = await _pumpRoutedWizard(
        tester,
        authRepo: auth,
        profileRepo: profiles,
      );

      await advanceToAuthStep(tester);
      final google = find.widgetWithText(
        BbSocialButton,
        'Mit Google fortfahren',
      );
      await tester.tap(google);
      await tester.pumpAndSettle();

      expect(app.path, RoutePaths.registration);
      expect(find.text(ErrorCopy.actionFailed('Speichern')), findsOneWidget);
      expect(auth.oauthSignInCount, 1);

      await tester.tap(google);
      await tester.pumpAndSettle();

      expect(auth.oauthSignInCount, 1);
      expect(profiles.createCount, 2);
      expect(app.path, RoutePaths.buddyOnboarding);
      expect(profiles.storedProfile!.registeredAt, isNotNull);
    });

    testWidgets('Google into an account that finished the registration: '
        'nothing is saved over it, it goes on as a sign-in', (tester) async {
      final registered = UserProfile(
        userId: testUserId,
        birthYear: 1980,
        registeredAt: DateTime.utc(2026, 10, 1),
      );
      final profiles = _FailOnceUpsertProfileRepository()
        ..seedProfile(registered);
      final buddies = FakeBuddyRepository();
      final app = await _pumpRoutedWizard(
        tester,
        profileRepo: profiles,
        buddyRepo: buddies,
      );

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pumpAndSettle();

      expect(app.path, RoutePaths.dashboard);
      expect(profiles.createCount, 0);
      expect(profiles.storedProfile, registered);
      expect(buddies.saveCount, 0);
    });

    testWidgets('email capture skip saves the name, then opens the Buddy '
        'onboarding', (tester) async {
      final app = await _pumpRoutedWizard(
        tester,
        authRepo: FakeAuthRepository(
          signedIn: false,
          signInEmail: 'abc@privaterelay.appleid.com',
        ),
      );

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(EmailCaptureStep), findsOneWidget);
      expect(_lines('emailCapture:intro'), contains(_buddy(tester).bubble));
      expect(app.buddyName, isNull);

      await tester.tap(find.byKey(EmailCaptureStep.skipButtonKey));
      await tester.pumpAndSettle();

      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:afterRegistration'), findsOneWidget);
      expect(app.buddyName, 'Bauchi');
      final stored = app.profileRepo.storedProfile!;
      expect(stored.email, isNull);
      expect(stored.healthConsentAt, isNotNull);
      expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
    });

    testWidgets('email capture submit saves the name, then opens the Buddy '
        'onboarding', (tester) async {
      final app = await _pumpRoutedWizard(
        tester,
        authRepo: FakeAuthRepository(signedIn: false, signInEmail: null),
      );

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(EmailCaptureStep.emailFieldKey),
        'user@example.com',
      );
      await tester.pump();
      await tester.tap(find.byKey(EmailCaptureStep.submitButtonKey));
      await tester.pumpAndSettle();

      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:afterRegistration'), findsOneWidget);
      expect(app.buddyName, 'Bauchi');
      expect(app.profileRepo.lastWrittenEmail, 'user@example.com');
    });

    testWidgets('the name save does not hold up the onboarding', (
      tester,
    ) async {
      final buddies = _SlowSaveBuddyRepository();
      final app = await _pumpRoutedWizard(tester, buddyRepo: buddies);

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await _signUpWithEmail(tester);

      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:afterRegistration'), findsOneWidget);
      expect(app.buddyName, isNull);
      // One attempt each, no retries: the Buddy lookup and the name write.
      expect(buddies.fetchRetries.where((retry) => !retry), hasLength(2));

      buddies.release();
      await tester.pumpAndSettle();
      expect(app.buddyName, 'Bauchi');
    });

    testWidgets('Google into an account whose Buddy is set up: keeps its '
        'name, goes to the dashboard', (tester) async {
      final buddies = FakeBuddyRepository()
        ..store[testUserId] = BuddyState(
          userId: testUserId,
          name: 'Bubu',
          onboardingCompletedAt: DateTime.utc(2026, 11, 1),
        );
      final app = await _pumpRoutedWizard(tester, buddyRepo: buddies);

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pumpAndSettle();

      expect(app.path, RoutePaths.dashboard);
      expect(app.buddyName, 'Bubu');
      expect(buddies.saveCount, 0);
    });

    testWidgets('Google into an account whose Buddy onboarding is unfinished: '
        'keeps its name, opens the onboarding from the gate', (tester) async {
      final buddies = FakeBuddyRepository()
        ..store[testUserId] = const BuddyState(
          userId: testUserId,
          name: 'Bubu',
        );
      final app = await _pumpRoutedWizard(tester, buddyRepo: buddies);

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await tester.tap(
        find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
      );
      await tester.pumpAndSettle();

      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:gate'), findsOneWidget);
      expect(app.buddyName, 'Bubu');
      expect(buddies.saveCount, 0);
    });

    testWidgets('the Buddy lookup fails: no name is written, the onboarding '
        'opens as from the gate', (tester) async {
      final buddies = FakeBuddyRepository()..throwOnFetch = true;
      final app = await _pumpRoutedWizard(tester, buddyRepo: buddies);

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await advanceToAuthStep(tester);
      await _signUpWithEmail(tester);

      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:gate'), findsOneWidget);
      expect(buddies.saveCount, 0);
      // One attempt for the lookup, no retries.
      expect(buddies.fetchRetries.where((retry) => !retry), hasLength(1));
    });

    testWidgets('the Buddy lookup takes longer than 4 s: no name is written, '
        'the onboarding opens as from the gate', (tester) async {
      final buddies = _HangingBuddyRepository();
      final app = await _pumpRoutedWizard(tester, buddyRepo: buddies);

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
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(app.path, RoutePaths.registration);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:gate'), findsOneWidget);
      expect(buddies.saveCount, 0);
    });

    testWidgets('a failing name save does not block the onboarding', (
      tester,
    ) async {
      final buddies = _FailingBuddyRepository();
      final app = await _pumpRoutedWizard(tester, buddyRepo: buddies);

      await advanceToAuthStep(tester);
      await _signUpWithEmail(tester);

      expect(buddies.saveCount, greaterThan(0));
      expect(app.path, RoutePaths.buddyOnboarding);
      expect(find.text('onboarding:afterRegistration'), findsOneWidget);
      expect(app.profileRepo.storedProfile, isNotNull);
    });
  });

  group('Resumed wizard and races', () {
    testWidgets('buddy name is saved after a slow upsert', (tester) async {
      final profiles = _SlowUpsertProfileRepository();
      final buddies = FakeBuddyRepository();
      final auth =
          FakeAuthRepository(signedIn: false, signInEmail: 'new@example.com')
            ..onSignedIn = ((_) => profiles.simulateTriggerRow())
            ..signUpDelay = const Duration(milliseconds: 50);
      final container = await _pumpApp(
        tester,
        auth: auth,
        profiles: profiles,
        buddies: buddies,
      );
      container.read(routerProvider).go(RoutePaths.registration);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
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
      // The upsert hangs; the wizard stays and nothing is named yet.
      expect(_appLocation(container).path, RoutePaths.registration);
      expect(buddies.store[testUserId]?.name, isNull);

      profiles.release();
      await tester.pumpAndSettle();

      expect(_appLocation(container).path, RoutePaths.buddyOnboarding);
      expect(buddies.store[testUserId]?.name, 'Bauchi');
      expect(profiles.storedProfile!.registeredAt, isNotNull);
    });

    testWidgets('resume hides auth and consent steps', (tester) async {
      // Signed in with a current consent, never finished the wizard.
      final profiles = FakeProfileRepository()
        ..seedProfile(
          UserProfile(
            userId: testUserId,
            healthConsentAt: testHealthConsentAt,
            privacyPolicyVersion: AppConstants.privacyPolicyVersion,
          ),
        );
      final buddies = FakeBuddyRepository();
      final container = await _pumpApp(
        tester,
        auth: FakeAuthRepository(signInEmail: 'old@example.com'),
        profiles: profiles,
        buddies: buddies,
      );
      expect(_appLocation(container).toString(), '/registration?resume=1');
      expect(registrationNextEnabled(tester), isTrue);

      await tester.enterText(find.byKey(BuddyNameStep.fieldKey), 'Bauchi');
      await tester.pump();
      await _walkResumed(tester, consent: false);

      expect(find.byType(AuthStep), findsNothing);
      expect(find.byType(EmailCaptureStep), findsNothing);
      expect(_appLocation(container).path, RoutePaths.buddyOnboarding);
      final stored = profiles.storedProfile!;
      expect(stored.registeredAt, isNotNull);
      expect(stored.gender, isNotNull);
      expect(stored.email, 'old@example.com');
      expect(stored.healthConsentAt, testHealthConsentAt);
      expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
      expect(buddies.store[testUserId]?.name, 'Bauchi');
    });

    testWidgets('resume without a current consent asks for it in the wizard', (
      tester,
    ) async {
      final profiles = FakeProfileRepository()..simulateTriggerRow();
      final container = await _pumpApp(
        tester,
        auth: FakeAuthRepository(signInEmail: 'old@example.com'),
        profiles: profiles,
        buddies: FakeBuddyRepository(),
      );
      expect(_appLocation(container).toString(), '/registration?resume=1');

      await _walkResumed(tester, consent: true);

      expect(find.byType(AuthStep), findsNothing);
      expect(_appLocation(container).path, RoutePaths.buddyOnboarding);
      final stored = profiles.storedProfile!;
      expect(stored.registeredAt, isNotNull);
      expect(stored.healthConsentAt, isNotNull);
      expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
    });

    testWidgets('the resumed wizard\'s first step signs out instead of '
        'going to the sign-in', (tester) async {
      // Signing out clears the shared-link secrets stored there.
      SharedPreferences.setMockInitialValues({});
      final auth = FakeAuthRepository();
      final container = await _pumpApp(
        tester,
        auth: auth,
        profiles: FakeProfileRepository()..simulateTriggerRow(),
        buddies: FakeBuddyRepository(),
      );
      expect(find.text('Zur Anmeldung'), findsNothing);

      await tester.tap(find.text('Abmelden'));
      await tester.pumpAndSettle();

      expect(auth.signedIn, isFalse);
      expect(_appLocation(container).path, RoutePaths.auth);
    });

    testWidgets('resume with an Apple relay address stores no e-mail', (
      tester,
    ) async {
      final profiles = FakeProfileRepository()..simulateTriggerRow();
      await _pumpApp(
        tester,
        auth: FakeAuthRepository(signInEmail: 'abc@privaterelay.appleid.com'),
        profiles: profiles,
        buddies: FakeBuddyRepository(),
      );

      await _walkResumed(tester, consent: true);

      expect(find.byType(EmailCaptureStep), findsNothing);
      expect(profiles.storedProfile!.registeredAt, isNotNull);
      expect(profiles.storedProfile!.email, isNull);
    });
  });

  group('OAuth email capture branch', () {
    // All three tests drive sign-in through the Google button. Apple's
    // `BbSocialButton.apple` is only rendered when `Platform.isIOS`, which is
    // false under `flutter test` on the host VM. The detection logic in the
    // wizard (`_needsEmailCapture` + `_finalizeAfterOAuthSignIn`) is
    // provider-agnostic, so driving the three seeded-email cases through
    // Google exercises the same branching regardless of which OAuth provider
    // would be used in production.

    Future<void> pumpWizard(
      WidgetTester tester, {
      required FakeAuthRepository authRepo,
      required FakeProfileRepository profileRepo,
    }) async {
      // The Gender and Diet steps use column layouts with chips that need
      // more vertical room than the default 800x600 test viewport provides.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWithProviders(
        const RegistrationWizardScreen(),
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
          currentUserIdProvider.overrideWithValue(null),
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'Google sign-in with a real email skips the email capture step',
      (tester) async {
        final authRepo = FakeAuthRepository(
          signedIn: false,
          signInEmail: 'real@example.com',
        );
        final profileRepo = FakeProfileRepository();
        await pumpWizard(tester, authRepo: authRepo, profileRepo: profileRepo);
        await advanceToAuthStep(tester);

        await tester.tap(
          find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(EmailCaptureStep), findsNothing);
        // Positive assertion: the skip branch must have reached _createProfile
        // with the auth user's email. Without this, a silent failure in
        // _finalizeAfterOAuthSignIn (e.g. GoRouter not found) would also
        // produce `findsNothing` and pass vacuously.
        expect(profileRepo.lastWrittenEmail, equals('real@example.com'));

        // The consent given on the first step is stored with the profile.
        final stored = profileRepo.storedProfile!;
        expect(stored.healthConsentAt, isNotNull);
        expect(stored.healthConsentAt!.isUtc, isTrue);
        expect(stored.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
      },
    );

    testWidgets(
      'Google sign-in with Apple relay email shows the email capture step',
      (tester) async {
        // Seeds an Apple relay address on the Google path (see group comment):
        // the branching logic is provider-agnostic, so this exercises the
        // "Apple Hide My Email" case through the only button that renders
        // in the host-VM test binding.
        final authRepo = FakeAuthRepository(
          signedIn: false,
          signInEmail: 'abc@privaterelay.appleid.com',
        );
        final profileRepo = FakeProfileRepository();
        await pumpWizard(tester, authRepo: authRepo, profileRepo: profileRepo);
        await advanceToAuthStep(tester);

        await tester.tap(
          find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(EmailCaptureStep), findsOneWidget);
        // createProfile must NOT have fired yet — the wizard is waiting on
        // the user to type a real email on the new step.
        expect(profileRepo.lastWrittenEmail, isNull);
      },
    );

    testWidgets(
      'Google sign-in with empty email shows the email capture step',
      (tester) async {
        // Seeds a null email (simulates Apple second-sign-in) via the Google
        // path for the reasons documented in the group comment.
        final authRepo = FakeAuthRepository(signedIn: false, signInEmail: null);
        final profileRepo = FakeProfileRepository();
        await pumpWizard(tester, authRepo: authRepo, profileRepo: profileRepo);
        await advanceToAuthStep(tester);

        await tester.tap(
          find.widgetWithText(BbSocialButton, 'Mit Google fortfahren'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(EmailCaptureStep), findsOneWidget);
        expect(profileRepo.lastWrittenEmail, isNull);
      },
    );
  });

  group('Screen readers', () {
    /// The picker's node named [label].
    SemanticsNode picker(WidgetTester tester, String label) =>
        find.semantics.byLabel(label).evaluate().single;

    testWidgets('the height and weight steps can be completed with '
        'increase/decrease alone', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await _pumpRoutedWizard(tester);
      await _walkTo(tester, BirthYearStep.birthYearTitleKey);

      expect(
        picker(tester, 'Geburtsjahr'),
        isSemantics(label: 'Geburtsjahr', value: '1985'),
      );
      // The wheel lists the years newest first; increase still means later.
      tester.semantics.increase(find.semantics.byLabel('Geburtsjahr'));
      await tester.pumpAndSettle();
      expect(
        picker(tester, 'Geburtsjahr'),
        isSemantics(
          label: 'Geburtsjahr',
          value: '1986',
          increasedValue: '1987',
          decreasedValue: '1985',
        ),
      );
      await _tapNext(tester);
      await tester.tap(find.byKey(GenderStep.genderMaennlichKey));
      await tester.pumpAndSettle();
      await _tapNext(tester);

      expect(find.byKey(HeightWeightStep.heightWeightTitleKey), findsOneWidget);
      expect(
        picker(tester, 'Größe'),
        isSemantics(
          label: 'Größe',
          value: '170 cm',
          increasedValue: '171 cm',
          decreasedValue: '169 cm',
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      expect(
        picker(tester, 'Gewicht'),
        isSemantics(label: 'Gewicht', value: '70 kg'),
      );
      for (var i = 0; i < 2; i++) {
        tester.semantics.increase(find.semantics.byLabel('Größe'));
        await tester.pumpAndSettle();
        tester.semantics.decrease(find.semantics.byLabel('Gewicht'));
        await tester.pumpAndSettle();
      }
      expect(
        picker(tester, 'Größe'),
        isSemantics(label: 'Größe', value: '172 cm'),
      );
      expect(
        picker(tester, 'Gewicht'),
        isSemantics(label: 'Gewicht', value: '68 kg'),
      );

      await _tapNext(tester);
      await tester.tap(find.byKey(DietStep.dietAllesKey));
      await tester.pumpAndSettle();
      await _tapNext(tester);
      await _tapNext(tester);
      await _tapNext(tester);
      await _signUpWithEmail(tester);

      expect(app.path, RoutePaths.buddyOnboarding);
      final stored = app.profileRepo.storedProfile!;
      expect(stored.birthYear, 1986);
      expect(stored.height, 172);
      expect(stored.weight, 68);
      handle.dispose();
    });

    testWidgets('the selected gender option is selected to assistive tech', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpWizard(tester);
      await _walkTo(tester, GenderStep.genderTitleKey);

      await tester.tap(find.byKey(GenderStep.genderWeiblichKey));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.byKey(GenderStep.genderWeiblichKey)),
        isSemantics(
          label: 'Weiblich',
          isButton: true,
          hasSelectedState: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
        ),
      );
      for (final other in [
        GenderStep.genderMaennlichKey,
        GenderStep.genderAndereKey,
      ]) {
        expect(
          tester.getSemantics(find.byKey(other)),
          isSemantics(
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
          ),
        );
      }
      handle.dispose();
    });
  });
}
