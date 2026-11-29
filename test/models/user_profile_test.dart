import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/models/user_profile.dart';

void main() {
  group('UserProfile health consent JSON', () {
    test('maps the snake_case consent columns', () {
      final profile = UserProfile.fromJson({
        'health_consent_at': '2026-11-22T09:30:00.000Z',
        'privacy_policy_version': '2026-11-22',
      });
      expect(profile.healthConsentAt, DateTime.utc(2026, 11, 22, 9, 30));
      expect(profile.privacyPolicyVersion, '2026-11-22');

      final json = profile.toJson();
      expect(json['health_consent_at'], '2026-11-22T09:30:00.000Z');
      expect(json['privacy_policy_version'], '2026-11-22');
    });

    test('consent columns default to null', () {
      final profile = UserProfile.fromJson(const {});
      expect(profile.healthConsentAt, isNull);
      expect(profile.privacyPolicyVersion, isNull);
    });
  });

  group('UserProfile.weeklyTipsEnabled', () {
    test('is false when the key is missing', () {
      expect(UserProfile.fromJson(const {}).weeklyTipsEnabled, isFalse);
    });

    test('reads weekly_tips_enabled', () {
      final profile = UserProfile.fromJson(const {'weekly_tips_enabled': true});
      expect(profile.weeklyTipsEnabled, isTrue);
    });
  });

  group('UserProfile daily review', () {
    test(
      'profile JSON without the new keys → 20:00 and false; with them → read',
      () {
        final plain = UserProfile.fromJson(const {});
        expect(plain.dailyReviewTime, '20:00');
        expect(plain.dailyReviewReminder, isFalse);

        final set = UserProfile.fromJson(const {
          'daily_review_time': '21:00',
          'daily_review_reminder': true,
        });
        expect(set.dailyReviewTime, '21:00');
        expect(set.dailyReviewReminder, isTrue);
        expect(set.toJson()['daily_review_time'], '21:00');
        expect(set.toJson()['daily_review_reminder'], isTrue);
      },
    );
  });

  group('UserProfile notification model', () {
    test('without the keys: the server defaults', () {
      final profile = UserProfile.fromJson(const {});
      expect(profile.notificationsEnabled, isTrue);
      expect(profile.dietitianTipPush, isTrue);
      expect(profile.testReminders, isTrue);
      expect(profile.weeklyRecapReminder, isFalse);
      expect(profile.quietHoursEnabled, isTrue);
      expect(profile.quietStart, '22:00');
      expect(profile.quietEnd, '07:00');
      expect(profile.notificationOptInAt, isNull);
      expect(profile.mealReminderTimes, ['12:30', '18:30']);
      expect(profile.dailyReviewTime, '20:00');
    });

    test('reads and writes the snake_case columns', () {
      final profile = UserProfile.fromJson(const {
        'notifications_enabled': false,
        'dietitian_tip_push': false,
        'test_reminders': false,
        'weekly_recap_reminder': true,
        'quiet_hours_enabled': false,
        'quiet_start': '23:00',
        'quiet_end': '06:30',
        'notification_opt_in_at': '2026-11-29T08:15:00.000Z',
      });
      expect(profile.notificationsEnabled, isFalse);
      expect(profile.dietitianTipPush, isFalse);
      expect(profile.testReminders, isFalse);
      expect(profile.weeklyRecapReminder, isTrue);
      expect(profile.quietHoursEnabled, isFalse);
      expect(profile.quietStart, '23:00');
      expect(profile.quietEnd, '06:30');
      expect(profile.notificationOptInAt, DateTime.utc(2026, 11, 29, 8, 15));

      final json = profile.toJson();
      expect(json['notifications_enabled'], isFalse);
      expect(json['dietitian_tip_push'], isFalse);
      expect(json['test_reminders'], isFalse);
      expect(json['weekly_recap_reminder'], isTrue);
      expect(json['quiet_hours_enabled'], isFalse);
      expect(json['quiet_start'], '23:00');
      expect(json['quiet_end'], '06:30');
      expect(json['notification_opt_in_at'], '2026-11-29T08:15:00.000Z');
      expect(UserProfile.fromJson(json), profile);
    });

    const allOff = UserProfile(
      remindersEnabled: false,
      dailySummaryEnabled: false,
      pushEnabled: false,
      dietitianTipPush: false,
      testReminders: false,
      weeklyRecapReminder: false,
    );

    test('anyNotificationOn: one type on is on', () {
      expect(allOff.anyNotificationOn, isFalse);
      for (final one in <UserProfile>[
        allOff.copyWith(remindersEnabled: true),
        allOff.copyWith(dailySummaryEnabled: true),
        allOff.copyWith(pushEnabled: true),
        allOff.copyWith(testReminders: true),
        allOff.copyWith(weeklyRecapReminder: true),
      ]) {
        expect(one.anyNotificationOn, isTrue, reason: '$one');
      }
    });

    test('anyNotificationOn: the master off pauses every type', () {
      const profile = UserProfile(notificationsEnabled: false);
      expect(profile.remindersEnabled, isTrue);
      expect(profile.anyNotificationOn, isFalse);
    });

    test('anyNotificationOn does not read dietitianTipPush (R-T5-25: its '
        'switch is hidden without a dietitian)', () {
      expect(
        allOff.copyWith(dietitianTipPush: true).anyNotificationOn,
        isFalse,
      );
    });

    test('anyNotificationOn no longer reads dailyReviewReminder', () {
      expect(
        allOff.copyWith(dailyReviewReminder: true).anyNotificationOn,
        isFalse,
      );
    });

    test('enableAll turns the master and every type on; the opt-in ones '
        '(weekly recap, daily review notice) stay as they are', () {
      final on = allOff.copyWith(notificationsEnabled: false).enableAll();
      expect(on.notificationsEnabled, isTrue);
      expect(on.remindersEnabled, isTrue);
      expect(on.dailySummaryEnabled, isTrue);
      expect(on.pushEnabled, isTrue);
      expect(on.dietitianTipPush, isTrue);
      expect(on.testReminders, isTrue);
      expect(on.weeklyRecapReminder, isFalse);
      expect(on.dailyReviewReminder, isFalse);

      final kept = allOff
          .copyWith(weeklyRecapReminder: true, dailyReviewReminder: true)
          .enableAll();
      expect(kept.weeklyRecapReminder, isTrue);
      expect(kept.dailyReviewReminder, isTrue);
    });
  });
}
