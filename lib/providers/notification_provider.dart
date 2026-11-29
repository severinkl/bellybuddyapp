import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/constants.dart';
import '../repositories/notification_repository.dart';
import '../services/daily_review/daily_review_rules.dart';
import '../services/notifications/reminder_planner.dart';
import '../utils/coalesced_runner.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import 'app_foreground_provider.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'daily_review_provider.dart';
import 'entries_provider.dart';
import 'insights_provider.dart';
import 'pattern_stats_provider.dart';
import 'plus_provider.dart';
import 'profile_provider.dart';
import 'today_provider.dart';

const _log = AppLogger('NotificationProvider');

/// How long the plan waits after a change: a burst schedules once.
const notificationSyncDelay = Duration(milliseconds: 500);

/// The meal texts' random pick, one per plan (tests inject a seeded one).
final notificationRandomProvider = Provider<Random Function()>(
  (_) => Random.new,
);

/// Schedules the plan ([NotificationRepository.syncNotifications]) once
/// [notificationSyncDelay] has passed without another request, one run
/// after the other ([CoalescedRunner]): the latest request wins.
class NotificationSyncQueue {
  NotificationSyncQueue(this._sync);

  final Future<void> Function(List<PlannedNotification> plan) _sync;
  final _runner = CoalescedRunner();
  Timer? _timer;
  List<PlannedNotification> Function()? _next;

  /// Plans with [plan] (called when the run starts, so its „now" is fresh)
  /// once the requests settle.
  void request(List<PlannedNotification> Function() plan) {
    _next = plan;
    _timer?.cancel();
    _timer = Timer(notificationSyncDelay, _fire);
  }

  /// Cancels the plan at once (signed out), dropping a waiting request.
  void cancel() {
    _timer?.cancel();
    _next = () => const [];
    _fire();
  }

  void _fire() {
    _timer = null;
    _runner.run(() async {
      final plan = _next;
      _next = null;
      if (plan == null) return;
      // Caught here, not by the runner: a throw would end its run and
      // drop a request that joined meanwhile.
      try {
        await _sync(plan());
      } catch (e, st) {
        _log.error('failed to sync notifications', e, st);
      }
    }).ignore();
  }

  void dispose() => _timer?.cancel();
}

final notificationSyncQueueProvider = Provider<NotificationSyncQueue>((ref) {
  final notifications = ref.watch(notificationRepositoryProvider);
  final queue = NotificationSyncQueue(notifications.syncNotifications);
  ref.onDispose(queue.dispose);
  return queue;
});

/// Plans the local notifications ([planNotifications]) again on every
/// change that moves them: the profile, today's meals and Bauchgefühl
/// ([entriesProvider] while it holds today), the review closed, the active
/// tolerance test, the day ([todayProvider]), a return to the foreground,
/// this device's OS permission ([notificationPermissionProvider], read
/// again after every request), the Buddy's name. Debounced ([NotificationSyncQueue]). Waits for the
/// profile, today's entries, the closed day and the Buddy's first load
/// (so a cold start plans once, with his name). Signed out: cancelled.
final notificationSyncProvider = Provider<void>((ref) {
  final queue = ref.watch(notificationSyncQueueProvider);
  if (ref.watch(currentUserIdProvider) == null) {
    queue.cancel();
    return;
  }
  final profile = ref.watch(profileProvider.select((s) => s.value));
  // Only the first load settling, a rename (or the row appearing) re-plans;
  // streak changes do not.
  final buddy = ref.watch(
    buddyProvider.select((s) {
      final status = s.value;
      return (
        firstLoad: s.isLoading && !s.hasValue && !s.hasError,
        name: status != null && status.hasRow ? status.state.name : null,
      );
    }),
  );
  final today = ref.watch(todayProvider);
  ref.watch(appForegroundProvider);
  // Allowed (or not) since the last plan: the plan follows; the repository
  // reads the permission itself as it schedules.
  ref.watch(notificationPermissionProvider.select((s) => s.value));
  // Null while the entries hold another day, none yet, are loading, or
  // failed to load (nothing known: the pending plan stays). A failed reload
  // keeps the day's entries and counts.
  final todays = ref.watch(
    entriesProvider.select((e) {
      final day = e.day;
      if (day == null || e.isLoading || !isSameDay(day, today)) return null;
      if (e.error != null && e.meals.isEmpty && e.gutFeelings.isEmpty) {
        return null;
      }
      return (meals: e.meals, gutFeelings: e.gutFeelings);
    }),
  );
  final closed = ref.watch(dailyReviewClosedProvider);
  // Known locked (an unknown status reads open): no test, no stats load.
  final test = ref.watch(plusLockedProvider)
      ? null
      : ref.watch(
          patternStatsProvider.select((s) => s.isLocked ? null : s.value?.test),
        );
  if (profile == null || buddy.firstLoad || todays == null) return;
  if (closed.isLoading) return;

  final meals = [
    for (final m in todays.meals)
      if (onWallClockDay(m.trackedAt, today)) m,
  ];
  final gutFeelingToday = todays.gutFeelings.any(
    (g) => onWallClockDay(g.trackedAt, today),
  );
  final closedDay = closed.value;
  // Done: closed today, or empty (a review needs a meal).
  final reviewDoneToday =
      meals.isEmpty || (closedDay != null && isSameDay(closedDay, today));
  final clock = ref.read(buddyClockProvider);
  final random = ref.read(notificationRandomProvider);
  queue.request(
    () => planNotifications(
      profile: profile,
      now: clock(),
      todayMeals: meals,
      gutFeelingToday: gutFeelingToday,
      reviewDoneToday: reviewDoneToday,
      test: test != null && test.isActive ? test : null,
      // No Wochenrückblick yet (T6).
      recapOpenedThisWeek: false,
      buddyName: buddy.name,
      random: random(),
    ),
  );
});

