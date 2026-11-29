import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../utils/error_copy.dart';
import '../../../config/app_theme.dart';
import '../../../config/constants.dart';
import '../../../models/user_profile.dart';
import '../../../providers/notification_provider.dart';
import '../../../providers/profile_provider.dart';
import '../../../providers/shares_provider.dart';
import '../../../repositories/notification_repository.dart';
import '../../../services/daily_review/daily_review_rules.dart';
import '../../../services/notifications/reminder_planner.dart';
import '../../../utils/date_format_utils.dart';
import '../../../utils/logger.dart';
import '../../../widgets/common/bb_async_state.dart';
import '../../../widgets/common/bb_card.dart';
import '../../../widgets/common/settings_section_card.dart';
import '../../../widgets/common/weekly_tips_switch.dart';
import '../../dashboard/widgets/reminders_ask_sheet.dart';
import 'quiet_hours_sheet.dart';
import 'reminder_time_picker.dart';

/// The notification centre (spec §10a): one list. The master switch
/// „Benachrichtigungen" with this device's OS permission below it
/// („Einschalten" takes the opt-in path, [turnOnRemindersOrSay]); one row
/// per type with its time(s) and switch; „Ruhezeiten". The rows show the
/// user's wishes (the profile), whatever the OS allows; the master off
/// greys them, keeping their values. No switch is ever written because of
/// the OS permission. Times picked inside the quiet hours are refused
/// ([insideQuietHours]).
class SettingsNotificationsScreen extends ConsumerStatefulWidget {
  const SettingsNotificationsScreen({super.key});

  /// The „Am Abend" time chip.
  static const eveningTimeKey = Key('settings_evening_time');

  /// The „Ruhezeiten" times chip (opens [QuietHoursSheet]).
  static const quietHoursKey = Key('settings_quiet_hours');

  /// „Das liegt in deinen Ruhezeiten (22:00–07:00)."
  static String insideQuietHoursCopy(UserProfile p) =>
      'Das liegt in deinen Ruhezeiten (${p.quietStart}–${p.quietEnd}).';

  static const footer =
      'Wir erinnern dich nicht, wenn du schon eingetragen hast.';

  @override
  ConsumerState<SettingsNotificationsScreen> createState() =>
      _SettingsNotificationsScreenState();
}

