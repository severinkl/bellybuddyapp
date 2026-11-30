import 'dart:io' show Directory;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/providers/diary_provider.dart';
import 'package:belly_buddy/providers/entries_provider.dart';
import 'package:belly_buddy/providers/outbox_provider.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:belly_buddy/screens/diary/widgets/diary_detail_sheets.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/services/outbox/entry_writer.dart';
import 'package:belly_buddy/services/outbox/outbox.dart';
import 'package:belly_buddy/services/outbox/outbox_item.dart';
import 'package:belly_buddy/utils/error_copy.dart';

import '../../helpers/app_host.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/mocks.dart';
import '../../helpers/riverpod_helpers.dart';

/// Undo instead of confirm: „Eintrag löschen" closes the sheet and hides
/// the entry; the delete is made once „Rückgängig" has had its five
/// seconds, never twice, and never lost when the diary is left.
void main() {
  final day = DateTime(2026, 3, 25);
  final toilet = testToiletEntry(id: 't1');
  late MockEntryRepository repo;

  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
  });

  setUp(() {
    repo = MockEntryRepository();
    when(
      () => repo.fetchForDate(
        userId: any(named: 'userId'),
        date: any(named: 'date'),
        ordered: any(named: 'ordered'),
      ),
    ).thenAnswer(
      (inv) async => startOfDayOf(inv.namedArguments[#date] as DateTime) == day
          ? testEntryQueryResult(
              meals: [],
              toiletEntries: [toilet],
              gutFeelings: [],
              drinks: [],
            )
          : EntryQueryResult.empty,
    );
    when(
      () => repo.fetchLatestBefore(
        userId: any(named: 'userId'),
        before: any(named: 'before'),
      ),
    ).thenAnswer((_) async => const LatestEntries());
    when(() => repo.deleteByType(any(), any())).thenAnswer((_) async {});
  });

  /// A diary page listing [day]'s ids, with a sheet for the first one and
  /// a way out („weg").
  Future<ProviderContainer> openSheet(
    WidgetTester tester, {
    List<Override> overrides = const [],
    SwitchableUserId? user,
  }) async {
    final container = createContainer(
      overrides: [
        entryRepositoryProvider.overrideWithValue(repo),
        user?.override ?? currentUserIdProvider.overrideWithValue(testUserId),
        ...overrides,
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.theme,
          localizationsDelegates: germanLocalizations,
          supportedLocales: const [germanLocale],
          locale: germanLocale,
          home: const _Diary(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    container.read(diaryDateProvider.notifier).set(day);
    await tester.pumpAndSettle();
    expect(find.text('id t1'), findsOneWidget);
    await tester.tap(find.text('öffnen'));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tapDelete(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Eintrag löschen'));
    await tester.tap(find.text('Eintrag löschen'));
    await tester.pumpAndSettle();
  }

  /// Waits out the SnackBar's five seconds and its exit.
  Future<void> waitOut(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  Future<void> leaveDiary(WidgetTester tester) async {
    Navigator.of(
      tester.element(find.byType(_Diary)),
    ).pushReplacement(MaterialPageRoute<void>(builder: (_) => const _Away()));
    await tester.pumpAndSettle();
    expect(find.byType(_Diary), findsNothing);
  }

  testWidgets('no question: the sheet closes, the entry is gone, „Eintrag '
      'gelöscht." with „Rückgängig"', (tester) async {
    await openSheet(tester);

    await tapDelete(tester);

    expect(find.text('Eintrag löschen?'), findsNothing);
    expect(find.text('Eintrag löschen'), findsNothing);
    expect(find.text('id t1'), findsNothing);
    expect(find.text('Eintrag gelöscht.'), findsOneWidget);
    expect(find.text('Rückgängig'), findsOneWidget);
    verifyNever(() => repo.deleteByType(any(), any()));
  });

  testWidgets('after five seconds the delete is made, once', (tester) async {
    await openSheet(tester);
    await tapDelete(tester);

    await waitOut(tester);

    verify(() => repo.deleteByType('toilet', 't1')).called(1);
    expect(find.text('Eintrag gelöscht.'), findsNothing);
    expect(find.text('id t1'), findsNothing);
    await waitOut(tester);
    verifyNever(() => repo.deleteByType(any(), any()));
  });

  testWidgets('with a screen reader the SnackBar stays until closed, then '
      'the delete is made', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openSheet(tester);
    await tapDelete(tester);

    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Eintrag gelöscht.'), findsOneWidget);
    verifyNever(() => repo.deleteByType(any(), any()));

    await tester.drag(find.text('Eintrag gelöscht.'), const Offset(0, 300));
    await tester.pumpAndSettle();
    verify(() => repo.deleteByType('toilet', 't1')).called(1);
  });

  testWidgets('swiped away, the SnackBar makes the delete, once', (
    tester,
  ) async {
    await openSheet(tester);
    await tapDelete(tester);

    await tester.drag(find.text('Eintrag gelöscht.'), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(find.text('Eintrag gelöscht.'), findsNothing);
    verify(() => repo.deleteByType('toilet', 't1')).called(1);
    await waitOut(tester);
    verifyNever(() => repo.deleteByType(any(), any()));
    expect(find.text('id t1'), findsNothing);
  });

  testWidgets('„Rückgängig" brings it back and never deletes', (tester) async {
    await openSheet(tester);
    await tapDelete(tester);

    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();

    expect(find.text('id t1'), findsOneWidget);
    await waitOut(tester);
    verifyNever(() => repo.deleteByType(any(), any()));
  });

  group('the diary is left before five seconds', () {
    testWidgets('the delete is still made, once', (tester) async {
      final container = await openSheet(tester);
      await tapDelete(tester);

      await leaveDiary(tester);
      await waitOut(tester);

      verify(() => repo.deleteByType('toilet', 't1')).called(1);
      // Gone, also as the day is fetched again (the server still has it).
      container.invalidate(diaryEntriesProvider(day));
      final ids = (await container.read(
        diaryEntriesProvider(day).future,
      )).map((e) => e.id);
      expect(ids, isNot(contains('t1')));
    });

    testWidgets('after „Rückgängig" nothing is deleted', (tester) async {
      final container = await openSheet(tester);
      await tapDelete(tester);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();

      await leaveDiary(tester);
      await waitOut(tester);
      container.dispose();
      await tester.pump();

      verifyNever(() => repo.deleteByType(any(), any()));
    });

    testWidgets('signing out meanwhile and back in: never deleted twice, '
        'never hidden while it exists', (tester) async {
      final user = SwitchableUserId();
      final container = await openSheet(tester, user: user);
      await tapDelete(tester);
      await leaveDiary(tester);

      // As the app does on sign-out: the user goes, the entries are
      // dropped.
      user.set(container, null);
      container.invalidate(entriesProvider);
      container.invalidate(hiddenEntryIdsProvider);
      container.invalidate(diaryEntriesProvider);
      await tester.pumpAndSettle();
      user.set(container, testUserId);
      await waitOut(tester);

      // No outbox on the device in a widget test: the delete is kept, and
      // the entry shows again rather than staying out of view.
      verifyNever(() => repo.deleteByType(any(), any()));
      expect(container.read(hiddenEntryIdsProvider), isEmpty);
      final ids = (await container.read(
        diaryEntriesProvider(day).future,
      )).map((e) => e.id);
      expect(ids, contains('t1'));
    });
  });

  testWidgets('signing out while „Rückgängig" shows: the delete is queued '
      'and the SnackBar goes (no „Rückgängig" that undoes nothing)', (
    tester,
  ) async {
    final user = SwitchableUserId();
    final outbox = _RecordingOutbox();
    final container = await openSheet(
      tester,
      user: user,
      overrides: [outboxProvider.overrideWith((ref) async => outbox)],
    );
    await tapDelete(tester);
    expect(find.text('Rückgängig'), findsOneWidget);

    user.set(container, null);
    await tester.pumpAndSettle();

    expect(outbox.added, [('t1', OutboxOp.delete)]);
    expect(find.text('Eintrag gelöscht.'), findsNothing);
    expect(find.text('Rückgängig'), findsNothing);
    await waitOut(tester);
    verifyNever(() => repo.deleteByType(any(), any()));
    expect(outbox.added, [('t1', OutboxOp.delete)]);
  });

  group('the app is left while „Rückgängig" shows', () {
    Future<void> leaveApp(WidgetTester tester) async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
    }

    Future<void> comeBack(WidgetTester tester) async {
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
    }

    testWidgets('with a screen reader: the delete is queued once, the '
        'SnackBar goes, and its later close does nothing', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final outbox = _RecordingOutbox();
      await openSheet(
        tester,
        overrides: [outboxProvider.overrideWith((ref) async => outbox)],
      );
      await tapDelete(tester);
      expect(find.text('Eintrag gelöscht.'), findsOneWidget);

      await leaveApp(tester);
      expect(outbox.added, [('t1', OutboxOp.delete)]);

      await comeBack(tester);
      expect(find.text('Eintrag gelöscht.'), findsNothing);
      expect(find.text('Rückgängig'), findsNothing);
      await waitOut(tester);
      await leaveApp(tester);
      await comeBack(tester);

      verifyNever(() => repo.deleteByType(any(), any()));
      expect(outbox.added, [('t1', OutboxOp.delete)]);
      expect(find.text('id t1'), findsNothing);
    });

    testWidgets('after „Rückgängig" leaving the app queues nothing', (
      tester,
    ) async {
      final outbox = _RecordingOutbox();
      await openSheet(
        tester,
        overrides: [outboxProvider.overrideWith((ref) async => outbox)],
      );
      await tapDelete(tester);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();

      await leaveApp(tester);
      await comeBack(tester);

      expect(outbox.added, isEmpty);
      expect(find.text('id t1'), findsOneWidget);
    });
  });

  testWidgets('a day swipe meanwhile keeps it hidden; it is deleted once', (
    tester,
  ) async {
    final container = await openSheet(tester);
    await tapDelete(tester);

    container.read(diaryDateProvider.notifier).set(DateTime(2026, 3, 24));
    await tester.pump(const Duration(seconds: 1));
    container.read(diaryDateProvider.notifier).set(day);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('id t1'), findsNothing);

    await waitOut(tester);
    verify(() => repo.deleteByType('toilet', 't1')).called(1);
    expect(find.text('id t1'), findsNothing);
  });

  testWidgets('a failed delete says so and brings the entry back', (
    tester,
  ) async {
    when(
      () => repo.deleteByType(any(), any()),
    ).thenThrow(Exception('server says no'));
    await openSheet(tester);
    await tapDelete(tester);

    await waitOut(tester);

    expect(find.text(ErrorCopy.actionFailed('Löschen')), findsOneWidget);
    expect(find.text('id t1'), findsOneWidget);
  });

  testWidgets('a delete made offline waits on the phone, the entry gone', (
    tester,
  ) async {
    final writer = _OfflineWriter();
    await openSheet(
      tester,
      overrides: [entryWriterProvider.overrideWithValue(writer)],
    );
    await tapDelete(tester);

    await waitOut(tester);

    expect(writer.deletes, ['t1']);
    expect(find.text(ErrorCopy.savedOnPhone), findsOneWidget);
    expect(find.text('id t1'), findsNothing);
  });
}

/// Puts every delete into the outbox, as offline.
class _OfflineWriter implements EntryWriter {
  final deletes = <String>[];

  @override
  Future<WriteResult> delete(DiaryEntryType type, String id) async {
    deletes.add(id);
    return WriteResult.queued;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DateTime startOfDayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// The diary's shown day as a list of ids, and a button opening the sheet
/// of its first entry.
class _Diary extends ConsumerWidget {
  const _Diary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries =
        ref.watch(diaryEntriesProvider(ref.watch(diaryDateProvider))).value ??
        const <DiaryEntry>[];
    return Scaffold(
      body: Column(
        children: [
          for (final e in entries) Text('id ${e.id}'),
          if (entries.isNotEmpty)
            TextButton(
              onPressed: () =>
                  showDiaryDetailSheet(context, ref, entries.first),
              child: const Text('öffnen'),
            ),
        ],
      ),
    );
  }
}

class _Away extends StatelessWidget {
  const _Away();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('woanders'));
}

/// An outbox that only records what is added (no device files).
class _RecordingOutbox extends Outbox {
  _RecordingOutbox() : super(Directory('/nonexistent'), testUserId);

  final added = <(String, OutboxOp)>[];

  @override
  Future<bool> add(OutboxItem item, {Uint8List? photo}) async {
    added.add((item.id, item.op));
    return true;
  }

  @override
  Future<List<OutboxItem>> items() async => const [];
}