// The notification model (spec §6): the profile's switches (the master
// `notificationsEnabled` and one per type) say what the user wants, on
// every device; a notification arrives only while this device's OS allows
// them, too. A device without the permission never writes a switch off.
// `notificationOptInAt` records that the user answered the opt-in once
// (on any device); the first answer with permission turns „Neue Tipps"
// (`pushEnabled`) on, and meals and the evening too while both are off.

/// Turns reminders on: asks the OS for notification permissions, remembers
/// on this device that the opt-in was offered ([markNotificationOptInOffered],
/// so the Buddy's first-run opt-in doesn't come again) and records the answer
/// ([ProfileNotifier.markNotificationOptIn]). The first answer with
/// permission turns „Neue Tipps" on ([_answerOptIn]); no switch is ever
/// written off. The OS permission is read again afterwards
/// ([notificationPermissionProvider]: the plan, Ich's row and the centre
/// follow it). Returns whether permission was granted.
///
/// Does nothing and returns false while no profile is loaded. Errors (e.g.
/// saving the profile) are rethrown to the caller.
Future<bool> enableReminders(WidgetRef ref) async {
  final profile = ref.read(profileProvider).whenOrNull(data: (p) => p);
  if (profile == null) return false;

  // Read before the async gaps: the caller may unmount during the OS dialog.
  final notifications = ref.read(notificationRepositoryProvider);
  final profiles = ref.read(profileProvider.notifier);
  final markOffered = _optInOffered(ref);
  final container = ProviderScope.containerOf(ref.context, listen: false);

  final granted = await notifications.requestAllPermissions();
  container.invalidate(notificationPermissionProvider);
  await markOffered();
  await _answerOptIn(profiles, granted: granted);
  return granted;
}

/// Records the opt-in's answer; the first one with permission [granted]
/// turns „Neue Tipps" on (spec §6: off until the user allows notifications,
/// then on). While meals and the evening are both off then, too (R-T5-16),
/// it turns every type on ([UserProfile.withNotifications]): allowing
/// notifications with none to come would bring nothing. Never on a later
/// answer.
Future<void> _answerOptIn(
  ProfileNotifier profiles, {
  required bool granted,
}) async {
  final first = await profiles.markNotificationOptIn();
  if (!granted || !first) return;
  await profiles.updateWith((p) {
    if (!p.remindersEnabled && !p.dailySummaryEnabled) {
      return p.withNotifications(true);
    }
    return p.pushEnabled ? p : p.copyWith(pushEnabled: true);
  });
}

/// The reminder opt-in answered with „Später": only remembers on this
/// device that it was offered. Nothing is written on the server, and the
/// opt-in counts as not answered yet (`notificationOptInAt` stays).
Future<void> postponeReminders(WidgetRef ref) =>
    markNotificationOptInOffered(ref);

