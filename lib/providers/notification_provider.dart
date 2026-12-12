import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/constants.dart';
import '../models/user_profile.dart';
import '../repositories/notification_repository.dart';
import '../services/daily_review/daily_review_rules.dart';
import '../services/notifications/reminder_planner.dart';
import '../utils/coalesced_runner.dart';
import '../utils/date_format_utils.dart';
import '../utils/logger.dart';
import 'app_foreground_provider.dart';
import 'auth_provider.dart';
import 'buddy_provider.dart';
import 'current_test_provider.dart';
import 'daily_review_provider.dart';
import 'entries_provider.dart';
import 'insights_provider.dart';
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

  final Future<void> Function(
    List<PlannedNotification> plan, {
    required bool granted,
  })
  _sync;
  final _runner = CoalescedRunner();
  Timer? _timer;
  ({List<PlannedNotification> Function() plan, bool granted})? _next;

  /// Plans with [plan] once the requests settle; called when the run
  /// starts, so its „now" is fresh. [granted]: this device's OS permission.
  void request(
    List<PlannedNotification> Function() plan, {
    required bool granted,
  }) {
    _next = (plan: plan, granted: granted);
    _timer?.cancel();
    _timer = Timer(notificationSyncDelay, _fire);
  }

  /// Cancels the plan at once (signed out), dropping a waiting request.
  void cancel() {
    _timer?.cancel();
    _next = (plan: () => const [], granted: false);
    _fire();
  }

  void _fire() {
    _timer = null;
    _runner.run(() async {
      final next = _next;
      _next = null;
      if (next == null) return;
      // Caught here, not by the runner: a throw would end its run and
      // drop a request that joined meanwhile.
      try {
        await _sync(next.plan(), granted: next.granted);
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

/// Re-plans the local notifications ([planNotifications]) on every change of
/// their inputs, debounced ([NotificationSyncQueue]); waits for the first
/// loads so a cold start plans once. Signed out: cancelled.
final notificationSyncProvider = Provider<void>((ref) {
  final queue = ref.watch(notificationSyncQueueProvider);
  if (ref.watch(currentUserIdProvider) == null) {
    queue.cancel();
    return;
  }
  // Only the planner's inputs re-plan (not e.g. a weight or diet change).
  final planning = ref.watch(
    profileProvider.select((s) {
      final p = s.value;
      if (p == null) return null;
      return (
        p.notificationsEnabled,
        p.remindersEnabled,
        p.mealReminderTimes.join(','),
        p.dailySummaryEnabled,
        p.dailyReviewTime,
        p.testReminders,
        p.weeklyRecapReminder,
        p.quietHoursEnabled,
        p.quietStart,
        p.quietEnd,
      );
    }),
  );
  // The current profile for those inputs ([planning] holds its fields).
  final profile = planning == null ? null : ref.read(profileProvider).value;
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
  // Allowed (or not) since the last plan: the plan follows.
  final permission = ref.watch(
    notificationPermissionProvider.select((s) => s.value),
  );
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
  // The day's entries include the writes waiting in the outbox, so a meal
  // logged offline already counts. A write (or the outbox sending queued
  // ones later) re-plans too, whether or not the merged lists changed.
  ref.watch(entriesRevisionProvider);
  final closed = ref.watch(dailyReviewClosedProvider);
  // No test reminders wanted: no test, no load. The running test (also
  // one started before the Muster locked: it may finish) as of today.
  final wantsTest =
      profile != null && profile.notificationsEnabled && profile.testReminders;
  final test = wantsTest ? ref.watch(currentTestProvider) : null;
  if (profile == null || buddy.firstLoad || todays == null) return;
  if (permission == null) return;
  if (closed.isLoading) return;

  final meals = [
    for (final m in todays.meals)
      if (onWallClockDay(m.trackedAt, today)) m,
  ];
  final gutFeelingToday = todays.gutFeelings.any(
    (g) => onWallClockDay(g.trackedAt, today),
  );
  final closedDay = closed.value;
  // Done: closed today, empty (a review needs a meal), or — asked only
  // with a gut feeling in, the one case the review push is planned for —
  // nothing to do on it: Home hides such a review, and a hidden one can
  // never be closed.
  final reviewDoneToday =
      meals.isEmpty ||
      (closedDay != null && isSameDay(closedDay, today)) ||
      (gutFeelingToday && !ref.watch(reviewActionableOnProvider(today)));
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
    granted: permission == NotificationPermission.granted,
  );
});

// The notification model (spec §6): the profile's switches (the master
// `notificationsEnabled` and one per type) say what the user wants, on
// every device; a notification arrives only while this device's OS allows
// them, too. A device without the permission never writes a switch off.
// `notificationOptInAt` records that the user answered the opt-in once
// (on any device); the first answer turns „Neue Tipps" (`pushEnabled`) on
// at the first grant (R-T5-26: right away, or later on this device once
// allowed), and meals and the evening too while both are off.

/// Turns reminders on: asks the OS, marks the opt-in offered here and
/// records the answer ([_answerOptIn]); no switch is ever written off.
/// Returns whether permission was granted.
///
/// Does nothing and returns false while no profile is loaded. Errors (e.g.
/// saving the profile) are rethrown to the caller.
Future<bool> enableReminders(WidgetRef ref) async {
  final profile = ref.read(profileProvider).whenOrNull(data: (p) => p);
  final userId = profile?.userId;
  if (profile == null || userId == null) return false;

  // Read before the async gaps: the caller may unmount during the OS dialog.
  final notifications = ref.read(notificationRepositoryProvider);
  final profiles = ref.read(profileProvider.notifier);
  final markOffered = _optInOffered(ref);
  final container = ProviderScope.containerOf(ref.context, listen: false);

  final granted = await notifications.requestAllPermissions();
  container.invalidate(notificationPermissionProvider);
  await markOffered();
  await _answerOptIn(profiles, userId, granted: granted);
  return granted;
}

/// Records the opt-in's answer (`notificationOptInAt`). Only the first one
/// turns anything on: with permission right away ([_turnOnAtFirstGrant]),
/// declined at the first grant on this device later
/// ([AppConstants.keyPushOnAtGrantPrefix], [notificationOptInMarkerProvider]).
/// A failed marker write is kept on this device and retried
/// ([AppConstants.keyOptInPendingPrefix]); the answer counts as the first.
Future<void> _answerOptIn(
  ProfileNotifier profiles,
  String userId, {
  required bool granted,
}) async {
  bool first;
  try {
    first = await profiles.markNotificationOptIn();
  } catch (e, st) {
    _log.error('recording the notification opt-in failed; kept', e, st);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('${AppConstants.keyOptInPendingPrefix}$userId', true);
    // It throws only while the loaded marker is null: the first answer.
    first = true;
  }
  if (!first) return;
  if (granted) {
    await _turnOnAtFirstGrant(profiles);
  } else {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('${AppConstants.keyPushOnAtGrantPrefix}$userId', true);
  }
}

/// The first grant after the first answer: „Neue Tipps" on (spec §6), or
/// every type while meals and the evening are both off (R-T5-16: allowing
/// them with none to come would bring nothing). Writes nothing when that
/// changes nothing.
Future<void> _turnOnAtFirstGrant(ProfileNotifier profiles) async {
  UserProfile turnOn(UserProfile p) {
    if (!p.remindersEnabled && !p.dailySummaryEnabled) return p.enableAll();
    return p.pushEnabled ? p : p.copyWith(pushEnabled: true);
  }

  final loaded = profiles.loaded;
  if (loaded == null || turnOn(loaded) == loaded) return;
  await profiles.updateWith(turnOn);
}

/// „Neue Tipps" switched in the notification centre: the user decided, so
/// a later grant on this device no longer turns it on
/// ([AppConstants.keyPushOnAtGrantPrefix]).
Future<void> clearPushOnAtGrant(WidgetRef ref) async {
  final userId = ref.read(currentUserIdProvider);
  if (userId == null) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove('${AppConstants.keyPushOnAtGrantPrefix}$userId');
}

/// The opt-in's follow-ups on this device, whenever a profile loads, the
/// app is back in the foreground or the OS permission turns granted:
/// - retries a failed `notificationOptInAt` write
///   ([AppConstants.keyOptInPendingPrefix]) while the marker is null;
/// - at the first grant after a declined first answer, turns „Neue Tipps"
///   on once ([AppConstants.keyPushOnAtGrantPrefix], [_turnOnAtFirstGrant]);
/// - first start of this build for an existing user whose device allows
///   notifications already: records the opt-in as answered
///   ([ProfileNotifier.markNotificationOptIn]) without writing a switch.
///   Existing means the old build had offered the opt-in on this device
///   ([AppConstants.keyNotificationModalShown]) when this build first
///   loaded a profile without the marker, and it is that profile's user: a
///   snapshot taken once ([AppConstants.keyNotificationOptInExistingUser])
///   when this build first loads any profile (also one with the marker),
///   so a „Später" on this build (which sets the offer, too) or another
///   account on the device is never taken for an answer.
///
/// Idempotent; never throws.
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
  ref.watch(appForegroundProvider);
  final granted = ref.watch(
    notificationPermissionProvider.select(
      (s) => s.value == NotificationPermission.granted,
    ),
  );
  if (loaded == null) return;
  unawaited(
    _followUpOptIn(ref, loaded.userId, marked: loaded.marked, granted: granted),
  );
});

Future<void> _followUpOptIn(
  Ref ref,
  String userId, {
  required bool marked,
  required bool granted,
}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    await _retryOptInMarker(ref, prefs, userId, marked: marked);
    if (!ref.mounted) return;
    if (granted) await _pushOnAtGrant(ref, prefs, userId);
    if (!ref.mounted) return;
    await _markExistingOptIn(ref, prefs, userId, marked: marked);
  } catch (e, st) {
    _log.error('following up the notification opt-in failed', e, st);
  }
}

