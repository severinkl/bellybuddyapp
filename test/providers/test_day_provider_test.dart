import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/fodmap_flags.dart';
import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/providers/patterns_access_provider.dart';
import 'package:belly_buddy/providers/test_day_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/ingredient_service.dart';
import 'package:belly_buddy/services/insights/test_day.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

const _fructans = TestSubject('group', 'fructans', 'Fruktane');

/// Day 3 of a test that started on 25 Nov 2026.
ToleranceTestView _test(TestSubject s) => ToleranceTestView(
  id: 't1',
  subject: s,
  origin: 'picked',
  status: 'active',
  phase: TestPhase.leaveOut,
  startsOn: DateTime(2026, 11, 25),
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: 3,
  days: const [],
);

PatternStats _stats(ToleranceTestView? test) => PatternStats(
  windowDays: 90,
  ratedDays: 10,
  hardDays: 3,
  ready: true,
  ingredients: const [],
  calm: const [],
  test: test,
);

class _Stats extends PatternStatsNotifier {
  _Stats(this._stats);
  final PatternStats? _stats;

  @override
  Future<PatternStats?> build() async => _stats;
}

class _Entries extends EntriesNotifier {
  _Entries(this._state);
  final EntriesState _state;

  @override
  EntriesState build() => _state;
}

void main() {
  late MockIngredientService ingredients;
  late FakeEntryRepository entries;

  setUp(() {
    ingredients = MockIngredientService();
    when(
      () => ingredients.fetchFodmapFlags(any(), userId: any(named: 'userId')),
    ).thenAnswer(
      (_) async => {
        'Zwiebel': const FodmapFlags(fructans: true),
        'Reis': const FodmapFlags(),
      },
    );
    entries = FakeEntryRepository()
      ..seedResult(
        EntryQueryResult(
          meals: [
            MealEntry(
              id: 'm1',
              trackedAt: DateTime(2026, 11, 20, 12),
              title: 'Essen',
              ingredients: const ['Zwiebel', 'Reis'],
            ),
          ],
          toiletEntries: const [],
          gutFeelings: const [],
          drinks: const [],
        ),
      );
  });

  ProviderContainer make({
    ToleranceTestView? test,
    bool plusLocked = false,
    DateTime? now,
    EntriesState? today,
  }) => createContainer(
    overrides: [
      SwitchableUserId(testUserId).override,
      patternsLockedProvider.overrideWithValue(plusLocked),
      patternStatsProvider.overrideWith(() => _Stats(_stats(test))),
      buddyClockProvider.overrideWithValue(
        () => now ?? DateTime(2026, 11, 27, 12),
      ),
      ingredientServiceProvider.overrideWithValue(ingredients),
      entryRepositoryProvider.overrideWithValue(entries),
      entriesProvider.overrideWith(
        () => _Entries(today ?? EntriesState(day: DateTime(2026, 11, 27))),
      ),
    ],
  );

  Future<TestDay?> read(ProviderContainer c) async {
    c.listen(testDayProvider, (_, _) {});
    await c.read(patternStatsProvider.future);
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    return c.read(testDayProvider);
  }

  test('a group test: the user\'s own foods with the group, by the '
      'catalogue', () async {
    final day = await read(make(test: _test(_fructans)));
    expect(day!.avoidChips, ['Zwiebel']);
  });

  test('none while Plus is locked or without a test', () async {
    expect(await read(make(test: _test(_fructans), plusLocked: true)), isNull);
    expect(await read(make()), isNull);
  });

  test('the nudge: after 18:00 without a Bauchgefühl today; not while '
      'today\'s entries are unknown, nor with one', () async {
    final evening = DateTime(2026, 11, 27, 19);
    expect(
      (await read(make(test: _test(_fructans), now: evening)))!.eveningNudge,
      isTrue,
    );
    expect(
      (await read(
        make(test: _test(_fructans), now: evening, today: const EntriesState()),
      ))!.eveningNudge,
      isFalse,
    );
    // Today's load failed: unknown too, no nudge.
    expect(
      (await read(
        make(
          test: _test(_fructans),
          now: evening,
          today: EntriesState(
            day: DateTime(2026, 11, 27),
            error: Exception('offline'),
          ),
        ),
      ))!.eveningNudge,
      isFalse,
    );
    final withGut = EntriesState(
      day: DateTime(2026, 11, 27),
      gutFeelings: [
        GutFeelingEntry(
          id: 'g1',
          trackedAt: DateTime(2026, 11, 27, 8),
          bloating: 1,
          gas: 1,
          cramps: 1,
          fullness: 1,
        ),
      ],
    );
    expect(
      (await read(
        make(test: _test(_fructans), now: evening, today: withGut),
      ))!.eveningNudge,
      isFalse,
    );
  });
}