/// First start of this build for an existing user whose device allows
/// notifications already: records the opt-in as answered
/// ([ProfileNotifier.markNotificationOptIn]) without writing a switch.
/// Existing means the old build had offered the opt-in on this device
/// ([AppConstants.keyNotificationModalShown]) when this build first loaded
/// a profile without the marker, and it is that profile's user: a snapshot
/// taken once ([AppConstants.keyNotificationOptInExistingUser]) when this
/// build first loads any profile (also one with the marker), so a „Später"
/// on this build (which sets the offer, too) or another account on the
/// device is never taken for an answer. Runs whenever a profile loads;
/// idempotent.
final notificationOptInMarkerProvider = Provider<void>((ref) {
  final loaded = ref.watch(
    profileProvider.select((s) {
      final p = s.value;
      final userId = p?.userId;
      return p == null || userId == null
          ? null
          : (userId: userId, marked: p.notificationOptInAt != null);
    }),
  );
  if (loaded == null) return;
  unawaited(_markExistingOptIn(ref, loaded.userId, marked: loaded.marked));
});

Future<void> _markExistingOptIn(
  Ref ref,
  String userId, {
  required bool marked,
}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    var existing = prefs.getString(
      AppConstants.keyNotificationOptInExistingUser,
    );
    if (existing == null) {
      final offered =
          prefs.getBool(AppConstants.keyNotificationModalShown) ?? false;
      existing = offered ? userId : '';
      await prefs.setString(
        AppConstants.keyNotificationOptInExistingUser,
        existing,
      );
    }
    if (marked || existing != userId || !ref.mounted) return;
    final permission = await ref
        .read(notificationRepositoryProvider)
        .permissionStatus();
    if (!ref.mounted || permission != NotificationPermission.granted) return;
    await ref.read(profileProvider.notifier).markNotificationOptIn();
  } catch (e, st) {
    _log.error('recording the notification opt-in failed', e, st);
  }
}

/// Registers this device's push token whenever a user signs in (or
/// another one does); a session restored at launch is registered by
/// `PushNotificationService.initialize`. Never throws.
final pushTokenRegistrationProvider = Provider<void>((ref) {
  ref.listen<String?>(currentUserIdProvider, (previous, next) {
    if (next == null || next == previous) return;
    unawaited(ref.read(notificationRepositoryProvider).registerToken());
  });
});

/// Remembers that the reminder opt-in was offered
/// ([AppConstants.keyNotificationModalShown]), so the Buddy's first-run
/// opt-in ([ReminderAsk.optIn]) doesn't come (again), and holds his device
/// ask off for a week from today, as an ask would ([reminderAskScheduled]).
Future<void> markNotificationOptInOffered(WidgetRef ref) =>
    _optInOffered(ref)();

/// [markNotificationOptInOffered], with [ref] read right away: it may run
/// after the caller is gone (e.g. after the OS dialog).
Future<void> Function() _optInOffered(WidgetRef ref) {
  final storeAskDay = _askDayStore(ref);
  return () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyNotificationModalShown, true);
    await storeAskDay(prefs, counts: false);
  };
}

// --- Asking again --------------------------------------------------------------

/// Whether notifications are off: the profile has every one off, or the OS
/// doesn't allow them ([notificationPermissionProvider]). False while no
/// profile is loaded (nothing to offer).
final remindersOffProvider = FutureProvider.autoDispose<bool>((ref) async {
  final wanted = ref.watch(
    profileProvider.select((p) => p.value?.anyNotificationOn),
  );
  if (wanted == null) return false;
  if (!wanted) return true;
  final permission = await ref.watch(notificationPermissionProvider.future);
  return permission != NotificationPermission.granted;
});

/// This device's OS permission for notifications, read again whenever the
/// app is back in the foreground (e.g. from the Settings app) and after
/// every request ([enableReminders]).
final notificationPermissionProvider =
    FutureProvider.autoDispose<NotificationPermission>((ref) {
      ref.watch(appForegroundProvider);
      return ref.read(notificationRepositoryProvider).permissionStatus();
    });

/// How often the Buddy may ask again for reminders, in all.
const reminderAsksMax = 4;

/// Active days before his first and his second ask.
const reminderAskFirstDays = 2, reminderAskSecondDays = 7;

/// Days from one ask to the next, from the third on.
const reminderAskInterval = 30;

/// Days at least from one ask to the next (also from the first offer, or
/// from switching them off in Einstellungen, to the first).
const reminderAskMinGap = 7;

