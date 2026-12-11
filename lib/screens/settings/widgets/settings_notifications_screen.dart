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
import '../../dashboard/widgets/reminders_turn_on_button.dart';
import '../../../widgets/common/time_picker_24h.dart';
import 'quiet_hours_sheet.dart';
import 'reminder_time_picker.dart';
import '../../../widgets/common/bottom_inset_padding.dart';

/// The notification centre (spec §10a). The rows show the user's wishes
/// (the profile), never rewritten for the OS permission; the master off
/// greys them but keeps the „Abend-Check" time editable (it also sets the
/// daily review). Quiet-hour times: new ones refused, saved ones marked.
class SettingsNotificationsScreen extends ConsumerStatefulWidget {
  const SettingsNotificationsScreen({super.key});

  /// The „Abend-Check" time chip.
  static const eveningTimeKey = Key('settings_evening_time');

  /// The „Ruhezeiten" times chip (opens [QuietHoursSheet]).
  static const quietHoursKey = Key('settings_quiet_hours');

  /// „Das liegt in deinen Ruhezeiten (22:00–07:00)."
  static String insideQuietHoursCopy(UserProfile p) =>
      'Das liegt in deinen Ruhezeiten (${p.quietStart}–${p.quietEnd}).';

  /// The mark of a saved [time] inside the quiet hours.
  static String quietHoursHint(String time) =>
      '$time liegt in deinen Ruhezeiten – diese Erinnerung kommt nicht.';

  /// The mark of a saved meal [time] past the first [maxMealSlots]: the
  /// plan never schedules it.
  static String pastMaxMealTimesHint(String time) =>
      'Wir erinnern dich nur an $maxMealSlots Zeiten – an $time nicht.';

  static const footer =
      'Wir erinnern dich nicht, wenn du schon eingetragen hast.';

  @override
  ConsumerState<SettingsNotificationsScreen> createState() =>
      _SettingsNotificationsScreenState();
}

