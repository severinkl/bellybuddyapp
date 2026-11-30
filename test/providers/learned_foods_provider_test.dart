import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/models/fodmap_flags.dart';
import 'package:belly_buddy/models/pattern_stats.dart';
import 'package:belly_buddy/models/tolerance_test.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/learned_record_provider.dart';
import 'package:belly_buddy/providers/pattern_stats_provider.dart';
import 'package:belly_buddy/services/daily_review/daily_review_rules.dart';
import 'package:belly_buddy/services/ingredient_service.dart';
import 'package:belly_buddy/services/learned/learned_foods.dart';
import 'package:belly_buddy/services/learned/learned_record.dart';
import 'package:belly_buddy/services/pattern_stats_service.dart';

import 'package:belly_buddy/models/ingredient_suggestion_group.dart';
import 'package:belly_buddy/models/ranked_replacement.dart';
import 'package:belly_buddy/models/replacement_ingredient.dart';

import '../helpers/app_lifecycle.dart';
import '../helpers/fixtures.dart';
import '../helpers/learned_fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/riverpod_helpers.dart';

ToleranceTestView _running(TestSubject s) => ToleranceTestView(
  id: 't1',
  subject: s,
  origin: 'picked',
  status: 'active',
  phase: TestPhase.leaveOut,
  startsOn: DateTime(2026, 12, 18),
  leaveOutDays: 5,
  reintroDays: 3,
  dayIndex: 3,
  days: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockIngredientService service;
  late AsyncValue<PatternStats?> statsState;
  late LearnedRecord record;

  setUp(() {
    service = MockIngredientService();
    when(
      () => service.fetchFodmapFlags(any(), userId: any(named: 'userId')),
    ).thenAnswer(
      (_) async => {
        'Zwiebel': const FodmapFlags(fructans: true),
        'Knoblauch': const FodmapFlags(fructans: true, fructose: true),
      },
    );
  });

  ProviderContainer make({Override? names}) => createContainer(
    overrides: [
      SwitchableUserId(testUserId).override,
      ingredientServiceProvider.overrideWithValue(service),
      names ?? learnedFoodNamesProvider.overrideWithValue('Knoblauch\nZwiebel'),
      learnedRecordProvider.overrideWithValue(record),
      patternStatsProvider.overrideWith(() => _Stats(() => statsState)),
      buddyClockProvider.overrideWithValue(() => learnedToday),
    ],
  );

  Future<LearnedFoods> read(ProviderContainer c) async {
    c.listen(learnedFoodsProvider, (_, _) {});
    await c.read(catalogGroupsProvider('Knoblauch\nZwiebel').future);
    try {
      await c.read(patternStatsProvider.future);
    } catch (_) {}
    await Future<void>.delayed(Duration.zero);
    return c.read(learnedFoodsProvider);
  }

  // No stats row for Zwiebel: only the catalogue knows its group.
  PatternStats stats({ToleranceTestView? test}) => PatternStats(
    windowDays: 90,
    ratedDays: 10,
    hardDays: 3,
    ready: true,
    test: test,
  );

  test('tolerated Fruktane, no stats row: Zwiebel quiet on Home and '
      'muted in „Fällt mir auf"', () async {
    record = buildLearnedRecord(
      tested: [learnedTest(learnedFructans, TestOutcome.better)],
      avoided: const [],
      intoleranceGroups: const {},
    );
    statsState = AsyncData(stats());
    final learned = await read(make());
    expect(learned.groupsOf('Zwiebel'), {'fructans'});
    expect(learned.quiet('Zwiebel'), isTrue);
    expect(learned.quiet('Knoblauch'), isFalse);
    final onion = learnedNoticed('Zwiebel');
    final garlic = learnedNoticed('Knoblauch');
    expect(
      learnedPick(learnedInsights(noticed: [onion, garlic]), learned),
      learnedPick(learnedInsights(noticed: [garlic]), learnedFoods()),
    );
    expect(quietBadge(onion, learned), 'getestet: kein Problem');
  });

  test('running Fruktane test, no stats row: Zwiebel never proposed', () async {
    record = LearnedRecord.empty;
    statsState = AsyncData(stats(test: _running(learnedFructans)));
    final learned = await read(make());
    final today = DateTime(2026, 12, 20, 12);
    IngredientSuggestionGroup group(String name) => IngredientSuggestionGroup(
      ingredientId: name,
      ingredientName: name,
      mealCount: 1,
      isNew: false,
      suggestionIds: const [],
      meals: [MealDetail(id: 'm', title: 'm', trackedAt: today)],
      replacements: RankedReplacement.inOrder([
        ReplacementIngredient(id: 'r$name', name: 'R$name'),
      ]),
    );
    final pick = pickAlternative(
      groups: [group('Zwiebel'), group('Reis')],
      dayMealIds: {'m'},
      chosen: const {},
      day: DateTime(2026, 12, 20),
      learned: learned,
    );
    expect(pick!.group.ingredientName, 'Reis');
  });

  test('stats locked: an avoided group still reaches Zwiebel', () async {
    record = buildLearnedRecord(
      tested: const [],
      avoided: [learnedAvoid(learnedFructans)],
      intoleranceGroups: const {},
    );
    statsState = const AsyncError<PatternStats?>(
      PatternStatsLockedException(),
      StackTrace.empty,
    );
    final learned = await read(make());
    expect(learned.avoided('Zwiebel'), isTrue);
    expect(learned.avoided('Reis'), isFalse);
  });

  test(
    'new names: the groups known so far stay while the new ones load',
    () async {
      record = LearnedRecord.empty;
      statsState = AsyncData(stats());
      final c = make(
        names: learnedFoodNamesProvider.overrideWith(
          (ref) => ref.watch(_namesProvider),
        ),
      );
      final learned = await read(c);
      expect(learned.groupsOf('Zwiebel'), {'fructans'});

      final gate = Completer<Map<String, FodmapFlags>>();
      when(
        () => service.fetchFodmapFlags(any(), userId: any(named: 'userId')),
      ).thenAnswer((_) => gate.future);
      c.read(_namesProvider.notifier).set('Knoblauch\nLauch\nZwiebel');
      await Future<void>.delayed(Duration.zero);
      expect(c.read(learnedFoodsProvider).groupsOf('Zwiebel'), {'fructans'});
      gate.complete({
        'Zwiebel': const FodmapFlags(fructans: true),
        'Lauch': const FodmapFlags(fructans: true),
      });
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(learnedFoodsProvider).groupsOf('Lauch'), {'fructans'});
    },
  );

  test('a failed catalogue read is tried again on the foreground', () async {
    when(
      () => service.fetchFodmapFlags(any(), userId: any(named: 'userId')),
    ).thenThrow(StateError('offline'));
    record = LearnedRecord.empty;
    statsState = AsyncData(stats());
    final c = make();
    c.listen(learnedFoodsProvider, (_, _) {});
    await expectLater(
      c.read(catalogGroupsProvider('Knoblauch\nZwiebel').future),
      throwsStateError,
    );
    when(
      () => service.fetchFodmapFlags(any(), userId: any(named: 'userId')),
    ).thenAnswer((_) async => {'Zwiebel': const FodmapFlags(fructans: true)});
    returnFromBackground();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(learnedFoodsProvider).groupsOf('Zwiebel'), {'fructans'});
  });

  test('a failed catalogue read leaves the groups empty', () async {
    when(
      () => service.fetchFodmapFlags(any(), userId: any(named: 'userId')),
    ).thenThrow(StateError('offline'));
    record = LearnedRecord.empty;
    statsState = AsyncData(stats());
    final c = make();
    c.listen(learnedFoodsProvider, (_, _) {});
    await expectLater(
      c.read(catalogGroupsProvider('Knoblauch\nZwiebel').future),
      throwsStateError,
    );
    expect(c.read(learnedFoodsProvider).groupsOf('Zwiebel'), isEmpty);
  });
}

class _Names extends Notifier<String> {
  @override
  String build() => 'Knoblauch\nZwiebel';

  void set(String v) => state = v;
}

final _namesProvider = NotifierProvider<_Names, String>(_Names.new);

class _Stats extends PatternStatsNotifier {
  _Stats(this._state);
  final AsyncValue<PatternStats?> Function() _state;

  @override
  Future<PatternStats?> build() async {
    final s = _state();
    if (s.hasError) throw s.error!;
    return s.value;
  }
}
