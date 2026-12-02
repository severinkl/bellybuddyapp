import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/share_preview_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/entry_query_service.dart';

import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

void main() {
  late MockEntryRepository repo;

  setUpAll(() => registerFallbackValue(DateTime(2026)));
  setUp(() => repo = MockEntryRepository());

  createPreviewContainer({String? userId = testUserId}) => createContainer(
    overrides: [
      entryRepositoryProvider.overrideWithValue(repo),
      currentUserIdProvider.overrideWithValue(userId),
      buddyClockProvider.overrideWithValue(() => DateTime(2026, 12, 2, 9)),
    ],
  );

  void latestIs(Future<LatestEntries> Function() answer) => when(
    () => repo.fetchLatestBefore(
      userId: any(named: 'userId'),
      before: any(named: 'before'),
      withToilet: any(named: 'withToilet'),
    ),
  ).thenAnswer((_) => answer());

  test(
    'the latest day with an entry, before tomorrow, toilet included',
    () async {
      latestIs(
        () async => LatestEntries(
          meal: DateTime(2026, 11, 30, 12),
          toilet: DateTime(2026, 12, 1, 7),
        ),
      );
      when(
        () => repo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      ).thenAnswer((_) async => testEntryQueryResult());

      final container = createPreviewContainer();
      final preview = await container.read(sharePreviewDayProvider.future);

      expect(preview!.day, DateTime(2026, 12, 1));
      expect(preview.entries, hasLength(4));
      verify(
        () => repo.fetchLatestBefore(
          userId: testUserId,
          before: DateTime(2026, 12, 3),
          withToilet: true,
        ),
      ).called(1);
      verify(
        () => repo.fetchForDate(
          userId: testUserId,
          date: DateTime(2026, 12, 1),
          ordered: any(named: 'ordered'),
        ),
      ).called(1);
    },
  );

  test('none without an entry or signed out', () async {
    latestIs(() async => const LatestEntries());
    expect(
      await createPreviewContainer().read(sharePreviewDayProvider.future),
      isNull,
    );
    expect(
      await createPreviewContainer(
        userId: null,
      ).read(sharePreviewDayProvider.future),
      isNull,
    );
  });

  test(
    'disposed while the latest entry loads: the day is not fetched',
    () async {
      final latest = Completer<LatestEntries>();
      latestIs(() => latest.future);
      final container = createPreviewContainer();
      final sub = container.listen(sharePreviewDayProvider, (_, _) {});
      await pumpEventQueue();
      sub.close();
      await pumpEventQueue();
      latest.complete(LatestEntries(meal: DateTime(2026, 12, 1, 8)));
      await pumpEventQueue();
      verifyNever(
        () => repo.fetchForDate(
          userId: any(named: 'userId'),
          date: any(named: 'date'),
          ordered: any(named: 'ordered'),
        ),
      );
    },
  );
}