class _SettingsNotificationsScreenState
    extends ConsumerState<SettingsNotificationsScreen> {
  static const _log = AppLogger('NotificationSettings');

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

  /// „Neue Tipps" switched: the user decided, a later grant on this device
  /// leaves it as it is ([clearPushOnAtGrant]).
  void _pushSwitched() => clearPushOnAtGrant(ref).catchError(
    (Object e) => _log.error('clearing the grant turn-on failed', e),
  );

  /// The message for [time] inside the quiet hours, else null.
  String? _refuse(String time) {
    final profile = ref.read(profileProvider).value;
    if (profile == null || !insideQuietHours(profile, time)) return null;
    return SettingsNotificationsScreen.insideQuietHoursCopy(profile);
  }

  /// „Abend-Check": the time from the system picker, clamped to the review's
  /// range ([clampReviewMinutes]: it also rules when Home shows the
  /// review); refused inside the quiet hours. Editable also while the
  /// master is off.
  Future<void> _pickEveningTime(UserProfile profile) async {
    final minutes = reviewMinutesOf(profile.dailyReviewTime);
    final picked = await showTimePicker24h(
      context: context,
      initialTime: timeOfDayOfMinutes(minutes),
      helpText: 'Uhrzeit wählen',
    );
    if (picked == null || !mounted) return;
    final time = formatMinutes(clampReviewMinutes(minutesOfTimeOfDay(picked)));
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
      VoidCallback? onSwitched,
    }) => SwitchListTile(
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, style: AppTheme.captionMutedStyle),
      value: value,
      activeThumbColor: AppTheme.primary,
      contentPadding: EdgeInsets.zero,
      onChanged: master
          ? (v) {
              _save((p) => change(p, v));
              onSwitched?.call();
            }
          : null,
    );

    const divider = Divider(
      color: AppTheme.border,
      thickness: AppConstants.dividerThickness,
    );

    Widget greyed(Widget child) => _Greyed(enabled: master, child: child);
    final eveningTime = formatMinutes(reviewMinutesOf(profile.dailyReviewTime));

    return BottomInsetPadding(
      padding: AppConstants.paddingLg,
      builder: (context, padding) => SingleChildScrollView(
        padding: padding,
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
                    ),
                ],
              ),
            ),
            AppConstants.gap16,
            BbCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  greyed(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        typeSwitch(
                          'Mahlzeiten',
                          profile.remindersEnabled,
                          (p, v) => p.copyWith(remindersEnabled: v),
                          subtitle:
                              'Erinnert dich ans Eintragen, wenn du kurz '
                              'davor noch nichts eingetragen hast',
                        ),
                        ReminderTimePicker(
                          selectedTimes: profile.mealReminderTimes,
                          refuse: _refuse,
                          onChanged: (times) => _save(
                            (p) => p.copyWith(mealReminderTimes: times),
                          ),
                        ),
                        for (final time in profile.mealReminderTimes)
                          if (insideQuietHours(profile, time))
                            _Hint(
                              SettingsNotificationsScreen.quietHoursHint(time),
                            ),
                        for (final time in profile.mealReminderTimes.skip(
                          maxMealSlots,
                        ))
                          _Hint(
                            SettingsNotificationsScreen.pastMaxMealTimesHint(
                              time,
                            ),
                          ),
                        AppConstants.gap8,
                        divider,
                        typeSwitch(
                          'Abend-Check',
                          profile.dailySummaryEnabled,
                          (p, v) => p.copyWith(dailySummaryEnabled: v),
                          subtitle: 'Fragt nach deinem Bauchgefühl',
                        ),
                      ],
                    ),
                  ),
                  // Also while the master is off: it sets when Home shows the
                  // daily review, too.
                  TimeChip(
                    tapKey: SettingsNotificationsScreen.eveningTimeKey,
                    text: eveningTime,
                    label: 'Uhrzeit am Abend ändern',
                    onTap: () => _pickEveningTime(profile),
                  ),
                  greyed(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (insideQuietHours(profile, eveningTime))
                          _Hint(
                            SettingsNotificationsScreen.quietHoursHint(
                              eveningTime,
                            ),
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
                          subtitle: 'Wenn deine Wochen-Tipps da sind',
                          onSwitched: _pushSwitched,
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
                          subtitle: 'Montag 09:00 · deine Woche in Zahlen',
                        ),
                      ],
                    ),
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
                      'Ruhezeiten',
                      profile.quietHoursEnabled,
                      (p, v) => p.copyWith(quietHoursEnabled: v),
                    ),
                    TimeChip(
                      tapKey: SettingsNotificationsScreen.quietHoursKey,
                      text: '${profile.quietStart} – ${profile.quietEnd}',
                      label: 'Ruhezeiten ändern',
                      onTap: () => _editQuietHours(profile),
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
      ),
    );
  }
}

/// „Auf diesem Handy erlaubt" / „Auf diesem Handy aus" [Einschalten].
class _DeviceStatus extends StatelessWidget {
  const _DeviceStatus({required this.allowed});

  final bool allowed;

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
      if (!allowed) const RemindersTurnOnButton(),
    ],
  );
}

/// A mark under the times: a saved one inside the quiet hours („12:30
/// liegt in deinen Ruhezeiten – diese Erinnerung kommt nicht.") or past
/// the first [maxMealSlots].
class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppConstants.spacingXs),
    child: Text(text, style: AppTheme.captionMutedStyle),
  );
}

/// [child] dimmed and inert unless [enabled] (the master switch off):
/// IgnorePointer also blocks its semantics actions, the values stay read.
class _Greyed extends StatelessWidget {
  const _Greyed({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !enabled,
    child: AnimatedOpacity(
      opacity: enabled ? 1.0 : AppConstants.disabledOpacity,
      duration: AppConstants.animFast,
      child: child,
    ),
  );
}