/// A failed marker write ([_answerOptIn]): written now, unless the marker
/// is there meanwhile; the pending pref goes once it is. Answered first on
/// another device meanwhile: this answer turns nothing on.
Future<void> _retryOptInMarker(
  Ref ref,
  SharedPreferences prefs,
  String userId, {
  required bool marked,
}) async {
  final key = '${AppConstants.keyOptInPendingPrefix}$userId';
  if (prefs.getBool(key) != true) return;
  if (!marked) {
    final first = await ref
        .read(profileProvider.notifier)
        .markNotificationOptIn();
    if (!first) {
      await prefs.remove('${AppConstants.keyPushOnAtGrantPrefix}$userId');
    }
  }
  await prefs.remove(key);
}

/// Granted on this device after a declined first answer: „Neue Tipps" on,
/// once. The pref goes first (a second run meanwhile finds none) and comes
/// back if the write fails.
Future<void> _pushOnAtGrant(
  Ref ref,
  SharedPreferences prefs,
  String userId,
) async {
  final key = '${AppConstants.keyPushOnAtGrantPrefix}$userId';
  if (prefs.getBool(key) != true) return;
  final profiles = ref.read(profileProvider.notifier);
  if (profiles.loaded?.userId != userId) return;
  final removed = prefs.remove(key);
  try {
    await _turnOnAtFirstGrant(profiles);
  } catch (_) {
    await prefs.setBool(key, true);
    rethrow;
  }
  await removed;
}

