import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_events_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/entry_log_effects.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart' show WriteResult;
import 'package:belly_buddy/providers/streak_celebration_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';

class _Insights extends InsightsNotifier {
  @override
  Future<Insights> build() async => lockedInsights();
}

void main() {
  final now = DateTime.now();
  final today = startOfDay(now);
  final yesterday = addDays(today, -1);
  late ProviderContainer container;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<EntryLogEffects> build({bool todayCounted = false}) async {
    container = ProviderContainer.test(
      overrides: [
        currentUserIdProvider.overrideWithValue(testUserId),
        buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
        entryRepositoryProvider.overrideWithValue(FakeEntryRepository()),
        insightsProvider.overrideWith(_Insights.new),
        buddyProvider.overrideWith(
          () => FakeBuddyNotifier(
            () => buddyStatus(
              streak: 4,
              todayCounted: todayCounted,
              weekDays: {yesterday, if (todayCounted) today},
            ),
          ),
        ),
        buddyClockProvider.overrideWithValue(() => now),
        careNowProvider.overrideWithValue(CareNow.at(const CareLog(), now)),
      ],
    );
    await container.read(insightsProvider.future);
    await container.read(buddyProvider.future);
    return container.read(entryLogEffectsProvider);
  }

  Future<WriteResult> sent() async => WriteResult.sent;

  test('log emits one Buddy event with the kind and times', () async {
    final effects = await build();
    final at = now.subtract(const Duration(minutes: 5));
    final logged = await effects.log(
      kind: EntryKind.drink,
      trackedAt: at,
      save: sent,
    );
    final event = container.read(buddyEventsProvider);
    expect(event, isNotNull);
    expect(event!.kind, EntryKind.drink);
    expect(event.sentiment, LogSentiment.good);
    expect(event.trackedAt, at);
    expect(event.at, now);
    expect(logged.event, same(event));
    expect(logged.result, WriteResult.sent);
  });

  test('the day\'s first entry offers a celebration, a second not', () async {
    var effects = await build();
    final first = await effects.log(
      kind: EntryKind.meal,
      trackedAt: now,
      save: sent,
    );
    expect(first.celebration, isNotNull);
    expect(first.celebration!.today, today);

    effects = await build(todayCounted: true);
    final second = await effects.log(
      kind: EntryKind.meal,
      trackedAt: now,
      save: sent,
    );
    expect(second.celebration, isNull);
  });

  test('a throwing save emits nothing and rethrows', () async {
    final effects = await build();
    await expectLater(
      effects.log(
        kind: EntryKind.meal,
        trackedAt: now,
        save: () async => throw StateError('offline'),
      ),
      throwsStateError,
    );
    expect(container.read(buddyEventsProvider), isNull);
  });

  test('a queued write still tells the Buddy and celebrates', () async {
    final effects = await build();
    final logged = await effects.log(
      kind: EntryKind.meal,
      trackedAt: now,
      save: () async => WriteResult.queued,
    );
    expect(logged.result, WriteResult.queued);
    expect(container.read(buddyEventsProvider), same(logged.event));
    expect(logged.celebration, isNotNull);
  });

  test('undo withdraws the event, revokes the celebration, deletes', () async {
    final effects = await build();
    final logged = (await effects.log(
      kind: EntryKind.meal,
      trackedAt: now,
      save: sent,
    ));
    await pumpEventQueue();
    expect(container.read(streakCelebrationProvider), logged.celebration);
    var deleted = false;
    await effects.undo(logged, delete: () async => deleted = true);
    final events = container.read(buddyEventsProvider.notifier);
    expect(events.isWithdrawn(logged.event), isTrue);
    expect(container.read(streakCelebrationProvider), isNull);
    expect(deleted, isTrue);
  });

  test('refusal: a time 10 minutes ahead, none for now', () async {
    final effects = await build();
    expect(effects.refusal(now.add(const Duration(minutes: 10))), isNotNull);
    expect(effects.refusal(now), isNull);
  });
}
