import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app_theme.dart';
import '../../config/constants.dart';
import '../../providers/buddy_chat_enabled_provider.dart';
import '../../providers/buddy_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/plus_provider.dart';
import '../../providers/rating_provider.dart';
import '../../providers/share_launcher_provider.dart';
import '../../providers/shares_provider.dart';
import '../../providers/tutorial_provider.dart';
import '../../providers/upgrade_gate_provider.dart';
import '../../router/navigation_extensions.dart';
import '../../router/route_names.dart';
import '../../services/app_version_service.dart';
import '../../services/plus/plus_copy.dart';
import '../../services/progress/progress_copy.dart';
import '../../services/purchases/purchases_gateway.dart';
import '../../utils/error_copy.dart';
import '../../utils/logger.dart';
import '../../utils/share_origin.dart';
import 'widgets/practice_card.dart';
import '../../widgets/buddy/buddy.dart';
import '../registration/widgets/step_field_label.dart';
import '../../widgets/common/bb_settings_item.dart';
import '../buddy_chat/buddy_memory_screen.dart';
import '../dashboard/widgets/reminders_ask_sheet.dart';
import '../dashboard/widgets/reminders_turn_on_button.dart';
import '../dashboard/widgets/streak_sheet.dart';
import '../../widgets/common/bottom_inset_padding.dart';

/// The Ich tab, without an app bar (its body sits in a [SafeArea], as
/// Home's does; the Buddy's name is the screen's heading): the Buddy with
/// his name (renaming him is in Einstellungen), then the rows in four groups
/// under small headers (none for a group with no row):
/// „Dein Fortschritt" (Streak & Ziel („Dein Streak"), Dein Verlauf),
/// „Dein Belly Buddy" (what he knows about me, „Erinnerungen sind aus" while
/// notifications are off ([remindersOffProvider]; „Einschalten": the
/// notification centre when switched off in the app, else the OS)),
/// „Teilen" (Mit Berater:in teilen, „Freund:innen einladen": the system
/// share sheet with a fixed text) and „App" (Einstellungen, Plus, Tutorial
/// wiederholen, „Belly Buddy bewerten", Feedback geben, the in-app form),
/// and the app version in small print.
///
/// Without a Buddy status (loading, error) the Buddy shows as 'Buddy',
/// without the Streak row.
class MeScreen extends ConsumerStatefulWidget {
  const MeScreen({super.key});

  static const remindersKey = Key('me_reminders');
  static const streakKey = Key('me_streak');
  static const progressKey = Key('me_progress');
  static const memoryKey = Key('me_buddy_memory');
  static const shareKey = Key('me_share');
  static const plusKey = Key('me_plus');
  static const settingsKey = Key('me_settings');
  static const tutorialKey = Key('me_tutorial');
  static const rateKey = Key('me_rate');
  static const feedbackKey = Key('me_feedback');
  static const inviteKey = Key('me_invite');