Future<void> _markExistingOptIn(
  Ref ref,
  SharedPreferences prefs,
  String userId, {
  required bool marked,
}) async {
  var existing = prefs.getString(AppConstants.keyNotificationOptInExistingUser);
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
}

/// The one owner of this device's push token registration: registers it
/// whenever a user is signed in and the OS permission is granted (a
/// sign-in, a session restored at launch, allowed in the app or in the
/// system settings). Once per user and grant: reading the permission again
/// while it stays granted registers nothing, unless the registration
/// failed: the next check retries. Never throws.
final pushTokenRegistrationProvider = Provider<void>((ref) {
  // The user registered for at the current grant; null while none.
  String? registered;
  void check() {
    final userId = ref.read(currentUserIdProvider);
    final granted =
        ref.read(notificationPermissionProvider).value ==
        NotificationPermission.granted;
    final key = granted ? userId : null;
    if (key != null && key != registered) {
      unawaited(
        ref.read(notificationRepositoryProvider).registerToken().then((ok) {
          // A failure is tried again at the next check.
          if (!ok && registered == key) registered = null;
        }),
      );
    }
    registered = key;
  }

  ref.listen(currentUserIdProvider, (_, _) => check());
  ref.listen(notificationPermissionProvider, (_, _) => check());
  check();
});

/// Remembers that the reminder opt-in was offered
/// ([AppConstants.keyNotificationModalShown]), so the Buddy's first-run
/// opt-in ([ReminderAsk.optIn]) doesn't come (again), and holds his device
/// ask off for a week from today, as an ask would ([reminderAskScheduled]).
/// Also all that „Später" does: nothing on the server, the opt-in stays
/// unanswered (`notificationOptInAt`).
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

/// Whether the Buddy's next device ask ([ReminderAsk.device]) is due
/// [today], after [asks] asks, the last one on [lastAsk], with [activeDays]
/// days with an entry (the insights' `activeDays`): the first once there
/// are [reminderAskFirstDays], the second once there are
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

/// Which ask is due now, if any: the opt-in on the first run; the device
/// ask on schedule ([reminderAskScheduled]) while the user wants
/// notifications but this device doesn't allow them and wasn't declined.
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
  final permission = await ref.watch(notificationPermissionProvider.future);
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

/// Whether an ask is due ([reminderAskProvider]).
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
    final userId = ref.read(profileProvider).value?.userId;
    if (!ref.mounted ||
        permission != NotificationPermission.granted ||
        userId == null) {
      return;
    }
    try {
      // The switches hold the user's wishes already: only the answer is
      // recorded (the first one turns „Neue Tipps" on).
      await _answerOptIn(
        ref.read(profileProvider.notifier),
        userId,
        granted: true,
      );
    } catch (e, st) {
      _log.error('recording the notification opt-in failed', e, st);
    }
  }
}

final reminderSettingsReturnProvider =
    NotifierProvider<ReminderSettingsReturnNotifier, bool>(
      ReminderSettingsReturnNotifier.new,
    );
