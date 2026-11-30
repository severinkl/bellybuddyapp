import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../config/app_theme.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/meal_draft_provider.dart';
import '../../../providers/outbox_provider.dart';
import '../../../utils/error_copy.dart';
import '../../../utils/settled_value.dart';

import '../../../router/route_names.dart';
import '../../../widgets/common/bb_button.dart';
import '../../../widgets/common/confirm_dialog.dart';
import '../../../widgets/common/settings_section_card.dart';
import '../../../widgets/common/unsent_sign_out_dialog.dart';
import 'delete_account_dialog.dart';
import 'password_change_section.dart';
import '../../../config/constants.dart';
import '../../../widgets/common/bottom_inset_padding.dart';

class SettingsAccountScreen extends ConsumerStatefulWidget {
  const SettingsAccountScreen({super.key});

  @override
  ConsumerState<SettingsAccountScreen> createState() =>
      _SettingsAccountScreenState();
}

class _SettingsAccountScreenState extends ConsumerState<SettingsAccountScreen> {
  bool _isDeleting = false;
  bool _isSigningOut = false;

  Future<void> _signOut() async {
    final hasEntries = ref.read(pendingOutboxProvider).isNotEmpty;
    final hasDraft = ref.read(mealDraftProvider).currentValue != null;
    if (!hasEntries && !hasDraft) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Abmelden?',
        body:
            'Deine Einträge bleiben gespeichert. Du kannst dich jederzeit '
            'wieder anmelden.',
        cancelLabel: 'Abbrechen',
        confirmLabel: 'Abmelden',
      );
      if (confirmed && mounted) await _finishSignOut();
      return;
    }
    final choice = await showUnsentSignOutDialog(
      context,
      entries: hasEntries,
      draft: hasDraft,
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case UnsentSignOutChoice.keep:
        await _finishSignOut();
      case UnsentSignOutChoice.discard:
        await _finishSignOut(discardUnsent: true);
      case UnsentSignOutChoice.sendFirst:
        await _sendThenSignOut();
    }
  }

  Future<void> _sendThenSignOut() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSigningOut = true);
    try {
      await ref.read(outboxRunnerProvider).flush();
    } catch (_) {
      // Still pending below: stays signed in and says so.
    }
    if (!mounted) return;
    if (ref.read(pendingOutboxProvider).isNotEmpty) {
      setState(() => _isSigningOut = false);
      showErrorSnackOn(messenger, ErrorCopy.offline);
      return;
    }
    await _finishSignOut();
  }

  Future<void> _finishSignOut({bool discardUnsent = false}) async {
    setState(() => _isSigningOut = true);
    try {
      await ref
          .read(authNotifierProvider.notifier)
          .signOut(discardUnsent: discardUnsent);
    } finally {
      if (mounted) setState(() => _isSigningOut = false);
    }
    if (mounted) context.go(RoutePaths.auth);
  }

  void _showDeleteDialog() async {
    final deleted = await showDeleteAccountDialog(context);
    if (deleted && mounted) {
      setState(() => _isDeleting = true);
    }
  }

  String _formatAuthMethod(String? method) {
    return switch (method) {
      'google' => 'Google',
      'apple' => 'Apple',
      'email' => 'E-Mail',
      _ => 'E-Mail',
    };
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final authMethod = ref
        .read(authNotifierProvider.notifier)
        .detectAuthMethod();
    final showPasswordSection = authMethod == 'email' || authMethod == null;

    return Scaffold(
      backgroundColor: AppTheme.screenBackground,
      appBar: AppBar(
        backgroundColor: AppTheme.screenBackground,
        title: const Text('Konto & Sicherheit'),
      ),
      body: BottomInsetPadding(
        padding: AppConstants.paddingLg,
        builder: (context, padding) => SingleChildScrollView(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Account info card
              SettingsSectionCard(
                icon: Icons.person_outline,
                title: 'Kontoinformationen',
                child: Column(
                  children: [
                    // TODO(email-capture-followup): prefer profile.email (the
                    // address captured in the registration wizard's email-
                    // capture step) over auth.users.email so users who signed
                    // up with Apple "Hide My Email" see their real address
                    // here instead of `…@privaterelay.appleid.com`.
                    _InfoRow(label: 'E-Mail', value: user?.email ?? '—'),
                    AppConstants.gap8,
                    _InfoRow(
                      label: 'Anmeldemethode',
                      value: _formatAuthMethod(authMethod),
                    ),
                    if (showPasswordSection) ...[
                      AppConstants.gap12,
                      const PasswordChangeSection(),
                    ],
                  ],
                ),
              ),
              AppConstants.gap16,

              // Sign out
              BbButton(
                label: 'Abmelden',
                isSecondary: true,
                icon: Icons.logout,
                isLoading: _isSigningOut,
                onPressed: _signOut,
              ),
              AppConstants.gap24,

              // Danger zone
              SettingsSectionCard(
                icon: Icons.warning_amber_rounded,
                title: 'Konto löschen',
                iconColor: AppTheme.destructive,
                titleColor: AppTheme.destructive,
                cardColor: Colors.white,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Das Löschen deines Kontos entfernt alle deine Daten dauerhaft. Diese Aktion kann nicht rückgängig gemacht werden.',
                      style: TextStyle(fontSize: AppTheme.fontSizeBody),
                    ),
                    AppConstants.gap16,
                    BbButton(
                      label: _isDeleting ? 'Wird gelöscht...' : 'Konto löschen',
                      isDestructive: true,
                      icon: Icons.delete_outline,
                      isLoading: _isDeleting,
                      onPressed: _showDeleteDialog,
                    ),
                  ],
                ),
              ),
              AppConstants.gap32,
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeBody,
            color: AppTheme.mutedForeground,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(
            fontSize: AppTheme.fontSizeBody,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