/// Whether the Buddy's next device ask ([ReminderAsk.device]) is due [today], after [asks]
/// asks, the last one on [lastAsk], with [activeDays] days with an entry
/// (the insights' `activeDays`): the first once there are
/// [reminderAskFirstDays], the second once there are
/// [reminderAskSecondDays], then [reminderAskInterval] days after the
/// last; at most [reminderAsksMax] in all, and never within
/// [reminderAskMinGap] days of [lastAsk] (which the first offer and a
/// switch-off in Einstellungen set, too, [holdOffReminderAsks]).
bool reminderAskScheduled({
  required int asks,
  required DateTime? lastAsk,
  required int activeDays,
  required DateTime today,
}) {
  if (asks >= reminderAsksMax) return false;
  if (lastAsk != null && daysBetween(lastAsk, today) < reminderAskMinGap) {
    return false;
  }
  return switch (asks) {
    0 => activeDays >= reminderAskFirstDays,
    1 => activeDays >= reminderAskSecondDays,
    _ => lastAsk == null || daysBetween(lastAsk, today) >= reminderAskInterval,
  };
}

/// Which of the Buddy's asks for notifications (his cue on Home) is due.
enum ReminderAsk {
  /// The first run: the opt-in was never answered (`notificationOptInAt`)
  /// nor offered on this device ([AppConstants.keyNotificationModalShown]).
  optIn,

  /// The light ask on a device without the OS permission (a new phone, a
  /// reinstall): the user wants notifications, this device doesn't allow
  /// them.
  device,
}

/// Which ask is due now, if any. [ReminderAsk.optIn] right away on the
/// first run. [ReminderAsk.device] once his next ask is due
/// ([reminderAskScheduled]), while the master switch and at least one type
/// are on, the OS doesn't allow notifications on this device (read again
/// whenever the app is back in the foreground) and the user hasn't said
/// „Nicht auf diesem Handy" here ([declineRemindersOnDevice]). Never while
/// every type or the master is off: the user switched them off. Follows the
/// day, the profile, the OS permission and the active days.
final reminderAskProvider = FutureProvider.autoDispose<ReminderAsk?>((
  ref,
) async {
  final userId = ref.watch(currentUserIdProvider);
  final today = ref.watch(todayProvider);
  final wish = ref.watch(
    profileProvider.select((s) {
      final p = s.value;
      if (p == null) return null;
      return (answered: p.notificationOptInAt != null, on: p.anyNotificationOn);
    }),
  );
  if (userId == null || wish == null) return null;
  ref.watch(appForegroundProvider);
  final prefs = await SharedPreferences.getInstance();
  final offered =
      prefs.getBool(AppConstants.keyNotificationModalShown) ?? false;
  if (!wish.answered && !offered) return ReminderAsk.optIn;
  if (!wish.on ||
      (prefs.getBool(AppConstants.keyDeviceOptInDeclined) ?? false)) {
    return null;
  }
  final permission = await ref
      .read(notificationRepositoryProvider)
      .permissionStatus();
  if (permission == NotificationPermission.granted) return null;
  // Only then: the insights load only for this.
  final activeDays = await ref.watch(
    insightsProvider.selectAsync((i) => i.progress.activeDays),
  );
  final lastAsk = prefs.getString(
    '${AppConstants.keyReminderAskedOnPrefix}$userId',
  );
  final scheduled = reminderAskScheduled(
    asks: prefs.getInt('${AppConstants.keyReminderAsksPrefix}$userId') ?? 0,
    lastAsk: lastAsk == null ? null : DateTime.tryParse(lastAsk),
    activeDays: activeDays,
    today: today,
  );
  return scheduled ? ReminderAsk.device : null;
});

/// Whether one of the Buddy's asks for notifications is due
/// ([reminderAskProvider]).
final reminderAskDueProvider = FutureProvider.autoDispose<bool>(
  (ref) async => await ref.watch(reminderAskProvider.future) != null,
);

/// „Nicht auf diesem Handy": the Buddy's device ask never comes again on
/// this device ([AppConstants.keyDeviceOptInDeclined]). Nothing is written
/// on the server.
Future<void> declineRemindersOnDevice(WidgetRef ref) async {
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(AppConstants.keyDeviceOptInDeclined, true);
  container.invalidate(reminderAskProvider);
}

/// Counts an ask of the Buddy for reminders, today
/// ([reminderAskProvider] then holds off until the next one is due).
Future<void> recordReminderAsk(WidgetRef ref) async {
  final storeAskDay = _askDayStore(ref);
  await storeAskDay(await SharedPreferences.getInstance(), counts: true);
}