class _SettingsNotificationsScreenState
    extends ConsumerState<SettingsNotificationsScreen> {
  static const _log = AppLogger('NotificationSettings');

  /// „Einschalten" is under way.
  bool _turningOn = false;

  /// Saves [change] applied to the profile as it is now
  /// ([ProfileNotifier.updateWith]), so writes close together never undo
  /// each other. A failure says so.
  void _save(UserProfile Function(UserProfile) change) {
    final messenger = ScaffoldMessenger.of(context);
    ref.read(profileProvider.notifier).updateWith(change).catchError((
      Object e,
    ) {
      _log.error('saving failed', e);
      showErrorSnackOn(messenger, ErrorCopy.actionFailed('Speichern'));
    });
  }

  /// The master switch: only `notifications_enabled`; the types keep their
  /// values. Off on purpose holds the Buddy's ask off for a week
  /// ([holdOffReminderAsks]).
  void _setMaster(bool on) {
    _save((p) => p.copyWith(notificationsEnabled: on));
    if (on) return;
    holdOffReminderAsks(
      ref,
    ).catchError((Object e) => _log.error('storing the hold-off failed', e));
  }

  Future<void> _turnOn() async {
    if (_turningOn) return;
    setState(() => _turningOn = true);
    try {
      await turnOnRemindersOrSay(context, ref);
    } finally {
      if (mounted) {
        ref.invalidate(notificationPermissionProvider);
        setState(() => _turningOn = false);
      }
    }
  }

  /// The message for [time] inside the quiet hours, else null.
  String? _refuse(String time) {
    final profile = ref.read(profileProvider).value;
    if (profile == null || !insideQuietHours(profile, time)) return null;
    return SettingsNotificationsScreen.insideQuietHoursCopy(profile);
  }

  /// „Am Abend": the time from the system picker, clamped to the review's
  /// range ([clampReviewMinutes]: it also rules when Home shows the
  /// review); refused inside the quiet hours.
  Future<void> _pickEveningTime(UserProfile profile) async {
    final minutes = reviewMinutesOf(profile.dailyReviewTime);
    final picked = await showTimePicker24h(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      helpText: 'Uhrzeit wählen',
    );
    if (picked == null || !mounted) return;
    final time = _formatMinutes(
      clampReviewMinutes(picked.hour * 60 + picked.minute),
    );
    final refusal = _refuse(time);
    if (refusal != null) {
      showErrorSnack(context, refusal);
      return;
    }
    if (time == ref.read(profileProvider).value?.dailyReviewTime) return;
    _save((p) => p.copyWith(dailyReviewTime: time));
  }

  Future<void> _editQuietHours(UserProfile profile) async {
    final picked = await showQuietHoursSheet(
      context,
      start: profile.quietStart,
      end: profile.quietEnd,
    );
    if (picked == null || !mounted) return;
    _save((p) => p.copyWith(quietStart: picked.start, quietEnd: picked.end));
  }

  static String _formatMinutes(int minutes) =>
      formatHourMinute(minutes ~/ 60, minutes % 60);

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileProvider);

    return Scaffold(
      backgroundColor: AppTheme.screenBackground,
      appBar: AppBar(
        backgroundColor: AppTheme.screenBackground,
        title: const Text('Benachrichtigungen'),
      ),
      body: profileState.when(
        loading: () => const BbLoadingState(),
        error: (e, _) => BbErrorState(
          message: ErrorCopy.loadFailed('Deine Einstellungen', plural: true),
          onRetry: () => ref.read(profileProvider.notifier).fetchProfile(),
        ),
        data: (profile) {
          if (profile == null) {
            return const Center(child: Text('Kein Profil.'));
          }
          return _list(profile);
        },
      ),
    );
  }

  Widget _list(UserProfile profile) {
    final master = profile.notificationsEnabled;
    final hadDietitian = ref.watch(hadDietitianProvider);
    final permission = ref.watch(notificationPermissionProvider).value;

    /// A type's switch: editable only while the master is on.
    Widget typeSwitch(
      String title,
      bool value,
      UserProfile Function(UserProfile, bool) change, {
      String? subtitle,
    }) => SwitchListTile(
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, style: AppTheme.captionMutedStyle),
      value: value,
      activeThumbColor: AppTheme.primary,
      contentPadding: EdgeInsets.zero,
      onChanged: master ? (v) => _save((p) => change(p, v)) : null,
    );

    const divider = Divider(
      color: AppTheme.border,
      thickness: AppConstants.dividerThickness,
    );

    return SingleChildScrollView(
      padding: AppConstants.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BbCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  title: const Text('Benachrichtigungen'),
                  value: master,
                  activeThumbColor: AppTheme.primary,
                  contentPadding: EdgeInsets.zero,
                  onChanged: _setMaster,
                ),
                if (permission != null)
                  _DeviceStatus(
                    allowed: permission == NotificationPermission.granted,
                    busy: _turningOn,
                    onTurnOn: () => unawaited(_turnOn()),
                  ),
              ],
            ),
          ),
          AppConstants.gap16,
          _Greyed(
            enabled: master,
            child: BbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  typeSwitch(
                    'Mahlzeiten',
                    profile.remindersEnabled,
                    (p, v) => p.copyWith(remindersEnabled: v),
                  ),
                  ReminderTimePicker(
                    selectedTimes: profile.mealReminderTimes,
                    refuse: _refuse,
                    onChanged: master
                        ? (times) =>
                              _save((p) => p.copyWith(mealReminderTimes: times))
                        : null,
                  ),
                  AppConstants.gap8,
                  divider,
                  typeSwitch(
                    'Am Abend',
                    profile.dailySummaryEnabled,
                    (p, v) => p.copyWith(dailySummaryEnabled: v),
                  ),
                  TimeChip(
                    tapKey: SettingsNotificationsScreen.eveningTimeKey,
                    text: _formatMinutes(
                      reviewMinutesOf(profile.dailyReviewTime),
                    ),
                    label: 'Uhrzeit am Abend ändern',
                    onTap: master ? () => _pickEveningTime(profile) : null,
                  ),
                  AppConstants.gap8,
                  divider,
                  typeSwitch(
                    'Verträglichkeits-Test',
                    profile.testReminders,
                    (p, v) => p.copyWith(testReminders: v),
                    subtitle: '09:00 an Test-Tagen',
                  ),
                  divider,
                  typeSwitch(
                    'Neue Tipps',
                    profile.pushEnabled,
                    (p, v) => p.copyWith(pushEnabled: v),
                  ),
                  if (hadDietitian) ...[
                    divider,
                    typeSwitch(
                      'Tipps von deiner Berater:in',
                      profile.dietitianTipPush,
                      (p, v) => p.copyWith(dietitianTipPush: v),
                    ),
                  ],
                  divider,
                  typeSwitch(
                    'Wochenrückblick',
                    profile.weeklyRecapReminder,
                    (p, v) => p.copyWith(weeklyRecapReminder: v),
                    subtitle: 'Montag 09:00',
                  ),
                ],
              ),
            ),
          ),
          AppConstants.gap16,
          _Greyed(
            enabled: master,
            child: BbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  typeSwitch(
                    'Ruhezeiten',
                    profile.quietHoursEnabled,
                    (p, v) => p.copyWith(quietHoursEnabled: v),
                  ),
                  TimeChip(
                    tapKey: SettingsNotificationsScreen.quietHoursKey,
                    text: '${profile.quietStart} – ${profile.quietEnd}',
                    label: 'Ruhezeiten ändern',
                    onTap: master ? () => _editQuietHours(profile) : null,
                  ),
                  AppConstants.gap8,
                ],
              ),
            ),
          ),
          AppConstants.gap12,
          const Text(
            SettingsNotificationsScreen.footer,
            style: AppTheme.captionMutedStyle,
          ),
          AppConstants.gap24,
          // Generation, not delivery: its own section, never greyed.
          const SettingsSectionCard(
            icon: Icons.lightbulb_outline,
            title: 'Tipps',
            child: WeeklyTipsSwitch(),
          ),
          AppConstants.gap32,
        ],
      ),
    );
  }
}

