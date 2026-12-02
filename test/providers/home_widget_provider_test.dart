import 'package:belly_buddy/models/buddy_state.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/home_widget_provider.dart';
import 'package:belly_buddy/services/home_widget/home_widget_data.dart';
import 'package:belly_buddy/services/home_widget/home_widget_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes.dart';

class _RecordingSync implements HomeWidgetSync {
  final pushed = <HomeWidgetData>[];

  @override
  Future<void> push(HomeWidgetData data) async => pushed.add(data);
}

BuddyStatus _status(int streak, {bool today = true, DateTime? day}) =>
    BuddyStatus(
      state: const BuddyState(),
      hasRow: true,
      streak: streak,
      todayCounted: today,
      day: day,
    );

void main() {
  final now = DateTime(2026, 12, 2, 12);

  ProviderContainer container(FakeBuddyNotifier buddy, _RecordingSync sync) {
    final c = ProviderContainer(
      overrides: [
        buddyProvider.overrideWith(() => buddy),
        buddyClockProvider.overrideWithValue(() => now),
        homeWidgetSyncProvider.overrideWithValue(sync),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('pushes the loaded status, then each new one once', () async {
    final sync = _RecordingSync();
    final buddy = FakeBuddyNotifier(() => _status(3));
    final c = container(buddy, sync);
    c.read(homeWidgetUpdaterProvider);
    await c.read(buddyProvider.future);

    expect(sync.pushed, [
      HomeWidgetData(streak: 3, countedDay: DateTime(2026, 12, 2)),
    ]);

    buddy.push(_status(3));
    await Future<void>.delayed(Duration.zero);
    expect(sync.pushed, hasLength(1), reason: 'equal data is not re-pushed');

    buddy.push(_status(4));
    await Future<void>.delayed(Duration.zero);
    expect(
      sync.pushed.last,
      HomeWidgetData(streak: 4, countedDay: DateTime(2026, 12, 2)),
    );
  });

  test('a status evaluated for yesterday is not stamped with today', () async {
    final sync = _RecordingSync();
    final buddy = FakeBuddyNotifier(
      () => _status(3, day: DateTime(2026, 12, 1)),
    );
    final c = container(buddy, sync);
    c.read(homeWidgetUpdaterProvider);
    await c.read(buddyProvider.future);

    expect(sync.pushed, isEmpty);

    buddy.push(_status(3, today: false, day: DateTime(2026, 12, 2)));
    await Future<void>.delayed(Duration.zero);
    expect(sync.pushed, [
      HomeWidgetData(streak: 3, countedDay: DateTime(2026, 12, 1)),
    ]);
  });

  test('signed out pushes an empty widget', () async {
    final sync = _RecordingSync();
    final c = container(FakeBuddyNotifier(() => null), sync);
    c.read(homeWidgetUpdaterProvider);
    await c.read(buddyProvider.future);

    expect(sync.pushed, [const HomeWidgetData(streak: 0, countedDay: null)]);
  });
}