/// Reminders were switched off on purpose (Einstellungen): the Buddy
/// doesn't ask for them again for [reminderAskMinGap] days; today counts
/// as his last ask, without counting as one.
Future<void> holdOffReminderAsks(WidgetRef ref) async {
  final storeAskDay = _askDayStore(ref);
  await storeAskDay(await SharedPreferences.getInstance(), counts: false);
}

/// Stores today as the day of the signed-in user's last ask (and, if it
/// [counts], one more ask), then has [reminderAskProvider] check again.
/// Reads [ref] right away: it may run after the caller is gone.
Future<void> Function(SharedPreferences prefs, {required bool counts})
_askDayStore(WidgetRef ref) {
  final userId = ref.read(currentUserIdProvider);
  final today = ref.read(todayProvider);
  final container = ProviderScope.containerOf(ref.context, listen: false);
  return (prefs, {required counts}) async {
    if (userId == null) return;
    if (counts) {
      final asksKey = '${AppConstants.keyReminderAsksPrefix}$userId';
      await prefs.setInt(asksKey, (prefs.getInt(asksKey) ?? 0) + 1);
    }
    await prefs.setString(
      '${AppConstants.keyReminderAskedOnPrefix}$userId',
      formatIsoDate(today),
    );
    container.invalidate(reminderAskProvider);
  };
}

/// What „Einschalten" (the Buddy's ask, Ich's row) came to.
enum RemindersTurnOn {
  /// Allowed on this device ([enableReminders]).
  on,

  /// The OS dialog was declined: no switch changes.
  declined,

  /// The OS won't ask any more: the system settings opened; allowed there,
  /// the answer is recorded once the app is back
  /// ([reminderSettingsReturnProvider]).
  settingsOpened,

  /// Nothing happened: no profile loaded yet, or the settings didn't open.
  failed,
}

/// „Einschalten": turns notifications on ([enableReminders], the OS dialog
/// while it still asks). When the OS won't ask any more (denied for good,
/// [NotificationPermission.denied]) it opens the system settings instead,
/// so the button never does nothing. Errors (e.g. saving the profile) are
/// rethrown to the caller.
Future<RemindersTurnOn> turnOnReminders(WidgetRef ref) async {
  if (ref.read(profileProvider).value == null) return RemindersTurnOn.failed;
  // Read before the async gaps: the caller may unmount meanwhile.
  final notifications = ref.read(notificationRepositoryProvider);
  final settingsReturn = ref.read(reminderSettingsReturnProvider.notifier);

  Future<RemindersTurnOn> openSettings() async {
    if (!await notifications.openNotificationSettings()) {
      return RemindersTurnOn.failed;
    }
    settingsReturn.waitForReturn();
    return RemindersTurnOn.settingsOpened;
  }

  if (await notifications.permissionStatus() == NotificationPermission.denied) {
    return openSettings();
  }
  if (await enableReminders(ref)) return RemindersTurnOn.on;
  // Android 13+, denied for good after the local-notifications plugin's
  // request: firebase_messaging never recorded a request, so it reports
  // never asked, and a request shows nothing: only the settings can allow
  // them. (A dialog just declined reads as denied.)
  if (await notifications.permissionStatus() ==
      NotificationPermission.notDetermined) {
    return openSettings();
  }
  return RemindersTurnOn.declined;
}

/// Whether „Einschalten" sent the user to the system settings and the app
/// waits for them to come back: back in the foreground with notifications
/// allowed there, the opt-in's answer is recorded (as allowing them in the
/// app would, [enableReminders]).
class ReminderSettingsReturnNotifier extends Notifier<bool> {
  static const _log = AppLogger('ReminderSettingsReturn');

  @override
  bool build() {
    ref.listen(appForegroundProvider, (_, _) => unawaited(_back()));
    return false;
  }

  void waitForReturn() => state = true;

  Future<void> _back() async {
    if (!state) return;
    state = false;
    final permission = await ref
        .read(notificationRepositoryProvider)
        .permissionStatus();
    if (!ref.mounted ||
        permission != NotificationPermission.granted ||
        ref.read(profileProvider).value == null) {
      return;
    }
    try {
      // The switches hold the user's wishes already: only the answer is
      // recorded (the first one turns „Neue Tipps" on).
      await _answerOptIn(ref.read(profileProvider.notifier), granted: true);
    } catch (e, st) {
      _log.error('recording the notification opt-in failed', e, st);
    }
  }
}

final reminderSettingsReturnProvider =
    NotifierProvider<ReminderSettingsReturnNotifier, bool>(
      ReminderSettingsReturnNotifier.new,
    );
