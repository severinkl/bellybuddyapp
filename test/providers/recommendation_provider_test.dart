// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/recommendation.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/recommendation_provider.dart';
import 'package:belly_buddy/repositories/recommendation_repository.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

/// A tip, so a set holding it can be new.
final _item = testRecommendationItem();

/// The tip sets held as [_value].
class _FixedTips extends RecommendationNotifier {
  _FixedTips(this._value);

  final AsyncValue<List<Recommendation>> _value;

  @override
  AsyncValue<List<Recommendation>> build() => _value;
}

void main() {
  late MockRecommendationRepository mockRepo;

  setUpAll(() {
    registerFallbackValue(RecommendationState.unrated);
  });

  setUp(() {
    mockRepo = MockRecommendationRepository();
  });

  ProviderContainer makeContainer({String? userId = testUserId}) =>
      createContainer(
        overrides: [
          recommendationRepositoryProvider.overrideWithValue(mockRepo),
          currentUserIdProvider.overrideWithValue(userId),
        ],
      );

  group('RecommendationNotifier.fetchRecommendations', () {
    test('loading → data with recommendations', () async {
      final recs = [testRecommendation()];
      when(() => mockRepo.fetchByUserId(any())).thenAnswer((_) async => recs);

      final container = makeContainer();
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();

      final state = container.read(recommendationProvider);
      expect(state, isA<AsyncData>());
      expect(state.value, hasLength(1));
    });

    test('null userId → empty list', () async {
      final container = makeContainer(userId: null);
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();

      final state = container.read(recommendationProvider);
      expect(state, isA<AsyncData>());
      expect(state.value, isEmpty);
      verifyNever(() => mockRepo.fetchByUserId(any()));
    });

    test('repo error → AsyncError state', () async {
      when(
        () => mockRepo.fetchByUserId(any()),
      ).thenThrow(Exception('fetch failed'));

      final container = makeContainer();
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();

      final state = container.read(recommendationProvider);
      expect(state, isA<AsyncError>());
    });
  });

  test('fetchRecommendations: calls while a load runs make exactly one more '
      'after it, and wait for it', () async {
    final loads = <Completer<List<Recommendation>>>[];
    when(() => mockRepo.fetchByUserId(any())).thenAnswer((_) {
      final load = Completer<List<Recommendation>>();
      loads.add(load);
      return load.future;
    });
    final notifier = makeContainer().read(recommendationProvider.notifier);

    var done = 0;
    for (var i = 0; i < 3; i++) {
      unawaited(notifier.fetchRecommendations().then((_) => done++));
    }
    expect(loads, hasLength(1));

    loads.single.complete([testRecommendation()]);
    await pumpEventQueue();
    expect(loads, hasLength(2));
    expect(done, 0);

    loads.last.complete([testRecommendation()]);
    await pumpEventQueue();
    expect(loads, hasLength(2));
    expect(done, 3);
  });

  group('RecommendationNotifier.markAllAsSeen', () {
    final lastWeek = DateTime.utc(2026, 11, 9, 8);

    test('markAllAsSeen stamps the loaded sets at once', () async {
      when(() => mockRepo.fetchByUserId(any())).thenAnswer(
        (_) async => [
          testRecommendation(id: 'new'),
          testRecommendation(id: 'old', seenAt: lastWeek),
        ],
      );
      final write = Completer<void>();
      when(
        () => mockRepo.markSeen(any(), any()),
      ).thenAnswer((_) => write.future);

      final container = makeContainer();
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();
      expect(container.read(unseenTipSetProvider)?.id, 'new');

      final marking = notifier.markAllAsSeen();
      // The server has not answered yet.
      expect(container.read(unseenTipSetProvider), isNull);
      final list = container.read(recommendationProvider).value!;
      expect(list.first.seenAt, isNotNull);
      // A set seen before keeps its stamp.
      expect(list.last.seenAt, lastWeek);

      write.complete();
      await marking;
      verify(() => mockRepo.markSeen(testUserId, ['new'])).called(1);
      expect(container.read(unseenTipSetProvider), isNull);
    });

    test('a fetch landing after markAllAsSeen keeps the sets seen', () async {
      final unseen = testRecommendation(id: 'new');
      final held = Completer<List<Recommendation>>();
      var fetches = 0;
      when(() => mockRepo.fetchByUserId(any())).thenAnswer(
        (_) => ++fetches == 1 ? Future.value([unseen]) : held.future,
      );
      when(() => mockRepo.markSeen(any(), any())).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();

      // A refresh (Entdecken, a push) starts before the Tipps are opened …
      final refresh = notifier.fetchRecommendations();
      await notifier.markAllAsSeen();
      // … and lands after, from a server that had not stamped the set yet.
      held.complete([unseen]);
      await refresh;

      expect(container.read(unseenTipSetProvider), isNull);
      expect(
        container.read(recommendationProvider).value!.single.seenAt,
        isNotNull,
      );
    });

    test('a set that arrives after the mark is new', () async {
      var sets = [testRecommendation(id: 'old')];
      when(() => mockRepo.fetchByUserId(any())).thenAnswer((_) async => sets);
      when(() => mockRepo.markSeen(any(), any())).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();
      await notifier.markAllAsSeen();

      sets = [testRecommendation(id: 'newer'), ...sets];
      await notifier.fetchRecommendations();

      expect(container.read(unseenTipSetProvider)?.id, 'newer');
    });

    test('after a failed reload the kept sets are stamped (the Tipps still '
        'show them)', () async {
      var fetches = 0;
      when(() => mockRepo.fetchByUserId(any())).thenAnswer(
        (_) => ++fetches == 1
            ? Future.value([testRecommendation(id: 'new')])
            : Future.error(Exception('offline')),
      );
      when(() => mockRepo.markSeen(any(), any())).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();
      await notifier.fetchRecommendations();
      await notifier.markAllAsSeen();

      verify(() => mockRepo.markSeen(testUserId, ['new'])).called(1);
      expect(container.read(unseenTipSetProvider), isNull);
    });

    test('only the loaded sets are marked: one that arrived after the '
        'fetch stays new', () async {
      final repo = FakeRecommendationRepository(
        sets: [testRecommendation(id: 'a')],
      );
      final container = createContainer(
        overrides: [
          recommendationRepositoryProvider.overrideWithValue(repo),
          currentUserIdProvider.overrideWithValue(testUserId),
        ],
      );
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();

      // The weekly job inserts set b before the Tipps mark what they show.
      repo.sets = [testRecommendation(id: 'b'), ...repo.sets];
      await notifier.markAllAsSeen();
      expect(repo.marked, [
        ['a'],
      ]);

      await notifier.fetchRecommendations();
      expect(container.read(unseenTipSetProvider)?.id, 'b');
    });

    test('nothing unseen: no write', () async {
      when(() => mockRepo.fetchByUserId(any())).thenAnswer(
        (_) async => [testRecommendation(id: 'old', seenAt: lastWeek)],
      );

      final container = makeContainer();
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();
      await notifier.markAllAsSeen();

      verifyNever(() => mockRepo.markSeen(any(), any()));
    });

    test('a failed mark rethrows and shows the sets new again, also after '
        'a fetch', () async {
      when(() => mockRepo.fetchByUserId(any())).thenAnswer(
        (_) async => [
          testRecommendation(id: 'new'),
          testRecommendation(id: 'old', seenAt: lastWeek),
        ],
      );
      when(
        () => mockRepo.markSeen(any(), any()),
      ).thenAnswer((_) => Future.error(Exception('offline')));

      final container = makeContainer();
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();

      await expectLater(notifier.markAllAsSeen(), throwsException);
      expect(container.read(unseenTipSetProvider)?.id, 'new');
      expect(
        container.read(recommendationProvider).value!.last.seenAt,
        lastWeek,
      );

      await notifier.fetchRecommendations();
      expect(container.read(unseenTipSetProvider)?.id, 'new');
    });

    test('a rebuild (sign-out) forgets the stamps', () async {
      when(
        () => mockRepo.fetchByUserId(any()),
      ).thenAnswer((_) async => [testRecommendation(id: 'new')]);
      when(() => mockRepo.markSeen(any(), any())).thenAnswer((_) async {});

      final container = makeContainer();
      final notifier = container.read(recommendationProvider.notifier);
      await notifier.fetchRecommendations();
      await notifier.markAllAsSeen();
      expect(container.read(unseenTipSetProvider), isNull);

      container.invalidate(recommendationProvider);
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();

      expect(container.read(unseenTipSetProvider)?.id, 'new');
    });
  });

  group('newestTipSetProvider', () {
    final newest = testRecommendation(id: 'newest', recommendations: [_item]);
    final empty = testRecommendation(id: 'empty', recommendations: const []);
    final older = testRecommendation(id: 'older', recommendations: [_item]);

    Recommendation? newestOf(AsyncValue<List<Recommendation>> tips) =>
        createContainer(
          overrides: [
            recommendationProvider.overrideWith(() => _FixedTips(tips)),
          ],
        ).read(newestTipSetProvider);

    test('none while loading, failed, or without a set with tips', () {
      for (final tips in <AsyncValue<List<Recommendation>>>[
        const AsyncLoading(),
        AsyncError(Exception('offline'), StackTrace.empty),
        const AsyncData([]),
        AsyncData([empty]),
      ]) {
        expect(newestOf(tips), isNull, reason: '$tips');
      }
    });

    test('the newest set with tips: one without tips is skipped', () {
      expect(newestOf(AsyncData([newest, older]))?.id, 'newest');
      expect(newestOf(AsyncData([empty, older]))?.id, 'older');
    });

    test('kept while a refresh runs or after it failed', () {
      for (final tips in [
        const AsyncLoading<List<Recommendation>>().copyWithPrevious(
          AsyncData([newest]),
        ),
        AsyncError<List<Recommendation>>(
          Exception('offline'),
          StackTrace.empty,
        ).copyWithPrevious(AsyncData([newest])),
      ]) {
        expect(newestOf(tips)?.id, 'newest', reason: '$tips');
      }
    });
  });

  group('tipSetsProvider', () {
    test(
      'the sets with tips, newest first; ones without are left out',
      () async {
        when(() => mockRepo.fetchByUserId(any())).thenAnswer(
          (_) async => [
            testRecommendation(id: 'bc', recommendations: const []),
            testRecommendation(id: 'a'),
            testRecommendation(id: 'b'),
          ],
        );
        final container = makeContainer();
        await container
            .read(recommendationProvider.notifier)
            .fetchRecommendations();

        expect(container.read(tipSetsProvider).value?.map((s) => s.id), [
          'a',
          'b',
        ]);
      },
    );
  });

  group('unseenTipSetProvider', () {
    Future<ProviderContainer> loaded(List<Recommendation> sets) async {
      when(() => mockRepo.fetchByUserId(any())).thenAnswer((_) async => sets);
      final container = makeContainer();
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();
      return container;
    }

    final seen = DateTime.utc(2026, 11, 10);

    test('the newest set while it is unseen', () async {
      final container = await loaded([
        testRecommendation(id: 'new'),
        testRecommendation(id: 'old', seenAt: seen),
      ]);

      expect(container.read(unseenTipSetProvider)?.id, 'new');
    });

    test('null once the newest set is seen', () async {
      final container = await loaded([testRecommendation(seenAt: seen)]);

      expect(container.read(unseenTipSetProvider), isNull);
    });

    test('null for an older unseen set behind a seen newest one', () async {
      final container = await loaded([
        testRecommendation(id: 'new', seenAt: seen),
        testRecommendation(id: 'old'),
      ]);

      expect(container.read(unseenTipSetProvider), isNull);
    });

    test('a set without tips is never new', () async {
      // E.g. core's fallback, saved after the first tip's timeout.
      final container = await loaded([
        testRecommendation(id: 'empty', recommendations: []),
      ]);

      expect(container.read(unseenTipSetProvider), isNull);
    });

    test('an empty newer set doesn\'t hide an older unseen one with tips: '
        'empty sets are skipped, then the newest counts', () async {
      final container = await loaded([
        testRecommendation(id: 'empty', recommendations: []),
        testRecommendation(id: 'old', recommendations: [_item]),
      ]);

      expect(container.read(unseenTipSetProvider)?.id, 'old');
    });

    test('an empty newer set: a seen one behind it stays seen', () async {
      final container = await loaded([
        testRecommendation(id: 'empty', recommendations: []),
        testRecommendation(id: 'new', recommendations: [_item], seenAt: seen),
        testRecommendation(id: 'old', recommendations: [_item]),
      ]);

      expect(container.read(unseenTipSetProvider), isNull);
    });

    test('null while loading', () {
      final container = makeContainer();

      expect(container.read(recommendationProvider).isLoading, isTrue);
      expect(container.read(unseenTipSetProvider), isNull);
    });

    test('null when empty or failed', () async {
      expect((await loaded([])).read(unseenTipSetProvider), isNull);

      when(() => mockRepo.fetchByUserId(any())).thenThrow(Exception('offline'));
      final failed = makeContainer();
      await failed.read(recommendationProvider.notifier).fetchRecommendations();
      expect(failed.read(recommendationProvider).hasError, isTrue);
      expect(failed.read(unseenTipSetProvider), isNull);
    });

    test('a failed refresh (offline resume) keeps the answer', () async {
      final sets = [testRecommendation(id: 'new')];
      final container = await loaded(sets);
      expect(container.read(unseenTipSetProvider)?.id, 'new');

      when(() => mockRepo.fetchByUserId(any())).thenThrow(Exception('offline'));
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();

      // Still the loaded data, not an error: the open Tipps keep their set.
      final state = container.read(recommendationProvider);
      expect(state, isA<AsyncData<List<Recommendation>>>());
      expect(state.value, sets);
      expect(container.read(unseenTipSetProvider)?.id, 'new');
    });
  });

  group('RecommendationNotifier.setRecommendationState', () {
    final rec1 = testRecommendation(id: 'rec-1');
    final rec2 = testRecommendation(id: 'rec-2');
    final rec3 = testRecommendation(id: 'rec-3');

    Future<ProviderContainer> seeded(List<Recommendation> recs) async {
      when(() => mockRepo.fetchByUserId(any())).thenAnswer((_) async => recs);
      final container = makeContainer();
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();
      return container;
    }

    test('liked → replaces the recommendation with state=liked', () async {
      final container = await seeded([rec1, rec2, rec3]);
      when(
        () => mockRepo.updateFeedback(
          id: any(named: 'id'),
          state: any(named: 'state'),
          dislikeComment: any(named: 'dislikeComment'),
        ),
      ).thenAnswer((_) async {});

      await container
          .read(recommendationProvider.notifier)
          .setRecommendationState(
            id: 'rec-1',
            state: RecommendationState.liked,
          );

      verify(
        () => mockRepo.updateFeedback(
          id: 'rec-1',
          state: RecommendationState.liked,
          dislikeComment: null,
        ),
      ).called(1);

      final list = container.read(recommendationProvider).value!;
      expect(list, hasLength(3));
      expect(
        list.firstWhere((r) => r.id == 'rec-1').state,
        RecommendationState.liked,
      );
      expect(
        list.firstWhere((r) => r.id == 'rec-2').state,
        RecommendationState.unrated,
      );
    });

    test('disliked + comment → repo receives both', () async {
      final container = await seeded([rec1, rec2]);
      when(
        () => mockRepo.updateFeedback(
          id: any(named: 'id'),
          state: any(named: 'state'),
          dislikeComment: any(named: 'dislikeComment'),
        ),
      ).thenAnswer((_) async {});

      await container
          .read(recommendationProvider.notifier)
          .setRecommendationState(
            id: 'rec-1',
            state: RecommendationState.disliked,
            comment: 'Text',
          );

      verify(
        () => mockRepo.updateFeedback(
          id: 'rec-1',
          state: RecommendationState.disliked,
          dislikeComment: 'Text',
        ),
      ).called(1);

      final updated = container
          .read(recommendationProvider)
          .value!
          .firstWhere((r) => r.id == 'rec-1');
      expect(updated.state, RecommendationState.disliked);
      expect(updated.dislikeComment, 'Text');
    });

    test('hidden → removes the recommendation from the list', () async {
      final container = await seeded([rec1, rec2, rec3]);
      when(
        () => mockRepo.updateFeedback(
          id: any(named: 'id'),
          state: any(named: 'state'),
          dislikeComment: any(named: 'dislikeComment'),
        ),
      ).thenAnswer((_) async {});

      await container
          .read(recommendationProvider.notifier)
          .setRecommendationState(
            id: 'rec-1',
            state: RecommendationState.hidden,
          );

      final list = container.read(recommendationProvider).value!;
      expect(list, hasLength(2));
      expect(list.any((r) => r.id == 'rec-1'), isFalse);
    });

    test(
      'on repo error, the list is reverted and the exception rethrows',
      () async {
        final container = await seeded([rec1, rec2, rec3]);
        final seedSnapshot = container.read(recommendationProvider).value!;
        when(
          () => mockRepo.updateFeedback(
            id: any(named: 'id'),
            state: any(named: 'state'),
            dislikeComment: any(named: 'dislikeComment'),
          ),
        ).thenThrow(Exception('boom'));

        await expectLater(
          container
              .read(recommendationProvider.notifier)
              .setRecommendationState(
                id: 'rec-1',
                state: RecommendationState.liked,
              ),
          throwsA(isA<Exception>()),
        );

        final list = container.read(recommendationProvider).value!;
        expect(list, hasLength(seedSnapshot.length));
        for (var i = 0; i < seedSnapshot.length; i++) {
          expect(list[i].id, seedSnapshot[i].id);
          expect(list[i].state, seedSnapshot[i].state);
        }
      },
    );
  });

  group('RecommendationNotifier.setDislikeComment', () {
    test(
      'updates only the comment locally and calls repo with current state',
      () async {
        final seeded = testRecommendation(
          id: 'rec-1',
        ).copyWith(state: RecommendationState.disliked);
        when(
          () => mockRepo.fetchByUserId(any()),
        ).thenAnswer((_) async => [seeded]);
        when(
          () => mockRepo.updateFeedback(
            id: any(named: 'id'),
            state: any(named: 'state'),
            dislikeComment: any(named: 'dislikeComment'),
          ),
        ).thenAnswer((_) async {});

        final container = makeContainer();
        await container
            .read(recommendationProvider.notifier)
            .fetchRecommendations();

        await container
            .read(recommendationProvider.notifier)
            .setDislikeComment(id: 'rec-1', comment: 'hallo');

        verify(
          () => mockRepo.updateFeedback(
            id: 'rec-1',
            state: RecommendationState.disliked,
            dislikeComment: 'hallo',
          ),
        ).called(1);

        final updated = container
            .read(recommendationProvider)
            .value!
            .firstWhere((r) => r.id == 'rec-1');
        expect(updated.state, RecommendationState.disliked);
        expect(updated.dislikeComment, 'hallo');
      },
    );

    test('no-ops when comment is unchanged (no repo call)', () async {
      final seeded = testRecommendation(
        id: 'rec-1',
      ).copyWith(state: RecommendationState.disliked, dislikeComment: 'hallo');
      when(
        () => mockRepo.fetchByUserId(any()),
      ).thenAnswer((_) async => [seeded]);
      when(
        () => mockRepo.updateFeedback(
          id: any(named: 'id'),
          state: any(named: 'state'),
          dislikeComment: any(named: 'dislikeComment'),
        ),
      ).thenAnswer((_) async {});

      final container = makeContainer();
      await container
          .read(recommendationProvider.notifier)
          .fetchRecommendations();

      await container
          .read(recommendationProvider.notifier)
          .setDislikeComment(id: 'rec-1', comment: 'hallo');

      verifyNever(
        () => mockRepo.updateFeedback(
          id: any(named: 'id'),
          state: any(named: 'state'),
          dislikeComment: any(named: 'dislikeComment'),
        ),
      );
    });
  });
}
