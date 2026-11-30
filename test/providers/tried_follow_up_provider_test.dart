// ignore_for_file: invalid_use_of_internal_member
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/alternative_choice.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/providers/alternative_choices_provider.dart';
import 'package:belly_buddy/providers/buddy_offers_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/tried_follow_up_provider.dart';
import 'package:belly_buddy/services/alternatives/alternative_ranking.dart';
import 'package:belly_buddy/services/ingredient_service.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/mocks.dart';
import '../helpers/purchases_fakes.dart';
import '../helpers/riverpod_helpers.dart';

/// Today: Sunday 6 Dec 2026, afternoon.
final _now = DateTime(2026, 12, 6, 15);

/// [chosenAt]: „Probiere ich" given later than the row was created (a
/// changed verdict); [createdAt] when omitted.
AlternativeChoice _choice(
  String id, {
  required DateTime createdAt,
  DateTime? chosenAt,
  AlternativeChoiceKind kind = AlternativeChoiceKind.tryIt,
  String replacement = 'Kiwi',
  String ingredient = 'Banane',
}) => AlternativeChoice(
  id: id,
  ingredientId: 'i-$ingredient',
  ingredientName: ingredient,
  replacementId: 'r-$replacement',
  replacementName: replacement,
  kind: kind,
  createdAt: createdAt,
  chosenAt: chosenAt ?? createdAt,
);

/// Chosen [days] local days before today, at 10:00 local.
DateTime _daysAgo(int days) =>
    DateTime(_now.year, _now.month, _now.day - days, 10).toUtc();

class _FixedChoices extends AlternativeChoicesNotifier {
  _FixedChoices(this.choices);

  final List<AlternativeChoice> choices;

  @override
  Future<List<AlternativeChoice>> build() async => choices;
}

