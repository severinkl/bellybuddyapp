// ignore_for_file: invalid_use_of_internal_member
import 'dart:io';

import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/providers/auth_provider.dart';
import 'package:belly_buddy/providers/meal_draft_provider.dart';
import 'package:belly_buddy/providers/meal_tracker_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/auth_repository.dart';
import 'package:belly_buddy/router/route_names.dart';
import 'package:belly_buddy/screens/settings/widgets/settings_account_screen.dart';
import 'package:belly_buddy/services/outbox/meal_draft.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/services/outbox/outbox_runner.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod/src/internals.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/outbox_fakes.dart';

final _item = OutboxItem(
  id: 't1',
  type: DiaryEntryType.toilet,
  op: OutboxOp.upsert,
  row: const {},
  queuedAt: DateTime.utc(2026, 11, 29),
);

final _draft = MealTrackerState(
  title: 'Frühstück',
  ingredients: const ['Hafer'],
  trackedAt: DateTime.utc(2026, 11, 29, 7, 45),
);

/// A runner that "sends" by emptying the queue, or fails offline.
class _Runner implements OutboxRunner {
  _Runner(this.onFlush);
  final void Function() onFlush;
  int flushes = 0;

  @override
  Future<void> flush() async {
    flushes++;
    onFlush();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Fixture {
  _Fixture(this.tester, {this.draft, this.root})
    : store = FakeMealDraftStore(draft),
      signOuts = _Count() {
    auth = FakeAuthRepository(onSignedOut: signOuts.count);
  }

  final WidgetTester tester;
  final FakeMealDraftStore store;
  final _Count signOuts;
  final MealTrackerState? draft;
  final Directory? root;
  late final FakeAuthRepository auth;
  late ProviderContainer container;
  late _Runner runner;
  bool offline = false;
  List<OutboxItem> pendingNow = const [];

  Future<void> pump({List<OutboxItem> pending = const []}) async {
    pendingNow = pending;
    runner = _Runner(() {
      if (!offline) {
        pendingNow = const [];
        (container.read(pendingOutboxProvider.notifier) as FakePendingOutbox)
            .push(const []);
      }
    });
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SettingsAccountScreen()),
        GoRoute(
          path: RoutePaths.auth,
          builder: (_, _) => const Scaffold(body: Text('page:/auth')),
        ),
      ],
    );
    addTearDown(router.dispose);
    final List<Override> overrides = [
      currentUserProvider.overrideWithValue(null),
      authRepositoryProvider.overrideWithValue(auth),
      currentUserIdProvider.overrideWithValue(testUserId),
      pendingOutboxProvider.overrideWith(() => FakePendingOutbox(pending)),
      mealDraftStoreProvider.overrideWith((ref) async => store),
      outboxRunnerProvider.overrideWithValue(runner),
      if (root != null) outboxRootProvider.overrideWith((ref) async => root),
    ];
    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: germanRouterApp(router)),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsAccountScreen)),
    );
    await container.read(mealDraftProvider.future);
    await tester.pump();
    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(String label) async {
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text(label)),
    );
    await tester.pumpAndSettle();
  }
}

class _Count {
  int calls = 0;
  void count() => calls++;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('nothing unsent: the plain dialog', (tester) async {
    final f = _Fixture(tester);
    await f.pump();
    expect(
      find.textContaining('Deine Einträge bleiben gespeichert'),
      findsOneWidget,
    );
    expect(find.text('Erst senden'), findsNothing);
  });

  testWidgets('unsent entries: four actions', (tester) async {
    final f = _Fixture(tester);
    await f.pump(pending: [_item]);
    expect(
      find.textContaining('Du hast noch Einträge, die nicht gesendet'),
      findsOneWidget,
    );
    for (final l in ['Erst senden', 'Behalten', 'Verwerfen', 'Abbrechen']) {
      expect(find.text(l), findsOneWidget);
    }
  });

  testWidgets('„Erst senden" online: queue empty, signed out', (tester) async {
    final f = _Fixture(tester);
    await f.pump(pending: [_item]);
    await f.choose('Erst senden');
    expect(f.runner.flushes, 1);
    expect(f.signOuts.calls, 1);
    expect(find.text('page:/auth'), findsOneWidget);
  });

  testWidgets('„Erst senden" offline: stays signed in, offline snack', (
    tester,
  ) async {
    final f = _Fixture(tester)..offline = true;
    await f.pump(pending: [_item]);
    await f.choose('Erst senden');
    expect(f.signOuts.calls, 0);
    expect(find.text(ErrorCopy.offline), findsOneWidget);
    expect(find.text('page:/auth'), findsNothing);
  });

  testWidgets('only a draft: no „Erst senden"', (tester) async {
    final f = _Fixture(tester, draft: _draft);
    await f.pump();
    expect(
      find.textContaining('einen Entwurf, der nicht gesendet ist'),
      findsOneWidget,
    );
    expect(find.text('Erst senden'), findsNothing);
    expect(find.text('Behalten'), findsOneWidget);
  });

  testWidgets('„Behalten" signs out and keeps outbox and draft', (
    tester,
  ) async {
    final f = _Fixture(tester, draft: _draft);
    await f.pump(pending: [_item]);
    await f.choose('Behalten');
    expect(f.signOuts.calls, 1);
    expect(f.store.kept, isNotNull);
    expect(f.pendingNow, isNotEmpty);
  });

  testWidgets('„Abbrechen" does nothing', (tester) async {
    final f = _Fixture(tester, draft: _draft);
    await f.pump(pending: [_item]);
    await f.choose('Abbrechen');
    expect(f.signOuts.calls, 0);
    expect(f.store.kept, isNotNull);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('„Verwerfen" wipes outbox and draft, then signs out', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('signout_test');
    addTearDown(() => root.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await Outbox.forUser(root, testUserId).add(_item);
      await MealDraftStore(root, testUserId).save(_draft);
    });
    final f = _Fixture(tester, draft: _draft, root: root);
    await f.pump(pending: [_item]);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Verwerfen'),
      ),
    );
    // Real file IO runs outside the fake clock: let it finish, frame by frame.
    for (var i = 0; i < 20 && f.signOuts.calls == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(f.signOuts.calls, 1);
    await tester.runAsync(() async {
      expect(await Outbox.forUser(root, testUserId).items(), isEmpty);
      expect(await MealDraftStore(root, testUserId).load(), isNull);
    });
  });
}
