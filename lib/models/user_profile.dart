import 'package:freezed_annotation/freezed_annotation.dart';
import '../config/constants.dart';
import '../utils/reminder_times_converter.dart';
import '../utils/symptoms_converter.dart';

part 'user_profile.freezed.dart';
part 'user_profile.g.dart';

@freezed
abstract class UserProfile with _$UserProfile {
  const factory UserProfile({
    @JsonKey(name: 'user_id') String? userId,
    @JsonKey(name: 'birth_year') int? birthYear,
    String? gender,
    int? height,
    int? weight,
    String? diet,
    // Canonical values (kSymptomOptions); older spellings are read as them.
    @SymptomsConverter() @Default([]) List<String> symptoms,
    @Default([]) List<String> intolerances,
    @JsonKey(name: 'auth_method') String? authMethod,
    @JsonKey(name: 'meal_reminder_times')
    @ReminderTimesConverter()
    @Default(['12:30', '18:30'])
    List<String> mealReminderTimes,
    @Default('Europe/Berlin') String? timezone,
    @JsonKey(name: 'fructose_triggers')
    @Default([])
    List<String> fructoseTriggers,
    @JsonKey(name: 'lactose_triggers')
    @Default([])
    List<String> lactoseTriggers,
    @JsonKey(name: 'histamin_triggers')
    @Default([])
    List<String> histaminTriggers,
    @JsonKey(name: 'reminders_enabled') @Default(true) bool remindersEnabled,
    @JsonKey(name: 'daily_summary_enabled')
    @Default(true)
    bool dailySummaryEnabled,
    // „Neue Tipps" (server push): off until the user first allows
    // notifications, then on (see `enableReminders`).
    @JsonKey(name: 'push_enabled') @Default(false) bool pushEnabled,
    // The master switch „Benachrichtigungen": off pauses every type without
    // changing the per-type switches.
    @JsonKey(name: 'notifications_enabled')
    @Default(true)
    bool notificationsEnabled,
    // „Tipps von deiner Berater:in" (server push).
    @JsonKey(name: 'dietitian_tip_push') @Default(true) bool dietitianTipPush,
    // The tolerance test's reminders (local).
    @JsonKey(name: 'test_reminders') @Default(true) bool testReminders,
    // The Monday notice of the Wochenrückblick (local); opt-in.
    @JsonKey(name: 'weekly_recap_reminder')
    @Default(false)
    bool weeklyRecapReminder,
    // „Ruhezeiten": no notification between [quietStart] and [quietEnd]
    // (local 'HH:MM').
    @JsonKey(name: 'quiet_hours_enabled') @Default(true) bool quietHoursEnabled,
    @JsonKey(name: 'quiet_start') @Default('22:00') String quietStart,
    @JsonKey(name: 'quiet_end') @Default('07:00') String quietEnd,
    // When the user first answered the notification opt-in (on any device).
    // Written only by ProfileRepository.markNotificationOptIn, never by
    // profile updates or the create; the server never clears it. While null
    // the server treats the user as on an old app.
    @JsonKey(name: 'notification_opt_in_at') DateTime? notificationOptInAt,
    @JsonKey(name: 'mood_reminder_times')
    @ReminderTimesConverter()
    @Default(['20:00'])
    List<String> moodReminderTimes,
    @JsonKey(name: 'fcm_token') String? fcmToken,
    @JsonKey(name: 'last_inactivity_nudge') DateTime? lastInactivityNudge,
    @JsonKey(name: 'tutorial_seen_at') DateTime? tutorialSeenAt,
    @JsonKey(name: 'email') String? email,
    // GDPR Art. 9 consent to health-data processing. Written only by
    // ProfileRepository.acceptHealthConsent, never by profile updates.
    @JsonKey(name: 'health_consent_at') DateTime? healthConsentAt,
    @JsonKey(name: 'privacy_policy_version') String? privacyPolicyVersion,
    // Opt-in to the weekly AI tips. Written only by
    // ProfileRepository.setWeeklyTips, never by profile updates.
    @JsonKey(name: 'weekly_tips_enabled')
    @Default(false)
    bool weeklyTipsEnabled,
    // From this local time ('HH:MM') Home shows the daily review.
    @JsonKey(name: 'daily_review_time')
    @Default(AppConstants.dailyReviewDefaultTime)
    String dailyReviewTime,
    // Opt-in to the evening notice that the daily review is there. No longer
    // read by the server (the evening reminder replaces it); the column stays.
    @JsonKey(name: 'daily_review_reminder')
    @Default(false)
    bool dailyReviewReminder,
    // When the first Muster unlocked; once set they stay unlocked. Written
    // only by ProfileRepository.markPatternsUnlocked, never by profile
    // updates; the server never clears it.
    @JsonKey(name: 'patterns_unlocked_at') DateTime? patternsUnlockedAt,
    // When the registration wizard finished. Never sent by profile updates;
    // the server never clears it.
    @JsonKey(name: 'registered_at') DateTime? registeredAt,
    // Paywall-Vorschau: Plus is on for this user while the global switch is
    // off (store review, owner). Set only by an admin on the server; app
    // roles cannot write it, so it is never sent (includeToJson: false).
    @JsonKey(name: 'paywall_preview', includeToJson: false)
    @Default(false)
    bool paywallPreview,
  }) = _UserProfile;

  const UserProfile._();

  factory UserProfile.fromJson(Map<String, dynamic> json) =>
      _$UserProfileFromJson(json);

  /// Whether any notification is on: the master switch and at least one
  /// type (meals, the evening, „Neue Tipps", the test's reminders, the
  /// weekly recap). Not the dietitian's tips (R-T5-25): their switch is
  /// hidden without a dietitian, so „all off" could never be reached.
  /// These say what the user wants (on every device); they only arrive
  /// while the OS allows notifications (see `NotificationPermission`).
  bool get anyNotificationOn =>
      notificationsEnabled &&
      (remindersEnabled ||
          dailySummaryEnabled ||
          pushEnabled ||
          testReminders ||
          weeklyRecapReminder);

  /// The master and every type on; the opt-in ones (the weekly recap, the
  /// daily review's evening notice) stay as they are.
  UserProfile enableAll() => copyWith(
    notificationsEnabled: true,
    remindersEnabled: true,
    dailySummaryEnabled: true,
    pushEnabled: true,
    dietitianTipPush: true,
    testReminders: true,
  );
}