Map<String, dynamic> _meal(DateTime wallClock, List<String> ingredients) => {
  'id': 'm-${wallClock.toIso8601String()}',
  // Wall clock in the UTC slot, as stored.
  'tracked_at': '${wallClock.toIso8601String().split('.').first}+00:00',
  'ingredients': ingredients,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('triedFollowUpCandidates', () {
    test('„Probiere ich" at least 3 local days old, stored, oldest first', () {
      final list = triedFollowUpCandidates([
        _choice('two', createdAt: _daysAgo(2)),
        _choice('five', createdAt: _daysAgo(5), replacement: 'Lauch'),
        _choice('three', createdAt: _daysAgo(3), replacement: 'Reis'),
        _choice(
          'fits',
          createdAt: _daysAgo(9),
          kind: AlternativeChoiceKind.fits,
        ),
        _choice('local-0', createdAt: _daysAgo(4)),
      ], _now);
      expect([for (final c in list) c.id], ['five', 'three']);
    });

    test('a verdict changed to „Probiere ich" counts from then, not from '
        'the row\'s first verdict', () {
      final list = triedFollowUpCandidates([
        // First „Passt nicht" 40 days ago, „Probiere ich" 2 days ago: not
        // yet, and not stale.
        _choice('recent', createdAt: _daysAgo(40), chosenAt: _daysAgo(2)),
        // Changed 4 days ago: due, though the row is 40 days old.
        _choice(
          'due',
          createdAt: _daysAgo(40),
          chosenAt: _daysAgo(4),
          replacement: 'Lauch',
        ),
        _choice(
          'older',
          createdAt: _daysAgo(10),
          chosenAt: _daysAgo(6),
          replacement: 'Reis',
        ),
      ], _now);
      // Oldest verdict first.
      expect([for (final c in list) c.id], ['older', 'due']);
    });
  });

  group('firstEatenSince', () {
    final kiwi = _choice('k', createdAt: _daysAgo(3));

    test('a meal on a later day with the replacement counts', () {
      final meals = KeyedMeals([
        (trackedAt: DateTime(2026, 12, 4, 12), ingredients: ['Kiwi']),
      ]);
      expect(firstEatenSince([kiwi], meals), kiwi);
    });

    test(
      'one on the choice\'s own day does not (it may be the one before)',
      () {
        final meals = KeyedMeals([
          (trackedAt: DateTime(2026, 12, 3, 20), ingredients: ['Kiwi']),
        ]);
        expect(firstEatenSince([kiwi], meals), isNull);
      },
    );

    test('eaten after the row was created but before „Probiere ich": '
        'not since', () {
      final changed = _choice(
        'c',
        createdAt: _daysAgo(20),
        chosenAt: _daysAgo(3),
      );
      final meals = KeyedMeals([
        (trackedAt: DateTime(2026, 12, 1, 12), ingredients: ['Kiwi']),
      ]);
      expect(firstEatenSince([changed], meals), isNull);
    });

    test('not eaten since: none', () {
      final meals = KeyedMeals([
        (trackedAt: DateTime(2026, 12, 5, 12), ingredients: ['Banane']),
      ]);
      expect(firstEatenSince([kiwi], meals), isNull);
    });
  });

  group('triedFollowUpDueProvider', () {
    late MockIngredientService service;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      service = MockIngredientService();
      registerFallbackValue(DateTime(2000));
    });

    ProviderContainer container(
      List<AlternativeChoice> choices, {
      List<Override> plus = const [],
      List<MealEntry> today = const [],
    }) {
      final c = ProviderContainer.test(
        overrides: [
          ...(plus.isEmpty ? plusOpenOverrides : plus),
          currentUserIdProvider.overrideWithValue(testUserId),
          buddyClockProvider.overrideWithValue(() => _now),
          alternativeChoicesProvider.overrideWith(() => _FixedChoices(choices)),
          ingredientServiceProvider.overrideWithValue(service),
          buddyProvider.overrideWith(() => FakeBuddyNotifier(() => null)),
          entriesProviderSeededWith(today),
        ],
      );
      return c;
    }

    Future<AlternativeChoice?> due(ProviderContainer c) async {
      await c.read(alternativeChoicesProvider.future);
      return c.read(triedFollowUpDueProvider.future);
    }

    test('3 days after „Probiere ich", eaten since: due (meals read from the '
        'choice\'s day)', () async {
      final kiwi = _choice('k', createdAt: _daysAgo(3));
      DateTime? since;
      when(() => service.fetchMealsSince(any(), any())).thenAnswer((i) async {
        since = i.positionalArguments[1] as DateTime;
        return [
          _meal(DateTime(2026, 12, 5, 12), ['Kiwi']),
        ];
      });
      expect(await due(container([kiwi])), kiwi);
      expect(since, DateTime(2026, 12, 3));
    });

    test('a changed verdict: meals read from the day of „Probiere ich", '
        'not from the row\'s first verdict', () async {
      final kiwi = _choice('k', createdAt: _daysAgo(25), chosenAt: _daysAgo(3));
      DateTime? since;
      when(() => service.fetchMealsSince(any(), any())).thenAnswer((i) async {
        since = i.positionalArguments[1] as DateTime;
        return [
          _meal(DateTime(2026, 12, 5, 12), ['Kiwi']),
        ];
      });
      expect(await due(container([kiwi])), kiwi);
      expect(since, DateTime(2026, 12, 3));
    });

    test('not eaten since: not due', () async {
      when(() => service.fetchMealsSince(any(), any())).thenAnswer(
        (_) async => [
          _meal(DateTime(2026, 12, 5, 12), ['Reis']),
        ],
      );
      expect(
        await due(container([_choice('k', createdAt: _daysAgo(4))])),
        isNull,
      );
    });

    test('only 2 days old: not due, no meals read', () async {
      expect(
        await due(container([_choice('k', createdAt: _daysAgo(2))])),
        isNull,
      );
      verifyNever(() => service.fetchMealsSince(any(), any()));
    });

    test('asked about already (its flag): not due, no meals read', () async {
      final kiwi = _choice('k', createdAt: _daysAgo(5));
      SharedPreferences.setMockInitialValues({
        '${AppConstants.keyBuddyAnnouncedPrefix}${testUserId}_'
                'triedFollowUp_${triedFollowUpSuffix(kiwi)}':
            true,
      });
      expect(await due(container([kiwi])), isNull);
      verifyNever(() => service.fetchMealsSince(any(), any()));
    });

    test('eaten today, not on the server yet: due today', () async {
      final kiwi = _choice('k', createdAt: _daysAgo(3));
      when(
        () => service.fetchMealsSince(any(), any()),
      ).thenAnswer((_) async => const []);
      final c = container(
        [kiwi],
        today: [
          testMealEntry(
            id: 'today',
            trackedAt: DateTime(2026, 12, 6, 12),
            ingredients: ['Kiwi'],
          ),
        ],
      );
      expect(await due(c), kiwi);
    });

    test('the first pair asked about already: the next one comes', () async {
      final first = _choice('k', createdAt: _daysAgo(6));
      final second = _choice('l', createdAt: _daysAgo(4), replacement: 'Lauch');
      SharedPreferences.setMockInitialValues({
        '${AppConstants.keyBuddyAnnouncedPrefix}${testUserId}_'
                'triedFollowUp_${triedFollowUpSuffix(first)}':
            true,
      });
      when(() => service.fetchMealsSince(any(), any())).thenAnswer(
        (_) async => [
          _meal(DateTime(2026, 12, 5, 12), ['Kiwi', 'Lauch']),
        ],
      );
      expect(await due(container([first, second])), second);
    });

    test('older than 30 days: no longer asked, no meals read', () async {
      expect(
        await due(container([_choice('k', createdAt: _daysAgo(31))])),
        isNull,
      );
      verifyNever(() => service.fetchMealsSince(any(), any()));
    });

    test('Plus locked: never', () async {
      expect(
        await due(
          container([
            _choice('k', createdAt: _daysAgo(5)),
          ], plus: plusLockedOverrides),
        ),
        isNull,
      );
      verifyNever(() => service.fetchMealsSince(any(), any()));
    });

    test(
      'the meals can\'t be read: not due (asked on a later visit)',
      () async {
        when(
          () => service.fetchMealsSince(any(), any()),
        ).thenThrow(Exception('offline'));
        expect(
          await due(container([_choice('k', createdAt: _daysAgo(5))])),
          isNull,
        );
      },
    );
  });

  test('the suffix names the pair', () {
    expect(
      triedFollowUpSuffix(_choice('k', createdAt: _daysAgo(3))),
      'i-Banane_r-Kiwi',
    );
  });

  group('as the follow-up plays', () {
    final kiwi = _choice('k', createdAt: _daysAgo(4));

    Future<ProviderContainer> pending(
      List<AlternativeChoice> choices, {
      List<Override> plus = const [],
    }) async {
      final c = ProviderContainer.test(
        overrides: [
          ...(plus.isEmpty ? plusOpenOverrides : plus),
          currentUserIdProvider.overrideWithValue(testUserId),
          alternativeChoicesProvider.overrideWith(() => _FixedChoices(choices)),
          buddyProvider.overrideWith(
            () => FakeBuddyNotifier(
              () => buddyStatus(
                announcements: const [BuddyAnnouncement.triedFollowUp],
                announcementKeys: {
                  BuddyAnnouncement.triedFollowUp:
                      '${AppConstants.keyBuddyAnnouncedPrefix}${testUserId}_'
                      'triedFollowUp_${triedFollowUpSuffix(kiwi)}',
                },
              ),
            ),
          ),
        ],
      );
      await c.read(buddyProvider.future);
      await c.read(alternativeChoicesProvider.future);
      return c;
    }

    bool applies(ProviderContainer c) =>
        c.read(offerStillAppliesProvider(BuddyAnnouncement.triedFollowUp));

    test('still „Probiere ich": applies, and names its pair', () async {
      final c = await pending([kiwi]);
      expect(applies(c), isTrue);
      expect(c.read(pendingTriedFollowUpProvider), kiwi);
    });

    test('answered meanwhile (e.g. „Passt für mich" in Alternativen): '
        'withdrawn', () async {
      final c = await pending([
        _choice('k', createdAt: _daysAgo(4), kind: AlternativeChoiceKind.fits),
      ]);
      expect(applies(c), isFalse);
      expect(c.read(pendingTriedFollowUpProvider), isNull);
    });

    test('Plus locked: withdrawn', () async {
      final c = await pending([kiwi], plus: plusLockedOverrides);
      expect(applies(c), isFalse);
    });
  });
}