/// „Auf diesem Handy erlaubt" / „Auf diesem Handy aus" [Einschalten].
class _DeviceStatus extends StatelessWidget {
  const _DeviceStatus({
    required this.allowed,
    required this.busy,
    required this.onTurnOn,
  });

  final bool allowed;
  final bool busy;
  final VoidCallback onTurnOn;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        allowed
            ? Icons.notifications_active_outlined
            : Icons.notifications_off_outlined,
        size: AppConstants.iconSizeSm,
        color: AppTheme.mutedForeground,
      ),
      const SizedBox(width: AppConstants.spacingSm),
      Expanded(
        child: Text(
          allowed ? 'Auf diesem Handy erlaubt' : 'Auf diesem Handy aus',
          style: AppTheme.captionMutedStyle,
        ),
      ),
      if (!allowed)
        TextButton(
          onPressed: busy ? null : onTurnOn,
          style: TextButton.styleFrom(
            minimumSize: AppConstants.minTapSize,
            foregroundColor: AppTheme.primaryForeground,
          ),
          child: const Text(remindersTurnOnLabel),
        ),
    ],
  );
}

/// [child] dimmed unless [enabled] (the master switch off); its controls
/// are disabled by their own callbacks.
class _Greyed extends StatelessWidget {
  const _Greyed({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: enabled ? 1.0 : AppConstants.disabledOpacity,
    duration: AppConstants.animFast,
    child: child,
  );
}
