import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';

import '../helpers/mocks.dart';
import '../helpers/fixtures.dart';

void main() {
  late MockProfileService profileService;
  late MockAuthService authService;
  late ProfileRepository repo;

  setUpAll(() {
    registerFallbackValue(testUserProfile());
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() {
    profileService = MockProfileService();
    authService = MockAuthService();
    repo = ProfileRepository(
      profileService,
      authService,
      deviceTimezone: () => 'Europe/Vienna',
    );
  });

  group('getProfile', () {
    test(
      'delegates to profileService.fetchByUserId and returns result',
      () async {
        final profile = testUserProfile();
        when(
          () => profileService.fetchByUserId(any()),
        ).thenAnswer((_) async => profile);

        final result = await repo.getProfile('user-123');

        expect(result, equals(profile));
        verify(() => profileService.fetchByUserId('user-123')).called(1);
      },
    );

    test('returns null when service returns null', () async {
      when(
        () => profileService.fetchByUserId(any()),
      ).thenAnswer((_) async => null);

      final result = await repo.getProfile('user-123');

      expect(result, isNull);
    });

    test('propagates exception from service', () async {
      when(
        () => profileService.fetchByUserId(any()),
      ).thenThrow(Exception('network error'));

      expect(() => repo.getProfile('user-123'), throwsException);
    });
  });

  group('timezone', () {
    test(
      'a new profile gets the device time zone, not Europe/Berlin',
      () async {
        when(() => authService.detectAuthMethod()).thenReturn('email');
        when(() => profileService.upsert(any())).thenAnswer((_) async {});

        // The model's default is Europe/Berlin.
        await repo.createProfile('user-123', testUserProfile(timezone: null));

        final captured =
            verify(() => profileService.upsert(captureAny())).captured.single
                as Map<String, dynamic>;
        expect(captured['timezone'], 'Europe/Vienna');
      },
    );

    test('an update keeps the stored time zone current', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateProfile(
        'user-123',
        testUserProfile(timezone: 'Europe/Berlin'),
      );

      final captured =
          verify(
                () => profileService.update('user-123', captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      expect(captured['timezone'], 'Europe/Vienna');
    });

    test('without the time zone database the zone counts as unknown', () async {
      // Nothing in this test isolate initialized package:timezone.
      final plain = ProfileRepository(profileService, authService);
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});

      await plain.createProfile('user-123', testUserProfile());

      final created =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;
      expect(created.containsKey('timezone'), isFalse);
    });

    test('an unknown device time zone is not written', () async {
      final unknown = ProfileRepository(
        profileService,
        authService,
        deviceTimezone: () => null,
      );
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await unknown.createProfile('user-123', testUserProfile());
      await unknown.updateProfile('user-123', testUserProfile());

      final created =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;
      final updated =
          verify(
                () => profileService.update('user-123', captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      // The database default applies, or the stored zone stays.
      expect(created.containsKey('timezone'), isFalse);
      expect(updated.containsKey('timezone'), isFalse);
    });
  });

  group('createProfile', () {
    test('calls detectAuthMethod and upserts with userId set', () async {
      final profile = testUserProfile(userId: null, authMethod: null);
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', profile);

      final captured =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;

      expect(captured['user_id'], equals('user-123'));
      expect(captured['auth_method'], equals('email'));
      verify(() => authService.detectAuthMethod()).called(1);
    });

    test('strips null values from data before upsert', () async {
      // Profile with many nullable fields set to null
      final profile = testUserProfile(
        userId: null,
        birthYear: null,
        gender: null,
        authMethod: null,
      );
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', profile);

      final captured =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;

      // Null values should have been removed
      for (final entry in captured.entries) {
        expect(
          entry.value,
          isNotNull,
          reason: 'Key "${entry.key}" should not be null',
        );
      }
    });

    test('sets user_id in data map', () async {
      final profile = testUserProfile();
      when(() => authService.detectAuthMethod()).thenReturn('google');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});

      await repo.createProfile('new-user-id', profile);

      final captured =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;

      expect(captured['user_id'], equals('new-user-id'));
    });

    test('handles null authMethod from detectAuthMethod', () async {
      final profile = testUserProfile(authMethod: null);
      when(() => authService.detectAuthMethod()).thenReturn(null);
      when(() => profileService.upsert(any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', profile);

      final captured =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;

      // null auth_method should be stripped
      expect(captured.containsKey('auth_method'), isFalse);
    });

    for (final field in ['meal_reminder_times', 'mood_reminder_times']) {
      test('omits $field so the DB default applies for new users', () async {
        final profile = testUserProfile();
        when(() => authService.detectAuthMethod()).thenReturn('email');
        when(() => profileService.upsert(any())).thenAnswer((_) async {});

        await repo.createProfile('user-123', profile);

        final captured =
            verify(() => profileService.upsert(captureAny())).captured.single
                as Map<String, dynamic>;

        expect(captured.containsKey(field), isFalse);
      });
    }
  });

  group('createProfile health consent', () {
    test(
      'the insert carries health_consent_at and privacy_policy_version',
      () async {
        when(() => authService.detectAuthMethod()).thenReturn('email');
        when(() => profileService.upsert(any())).thenAnswer((_) async {});

        await repo.createProfile(
          'user-123',
          testUserProfile(
            healthConsentAt: DateTime.utc(2026, 11, 22, 9, 30),
            privacyPolicyVersion: AppConstants.privacyPolicyVersion,
          ),
        );

        final captured =
            verify(() => profileService.upsert(captureAny())).captured.single
                as Map<String, dynamic>;
        expect(captured['health_consent_at'], '2026-11-22T09:30:00.000Z');
        expect(
          captured['privacy_policy_version'],
          AppConstants.privacyPolicyVersion,
        );
      },
    );
  });

  group('updateProfile', () {
    test('delegates to profileService.update without user_id key', () async {
      final profile = testUserProfile(userId: 'user-123');
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateProfile('user-123', profile);

      final captured =
          verify(
                () => profileService.update('user-123', captureAny()),
              ).captured.single
              as Map<String, dynamic>;

      expect(captured.containsKey('user_id'), isFalse);
    });

    test('passes userId to profileService.update', () async {
      final profile = testUserProfile();
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateProfile('user-abc', profile);

      verify(() => profileService.update('user-abc', any())).called(1);
    });

    test(
      'strips tutorial_seen_at so stale profile writes cannot overwrite it',
      () async {
        final profile = testUserProfile(
          tutorialSeenAt: DateTime.utc(2026, 1, 1),
        );
        when(
          () => profileService.update(any(), any()),
        ).thenAnswer((_) async {});

        await repo.updateProfile('user-123', profile);

        final captured =
            verify(
                  () => profileService.update('user-123', captureAny()),
                ).captured.single
                as Map<String, dynamic>;

        expect(captured.containsKey('tutorial_seen_at'), isFalse);
      },
    );

    test('strips the health consent fields so profile edits cannot clear '
        'or forge the consent', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateProfile(
        'user-123',
        testUserProfile(hasHealthConsent: false),
      );

      final captured =
          verify(
                () => profileService.update('user-123', captureAny()),
              ).captured.single
              as Map<String, dynamic>;

      expect(captured.containsKey('health_consent_at'), isFalse);
      expect(captured.containsKey('privacy_policy_version'), isFalse);
    });
  });

  group('ProfileRepository.acceptHealthConsent', () {
    test('writes the UTC timestamp and the current policy version', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      final acceptedAt = await repo.acceptHealthConsent(
        testUserId,
        now: DateTime.utc(2026, 11, 22, 9, 30),
      );

      expect(acceptedAt, DateTime.utc(2026, 11, 22, 9, 30));
      verify(
        () => profileService.update(testUserId, {
          'health_consent_at': '2026-11-22T09:30:00.000Z',
          'privacy_policy_version': AppConstants.privacyPolicyVersion,
        }),
      ).called(1);
    });

    test('converts a local timestamp to UTC', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      final acceptedAt = await repo.acceptHealthConsent(testUserId);

      expect(acceptedAt.isUtc, isTrue);
    });
  });

  group('ProfileRepository.updateTutorialSeenAt', () {
    test('writes tutorial_seen_at as ISO-8601 string', () async {
      final ts = DateTime.utc(2026, 4, 18, 12, 0, 0);
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateTutorialSeenAt(testUserId, ts);

      verify(
        () => profileService.update(testUserId, {
          'tutorial_seen_at': '2026-04-18T12:00:00.000Z',
        }),
      ).called(1);
    });

    test('writes null to clear the flag', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateTutorialSeenAt(testUserId, null);

      verify(
        () => profileService.update(testUserId, {'tutorial_seen_at': null}),
      ).called(1);
    });
  });

  group('Paywall-Vorschau (paywall_preview)', () {
    test('create and update never send paywall_preview', () async {
      final profile = testUserProfile(paywallPreview: true);
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', profile);
      await repo.updateProfile('user-123', profile);

      final upserted =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;
      final updated =
          verify(
                () => profileService.update('user-123', captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      expect(upserted.containsKey('paywall_preview'), isFalse);
      expect(updated.containsKey('paywall_preview'), isFalse);
    });

    test('fromJson reads it; a missing key means off', () {
      expect(
        UserProfile.fromJson({'paywall_preview': true}).paywallPreview,
        isTrue,
      );
      expect(UserProfile.fromJson({}).paywallPreview, isFalse);
    });
  });

  group('weekly tips opt-in', () {
    test('create and update never send weekly_tips_enabled', () async {
      final profile = testUserProfile(weeklyTipsEnabled: true);
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', profile);
      await repo.updateProfile('user-123', profile);

      final upserted =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;
      final updated =
          verify(
                () => profileService.update('user-123', captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      expect(upserted.containsKey('weekly_tips_enabled'), isFalse);
      expect(updated.containsKey('weekly_tips_enabled'), isFalse);
    });

    test('create and update send the daily review time and reminder', () async {
      final profile = testUserProfile(
        dailyReviewTime: '21:00',
        dailyReviewReminder: true,
      );
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', profile);
      await repo.updateProfile('user-123', profile);

      final upserted =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;
      final updated =
          verify(
                () => profileService.update('user-123', captureAny()),
              ).captured.single
              as Map<String, dynamic>;
      for (final data in [upserted, updated]) {
        expect(data['daily_review_time'], '21:00');
        expect(data['daily_review_reminder'], isTrue);
      }
    });

    test('setWeeklyTips writes only that column', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.setWeeklyTips('user-123', true);

      verify(
        () => profileService.update('user-123', {'weekly_tips_enabled': true}),
      ).called(1);
    });
  });

  group('patterns_unlocked_at and registered_at', () {
    final set = testUserProfile().copyWith(
      patternsUnlockedAt: DateTime.utc(2026, 11, 1),
      registeredAt: DateTime.utc(2026, 10, 1),
    );

    test('a profile update sends neither', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateProfile('user-123', set);
      await repo.updateProfile('user-123', testUserProfile());

      final captured = verify(
        () => profileService.update('user-123', captureAny()),
      ).captured.cast<Map<String, dynamic>>();
      for (final data in captured) {
        expect(data.containsKey('patterns_unlocked_at'), isFalse);
        expect(data.containsKey('registered_at'), isFalse);
      }
    });

    test('a create never sends patterns_unlocked_at, and registered_at only '
        'when set', () async {
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', set);
      await repo.createProfile('user-123', testUserProfile(registered: false));

      final [withDates, without] = verify(
        () => profileService.upsert(captureAny()),
      ).captured.cast<Map<String, dynamic>>();
      expect(withDates.containsKey('patterns_unlocked_at'), isFalse);
      expect(withDates['registered_at'], '2026-10-01T00:00:00.000Z');
      expect(without.containsKey('patterns_unlocked_at'), isFalse);
      expect(without.containsKey('registered_at'), isFalse);
    });

    test(
      'markPatternsUnlocked writes only the marker, as a UTC instant',
      () async {
        when(
          () => profileService.update(any(), any()),
        ).thenAnswer((_) async {});

        final at = await repo.markPatternsUnlocked(
          testUserId,
          now: DateTime.utc(2026, 11, 29, 8, 15),
        );

        expect(at, DateTime.utc(2026, 11, 29, 8, 15));
        verify(
          () => profileService.update(testUserId, {
            'patterns_unlocked_at': '2026-11-29T08:15:00.000Z',
          }),
        ).called(1);
      },
    );

    test('the profile reads both', () {
      final profile = UserProfile.fromJson({
        'patterns_unlocked_at': '2026-11-01T00:00:00.000Z',
        'registered_at': '2026-10-01T00:00:00.000Z',
      });

      expect(profile.patternsUnlockedAt, DateTime.utc(2026, 11, 1));
      expect(profile.registeredAt, DateTime.utc(2026, 10, 1));
    });
  });

  group('notification_opt_in_at', () {
    final answered = testUserProfile().copyWith(
      notificationOptInAt: DateTime.utc(2026, 11, 29),
      fcmToken: 'token-a',
    );

    test('a profile update sends neither it nor fcm_token', () async {
      when(() => profileService.update(any(), any())).thenAnswer((_) async {});

      await repo.updateProfile('user-123', answered);
      await repo.updateProfile('user-123', testUserProfile());

      final captured = verify(
        () => profileService.update('user-123', captureAny()),
      ).captured.cast<Map<String, dynamic>>();
      for (final data in captured) {
        expect(data.containsKey('notification_opt_in_at'), isFalse);
        expect(data.containsKey('fcm_token'), isFalse);
        // The per-type switches are the user's wishes: sent.
        expect(data['notifications_enabled'], isTrue);
        expect(data['dietitian_tip_push'], isTrue);
      }
    });

    test('a create never sends it', () async {
      when(() => authService.detectAuthMethod()).thenReturn('email');
      when(() => profileService.upsert(any())).thenAnswer((_) async {});

      await repo.createProfile('user-123', answered);

      final data =
          verify(() => profileService.upsert(captureAny())).captured.single
              as Map<String, dynamic>;
      expect(data.containsKey('notification_opt_in_at'), isFalse);
    });

    test('markNotificationOptIn writes now as a UTC instant, only while the '
        'column is null, and says whether it did', () async {
      when(
        () => profileService.setIfNull(any(), any(), any()),
      ).thenAnswer((_) async => true);

      final at = await repo.markNotificationOptIn(
        testUserId,
        now: DateTime.utc(2026, 11, 29, 8, 15),
      );

      expect(at, (at: DateTime.utc(2026, 11, 29, 8, 15), first: true));
      verify(
        () => profileService.setIfNull(
          testUserId,
          'notification_opt_in_at',
          '2026-11-29T08:15:00.000Z',
        ),
      ).called(1);

      when(
        () => profileService.setIfNull(any(), any(), any()),
      ).thenAnswer((_) async => false);
      expect(
        (await repo.markNotificationOptIn(testUserId)).first,
        isFalse,
        reason: 'already answered: the server keeps the earlier one',
      );
    });
  });
}
