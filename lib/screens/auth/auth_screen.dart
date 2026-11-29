import 'dart:io' show Platform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthApiException;
import '../../utils/error_copy.dart';
import '../../config/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/profile_provider.dart';
import '../../router/route_names.dart';
import '../../widgets/common/bb_button.dart';
import '../../widgets/common/bb_auth_banner.dart';
import '../../widgets/common/bb_password_field.dart';
import '../../widgets/common/bb_social_button.dart';
import '../../config/constants.dart';

enum _AuthView { login, forgotPassword }

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  static const emailFieldKey = Key('auth_email_field');
  static const passwordFieldKey = Key('auth_password_field');
  static const submitLoginButtonKey = Key('auth_submit_button');
  static const errorMessageKey = Key('auth_error_message');
  static const backButtonKey = Key('auth_back_button');
  static const signedOutMessageKey = Key('auth_signed_out_message');

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  _AuthView _view = _AuthView.login;
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  String? _error;
  bool _resetSent = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _navigateAfterAuth() async {
    if (!mounted) return;
    await ref.read(profileProvider.notifier).fetchProfile();
    if (!mounted) return;
    context.go(RoutePaths.dashboard);
  }

  Future<void> _handleEmailAuth() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await ref
          .read(authNotifierProvider.notifier)
          .signInWithEmail(
            _emailController.text.trim(),
            _passwordController.text,
          );
      await _navigateAfterAuth();
    } catch (e) {
      setState(() => _error = 'E-Mail oder Passwort ist falsch.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await ref.read(authNotifierProvider.notifier).signInWithGoogle();
      await _navigateAfterAuth();
    } catch (e) {
      setState(
        () => _error = ErrorCopy.actionFailed('Die Anmeldung mit Google'),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleAppleSignIn() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await ref.read(authNotifierProvider.notifier).signInWithApple();
      await _navigateAfterAuth();
    } catch (e) {
      setState(
        () => _error = ErrorCopy.actionFailed('Die Anmeldung mit Apple'),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleResetPassword() async {
    if (_emailController.text.trim().isEmpty) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await ref
          .read(authNotifierProvider.notifier)
          .resetPassword(_emailController.text.trim());
      setState(() => _resetSent = true);
    } catch (e) {
      setState(() => _error = _mapResetPasswordError(e));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Back to the welcome screen: to the one below when it pushed this
  /// screen (as it was left), otherwise a fresh one.
  void _toWelcome() {
    // The sign-out message was seen: the router sends there no more.
    ref.read(signedOutByServerProvider.notifier).dismiss();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RoutePaths.welcome);
    }
  }

  void _showLogin() => setState(() {
    _error = null;
    _resetSent = false;
    _view = _AuthView.login;
  });

  String _mapResetPasswordError(Object e) {
    if (e is AuthApiException && e.code == 'over_email_send_rate_limit') {
      return ErrorCopy.busy;
    }
    return ErrorCopy.actionFailed('Zurücksetzen');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppConstants.paddingLg,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // „Passwort vergessen?" goes back to the sign-in, the
                // sign-in to the welcome screen.
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    key: AuthScreen.backButtonKey,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Zurück',
                    onPressed: _view == _AuthView.forgotPassword
                        ? _showLogin
                        : _toWelcome,
                  ),
                ),
                Text(
                  _view == _AuthView.forgotPassword
                      ? 'Passwort vergessen?'
                      : 'Willkommen zurück',
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeDisplay,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.foreground,
                  ),
                  textAlign: TextAlign.center,
                ),
                AppConstants.gap8,
                Text(
                  _view == _AuthView.forgotPassword
                      ? 'Gib deine E-Mail ein, um dein Passwort zurückzusetzen.'
                      : 'Melde dich bei Belly Buddy an',
                  style: const TextStyle(
                    fontSize: AppTheme.fontSizeBodyLG,
                    color: AppTheme.mutedForeground,
                  ),
                  textAlign: TextAlign.center,
                ),
                AppConstants.gap32,

                // The server ended the session (spec §10c); a deliberate
                // „Abmelden" shows nothing.
                if (_error == null && ref.watch(signedOutByServerProvider))
                  const BbAuthBanner(
                    text: ErrorCopy.signedOut,
                    isError: false,
                    loginMessageKey: AuthScreen.signedOutMessageKey,
                  ),

                if (_error != null)
                  BbAuthBanner(
                    text: _error!,
                    isError: true,
                    loginMessageKey: AuthScreen.errorMessageKey,
                  ),

                if (_resetSent && _view == _AuthView.forgotPassword)
                  const BbAuthBanner(
                    text: 'E-Mail zum Zurücksetzen wurde gesendet!',
                    isError: false,
                  ),

                // Email field
                TextFormField(
                  key: AuthScreen.emailFieldKey,
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'E-Mail',
                    hintText: 'deine@email.de',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'E-Mail ist erforderlich';
                    }
                    if (!v.contains('@')) return 'Ungültige E-Mail';
                    return null;
                  },
                ),
                AppConstants.gap16,

                // Password field (not for forgot password)
                if (_view != _AuthView.forgotPassword) ...[
                  BbPasswordField(
                    key: AuthScreen.passwordFieldKey,
                    controller: _passwordController,
                    validator: (v) {
                      if (v == null || v.isEmpty) {
                        return 'Passwort ist erforderlich';
                      }
                      return null;
                    },
                  ),
                  AppConstants.gap8,

                  // Forgot password link
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => setState(() {
                        _view = _AuthView.forgotPassword;
                        _error = null;
                      }),
                      child: const Text('Passwort vergessen?'),
                    ),
                  ),
                ],

                AppConstants.gap16,

                // Submit button
                BbButton(
                  key: AuthScreen.submitLoginButtonKey,
                  label: _view == _AuthView.forgotPassword
                      ? 'Zurücksetzen'
                      : 'Anmelden',
                  isLoading: _isLoading,
                  onPressed: _view == _AuthView.forgotPassword
                      ? _handleResetPassword
                      : _handleEmailAuth,
                ),

                if (_view != _AuthView.forgotPassword) ...[
                  AppConstants.gap24,
                  const Row(
                    children: [
                      Expanded(child: Divider(color: AppTheme.border)),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'oder',
                          style: TextStyle(color: AppTheme.mutedForeground),
                        ),
                      ),
                      Expanded(child: Divider(color: AppTheme.border)),
                    ],
                  ),
                  AppConstants.gap24,

                  BbSocialButton.google(
                    onPressed: _isLoading ? null : _handleGoogleSignIn,
                  ),

                  if (Platform.isIOS) ...[
                    AppConstants.gap12,
                    BbSocialButton.apple(
                      onPressed: _isLoading ? null : _handleAppleSignIn,
                    ),
                  ],
                ],

                AppConstants.gap24,

                // Toggle or back
                TextButton(
                  // „Registrieren" goes straight into the sign-up: back on
                  // the welcome screen the Buddy would be asleep again, one
                  // wake-up away from „Los geht's".
                  onPressed: _view == _AuthView.forgotPassword
                      ? _showLogin
                      : () => context.go(RoutePaths.registration),
                  child: Text(
                    _view == _AuthView.forgotPassword
                        ? 'Zurück zur Anmeldung'
                        : 'Noch kein Konto? Registrieren',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
