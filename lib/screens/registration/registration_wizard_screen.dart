import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../utils/error_copy.dart';
import '../../config/app_theme.dart';
import '../../config/buddy_reactions.dart';
import '../../config/constants.dart';
import '../../models/buddy_state.dart';
import '../../models/user_profile.dart';
import '../../providers/auth_provider.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/health_consent_provider.dart';
import '../../providers/profile_provider.dart';
import '../../providers/registration_gate_provider.dart';
import '../../repositories/auth_repository.dart';
import '../../router/route_names.dart';
import '../../services/haptic_service.dart';
import '../../utils/logger.dart';
import '../../widgets/buddy/buddy.dart';
import '../../widgets/common/bb_button.dart';
import '../buddy/buddy_onboarding_screen.dart' show BuddyOnboardingEntry;
import 'steps/auth_step.dart';
import 'steps/buddy_name_step.dart';
import 'steps/email_capture_step.dart';
import 'steps/birth_year_step.dart';
import 'steps/gender_step.dart';
import 'steps/health_consent_step.dart';
import 'steps/height_weight_step.dart';
import 'steps/diet_step.dart';
import 'steps/symptoms_step.dart';
import 'steps/intolerances_step.dart';
import 'widgets/buddy_step_host.dart';

/// The registration wizard, hosted by the Buddy: the user names him first,
/// gives the health consent, answers the profile questions (he reacts to
/// every answer) and signs up. Afterwards the profile and his name are
/// saved and the Buddy onboarding (`/buddy-onboarding`) takes over.
///
/// [resume]d (`/registration?resume=1`, the registration gate) for a
/// signed-in account that never finished it: no sign-up steps, and the
/// consent step only without a current consent; the last profile step
/// saves.
class RegistrationWizardScreen extends ConsumerStatefulWidget {
  const RegistrationWizardScreen({super.key, this.resume = false});

  final bool resume;

  static const nextButtonKey = Key('registration_next_button');

  /// After a reaction to leaving a step (the name, „no symptoms", „no
  /// intolerances"), the next step's intro line waits this long.
  static const buddyFollowUpDelay = Duration(seconds: 3);

  /// The Buddy reacts to a scroll picker (birth year, height/weight) once it
  /// has rested this long, not on every item scrolled past.
  static const buddyPickerSettle = AppConstants.debounceDuration;

  @override
  ConsumerState<RegistrationWizardScreen> createState() =>
      _RegistrationWizardScreenState();
}

