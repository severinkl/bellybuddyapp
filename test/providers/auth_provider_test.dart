import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/models/data_share.dart';
import 'package:belly_buddy/repositories/auth_repository.dart';
import 'package:belly_buddy/services/share_secrets_store.dart';

import 'package:belly_buddy/repositories/notification_repository.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/services/outbox/meal_draft.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';

import '../helpers/fakes.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

/// A token removal that never answers (a dead network).
class _HangingTokenClear extends FakeNotificationRepository {
  @override
  Future<void> clearToken() {
    tokenClears++;
    return Completer<void>().future;
  }
}

/// A token removal that runs [onClear] first (to see what is already gone).
class _SpyTokenClear extends FakeNotificationRepository {
  _SpyTokenClear(this.onClear);

  final Future<void> Function() onClear;

  @override
  Future<void> clearToken() async {
    await onClear();
    tokenClears++;
  }
}

void main() {
  late MockAuthRepository mockRepo;

  setUp(() {
    mockRepo = MockAuthRepository();
  });

  ProviderContainer makeContainer() => createContainer(
    overrides: [authRepositoryProvider.overrideWithValue(mockRepo)],
  );

  group('AuthNotifier.signInWithEmail', () {
    test('success → state becomes AsyncData', () async {
      when(
        () => mockRepo.signInWithEmail(any(), any()),
      ).thenAnswer((_) async => AuthResponse());

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.signInWithEmail('test@test.com', 'pass');

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncData<void>>());
    });

    test('error → state becomes AsyncError and rethrows', () async {
      when(
        () => mockRepo.signInWithEmail(any(), any()),
      ).thenThrow(Exception('login failed'));

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await expectLater(
        () => notifier.signInWithEmail('test@test.com', 'wrong'),
        throwsA(isA<Exception>()),
      );

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncError<void>>());
    });
  });

  group('AuthNotifier.signUpWithEmail', () {
    test('success → state becomes AsyncData', () async {
      when(
        () => mockRepo.signUpWithEmail(any(), any()),
      ).thenAnswer((_) async => AuthResponse());

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.signUpWithEmail('new@test.com', 'secret');

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncData<void>>());
    });
  });

  group('AuthNotifier.signInWithGoogle', () {
    test('success → state becomes AsyncData', () async {
      when(
        () => mockRepo.signInWithGoogle(),
      ).thenAnswer((_) async => AuthResponse());

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.signInWithGoogle();

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncData<void>>());
    });
  });

  group('AuthNotifier.signInWithApple', () {
    test('success → state becomes AsyncData', () async {
      when(
        () => mockRepo.signInWithApple(),
      ).thenAnswer((_) async => AuthResponse());

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.signInWithApple();

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncData<void>>());
    });
  });

  group('AuthNotifier.signOut', () {
    test('success → state becomes AsyncData', () async {
      when(() => mockRepo.signOut()).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.signOut();

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncData<void>>());
    });

    test("removes this device's push token while still signed in", () async {
      final notifications = FakeNotificationRepository();
      int? clearsAtSignOut;
      when(() => mockRepo.signOut()).thenAnswer((_) async {
        clearsAtSignOut = notifications.tokenClears;
      });
      final container = createContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockRepo),
          notificationRepositoryProvider.overrideWithValue(notifications),
        ],
      );

      await container.read(authNotifierProvider.notifier).signOut();

      expect(clearsAtSignOut, 1);
    });

    testWidgets('a token removal that hangs holds the sign-out back '
        '${AuthNotifier.tokenClearTimeout.inSeconds} s at most', (
      tester,
    ) async {
      final notifications = _HangingTokenClear();
      when(() => mockRepo.signOut()).thenAnswer((_) async {});
      final container = createContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockRepo),
          notificationRepositoryProvider.overrideWithValue(notifications),
        ],
      );

      var done = false;
      unawaited(
        container
            .read(authNotifierProvider.notifier)
            .signOut()
            .then((_) => done = true),
      );
      await tester.pump(
        AuthNotifier.tokenClearTimeout - const Duration(milliseconds: 1),
      );
      expect(done, isFalse);
      verifyNever(() => mockRepo.signOut());

      await tester.pump(const Duration(milliseconds: 1));
      expect(done, isTrue);
      verify(() => mockRepo.signOut()).called(1);
      expect(notifications.tokenClears, 1);
    });

    test('error → state becomes AsyncError and rethrows', () async {
      when(() => mockRepo.signOut()).thenThrow(Exception('network error'));

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await expectLater(() => notifier.signOut(), throwsA(isA<Exception>()));

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncError<void>>());
    });
  });

  group('AuthNotifier.resetPassword', () {
    test('delegates to repo without changing state', () async {
      when(() => mockRepo.resetPassword(any())).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.resetPassword('test@test.com');

      verify(() => mockRepo.resetPassword('test@test.com')).called(1);
      // State should remain unchanged (no loading/data transition)
      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncData<void>>());
    });
  });

  group('AuthNotifier.updatePassword', () {
    test('delegates to repo', () async {
      final userJson = {
        'id': 'user-1',
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
        'is_anonymous': false,
      };
      when(
        () => mockRepo.updatePassword(any()),
      ).thenAnswer((_) async => UserResponse.fromJson(userJson));

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.updatePassword('newpass123');

      verify(() => mockRepo.updatePassword('newpass123')).called(1);
    });
  });

  group('AuthNotifier.deleteAccount', () {
    test('success → state becomes AsyncData', () async {
      when(() => mockRepo.deleteAccount()).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      await notifier.deleteAccount();

      final state = container.read(authNotifierProvider);
      expect(state, isA<AsyncData<void>>());
    });
  });

  group('AuthNotifier.detectAuthMethod', () {
    test('returns value from repo', () {
      when(() => mockRepo.detectAuthMethod()).thenReturn('google');

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      final result = notifier.detectAuthMethod();

      expect(result, equals('google'));
      verify(() => mockRepo.detectAuthMethod()).called(1);
    });

    test('returns null when repo returns null', () {
      when(() => mockRepo.detectAuthMethod()).thenReturn(null);

      final container = makeContainer();
      final notifier = container.read(authNotifierProvider.notifier);

      final result = notifier.detectAuthMethod();

      expect(result, isNull);
    });
  });

  group('share secrets', () {
    const secret = ShareSecret(link: 'l', code: '123456');

    Future<ProviderContainer> containerWithSecret([
      ShareSecretsStore? override,
    ]) async {
      SharedPreferences.setMockInitialValues({});
      final store = ShareSecretsStore(userId: () => 'u1');
      await store.save('s1', secret);
      return createContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue('u1'),
          shareSecretsStoreProvider.overrideWithValue(override ?? store),
        ],
      );
    }

    Future<bool> kept(ProviderContainer c) async =>
        await ShareSecretsStore(userId: () => 'u1').read('s1') != null;

    test('are cleared after a successful sign-out', () async {
      when(() => mockRepo.signOut()).thenAnswer((_) async {});
      final container = await containerWithSecret();
      await container.read(authNotifierProvider.notifier).signOut();
      expect(await kept(container), isFalse);
    });

    test('are cleared after a successful account deletion', () async {
      when(() => mockRepo.deleteAccount()).thenAnswer((_) async {});
      final container = await containerWithSecret();
      await container.read(authNotifierProvider.notifier).deleteAccount();
      expect(await kept(container), isFalse);
    });

    // Still signed in on this device after a failure.
    const signedIn = User(
      id: 'u1',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    );

    test('survive a failed sign-out', () async {
      when(() => mockRepo.currentUser).thenReturn(signedIn);
      when(() => mockRepo.signOut()).thenThrow(Exception('offline'));
      final container = await containerWithSecret();
      await expectLater(
        container.read(authNotifierProvider.notifier).signOut(),
        throwsA(isA<Exception>()),
      );
      expect(await kept(container), isTrue);
    });

    test('survive a failed account deletion', () async {
      when(() => mockRepo.currentUser).thenReturn(signedIn);
      when(() => mockRepo.deleteAccount()).thenThrow(Exception('offline'));
      final container = await containerWithSecret();
      await expectLater(
        container.read(authNotifierProvider.notifier).deleteAccount(),
        throwsA(isA<Exception>()),
      );
      expect(await kept(container), isTrue);
    });

    test('are cleared when the sign-out signed out locally but the server '
        'call failed', () async {
      // gotrue drops the local session first, then calls the server.
      when(() => mockRepo.currentUser).thenReturn(null);
      when(() => mockRepo.signOut()).thenThrow(Exception('offline'));
      final container = await containerWithSecret();
      await expectLater(
        container.read(authNotifierProvider.notifier).signOut(),
        throwsA(isA<Exception>()),
      );
      expect(await kept(container), isFalse);
    });

    test(
      'are cleared when the account deletion failed after signing out',
      () async {
        when(() => mockRepo.currentUser).thenReturn(null);
        when(() => mockRepo.deleteAccount()).thenThrow(Exception('offline'));
        final container = await containerWithSecret();
        await expectLater(
          container.read(authNotifierProvider.notifier).deleteAccount(),
          throwsA(isA<Exception>()),
        );
        expect(await kept(container), isFalse);
      },
    );

    test('a failing clear does not fail a successful sign-out', () async {
      when(() => mockRepo.signOut()).thenAnswer((_) async {});
      final container = await containerWithSecret(_FailingStore());
      await container.read(authNotifierProvider.notifier).signOut();
      expect(container.read(authNotifierProvider), isA<AsyncData<void>>());
    });
  });

  group('signedOutByServerProvider', () {
    late FakeAuthRepository auth;
    late ProviderContainer c;

    setUp(() {
      auth = FakeAuthRepository();
      c = createContainer(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
      );
      c.listen(signedOutByServerProvider, (_, _) {});
    });
    tearDown(() => auth.dispose());

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('false while signed in', () async {
      await settle();
      expect(c.read(signedOutByServerProvider), isFalse);
    });

    test('the server ending the session: true', () async {
      auth.simulateServerSignOut();
      await settle();
      expect(c.read(signedOutByServerProvider), isTrue);
    });

    test('a deliberate „Abmelden": false', () async {
      await c.read(authNotifierProvider.notifier).signOut();
      await settle();
      expect(c.read(signedOutByServerProvider), isFalse);
    });

    test('after a deliberate sign-out and a new sign-in, the server ending '
        'the session again: true', () async {
      await c.read(authNotifierProvider.notifier).signOut();
      await settle();
      await c.read(authNotifierProvider.notifier).signInWithEmail('a@b.c', 'x');
      await settle();
      auth.simulateServerSignOut();
      await settle();
      expect(c.read(signedOutByServerProvider), isTrue);
    });

    test('signing in again or dismissing resets it', () async {
      auth.simulateServerSignOut();
      await settle();
      c.read(signedOutByServerProvider.notifier).dismiss();
      expect(c.read(signedOutByServerProvider), isFalse);

      await c.read(authNotifierProvider.notifier).signInWithEmail('a@b.c', 'x');
      await settle();
      auth.simulateServerSignOut();
      await settle();
      expect(c.read(signedOutByServerProvider), isTrue);
      await c.read(authNotifierProvider.notifier).signInWithEmail('a@b.c', 'x');
      await settle();
      expect(c.read(signedOutByServerProvider), isFalse);
    });
  });

  group('the outbox and the meal draft on the device', () {
    late Directory root;

    setUp(() => root = Directory.systemTemp.createTempSync('auth_outbox'));
    tearDown(() => root.deleteSync(recursive: true));

    Future<ProviderContainer> seeded({
      List<Override> overrides = const [],
    }) async {
      SharedPreferences.setMockInitialValues({});
      await Outbox(root, 'u1').add(
        OutboxItem(
          id: 't1',
          type: DiaryEntryType.toilet,
          op: OutboxOp.upsert,
          row: const {},
          queuedAt: DateTime.now().toUtc(),
        ),
      );
      await MealDraftStore(root, 'u1').save(MealTrackerState(title: 'Mittag'));
      await Outbox(root, 'u2').add(
        OutboxItem(
          id: 't2',
          type: DiaryEntryType.toilet,
          op: OutboxOp.upsert,
          row: const {},
          queuedAt: DateTime.now().toUtc(),
        ),
      );
      return createContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue('u1'),
          outboxRootProvider.overrideWith((ref) async => root),
          ...overrides,
        ],
      );
    }

    test('go with a deleted account; other users\' stay', () async {
      when(() => mockRepo.deleteAccount()).thenAnswer((_) async {});
      final c = await seeded();
      await c.read(authNotifierProvider.notifier).deleteAccount();
      expect(await Outbox(root, 'u1').items(), isEmpty);
      expect(await MealDraftStore(root, 'u1').load(), isNull);
      expect(Directory('${root.path}/u1').existsSync(), isFalse);
      expect((await Outbox(root, 'u2').items()).single.id, 't2');
    });

    test('stay after a deliberate sign-out', () async {
      when(() => mockRepo.signOut()).thenAnswer((_) async {});
      final c = await seeded();
      await c.read(authNotifierProvider.notifier).signOut();
      expect((await Outbox(root, 'u1').items()).single.id, 't1');
      expect((await MealDraftStore(root, 'u1').load())!.title, 'Mittag');
    });

    test('„Abmelden" choosing discard: the outbox goes, then the push '
        'token, then the sign-out', () async {
      List<OutboxItem>? outboxAtTokenClear;
      final notifications = _SpyTokenClear(() async {
        outboxAtTokenClear = await Outbox(root, 'u1').items();
      });
      int? clearsAtSignOut;
      List<OutboxItem>? outboxAtSignOut;
      when(() => mockRepo.signOut()).thenAnswer((_) async {
        clearsAtSignOut = notifications.tokenClears;
        outboxAtSignOut = await Outbox(root, 'u1').items();
      });
      final c = await seeded(
        overrides: [
          notificationRepositoryProvider.overrideWithValue(notifications),
        ],
      );

      await c.read(authNotifierProvider.notifier).signOut(discardUnsent: true);

      expect(outboxAtTokenClear, isEmpty);
      expect(clearsAtSignOut, 1);
      expect(outboxAtSignOut, isEmpty);
      expect(await MealDraftStore(root, 'u1').load(), isNull);
      expect((await Outbox(root, 'u2').items()).single.id, 't2');
    });

    test('stay after a failed deletion, still signed in', () async {
      when(() => mockRepo.currentUser).thenReturn(
        const User(
          id: 'u1',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
      );
      when(() => mockRepo.deleteAccount()).thenThrow(Exception('offline'));
      final c = await seeded();
      await expectLater(
        c.read(authNotifierProvider.notifier).deleteAccount(),
        throwsA(isA<Exception>()),
      );
      expect((await Outbox(root, 'u1').items()).single.id, 't1');
    });

    test('go when the deletion signed out and then failed', () async {
      // The account was deleted; a later step (sign-out) failed.
      when(() => mockRepo.currentUser).thenReturn(null);
      when(() => mockRepo.deleteAccount()).thenThrow(Exception('offline'));
      final c = await seeded();
      await expectLater(
        c.read(authNotifierProvider.notifier).deleteAccount(),
        throwsA(isA<Exception>()),
      );
      expect(await Outbox(root, 'u1').items(), isEmpty);
      expect(await MealDraftStore(root, 'u1').load(), isNull);
      expect((await Outbox(root, 'u2').items()).single.id, 't2');
    });
  });
}

class _FailingStore extends ShareSecretsStore {
  _FailingStore() : super(userId: () => 'u1');

  @override
  Future<void> clearFor(String userId) async => throw Exception('disk');
}
