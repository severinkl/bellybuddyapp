import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/user_profile.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/profile_provider.dart';
import 'package:belly_buddy/repositories/profile_repository.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockProfileRepository mockRepo;
  late MockSupabaseClient mockSupabase;
  late MockGoTrueClient mockAuth;

  setUp(() {
    mockRepo = MockProfileRepository();
    mockSupabase = MockSupabaseClient();
    mockAuth = MockGoTrueClient();
    when(() => mockSupabase.auth).thenReturn(mockAuth);
    when(() => mockAuth.currentUser).thenReturn(null);
    registerFallbackValue(testUserProfile());
  });

  ProviderContainer makeContainer({String? userId = testUserId}) =>
      createContainer(
        overrides: [
          profileRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(userId),
          supabaseClientProvider.overrideWithValue(mockSupabase),
        ],
      );

  group('ProfileNotifier.fetchProfile', () {
    test('loading → data with profile', () async {
      final profile = testUserProfile();
      when(() => mockRepo.getProfile(any())).thenAnswer((_) async => profile);

      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);

      await notifier.fetchProfile();

      final state = container.read(profileProvider);
      expect(state, isA<AsyncData<UserProfile?>>());
      expect(state.value, equals(profile));
    });

    test('null userId → data(null)', () async {
      final container = makeContainer(userId: null);
      final notifier = container.read(profileProvider.notifier);

      await notifier.fetchProfile();

      final state = container.read(profileProvider);
      expect(state, isA<AsyncData<UserProfile?>>());
      expect(state.value, isNull);
      verifyNever(() => mockRepo.getProfile(any()));
    });

    test('repo error → state becomes AsyncError', () async {
      when(() => mockRepo.getProfile(any())).thenThrow(Exception('db error'));

      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);

      await notifier.fetchProfile();

      final state = container.read(profileProvider);
      expect(state, isA<AsyncError<UserProfile?>>());
    });
  });

  group('ProfileNotifier.completeRegistration', () {
    UserProfile captured() =>
        verify(
              () => mockRepo.createProfile(testUserId, captureAny()),
            ).captured.single
            as UserProfile;

    test('one upsert with the answers, the consent and registered_at now '
        '(UTC), then a refetch', () async {
      final consentAt = DateTime.utc(2026, 11, 29, 8);
      final draft = testUserProfile(
        registered: false,
        healthConsentAt: consentAt,
      ).copyWith(privacyPolicyVersion: null);
      when(() => mockRepo.createProfile(any(), any())).thenAnswer((_) async {});
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());

      final container = makeContainer();
      final before = DateTime.now().toUtc();
      await container
          .read(profileProvider.notifier)
          .completeRegistration(draft);

      final written = captured();
      expect(written.healthConsentAt, consentAt);
      expect(written.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
      expect(written.registeredAt!.isUtc, isTrue);
      expect(written.registeredAt!.isBefore(before), isFalse);
      expect(written.birthYear, draft.birthYear);
      verify(() => mockRepo.getProfile(testUserId)).called(1);
      expect(container.read(profileProvider).value, testUserProfile());
    });

    test(
      'without a consent of its own keeps the loaded current consent',
      () async {
        final row = testUserProfile(registered: false);
        when(() => mockRepo.getProfile(any())).thenAnswer((_) async => row);
        when(
          () => mockRepo.createProfile(any(), any()),
        ).thenAnswer((_) async {});
        final container = makeContainer();
        final notifier = container.read(profileProvider.notifier);
        await notifier.fetchProfile();

        await notifier.completeRegistration(
          testUserProfile(registered: false, hasHealthConsent: false),
        );

        final written = captured();
        expect(written.healthConsentAt, testHealthConsentAt);
        expect(written.privacyPolicyVersion, AppConstants.privacyPolicyVersion);
      },
    );

    test('without any consent writes none', () async {
      when(() => mockRepo.createProfile(any(), any())).thenAnswer((_) async {});
      when(() => mockRepo.getProfile(any())).thenAnswer((_) async => null);
      final container = makeContainer();

      await container
          .read(profileProvider.notifier)
          .completeRegistration(
            testUserProfile(registered: false, hasHealthConsent: false),
          );

      final written = captured();
      expect(written.healthConsentAt, isNull);
      expect(written.privacyPolicyVersion, isNull);
    });

    test('stale empty fetch after completeRegistration does not win', () async {
      // The sign-in's fetch reads the trigger row (empty) and answers only
      // after the registration's own fetch.
      final stale = Completer<UserProfile?>();
      var reads = 0;
      when(() => mockRepo.getProfile(any())).thenAnswer((_) {
        reads++;
        return reads == 1 ? stale.future : Future.value(testUserProfile());
      });
      when(() => mockRepo.createProfile(any(), any())).thenAnswer((_) async {});
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);

      final signInFetch = notifier.fetchProfile();
      await notifier.completeRegistration(testUserProfile(registered: false));
      stale.complete(const UserProfile(userId: testUserId));
      await signInFetch;

      final state = container.read(profileProvider);
      expect(state.value!.registeredAt, testRegisteredAt);
      expect(state.value!.healthConsentAt, testHealthConsentAt);
    });

    test('a newer fetch wins over an older one that answers later', () async {
      final first = Completer<UserProfile?>();
      var reads = 0;
      when(() => mockRepo.getProfile(any())).thenAnswer((_) {
        reads++;
        return reads == 1 ? first.future : Future.value(testUserProfile());
      });
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);

      final older = notifier.fetchProfile();
      await notifier.fetchProfile();
      first.complete(null);
      await older;

      expect(container.read(profileProvider).value, testUserProfile());
    });

    test('a sign-out during a fetch is not undone by its answer', () async {
      final answer = Completer<UserProfile?>();
      when(() => mockRepo.getProfile(any())).thenAnswer((_) => answer.future);
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);

      final fetch = notifier.fetchProfile();
      notifier.reset();
      answer.complete(testUserProfile());
      await fetch;

      expect(container.read(profileProvider).value, isNull);
    });

    test('null userId → throws, the state reads as signed out', () async {
      final container = makeContainer(userId: null);
      final notifier = container.read(profileProvider.notifier);

      await expectLater(
        () => notifier.completeRegistration(testUserProfile()),
        throwsA(isA<Exception>()),
      );

      final state = container.read(profileProvider);
      expect(state, const AsyncData<UserProfile?>(null));
    });

    test('a failed upsert rethrows and reads the profile again', () async {
      // The sign-in's read is still on its way when the upsert fails.
      final signInRead = Completer<UserProfile?>();
      final trigger = testUserProfile(registered: false);
      var reads = 0;
      when(() => mockRepo.getProfile(any())).thenAnswer((_) {
        reads++;
        return reads == 1 ? signInRead.future : Future.value(trigger);
      });
      when(
        () => mockRepo.createProfile(any(), any()),
      ).thenThrow(Exception('upsert failed'));
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);

      final signInFetch = notifier.fetchProfile();
      await expectLater(
        notifier.completeRegistration(testUserProfile(registered: false)),
        throwsException,
      );
      await pumpEventQueue();

      expect(reads, 2);
      expect(container.read(profileProvider), AsyncData<UserProfile?>(trigger));
      expect(notifier.loadedFor, testUserId);

      // The older read answering late changes nothing.
      signInRead.complete(null);
      await signInFetch;
      expect(container.read(profileProvider), AsyncData<UserProfile?>(trigger));
    });
  });

  group('ProfileNotifier.updateProfile', () {
    test(
      'optimistic update → state changes immediately before repo call',
      () async {
        final original = testUserProfile(weight: 70);
        final updated = testUserProfile(weight: 80);

        // Seed the state with the original profile first
        when(
          () => mockRepo.getProfile(any()),
        ).thenAnswer((_) async => original);
        final container = makeContainer();
        await container.read(profileProvider.notifier).fetchProfile();
        expect(container.read(profileProvider).value, equals(original));

        // Now stub updateProfile and capture state mid-call
        when(
          () => mockRepo.updateProfile(any(), any()),
        ).thenAnswer((_) async {});

        await container.read(profileProvider.notifier).updateProfile(updated);

        final state = container.read(profileProvider);
        expect(state, isA<AsyncData<UserProfile?>>());
        expect(state.value?.weight, equals(80));
      },
    );

    test('reverts state on error', () async {
      final original = testUserProfile(weight: 70);
      final updated = testUserProfile(weight: 80);

      when(() => mockRepo.getProfile(any())).thenAnswer((_) async => original);
      final container = makeContainer();
      await container.read(profileProvider.notifier).fetchProfile();

      when(
        () => mockRepo.updateProfile(any(), any()),
      ).thenThrow(Exception('update failed'));

      await expectLater(
        () => container.read(profileProvider.notifier).updateProfile(updated),
        throwsA(isA<Exception>()),
      );

      final state = container.read(profileProvider);
      expect(state.value, equals(original));
    });
    test(
      'an older profile without the markers keeps the loaded ones',
      () async {
        final original = testUserProfile(weight: 70).copyWith(
          patternsUnlockedAt: DateTime.utc(2026, 11, 1),
          registeredAt: DateTime.utc(2026, 10, 1),
        );
        when(
          () => mockRepo.getProfile(any()),
        ).thenAnswer((_) async => original);
        when(
          () => mockRepo.updateProfile(any(), any()),
        ).thenAnswer((_) async {});
        final container = makeContainer();
        await container.read(profileProvider.notifier).fetchProfile();

        await container
            .read(profileProvider.notifier)
            .updateProfile(testUserProfile(weight: 80, registered: false));

        final state = container.read(profileProvider).value!;
        expect(state.weight, 80);
        expect(state.patternsUnlockedAt, DateTime.utc(2026, 11, 1));
        expect(state.registeredAt, DateTime.utc(2026, 10, 1));
      },
    );
    for (final loaded in [true, false]) {
      test(
        'the loaded Paywall-Vorschau ($loaded) wins over an older copy',
        () async {
          when(() => mockRepo.getProfile(any())).thenAnswer(
            (_) async => testUserProfile(weight: 70, paywallPreview: loaded),
          );
          when(
            () => mockRepo.updateProfile(any(), any()),
          ).thenAnswer((_) async {});
          final container = makeContainer();
          await container.read(profileProvider.notifier).fetchProfile();

          await container
              .read(profileProvider.notifier)
              .updateProfile(
                testUserProfile(weight: 80, paywallPreview: !loaded),
              );

          final state = container.read(profileProvider).value!;
          expect(state.weight, 80);
          expect(state.paywallPreview, loaded);
        },
      );
    }
  });

  group('ProfileNotifier.reset', () {
    test('forgets whose profile it held', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());

      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);
      expect(notifier.loadedFor, isNull);
      await notifier.fetchProfile();
      expect(notifier.loadedFor, testUserId);

      notifier.reset();
      expect(notifier.loadedFor, isNull);
    });

    test('sets state to data(null)', () async {
      final profile = testUserProfile();
      when(() => mockRepo.getProfile(any())).thenAnswer((_) async => profile);

      final container = makeContainer();
      await container.read(profileProvider.notifier).fetchProfile();
      expect(container.read(profileProvider).value, isNotNull);

      container.read(profileProvider.notifier).reset();

      final state = container.read(profileProvider);
      expect(state, isA<AsyncData<UserProfile?>>());
      expect(state.value, isNull);
    });
  });

  group('weekly tips', () {
    test('setWeeklyTips is optimistic', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());
      final completer = Completer<void>();
      when(
        () => mockRepo.setWeeklyTips(any(), any()),
      ).thenAnswer((_) => completer.future);
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();

      final pending = notifier.setWeeklyTips(true);

      expect(container.read(weeklyTipsEnabledProvider), isTrue);
      completer.complete();
      await pending;
      expect(container.read(weeklyTipsEnabledProvider), isTrue);
      verify(() => mockRepo.setWeeklyTips(testUserId, true)).called(1);
    });

    test('a missing column reverts only the switch', () async {
      final fake = FakeProfileRepository()..seedProfile(testUserProfile());
      fake.weeklyTipsError = const PostgrestException(
        message:
            "Could not find the 'weekly_tips_enabled' column of 'profiles' in the schema cache",
        code: 'PGRST204',
      );
      final container = createContainer(
        overrides: [
          profileRepositoryProvider.overrideWithValue(fake),
          currentUserIdProvider.overrideWithValue(testUserId),
          supabaseClientProvider.overrideWithValue(mockSupabase),
        ],
      );
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();

      await expectLater(
        notifier.setWeeklyTips(true),
        throwsA(isA<PostgrestException>()),
      );
      expect(container.read(weeklyTipsEnabledProvider), isFalse);
      expect(fake.weeklyTipsWrites, [true]);

      final profile = container.read(profileProvider).value!;
      await notifier.updateProfile(profile.copyWith(remindersEnabled: false));
      expect(container.read(profileProvider).value!.remindersEnabled, isFalse);
    });

    test('a failure reverts only the switch: a profile write meanwhile '
        'stays', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());
      when(() => mockRepo.updateProfile(any(), any())).thenAnswer((_) async {});
      final write = Completer<void>();
      when(
        () => mockRepo.setWeeklyTips(any(), any()),
      ).thenAnswer((_) => write.future);
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();

      final switching = notifier.setWeeklyTips(true);
      final profile = container.read(profileProvider).value!;
      await notifier.updateProfile(profile.copyWith(remindersEnabled: false));
      write.completeError(Exception('offline'));
      await expectLater(switching, throwsException);

      final after = container.read(profileProvider).value!;
      expect(after.weeklyTipsEnabled, isFalse);
      expect(after.remindersEnabled, isFalse);
    });

    test('a save holding the profile from before the switch keeps the switch '
        '(the debounced reminder save)', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());
      when(() => mockRepo.updateProfile(any(), any())).thenAnswer((_) async {});
      when(() => mockRepo.setWeeklyTips(any(), any())).thenAnswer((_) async {});
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();
      final held = container.read(profileProvider).value!;

      await notifier.setWeeklyTips(true);
      await notifier.updateProfile(held.copyWith(mealReminderTimes: ['07:30']));

      final after = container.read(profileProvider).value!;
      expect(after.weeklyTipsEnabled, isTrue);
      expect(after.mealReminderTimes, ['07:30']);
    });

    test(
      'a save begun before the switch that fails keeps the switch',
      () async {
        when(
          () => mockRepo.getProfile(any()),
        ).thenAnswer((_) async => testUserProfile());
        final save = Completer<void>();
        when(
          () => mockRepo.updateProfile(any(), any()),
        ).thenAnswer((_) => save.future);
        when(
          () => mockRepo.setWeeklyTips(any(), any()),
        ).thenAnswer((_) async {});
        final container = makeContainer();
        final notifier = container.read(profileProvider.notifier);
        await notifier.fetchProfile();
        final held = container.read(profileProvider).value!;

        final saving = notifier.updateProfile(
          held.copyWith(remindersEnabled: false),
        );
        await notifier.setWeeklyTips(true);
        save.completeError(Exception('offline'));
        await expectLater(saving, throwsException);

        final after = container.read(profileProvider).value!;
        expect(after.weeklyTipsEnabled, isTrue);
        expect(after.remindersEnabled, isTrue);
      },
    );

    test('a fetch that read the profile before the switch landed keeps the '
        'switch', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());
      final write = Completer<void>();
      when(
        () => mockRepo.setWeeklyTips(any(), any()),
      ).thenAnswer((_) => write.future);
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();

      final switching = notifier.setWeeklyTips(true);
      final read = Completer<UserProfile?>();
      when(() => mockRepo.getProfile(any())).thenAnswer((_) => read.future);
      final fetching = notifier.fetchProfile();
      write.complete();
      await switching;
      read.complete(testUserProfile());
      await fetching;

      expect(container.read(weeklyTipsEnabledProvider), isTrue);
    });

    test('a switch that fails while a fetch runs leaves it off', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());
      final write = Completer<void>();
      when(
        () => mockRepo.setWeeklyTips(any(), any()),
      ).thenAnswer((_) => write.future);
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();

      final switching = notifier.setWeeklyTips(true);
      final read = Completer<UserProfile?>();
      when(() => mockRepo.getProfile(any())).thenAnswer((_) => read.future);
      final fetching = notifier.fetchProfile();
      write.completeError(Exception('offline'));
      await expectLater(switching, throwsException);
      // Read while the write was still on its way: shows it on.
      read.complete(testUserProfile(weeklyTipsEnabled: true));
      await fetching;

      expect(container.read(weeklyTipsEnabledProvider), isFalse);
    });

    test('a fetch begun after the switch landed takes the stored value '
        '(switched elsewhere)', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());
      when(() => mockRepo.setWeeklyTips(any(), any())).thenAnswer((_) async {});
      final container = makeContainer();
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();
      await notifier.setWeeklyTips(true);

      await notifier.fetchProfile();

      expect(container.read(weeklyTipsEnabledProvider), isFalse);
    });

    test('a switch still writing for the previous user is not carried into '
        'the next user\'s fetch', () async {
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile());
      final write = Completer<void>();
      when(
        () => mockRepo.setWeeklyTips(any(), any()),
      ).thenAnswer((_) => write.future);
      final user = SwitchableUserId(testUserId);
      final container = createContainer(
        overrides: [
          profileRepositoryProvider.overrideWithValue(mockRepo),
          user.override,
          supabaseClientProvider.overrideWithValue(mockSupabase),
        ],
      );
      final notifier = container.read(profileProvider.notifier);
      await notifier.fetchProfile();
      final switching = notifier.setWeeklyTips(true);

      notifier.reset();
      user.set(container, 'other-user');
      when(
        () => mockRepo.getProfile(any()),
      ).thenAnswer((_) async => testUserProfile(userId: 'other-user'));
      await notifier.fetchProfile();
      write.complete();
      await switching;

      expect(container.read(weeklyTipsEnabledProvider), isFalse);
    });

    test('setWeeklyTips without a loaded profile throws StateError', () {
      final container = makeContainer();
      expect(
        container.read(profileProvider.notifier).setWeeklyTips(true),
        throwsStateError,
      );
    });

    test(
      'weeklyTipsEnabledProvider is null until a profile is loaded',
      () async {
        when(
          () => mockRepo.getProfile(any()),
        ).thenAnswer((_) async => testUserProfile(weeklyTipsEnabled: true));
        final container = makeContainer();
        expect(container.read(weeklyTipsEnabledProvider), isNull);

        await container.read(profileProvider.notifier).fetchProfile();

        expect(container.read(weeklyTipsEnabledProvider), isTrue);
      },
    );
  });
}
