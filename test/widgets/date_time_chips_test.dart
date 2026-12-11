import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/utils/date_format_utils.dart';
import 'package:belly_buddy/widgets/common/date_time_chips.dart';

import '../helpers/riverpod_helpers.dart';

void main() {
  group('DateTimeChips', () {
    final testDate = DateTime(2024, 3, 15, 14, 30);

    testWidgets('displays an older date as the diary does', (tester) async {
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(value: testDate, onChanged: (_) {}),
        ),
      );
      expect(
        find.text(formatDiaryDayLabel(testDate, DateTime.now())),
        findsOneWidget,
      );
      expect(find.text('15.03.2024'), findsNothing);
    });

    testWidgets('the date chip names the year of a past year', (tester) async {
      final handle = tester.ensureSemantics();
      final now = DateTime(2026, 11, 29, 14, 30);
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(
            value: DateTime(2025, 11, 24, 9),
            clock: () => now,
            onChanged: (_) {},
          ),
        ),
      );
      expect(find.text('24. Nov. 2025'), findsOneWidget);
      // Read out in full, weekday included.
      expect(
        tester.getSemantics(find.bySemanticsLabel('Datum')).value,
        allOf(contains('Montag'), contains('2025')),
      );
      handle.dispose();
    });

    testWidgets('the date chip says „Heute" for today', (tester) async {
      final now = DateTime(2026, 11, 29, 14, 30);
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(value: now, clock: () => now, onChanged: (_) {}),
        ),
      );
      expect(find.text('Heute'), findsOneWidget);
    });

    /// Hosts the chips at [now] with their value kept in state, so a tap
    /// shows what it chose.
    Future<void> pumpLive(WidgetTester tester, DateTime now) =>
        tester.pumpWithProviders(Scaffold(body: _LiveChips(now: now)));

    testWidgets('at 01:00 „vor 3 Std" lands yesterday 22:00 and the date '
        'chip says „Gestern"', (tester) async {
      await pumpLive(tester, DateTime(2026, 11, 29, 1));
      expect(find.text('Heute'), findsOneWidget);
      await tester.tap(find.text('vor 3 Std'));
      await tester.pump();
      expect(find.text('Gestern'), findsNWidgets(2)); // quick chip + date
      expect(find.text('22:00'), findsOneWidget);
      expect(find.text('Heute'), findsNothing);
    });

    testWidgets('at 00:30 the „Gestern" chip lands yesterday 00:30', (
      tester,
    ) async {
      await pumpLive(tester, DateTime(2026, 11, 29, 0, 30));
      await tester.tap(find.text('Gestern'));
      await tester.pump();
      expect(find.text('Gestern'), findsNWidgets(2));
      expect(find.text('00:30'), findsOneWidget);
      expect(_LiveChips.last, DateTime(2026, 11, 28, 0, 30));
    });

    testWidgets('displays formatted time', (tester) async {
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(value: testDate, onChanged: (_) {}),
        ),
      );
      expect(find.text('14:30'), findsOneWidget);
    });

    testWidgets('renders calendar and time icons', (tester) async {
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(value: testDate, onChanged: (_) {}),
        ),
      );
      expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
      expect(find.byIcon(Icons.access_time_outlined), findsOneWidget);
    });

    testWidgets('side by side when they fit; the time wraps below the date '
        'instead of overflowing on a narrow sheet', (tester) async {
      Future<void> pumpAt(double width) => tester.pumpWithProviders(
        Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: DateTimeChips(value: testDate, onChanged: (_) {}),
            ),
          ),
        ),
      );

      await pumpAt(600);
      expect(
        tester.getCenter(find.text('14:30')).dy,
        tester
            .getCenter(find.text(formatDiaryDayLabel(testDate, DateTime.now())))
            .dy,
      );

      await pumpAt(300);
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.text('14:30')).dy,
        greaterThan(
          tester
              .getBottomLeft(
                find.text(formatDiaryDayLabel(testDate, DateTime.now())),
              )
              .dy,
        ),
      );
    });

    testWidgets('date and time chips read „Datum, Donnerstag, 26. November '
        '2026" and „Uhrzeit, 14:30", each ≥ 48 high', (tester) async {
      final handle = tester.ensureSemantics();
      final value = DateTime(2026, 11, 26, 14, 30);
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(value: value, onChanged: (_) {}),
        ),
      );

      for (final (shown, label, value) in [
        (
          formatDiaryDayLabel(value, DateTime.now()),
          'Datum',
          'Donnerstag, 26. November 2026',
        ),
        ('14:30', 'Uhrzeit', '14:30'),
      ]) {
        final node = tester.getSemantics(find.text(shown));
        expect(
          node,
          isSemantics(
            label: label,
            value: value,
            isButton: true,
            hasTapAction: true,
          ),
        );
        expect(node.rect.height, greaterThanOrEqualTo(48), reason: label);
      }
      handle.dispose();
    });

    testWidgets('a time picked later than now is clamped to now', (
      tester,
    ) async {
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1, 10);
      DateTime? changed;
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(value: tomorrow, onChanged: (v) => changed = v),
        ),
      );
      await tester.tap(find.text('10:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(changed, isNotNull);
      expect(changed!.isAfter(DateTime.now()), isFalse);
      expect(changed!.difference(now).inMinutes.abs(), lessThanOrEqualTo(1));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a date changed to today keeps no time later than now', (
      tester,
    ) async {
      final now = DateTime.now();
      final late = DateTime(now.year, now.month, now.day, 23, 59);
      DateTime? changed;
      await tester.pumpWithProviders(
        Scaffold(
          body: DateTimeChips(value: late, onChanged: (v) => changed = v),
        ),
      );
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(changed, isNotNull);
      expect(changed!.isAfter(DateTime.now()), isFalse);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('DateTimePill', () {
    final now = DateTime(2026, 11, 29, 14, 30);

    /// The pill at [now], its changes collected in [changes].
    Future<void> pumpPill(WidgetTester tester, List<DateTime> changes) =>
        tester.pumpWithProviders(
          Scaffold(
            body: DateTimePill(
              value: now,
              clock: () => now,
              onChanged: changes.add,
            ),
          ),
        );

    testWidgets('pill opens Wann sheet with quick chips', (tester) async {
      await pumpPill(tester, []);
      expect(find.byKey(DateTimePill.sheetKey), findsNothing);
      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      expect(find.byKey(DateTimePill.sheetKey), findsOneWidget);
      expect(find.text('Wann?'), findsOneWidget);
      expect(find.text('vor 1 Std'), findsOneWidget);
      expect(find.byKey(DateTimePill.doneKey), findsOneWidget);
    });

    testWidgets('quick chip sets time and closes sheet', (tester) async {
      final changes = <DateTime>[];
      await pumpPill(tester, changes);
      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('vor 1 Std'));
      await tester.pumpAndSettle();
      expect(changes, [DateTime(2026, 11, 29, 13, 30)]);
      expect(find.byKey(DateTimePill.sheetKey), findsNothing);
    });

    testWidgets('Fertig closes without change', (tester) async {
      final changes = <DateTime>[];
      await pumpPill(tester, changes);
      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(DateTimePill.doneKey));
      await tester.pumpAndSettle();
      expect(changes, isEmpty);
      expect(find.byKey(DateTimePill.sheetKey), findsNothing);
    });

    testWidgets('the time pill applies at once and keeps the sheet open', (
      tester,
    ) async {
      final changes = <DateTime>[];
      await pumpPill(tester, changes);
      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('14:30'));
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // Same minute: no change, sheet still open.
      expect(changes, isEmpty);
      expect(find.byKey(DateTimePill.sheetKey), findsOneWidget);
    });

    testWidgets('a time pick that differs applies at once, the sheet stays '
        'open', (tester) async {
      final changes = <DateTime>[];
      await pumpPill(tester, changes);
      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('14:30'));
      await tester.pumpAndSettle();
      // The test font's picker: type a new hour via the keyboard entry.
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '09');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(changes, [DateTime(2026, 11, 29, 9, 30)]);
      expect(find.byKey(DateTimePill.sheetKey), findsOneWidget);
    });

    testWidgets('a picked day applies at once, the sheet stays open', (
      tester,
    ) async {
      final changes = <DateTime>[];
      await pumpPill(tester, changes);
      await tester.tap(find.byKey(DateTimePill.tapKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(changes, [DateTime(2026, 11, 20, 14, 30)]);
      expect(find.byKey(DateTimePill.sheetKey), findsOneWidget);
      // Fertig keeps what was applied.
      await tester.tap(find.byKey(DateTimePill.doneKey));
      await tester.pumpAndSettle();
      expect(changes, hasLength(1));
    });
  });
}

class _LiveChips extends StatefulWidget {
  const _LiveChips({required this.now});

  final DateTime now;

  /// The value the last tap chose.
  static DateTime? last;

  @override
  State<_LiveChips> createState() => _LiveChipsState();
}

class _LiveChipsState extends State<_LiveChips> {
  late DateTime _value = widget.now;

  @override
  Widget build(BuildContext context) => DateTimeChips(
    value: _value,
    clock: () => widget.now,
    onChanged: (v) => setState(() => _value = _LiveChips.last = v),
  );
}