class _RegistrationWizardScreenState
    extends ConsumerState<RegistrationWizardScreen> {
  static const _log = AppLogger('Registration');

  /// How long the wizard waits to learn whether the account already has a
  /// Buddy before it moves on.
  static const _buddyLookupTimeout = Duration(seconds: 4);
  final _pageController = PageController();
  int _currentStep = 0;
  bool _isSaving = false;

  /// The e-mail account was created; a retry only saves the registration.
  bool _signedUp = false;

  /// The Google/Apple sign-in went through; a retry only saves the
  /// registration.
  bool _oauthSignedIn = false;
  String? _authError;

  // Wizard page indices. The Buddy's name comes first; the health consent
  // follows right after it, so no health data is collected before the user
  // has explicitly consented (GDPR Art. 9).
  static const _nameStep = 0;
  static const _consentStep = 1;
  static const _birthYearStep = 2;
  static const _genderStep = 3;
  static const _heightWeightStep = 4;
  static const _dietStep = 5;
  static const _symptomsStep = 6;
  static const _intolerancesStep = 7;
  static const _authStep = 8;
  static const _emailCaptureStep = 9;

  /// The Buddy's line when a step appears (catalog keys).
  static const _introKeys = {
    _nameStep: 'name:intro',
    _consentStep: 'consent:intro',
    _birthYearStep: 'step:birthYear',
    _genderStep: 'step:gender',
    _heightWeightStep: 'step:heightWeight',
    _dietStep: 'step:diet',
    _symptomsStep: 'step:symptoms',
    _intolerancesStep: 'step:intolerances',
    _authStep: 'auth:intro',
    _emailCaptureStep: 'emailCapture:intro',
  };

  // The Buddy, his name (saved after sign-up) and his pending lines.
  String _buddyName = 'Buddy';
  late final BuddyController _buddy;
  final _rnd = Random();
  Timer? _followUp;
  Timer? _pickerSettle;

  /// The catalog key of the multi-select pick the bubble reacts to (until
  /// the next line).
  String? _shownPick;

  // Form state
  bool _healthConsentChecked = false;
  // Set when the user advances past the consent step with the box ticked;
  // written to the profile together with the policy version.
  DateTime? _healthConsentAt;
  int _birthYear = 1985;
  String? _gender;
  int _height = 170;
  int _weight = 70;
  String? _diet;
  List<String> _symptoms = [];
  List<String> _intolerances = [];
  Map<String, List<String>> _triggers = {};

  // Dynamic: the email-capture step is only present for OAuth sign-ins that
  // didn't return a usable real email (Apple Hide-My-Email or empty).
  bool _showEmailCapture = false;
  String? _capturedEmail;

  /// Whether the consent step is shown: always, except in a [resume]d
  /// wizard whose account consented to the current policy already.
  late final bool _askConsent;

  /// The steps shown, in order (the PageView's pages); rebuilt only when
  /// [_showEmailCapture] flips.
  late List<int> _flow = _buildFlow();

  /// The position of [_currentStep] in [_flow].
  int get _pageIndex => _flow.indexOf(_currentStep);

  List<int> _buildFlow() => [
    _nameStep,
    if (_askConsent) _consentStep,
    for (var step = _birthYearStep; step <= _intolerancesStep; step++) step,
    if (!widget.resume) _authStep,
    if (!widget.resume && _showEmailCapture) _emailCaptureStep,
  ];

  bool get _onLastProfileStep => _currentStep == _intolerancesStep;

  /// Held from the first step until the wizard leaves; read once, so it
  /// works after an `await` and in [dispose].
  late final RegistrationInProgress _inProgress;

  @override
  void initState() {
    super.initState();
    _buddy = BuddyController();
    final profile = ref.read(profileProvider).value;
    _askConsent =
        !widget.resume || profile == null || needsHealthConsent(profile);
    _inProgress = ref.read(registrationInProgressProvider.notifier);
    // Not while the tree builds.
    Future.microtask(() {
      if (mounted) _inProgress.begin(this);
    });
    final intro = _introFor(_nameStep);
    if (intro != null) _react(intro);
  }

  static BuddyLine? _introFor(int step) {
    final key = _introKeys[step];
    return key == null ? null : wizardReaction(key);
  }

  /// The typed name as it will be saved (trimmed).
  String get _name => _buddyName.trim();

  /// Same rule as [BuddyNotifier.setName].
  bool get _nameValid => AppConstants.isValidBuddyName(_buddyName);

  /// Shows [step]; the Buddy introduces it. A [farewell] reaction to the
  /// step being left goes first, and the intro follows after
  /// [RegistrationWizardScreen.buddyFollowUpDelay].
  void _goToStep(int step, {BuddyLine? farewell}) {
    _pageController.animateToPage(
      _flow.indexOf(step),
      duration: AppConstants.animMedium,
      curve: Curves.easeInOut,
    );
    setState(() => _currentStep = step);

    final intro = _introFor(step);
    if (farewell == null) {
      // Every step has an intro, and reacting cancels the pending lines.
      if (intro != null) _react(intro);
      return;
    }
    _react(farewell);
    if (intro != null) {
      _followUp = Timer(
        RegistrationWizardScreen.buddyFollowUpDelay,
        () => _react(intro),
      );
    }
  }

  void _cancelPendingLines() {
    _followUp?.cancel();
    _followUp = null;
    _pickerSettle?.cancel();
    _pickerSettle = null;
  }

  /// Plays [line]: its mood and action, and one of its texts with `{name}`
  /// filled in. Replaces any line still waiting. Lines stay up until the
  /// next one: the bubble asks each step's question (the steps have no
  /// headline), and a reaction stays next to the step's label.
  void _react(BuddyLine line) {
    _cancelPendingLines();
    _shownPick = null;
    _buddy.react(line, name: _name, rnd: _rnd, duration: null);
  }

  void _reactTo(String key) {
    final line = wizardReaction(key);
    if (line != null) _react(line);
  }

  /// Reacts to [step]'s scroll picker once it rests.
  void _reactWhenSettled(String step) {
    _pickerSettle?.cancel();
    _pickerSettle = Timer(
      RegistrationWizardScreen.buddyPickerSettle,
      () => _reactTo(wizardKey(step)),
    );
  }

  /// The newest of [selected] that isn't in [previous], if any.
  static String? _newest(List<String> selected, List<String> previous) {
    final added = selected.where((s) => !previous.contains(s));
    return added.isEmpty ? null : added.last;
  }

  void _onSymptomsChanged(List<String> symptoms) {
    final previous = _symptoms;
    setState(() => _symptoms = symptoms);
    _reactToPicks('symptom', _symptomsStep, previous, symptoms);
  }

  void _onIntolerancesChanged(List<String> intolerances) {
    final previous = _intolerances;
    setState(() => _intolerances = intolerances);
    _reactToPicks('intolerance', _intolerancesStep, previous, intolerances);
  }

  /// On a multi-select [step] (catalog [group]): the Buddy reacts to the
  /// newest pick. Taking back the pick he is reacting to takes his reaction
  /// back too: he asks the step's question again.
  void _reactToPicks(
    String group,
    int step,
    List<String> previous,
    List<String> selected,
  ) {
    final added = _newest(selected, previous);
    if (added != null) {
      final key = wizardKey(group, added);
      _reactTo(key);
      _shownPick = key;
      return;
    }
    final shown = _shownPick;
    if (shown == null || selected.any((s) => wizardKey(group, s) == shown)) {
      return;
    }
    final intro = _introFor(step);
    if (intro != null) _react(intro);
  }

  bool get _canAdvance {
    return switch (_currentStep) {
      _nameStep => _nameValid, // The Buddy needs a name
      _consentStep => _healthConsentChecked, // Explicit consent is mandatory
      _genderStep => _gender != null, // Gender is mandatory
      _dietStep => _diet != null, // Diet is mandatory
      _ => true,
    };
  }

  /// The Buddy's reaction to leaving the current step, if any.
  BuddyLine? get _farewell => switch (_currentStep) {
    _nameStep => wizardReaction('name:confirmed'),
    _symptomsStep when _symptoms.isEmpty => wizardReaction(
      wizardKey('symptom', 'none'),
    ),
    _intolerancesStep when _intolerances.isEmpty => wizardReaction(
      wizardKey('intolerance', 'none'),
    ),
    _ => null,
  };

  void _next() {
    final flow = _flow;
    final index = _pageIndex;
    if (index < flow.length - 1 && _canAdvance) {
      HapticService.light();
      FocusManager.instance.primaryFocus?.unfocus();
      if (_currentStep == _consentStep) {
        _healthConsentAt = DateTime.now().toUtc();
      }
      _goToStep(flow[index + 1], farewell: _farewell);
    }
  }

  void _back() {
    HapticService.light();
    _goToStep(_flow[_pageIndex - 1]);
  }

  bool _needsEmailCapture(User? user) {
    final email = user?.email;
    if (email == null || email.isEmpty) return true;
    return email.toLowerCase().endsWith(AppConstants.appleRelayEmailSuffix);
  }

  /// The answers as the registration saves them.
  UserProfile _draft() {
    // If we've reached the capture step, the wizard already judged
    // authUser.email unusable (null/empty/Apple relay). In that case use
    // only the typed value — a null here means the user skipped, and we
    // must NOT silently persist the relay in profiles.email. A resumed
    // wizard asks for none: an unusable address stays unsaved. Otherwise
    // (OAuth already returned a real email, or email+password) fall back
    // to the auth-provided address.
    final authUser = ref.read(authRepositoryProvider).currentUser;
    final email = _showEmailCapture
        ? _capturedEmail
        : widget.resume && _needsEmailCapture(authUser)
        ? null
        : authUser?.email;
    return UserProfile(
      birthYear: _birthYear,
      gender: _gender,
      height: _height,
      weight: _weight,
      diet: _diet,
      symptoms: _symptoms,
      intolerances: _intolerances,
      fructoseTriggers: _triggers['Fruktose'] ?? [],
      lactoseTriggers: _triggers['Laktose'] ?? [],
      histaminTriggers: _triggers['Histamin'] ?? [],
      email: email,
      // Set by the consent step; null when a resumed wizard skipped it
      // (the account's current consent stays).
      healthConsentAt: _healthConsentAt,
    );
  }

  /// Every sign-up path ends here once the user is authenticated: saves the
  /// answers, the consent and `registered_at` in one write, then hands over
  /// to the Buddy onboarding. The notifiers are read before the first
  /// `await`, so the Buddy's name is saved even if the wizard is gone by
  /// then.
  ///
  /// An account that already has a Buddy (an OAuth sign-in into an existing
  /// account) keeps its name: it goes to the dashboard once its onboarding
  /// is done, else to the onboarding as the gate shows it. The same when
  /// that can't be told (one read, at most [_buddyLookupTimeout]): the
  /// name is never overwritten, and the gate's onboarding asks for one if
  /// there is no Buddy yet. Otherwise the typed name is saved in the
  /// background (one attempt; a failure is logged, not shown) and the
  /// onboarding's later writes queue behind it.
  Future<void> _completeRegistration() async {
    final profiles = ref.read(profileProvider.notifier);
    final buddy = ref.read(buddyProvider.notifier);
    await profiles.completeRegistration(_draft());
    final BuddyState? row;
    try {
      row = await buddy.fetchStoredRow().timeout(_buddyLookupTimeout);
    } catch (e, st) {
      _log.error('looking up the Buddy after sign-in failed', e, st);
      _openOnboardingFromGate();
      return;
    }
    if (row != null) {
      if (row.onboardingCompletedAt != null) {
        _leave(RoutePaths.dashboard);
      } else {
        _openOnboardingFromGate();
      }
      return;
    }
    unawaited(_saveName(buddy));
    _leave(
      RoutePaths.buddyOnboarding,
      extra: BuddyOnboardingEntry.afterRegistration,
    );
  }

  void _openOnboardingFromGate() =>
      _leave(RoutePaths.buddyOnboarding, extra: BuddyOnboardingEntry.gate);

  /// Ends the wizard's run, then goes to [location] if still shown.
  void _leave(String location, {Object? extra}) {
    _inProgress.end(this);
    if (mounted) context.go(location, extra: extra);
  }

  /// The resumed wizard's last step: saves the registration.
  Future<void> _finishResumed() async {
    if (_isSaving) return;
    HapticService.light();
    setState(() => _isSaving = true);
    try {
      await _completeRegistration();
    } catch (e) {
      _log.error('resumed registration failed', e);
      if (mounted) {
        showErrorSnack(
          context,
          ErrorCopy.actionFailed('Speichern'),
          onRetry: () {
            if (mounted) unawaited(_finishResumed());
          },
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// Leaves the resumed wizard for the sign-in, signed out.
  Future<void> _signOut() async {
    try {
      await ref.read(authNotifierProvider.notifier).signOut();
      _leave(RoutePaths.auth);
    } catch (e, st) {
      _log.error('signOut failed', e, st);
      if (mounted) {
        showErrorSnack(context, ErrorCopy.actionFailed('Abmelden'));
      }
    }
  }

  Future<void> _saveName(BuddyNotifier buddy) async {
    try {
      await buddy.setName(_name);
    } catch (e, st) {
      _log.error('saving the Buddy name failed', e, st);
    }
  }

  Future<void> _handleEmailSignUp(String email, String password) async {
    setState(() {
      _isSaving = true;
      _authError = null;
    });
    if (!_signedUp) {
      try {
        await ref
            .read(authNotifierProvider.notifier)
            .signUpWithEmail(email, password);
        _signedUp = true;
      } catch (e) {
        _log.error('email sign-up failed', e);
        if (mounted) {
          setState(() {
            _authError = _mapSignUpError(e);
            _isSaving = false;
          });
        }
        return;
      }
    }
    try {
      await _completeRegistration();
    } catch (e) {
      // The account exists: a retry only saves again.
      _log.error('saving the registration after sign-up failed', e);
      if (mounted) {
        setState(() => _authError = ErrorCopy.actionFailed('Speichern'));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _mapSignUpError(Object e) {
    if (e is AuthWeakPasswordException) {
      // Only claim the password is in a breach when the backend explicitly
      // says so — `reasons` may also be `length` / `characters` / etc.
      if (e.reasons.contains('pwned')) {
        return 'Dieses Passwort wurde in einem Datenleck gefunden. '
            'Bitte wähle ein anderes.';
      }
      return 'Das Passwort ist zu unsicher.';
    }
    if (e is AuthApiException && e.code == 'user_already_exists') {
      return 'Diese E-Mail ist bereits registriert. Bitte melde dich an.';
    }
    return ErrorCopy.actionFailed('Die Registrierung');
  }

  Future<void> _handleGoogleSignUp() => _handleOAuthSignUp(
    ref.read(authNotifierProvider.notifier).signInWithGoogle,
    'Die Anmeldung mit Google',
  );

  Future<void> _handleAppleSignUp() => _handleOAuthSignUp(
    ref.read(authNotifierProvider.notifier).signInWithApple,
    'Die Anmeldung mit Apple',
  );

  /// Signs in through [signIn] (once: after it went through, a retry only
  /// saves the registration), then finishes the registration.
  Future<void> _handleOAuthSignUp(
    Future<void> Function() signIn,
    String signInWhat,
  ) async {
    setState(() {
      _isSaving = true;
      _authError = null;
    });
    if (!_oauthSignedIn) {
      try {
        await signIn();
        _oauthSignedIn = true;
      } catch (e) {
        _log.error('oauth sign-up failed', e);
        if (mounted) {
          setState(() {
            _authError = ErrorCopy.actionFailed(signInWhat);
            _isSaving = false;
          });
        }
        return;
      }
    }
    try {
      await _finalizeAfterOAuthSignIn();
    } catch (e) {
      _log.error('saving the registration after the oauth sign-in failed', e);
      if (mounted) {
        setState(() => _authError = ErrorCopy.actionFailed('Speichern'));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// After the Google/Apple sign-in: an account that already finished the
  /// registration goes on as after a sign-in (nothing of the wizard is
  /// saved over it); otherwise asks for an e-mail if needed, then saves.
  /// Throws when the profile can't be read or saved.
  Future<void> _finalizeAfterOAuthSignIn() async {
    if (!mounted) return;
    final profiles = ref.read(profileProvider.notifier);
    await profiles.fetchProfile();
    if (!mounted) return;
    final loaded = ref.read(profileProvider);
    if (loaded case AsyncError(:final error, :final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    if (loaded is! AsyncData<UserProfile?>) {
      throw StateError('the profile did not load');
    }
    if (!needsRegistration(loaded.value)) {
      _leave(RoutePaths.dashboard);
      return;
    }
    final user = ref.read(authRepositoryProvider).currentUser;
    if (_needsEmailCapture(user)) {
      setState(() {
        _showEmailCapture = true;
        _flow = _buildFlow();
      });
      // Defer _goToStep until after the rebuild that materialises the
      // email-capture PageView child; animating to an index that doesn't
      // exist yet is undefined behaviour.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goToStep(_emailCaptureStep);
      });
      return;
    }
    await _completeRegistration();
  }

  Future<void> _handleEmailCaptureSubmit() async {
    // Re-entry guard against races between tap registration and the button
    // disabling itself once isLoading flows to true in the next frame.
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _authError = null;
    });
    try {
      await _completeRegistration();
    } catch (e) {
      _log.error('profile create after email capture failed', e);
      if (mounted) {
        setState(() => _authError = ErrorCopy.actionFailed('Speichern'));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _handleEmailCaptureSkip() async {
    // Apple's Sign in with Apple policy prohibits forcing the user to
    // share a real address; this path creates the profile with a null
    // email. _createProfile's capture-step branch already passes null
    // when _capturedEmail is null, so we just clear the field and reuse
    // the submit flow.
    if (_isSaving) return;
    setState(() => _capturedEmail = null);
    await _handleEmailCaptureSubmit();
  }

  @override
  void dispose() {
    // Not while the tree is finalized.
    Future.microtask(() => _inProgress.end(this));
    _cancelPendingLines();
    _buddy.dispose();
    _pageController.dispose();
    super.dispose();
  }

  /// Steps laid out as a plain column scroll when they don't fit below the
  /// Buddy.
  static Widget _scrollable(Widget step) => SingleChildScrollView(child: step);

  /// The page of [step].
  Widget _page(int step) => switch (step) {
    _nameStep => SingleChildScrollView(
      padding: AppConstants.wizardStepPadding,
      child: BuddyNameStep(
        value: _buddyName,
        onChanged: (v) => setState(() => _buddyName = v),
        onSubmitted: _next,
      ),
    ),
    _consentStep => HealthConsentStep(
      checked: _healthConsentChecked,
      onChanged: (v) => setState(() => _healthConsentChecked = v),
    ),
    _birthYearStep => BirthYearStep(
      value: _birthYear,
      onChanged: (v) {
        setState(() => _birthYear = v);
        _reactWhenSettled('birthYear');
      },
    ),
    _genderStep => _scrollable(
      GenderStep(
        value: _gender,
        onChanged: (v) {
          setState(() => _gender = v);
          _reactTo(wizardKey('gender', v));
        },
      ),
    ),
    _heightWeightStep => HeightWeightStep(
      height: _height,
      weight: _weight,
      onHeightChanged: (v) {
        setState(() => _height = v);
        _reactWhenSettled('heightWeight');
      },
      onWeightChanged: (v) {
        setState(() => _weight = v);
        _reactWhenSettled('heightWeight');
      },
    ),
    _dietStep => _scrollable(
      DietStep(
        value: _diet,
        onChanged: (v) {
          setState(() => _diet = v);
          _reactTo(wizardKey('diet', v));
        },
      ),
    ),
    _symptomsStep => _scrollable(
      SymptomsStep(selected: _symptoms, onChanged: _onSymptomsChanged),
    ),
    _intolerancesStep => IntolerancesStep(
      selected: _intolerances,
      onChanged: _onIntolerancesChanged,
      triggers: _triggers,
      onTriggersChanged: (intolerance, t) =>
          setState(() => _triggers = {..._triggers, intolerance: t}),
    ),
    _authStep => AuthStep(
      isLoading: _isSaving,
      error: _authError,
      onEmailSignUp: _handleEmailSignUp,
      onGoogleSignUp: _handleGoogleSignUp,
      onAppleSignUp: _handleAppleSignUp,
    ),
    _ => EmailCaptureStep(
      value: _capturedEmail,
      isLoading: _isSaving,
      error: _authError,
      // Plain assignment: the wizard only reads _capturedEmail at submit
      // time, so per-keystroke rebuilds of the entire wizard tree are pure
      // waste. The step drives its own button-enabled state via its
      // internal controller.
      onChanged: (v) => _capturedEmail = v,
      onSubmit: _handleEmailCaptureSubmit,
      onSkip: _handleEmailCaptureSkip,
    ),
  };

  @override
  Widget build(BuildContext context) {
    // Read above the Scaffold: its body's MediaQuery has the inset removed.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Progress indicator
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppConstants.spacingMd,
                AppConstants.spacingMd,
                AppConstants.spacingMd,
                AppConstants.spacingSm,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppConstants.radiusXs),
                child: LinearProgressIndicator(
                  value: (_pageIndex + 1) / _flow.length,
                  backgroundColor: AppTheme.muted,
                  valueColor: const AlwaysStoppedAnimation(AppTheme.primary),
                  minHeight: 6,
                ),
              ),
            ),
            // Steps, under the Buddy
            Expanded(
              child: BuddyStepHost(
                controller: _buddy,
                name: _nameValid ? _name : 'Buddy',
                keyboardOpen: keyboardOpen,
                // The sign-up forms open the keyboard right away: their
                // header is compact from the start, so nothing jumps (and no
                // field moves under a tap) when it opens.
                compact: _currentStep >= _authStep,
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [for (final step in _flow) _page(step)],
                ),
              ),
            ),
            // Next button — only shown on pre-auth pages (not AuthStep, not
            // EmailCaptureStep); a resumed wizard's last step saves.
            if (_currentStep < _authStep)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingLg,
                ),
                child: widget.resume && _onLastProfileStep
                    ? BbButton(
                        tapKey: RegistrationWizardScreen.nextButtonKey,
                        label: 'Fertig',
                        icon: Icons.check,
                        isLoading: _isSaving,
                        onPressed: _finishResumed,
                      )
                    : BbButton(
                        tapKey: RegistrationWizardScreen.nextButtonKey,
                        label: 'Weiter',
                        icon: Icons.arrow_forward,
                        onPressed: _canAdvance ? _next : null,
                      ),
              ),
            // Back button — shown everywhere except on EmailCaptureStep
            if (_currentStep < _emailCaptureStep)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppConstants.spacingLg,
                  AppConstants.spacingSm,
                  AppConstants.spacingLg,
                  AppConstants.spacingLg,
                ),
                child: TextButton.icon(
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: _currentStep != _nameStep
                      ? const Text('Zurück')
                      : widget.resume
                      ? const Text('Abmelden')
                      : const Text('Zur Anmeldung'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.mutedForeground,
                  ),
                  onPressed: () {
                    HapticService.light();
                    FocusManager.instance.primaryFocus?.unfocus();

                    if (_currentStep != _nameStep) {
                      _back();
                    } else if (widget.resume) {
                      _signOut();
                    } else {
                      _leave(RoutePaths.auth);
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