  @override
  ConsumerState<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends ConsumerState<MeScreen> {
  static const _log = AppLogger('MeScreen');

  final _buddy = BuddyController(mood: BuddyMood.happy);

  /// „Dein Streak" is open, or the goal chosen there still saves.
  bool _streakOpen = false;

  /// „Belly Buddy bewerten" is opening the store: further taps wait.
  bool _rating = false;

  @override
  void dispose() {
    _buddy.dispose();
    super.dispose();
  }

  /// „Dein Streak", saving a goal chosen there. Not while it is open or
  /// its goal still saves: a second one (a tap while the first closes)
  /// would start from the old status and race its write.
  Future<void> _openStreak() async {
    final status = ref.read(buddyProvider).value;
    if (_streakOpen || status == null) return;
    _streakOpen = true;
    try {
      await openStreakSheetAndSaveGoal(
        context,
        ref,
        status: status,
        today: ref.read(buddyClockProvider)(),
      );
    } finally {
      _streakOpen = false;
    }
  }

  /// „Belly Buddy bewerten": the store page for a review, else the plain
  /// store page, else a message. Never counts as the Buddy's rating ask.
  Future<void> _rate() async {
    if (_rating) return;
    _rating = true;
    try {
      final messenger = ScaffoldMessenger.of(context);
      final ok = await _openListing() || await _openStorePage();
      if (!ok) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Der Store konnte nicht geöffnet werden.'),
          ),
        );
      }
    } finally {
      _rating = false;
    }
  }

  /// The store page, ready for a review; whether it opened.
  Future<bool> _openListing() async {
    try {
      await ref.read(ratingLauncherProvider).openStoreListing();
      return true;
    } catch (e, st) {
      _log.error('Opening the store listing failed', e, st);
      return false;
    }
  }

  /// The plain store page; whether it opened.
  Future<bool> _openStorePage() async {
    try {
      final opened = await ref.read(appVersionServiceProvider).openStore();
      if (!opened) _log.error('The store page did not open');
      return opened;
    } catch (e, st) {
      _log.error('Opening the store failed', e, st);
      return false;
    }
  }

  /// The invite's share sheet is on its way: further taps wait.
  bool _sharing = false;

  /// „Freund:innen einladen": the share sheet with the invite text, anchored
  /// at the row ([rowContext]); a failing launcher says so (the text stays out of the log).
  Future<void> _invite(BuildContext rowContext) async {
    if (_sharing) return;
    _sharing = true;
    final origin = shareOriginOf(rowContext);
    final launcher = ref.read(shareLauncherProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await launcher(AppConstants.inviteShareText, origin);
    } catch (e, st) {
      _log.error('Opening the share sheet for the invite failed', e, st);
      messenger.showSnackBar(
        SnackBar(content: Text(ErrorCopy.actionFailed('Teilen'))),
      );
    } finally {
      _sharing = false;
    }
  }

  /// „Feedback geben" is on its way: a second tap in the same frame opens
  /// nothing (cleared on the next frame, as [_openingShare]).
  bool _openingFeedback = false;

  void _openFeedback() {
    if (_openingFeedback) return;
    _openingFeedback = true;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _openingFeedback = false,
    );
    unawaited(context.push(RoutePaths.feedback));
  }

  /// The share list is on its way: a second tap in the same frame opens
  /// nothing. From the next frame the pushed route covers this screen and
  /// takes the taps, so the flag is cleared then, not when the push
  /// completes: a `go` that replaces the stack never completes it.
  bool _openingShare = false;

  /// The share row: the list; with no share (or no list) the create screen
  /// on top of it, unless Plus is locked (a new link needs it, connecting
  /// to a dietitian from the list is free).
  void _openShare() {
    if (_openingShare) return;
    _openingShare = true;
    unawaited(ref.read(shareRowBadgeProvider.notifier).markTapped());
    final shares = ref.read(sharesProvider).value;
    WidgetsBinding.instance.addPostFrameCallback((_) => _openingShare = false);
    unawaited(context.push(RoutePaths.shares));
    // Without a share the create screen goes on top of the list at once;
    // while Plus is locked the list alone, so no paywall stands before the
    // free „Berater:in verbinden".
    if ((shares == null || shares.isEmpty) && !ref.read(plusLockedProvider)) {
      unawaited(context.push(RoutePaths.shareCreate));
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(buddyProvider).value;
    final version = ref.watch(currentVersionProvider).value;
    final remindersOff = ref.watch(remindersOffProvider).value ?? false;
    // Watched so the list is loaded when the row is tapped; only whether it
    // is empty matters here.
    ref.watch(sharesProvider.select((s) => s.value?.isEmpty));
    // Without an SDK key (R14) nothing can be bought: no row.
    final paywallOn =
        ref.watch(paywallEnabledProvider) &&
        ref.watch(purchasesGatewayProvider.select((g) => g.available));
    // While the status loads or fails the row shows without a subtitle: any
    // line could be wrong for a subscriber. The value is not enough: after
    // an account switch Riverpod keeps the previous (blanked) value while
    // the next user's status loads.
    final plusSubtitle = paywallOn
        ? ref.watch(
            plusProvider.select(
              (p) => p.isLoading || p.hasError ? null : p.value,
            ),
          )
        : null;
    final chatOn = ref.watch(buddyChatEnabledProvider);
    final showShareBadge = ref.watch(shareRowBadgeProvider).value ?? false;

    // A group whose rows are all hidden shows no header.
    final groups = <(String, List<Widget>)>[
      (
        'Dein Fortschritt',
        [
          if (status != null)
            BbSettingsItem(
              key: MeScreen.streakKey,
              icon: Icons.local_fire_department_outlined,
              title: 'Streak & Ziel',
              subtitle: _streakSubtitle(status),
              onTap: () => unawaited(_openStreak()),
            ),
          BbSettingsItem(
            key: MeScreen.progressKey,
            icon: Icons.calendar_view_week_outlined,
            title: ProgressCopy.title,
            subtitle: ProgressCopy.meSubtitle,
            onTap: () => context.push(RoutePaths.progress),
          ),
        ],
      ),
      (
        'Dein Belly Buddy',
        [
          if (chatOn)
            BbSettingsItem(
              key: MeScreen.memoryKey,
              icon: Icons.bookmark_outline,
              title: BuddyMemoryScreen.title,
              subtitle: 'Das merkt sich der Belly Buddy, du kannst es löschen',
              onTap: () => context.push(RoutePaths.buddyMemory),
            ),
          if (remindersOff)
            // Switched off in the app: the notification centre; else this
            // device's OS permission, as the Buddy's ask.
            RemindersTurnOnButton(
              openCentreWhenOff: true,
              builder: (context, onTurnOn) => BbSettingsItem(
                key: MeScreen.remindersKey,
                icon: Icons.notifications_off_outlined,
                title: 'Erinnerungen sind aus',
                subtitle: remindersTurnOnLabel,
                onTap: onTurnOn,
              ),
            ),
        ],
      ),
      (
        'Teilen',
        [
          BbSettingsItem(
            key: MeScreen.shareKey,
            icon: Icons.person_add_alt_1_outlined,
            title: 'Mit Berater:in teilen',
            subtitle: 'Tagebuch freigeben, z. B. für Diätolog:in oder Ärzt:in',
            badge: showShareBadge ? 'Neu' : null,
            onTap: _openShare,
          ),
          // The Builder's context is the row's: its box anchors the share popover.
          Builder(
            builder: (rowContext) => BbSettingsItem(
              key: MeScreen.inviteKey,
              icon: Icons.share_outlined,
              title: 'Freund:innen einladen',
              subtitle: 'Erzähl anderen von Belly Buddy',
              onTap: () => unawaited(_invite(rowContext)),
            ),
          ),
        ],
      ),
      (
        'App',
        [
          BbSettingsItem(
            key: MeScreen.settingsKey,
            icon: Icons.settings_outlined,
            title: 'Einstellungen',
            subtitle: 'Profil, Benachrichtigungen, Konto',
            onTap: () => context.push(RoutePaths.settings),
          ),
          if (paywallOn)
            BbSettingsItem(
              key: MeScreen.plusKey,
              icon: Icons.workspace_premium_outlined,
              title: PlusCopy.title,
              subtitle: plusSubtitle == null
                  ? null
                  : PlusCopy.statusLine(plusSubtitle),
              onTap: () => unawaited(context.openPlus()),
            ),
          BbSettingsItem(
            key: MeScreen.tutorialKey,
            icon: Icons.replay,
            title: 'Tutorial wiederholen',
            subtitle: 'Die Tour durch Home nochmal ansehen',
            onTap: () =>
                ref.read(tutorialProvider.notifier).replayFrom(context),
          ),
          BbSettingsItem(
            key: MeScreen.rateKey,
            icon: Icons.star_outline,
            title: 'Belly Buddy bewerten',
            subtitle: 'Sag anderen, wie dir die App gefällt',
            onTap: () => unawaited(_rate()),
          ),
          BbSettingsItem(
            key: MeScreen.feedbackKey,
            icon: Icons.feedback_outlined,
            title: 'Feedback geben',
            subtitle: 'Teile uns deine Ideen und Wünsche mit',
            onTap: _openFeedback,
          ),
        ],
      ),
    ].where((g) => g.$2.isNotEmpty).toList();

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        bottom: false,
        child: BottomInsetPadding(
          padding: const EdgeInsets.fromLTRB(
            AppConstants.spacingMd,
            AppConstants.spacingSm,
            AppConstants.spacingMd,
            AppConstants.spacingLg,
          ),
          builder: (context, padding) => SingleChildScrollView(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  controller: _buddy,
                  name: status?.state.name ?? 'Buddy',
                ),
                AppConstants.gap24,
                // Brings its own gap below, so without a practice there is
                // a single 24 under the header.
                const PracticeCardSlot(),
                for (final (g, (title, rows)) in groups.indexed) ...[
                  if (g > 0) AppConstants.gap24,
                  StepFieldLabel(title),
                  AppConstants.gap8,
                  for (final (i, row) in rows.indexed) ...[
                    if (i > 0) AppConstants.gap12,
                    row,
                  ],
                ],
                if (version != null) ...[
                  AppConstants.gap24,
                  Text(
                    'Version $version',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: AppTheme.fontSizeCaption,
                      color: AppTheme.mutedForeground,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// „🔥 3 Tage · Ziel: 14 Tage", or „· Noch kein Ziel".
  static String _streakSubtitle(BuddyStatus status) {
    final streak = status.streak;
    final goal = status.state.streakGoal;
    final days = '$streak ${streak == 1 ? 'Tag' : 'Tage'}';
    return '🔥 $days · ${goal == null ? 'Noch kein Ziel' : 'Ziel: $goal Tage'}';
  }
}

/// The Buddy and, centred beside him, his name.
class _Header extends StatelessWidget {
  const _Header({required this.controller, required this.name});

  final BuddyController controller;
  final String name;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox.square(
          dimension: AppConstants.meBuddySize,
          child: AnimatedBuddy(controller: controller, name: name),
        ),
        const SizedBox(width: AppConstants.spacingMd),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              name,
              style: const TextStyle(
                fontSize: AppTheme.fontSizeHeading,
                fontWeight: FontWeight.w700,
                color: AppTheme.foreground,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
