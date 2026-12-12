import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/providers/buddy_chat_enabled_provider.dart';
import 'package:belly_buddy/providers/core_providers.dart';
import 'package:belly_buddy/repositories/buddy_repository.dart';
import 'package:belly_buddy/repositories/entry_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../helpers/fakes.dart';
import 'package:belly_buddy/services/buddy/daily_care.dart';
import 'package:belly_buddy/utils/error_copy.dart';
import 'package:belly_buddy/utils/wall_clock.dart';
import 'package:belly_buddy/widgets/buddy/need_icon.dart';
import 'package:belly_buddy/widgets/log_sheet/log_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

final _now = DateTime(2026, 11, 23, 12, 40);

/// Pumps a page with an „open" button; returns the pushed (location, extra).
Future<List<(String, Object?)>> _pump(
  WidgetTester tester, {
  required DateTime day,
  CareNeed? suggested,
  FakeEntryRepository? entries,
  bool chat = false,
}) async {
  final pushed = <(String, Object?)>[];
  Widget stub(String name) => Scaffold(body: Text('stub $name'));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLogSheet(
                context,
                day: day,
                now: _now,
                suggested: suggested,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/buddy-chat',
        builder: (context, state) {
          pushed.add((state.uri.toString(), null));
          return Scaffold(
            body: Column(
              children: [
                const Text('stub chat'),
                TextButton(onPressed: context.pop, child: const Text('zurück')),
              ],
            ),
          );
        },
      ),
      for (final path in [
        '/meal-tracker',
        '/drink-tracker',
        '/gut-feeling-tracker',
        '/toilet-tracker',
        '/note-tracker',
      ])
        GoRoute(
          path: path,
          builder: (context, state) {
            pushed.add((state.uri.path, state.extra));
            return stub(path);
          },
        ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        entryRepositoryProvider.overrideWithValue(
          entries ?? FakeEntryRepository(),
        ),
        buddyRepositoryProvider.overrideWithValue(FakeBuddyRepository()),
        currentUserIdProvider.overrideWithValue('test-user'),
        buddyChatEnabledProvider.overrideWithValue(chat),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return pushed;
}

void _expectSelected(WidgetTester tester, CareNeed need, bool selected) {
  expect(
    tester.getSemantics(find.byKey(LogSheet.optionKey(need))),
    isSemantics(isSelected: selected, hasSelectedState: true),
    reason: need.name,
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('the four tiles are equally tall, with the chip inside', (
    tester,
  ) async {
    await _pump(tester, day: DateTime(2026, 11, 23));
    double h(CareNeed n) =>
        tester.getSize(find.byKey(LogSheet.optionKey(n))).height;
    expect(h(CareNeed.food), h(CareNeed.gutFeeling));
    expect(h(CareNeed.drink), h(CareNeed.gutFeeling));
    expect(h(CareNeed.toilet), h(CareNeed.gutFeeling));
    final tile = tester.getRect(
      find.byKey(LogSheet.optionKey(CareNeed.gutFeeling)),
    );
    final chip = tester.getRect(find.byKey(LogSheet.allGoodChipKey));
    expect(
      tile.contains(chip.topLeft) && tile.contains(chip.bottomRight),
      true,
    );
  });

  testWidgets('does not overflow at text scale 2 on 320 wide', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, day: DateTime(2026, 11, 23));
    expect(tester.takeException(), isNull);
    double h(CareNeed n) =>
        tester.getSize(find.byKey(LogSheet.optionKey(n))).height;
    // „Bauchgefühl" wraps here and its tile holds the chip: without the
    // shared intrinsic height the first row would be shorter.
    expect(h(CareNeed.gutFeeling), greaterThan(96));
    expect(h(CareNeed.food), h(CareNeed.gutFeeling));
    expect(h(CareNeed.drink), h(CareNeed.gutFeeling));
    expect(h(CareNeed.toilet), h(CareNeed.gutFeeling));
  });

  testWidgets('shows four options headed by the day', (tester) async {
    await _pump(tester, day: _now);
    expect(find.text('Eintragen'), findsOneWidget);
    expect(find.text('Heute · 12:40'), findsOneWidget);
    for (final need in CareNeed.values) {
      expect(find.byKey(LogSheet.optionKey(need)), findsOneWidget);
      expect(find.text(need.label), findsOneWidget);
    }
  });

  testWidgets("each option shows its need's sticker icon", (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, day: _now);
    for (final need in CareNeed.values) {
      final icon = tester.widget<NeedIcon>(
        find.descendant(
          of: find.byKey(LogSheet.optionKey(need)),
          matching: find.byType(NeedIcon),
        ),
      );
      expect(icon.need, need, reason: '$need');
      expect(icon.size, AppConstants.logSheetIconSize, reason: '$need');
      // The icon is decorative: only the label is read out.
      expect(
        find.bySemanticsLabel(RegExp('^${need.label}\$')),
        findsOneWidget,
        reason: '$need',
      );
    }
    handle.dispose();
  });

  testWidgets('a past day reads Für …', (tester) async {
    await _pump(tester, day: DateTime(2026, 11, 18));
    expect(find.text('Für Mi, 18. Nov'), findsOneWidget);
  });

  testWidgets('suggested option is highlighted', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, day: _now, suggested: CareNeed.drink);
    _expectSelected(tester, CareNeed.drink, true);
    _expectSelected(tester, CareNeed.food, false);
    _expectSelected(tester, CareNeed.toilet, false);
    handle.dispose();
  });

  testWidgets('tapping an option pushes its tracker with the day at 12:00', (
    tester,
  ) async {
    final pushed = await _pump(tester, day: DateTime(2026, 11, 18));
    await tester.tap(find.byKey(LogSheet.optionKey(CareNeed.drink)));
    await tester.pumpAndSettle();
    expect(pushed, [('/drink-tracker', DateTime(2026, 11, 18, 12))]);
    expect(find.text('Eintragen'), findsNothing);
  });

  group('„Buddy erzählen" row', () {
    testWidgets('is the first row, above the grid and „Notiz"', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, day: _now, chat: true);
      final row = find.byKey(LogSheet.talkOptionKey);
      expect(row, findsOneWidget);
      expect(find.text('Buddy erzählen'), findsOneWidget);
      expect(find.text('Einfach sagen, was war'), findsOneWidget);
      final rect = tester.getRect(row);
      expect(
        rect.bottom,
        lessThan(
          tester.getRect(find.byKey(LogSheet.optionKey(CareNeed.food))).top,
        ),
      );
      expect(
        tester.getRect(find.byKey(LogSheet.noteOptionKey)).top,
        greaterThan(rect.bottom),
      );
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(
        tester.getSemantics(row),
        isSemantics(
          label: 'Buddy erzählen, Einfach sagen, was war',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('is absent with the switch off', (tester) async {
      await _pump(tester, day: _now);
      expect(find.byKey(LogSheet.talkOptionKey), findsNothing);
      expect(find.text('Buddy erzählen'), findsNothing);
      expect(find.byKey(LogSheet.noteOptionKey), findsOneWidget);
    });

    testWidgets('closes the sheet, opens the chat, back leaves no sheet', (
      tester,
    ) async {
      final pushed = await _pump(tester, day: _now, chat: true);
      await tester.tap(find.byKey(LogSheet.talkOptionKey));
      await tester.pumpAndSettle();
      expect(pushed, [('/buddy-chat', null)]);
      expect(find.text('stub chat'), findsOneWidget);
      expect(find.byType(LogSheet), findsNothing);
      await tester.tap(find.text('zurück'));
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(find.byType(LogSheet), findsNothing);
    });
  });

  group('„Notiz" row', () {
    testWidgets('shows under the four options, full width, as a button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, day: _now);
      final row = find.byKey(LogSheet.noteOptionKey);
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('Notiz')), findsOne);
      final grid = tester.getRect(
        find.byKey(LogSheet.optionKey(CareNeed.toilet)),
      );
      final rect = tester.getRect(row);
      expect(rect.top, greaterThan(grid.bottom));
      expect(
        rect.width,
        closeTo(
          tester.getRect(find.byKey(LogSheet.optionKey(CareNeed.food))).width *
                  2 +
              AppConstants.spacing12,
          1,
        ),
      );
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(
        tester.getSemantics(row),
        isSemantics(label: 'Notiz', isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('opens the note tracker with the sheet\'s day at 12:00', (
      tester,
    ) async {
      final pushed = await _pump(tester, day: DateTime(2026, 11, 18));
      await tester.tap(find.byKey(LogSheet.noteOptionKey));
      await tester.pumpAndSettle();
      expect(pushed, [('/note-tracker', DateTime(2026, 11, 18, 12))]);
      expect(find.text('Eintragen'), findsNothing);
    });

    testWidgets('from today it opens the note tracker at now', (tester) async {
      final pushed = await _pump(tester, day: _now);
      await tester.tap(find.byKey(LogSheet.noteOptionKey));
      await tester.pumpAndSettle();
      expect(pushed, [('/note-tracker', null)]);
    });
  });

  testWidgets('from today pushes extra null', (tester) async {
    final pushed = await _pump(tester, day: _now);
    await tester.tap(find.byKey(LogSheet.optionKey(CareNeed.food)));
    await tester.pumpAndSettle();
    expect(pushed, [('/meal-tracker', null)]);
  });

  group('„Alles gut" chip', () {
    testWidgets('saves a Bauchgefühl at now without opening the tracker, '
        'then undo removes it', (tester) async {
      final entries = FakeEntryRepository();
      final pushed = await _pump(tester, day: _now, entries: entries);
      await tester.tap(find.byKey(LogSheet.allGoodChipKey));
      await tester.pumpAndSettle();

      final saved = entries.inserted.single;
      expect(saved['bloating'], 1);
      expect(saved['gas'], 1);
      expect(saved['cramps'], 1);
      expect(saved['fullness'], 1);
      expect(saved['stress'], isNull);
      expect(pushed, isEmpty);
      expect(find.text('Eintragen'), findsNothing);
      expect(find.text('Bauchgefühl eingetragen.'), findsOneWidget);

      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(entries.deleted, [('gutFeeling', saved['id'])]);
    });

    testWidgets('while it saves: a spinner, the options and the scrim take '
        'no tap; then the sheet closes with the undo snack', (tester) async {
      final entries = _GatedEntryRepository();
      final pushed = await _pump(tester, day: _now, entries: entries);
      await tester.tap(find.byKey(LogSheet.allGoodChipKey));
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      // An option, the note row, the chip again, the scrim: nothing happens.
      await tester.tap(find.byKey(LogSheet.optionKey(CareNeed.food)));
      await tester.tap(find.byKey(LogSheet.noteOptionKey));
      await tester.tap(
        find.byKey(LogSheet.allGoodChipKey),
        warnIfMissed: false,
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.drag(find.text('Eintragen'), const Offset(0, 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(pushed, isEmpty);
      expect(find.text('Eintragen'), findsOneWidget);

      entries.gate.complete();
      await tester.pumpAndSettle();
      expect(entries.inserted, hasLength(1));
      expect(find.text('Eintragen'), findsNothing);
      expect(find.text('Bauchgefühl eingetragen.'), findsOneWidget);
    });

    testWidgets('a failed save shows its error in the sheet; „Nochmal" '
        'saves once and closes the sheet', (tester) async {
      final entries = FakeEntryRepository()..insertFailures = 1;
      final pushed = await _pump(tester, day: _now, entries: entries);
      await tester.tap(find.byKey(LogSheet.allGoodChipKey));
      await tester.pumpAndSettle();

      final error = find.text(ErrorCopy.actionFailed('Speichern'));
      // Above the scrim: in the sheet's own messenger, not the page's.
      expect(
        find.descendant(of: find.byType(BottomSheet), matching: error),
        findsOneWidget,
      );
      expect(find.text('Eintragen'), findsOneWidget);
      expect(entries.inserted, isEmpty);

      await tester.tap(find.text(ErrorCopy.retryShort));
      await tester.pumpAndSettle();

      expect(entries.inserted, hasLength(1));
      expect(pushed, isEmpty);
      expect(find.text('Eintragen'), findsNothing);
      // The undo snack outlasts the sheet: on the page below.
      expect(find.text('Bauchgefühl eingetragen.'), findsOneWidget);
      // The sheet is gone: a second tap cannot log twice.
      expect(find.byKey(LogSheet.allGoodChipKey), findsNothing);
    });

    testWidgets('the sheet keeps its own height (it does not fill the '
        'screen)', (tester) async {
      await _pump(tester, day: _now);
      final sheet = tester.getSize(find.byType(LogSheet));
      final screen = tester.getSize(find.byType(MaterialApp));
      expect(sheet.height, lessThan(screen.height * 0.9));
    });

    testWidgets('saves at the moment of the tap, not when the sheet opened', (
      tester,
    ) async {
      final entries = FakeEntryRepository();
      await _pump(tester, day: _now, entries: entries);
      final before = DateTime.now();
      await tester.tap(find.byKey(LogSheet.allGoodChipKey));
      await tester.pumpAndSettle();

      final at = wallClockFromWire(
        entries.inserted.single['tracked_at'] as String,
      );
      expect(at, isNot(_now));
      expect(
        at.difference(before).inSeconds.abs(),
        lessThanOrEqualTo(60),
        reason: '$at',
      );
    });

    testWidgets('the chip is its own button inside the Bauchgefühl button: '
        'each is read and tapped on its own', (tester) async {
      final handle = tester.ensureSemantics();
      final pushed = await _pump(tester, day: _now);
      final chip = tester.getSemantics(find.byKey(LogSheet.allGoodChipKey));
      expect(
        chip,
        isSemantics(
          label: 'Alles gut, Bauchgefühl jetzt eintragen',
          isButton: true,
          hasTapAction: true,
        ),
      );
      final option = find.semantics.byLabel(CareNeed.gutFeeling.label);
      final node = option.evaluate().single;
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(node.label, isNot(contains('Alles gut')));

      tester.semantics.tap(option);
      await tester.pumpAndSettle();
      expect(pushed, [('/gut-feeling-tracker', null)]);
      handle.dispose();
    });

    testWidgets('is not offered for another day', (tester) async {
      await _pump(tester, day: DateTime(2026, 11, 18));
      expect(find.byKey(LogSheet.allGoodChipKey), findsNothing);
    });

    testWidgets('has a semantics label and is at least 48 high', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, day: _now);
      expect(
        find.bySemanticsLabel('Alles gut, Bauchgefühl jetzt eintragen'),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(LogSheet.allGoodChipKey)).height,
        greaterThanOrEqualTo(48),
      );
      handle.dispose();
    });
  });
}

/// Holds every insert until [gate] completes (a slow network).
class _GatedEntryRepository extends FakeEntryRepository {
  final gate = Completer<void>();

  @override
  Future<void> insertEntry(
    String table,
    Map<String, dynamic> data, {
    required String userId,
    bool overwrite = false,
  }) async {
    await gate.future;
    return super.insertEntry(table, data, userId: userId, overwrite: overwrite);
  }
}
