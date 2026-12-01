import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:belly_buddy/models/insights.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/care_log_provider.dart';
import 'package:belly_buddy/providers/insights_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart' show WriteResult;
import 'package:belly_buddy/providers/streak_celebration_provider.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/trackers/entry_logger.dart';
import 'package:belly_buddy/services/buddy/buddy_mood_logic.dart';
import 'package:belly_buddy/services/buddy/care_meters.dart';
import 'package:belly_buddy/services/buddy/care_now.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';

class _Insights extends InsightsNotifier {
  @override
  Future<Insights> build() async => lockedInsights();
}

/// A bare tracker that logs through [EntryLogger].
class _Host extends ConsumerStatefulWidget {
  const _Host({super.key});

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> with EntryLogger<_Host> {
  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  // The real clock: an entry ahead of it is refused.
  final now = DateTime.now();
  final today = startOfDay(now);
  final yesterday = addDays(today, -1);
  final hostKey = GlobalKey<_HostState>();
  late ProviderContainer container;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(WidgetTester tester, {bool todayCounted = false}) async {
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
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: _Host(key: hostKey)),
        ),
      ),
    );
  }

  Future<bool> log(
    WidgetTester tester, {
    DateTime? at,
    LogSentiment sentiment = LogSentiment.good,
    Future<WriteResult?> Function()? save,
  }) async {
    final logged = await hostKey.currentState!.logEntry(
      kind: EntryKind.meal,
      trackedAt: at ?? now,
      sentiment: sentiment,
      save: save ?? () async => WriteResult.sent,
    );
    await tester.pump();
    return logged;
  }

  testWidgets("today's first entry offers day 5", (tester) async {
    await pump(tester);
    expect(await log(tester), isTrue);
    final c = container.read(streakCelebrationProvider)!;
    expect(c.day, 5);
    expect(c.today, today);
    expect(c.weekBefore, {yesterday});
    expect(c.weekBefore, isNot(contains(today)));
    expect(c.calm, isFalse);
  });

  testWidgets('a later entry offers nothing', (tester) async {
    await pump(tester, todayCounted: true);
    await log(tester);
    expect(container.read(streakCelebrationProvider), isNull);
  });

  testWidgets('a back-dated entry for yesterday offers nothing', (
    tester,
  ) async {
    await pump(tester);
    await log(tester, at: now.subtract(const Duration(days: 1)));
    expect(container.read(streakCelebrationProvider), isNull);
  });

  testWidgets('a failed save offers nothing', (tester) async {
    await pump(tester);
    expect(
      await log(tester, save: () async => throw Exception('offline')),
      isFalse,
    );
    expect(container.read(streakCelebrationProvider), isNull);
  });

  testWidgets('a queued (offline) entry offers it', (tester) async {
    await pump(tester);
    await log(tester, save: () async => WriteResult.queued);
    expect(hostKey.currentState!.queued, isTrue);
    expect(container.read(streakCelebrationProvider)?.day, 5);
  });

  testWidgets('a bad Bauchgefühl offers it calm', (tester) async {
    await pump(tester);
    await hostKey.currentState!.logEntry(
      kind: EntryKind.gutFeeling,
      trackedAt: now,
      sentiment: LogSentiment.bad,
      save: () async => WriteResult.sent,
    );
    await tester.pump();
    expect(container.read(streakCelebrationProvider)?.calm, isTrue);
  });

  testWidgets('undo revokes it', (tester) async {
    await pump(tester);
    await log(tester);
    expect(container.read(streakCelebrationProvider), isNotNull);
    var deleted = 0;
    hostKey.currentState!.offerUndo(
      message: 'Bauchgefühl eingetragen.',
      delete: () async => deleted++,
      what: 'test',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(deleted, 1);
    expect(container.read(streakCelebrationProvider), isNull);
    // The day's next first entry celebrates again.
    expect(
      container.read(streakCelebrationProvider.notifier).celebratedOn(today),
      isFalse,
    );
  });

  testWidgets("another entry's undo leaves it", (tester) async {
    await pump(tester);
    await log(tester);
    final offered = container.read(streakCelebrationProvider);
    expect(offered, isNotNull);
    // A back-dated entry ignites nothing; its undo keeps today's.
    await log(tester, at: now.subtract(const Duration(days: 1)));
    expect(hostKey.currentState!.offeredCelebration, isNull);
    hostKey.currentState!.offerUndo(
      message: 'Eingetragen.',
      delete: () async {},
      what: 'test',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(container.read(streakCelebrationProvider), same(offered));
  });
}
