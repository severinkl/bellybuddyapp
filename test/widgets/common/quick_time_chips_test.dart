import 'package:belly_buddy/widgets/common/date_time_chips.dart';
import 'package:belly_buddy/widgets/common/quick_time_chips.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(
  DateTime value,
  DateTime now,
  ValueChanged<DateTime> on, {
  DateTime Function()? clock,
}) => MaterialApp(
  home: Scaffold(
    body: QuickTimeChips(
      value: value,
      onChanged: on,
      clock: clock ?? () => now,
    ),
  ),
);

void main() {
  group('QuickTime.value', () {
    final now = DateTime(2026, 11, 29, 14, 30);

    test('now, 1 h, 3 h, yesterday', () {
      expect(QuickTime.now.value(now), now);
      expect(QuickTime.oneHourAgo.value(now), DateTime(2026, 11, 29, 13, 30));
      expect(
        QuickTime.threeHoursAgo.value(now),
        DateTime(2026, 11, 29, 11, 30),
      );
      expect(QuickTime.yesterday.value(now), DateTime(2026, 11, 28, 14, 30));
    });

    test('Gestern at 00:30 is yesterday 00:30, not two days back', () {
      expect(
        QuickTime.yesterday.value(DateTime(2026, 11, 29, 0, 30)),
        DateTime(2026, 11, 28, 0, 30),
      );
    });

    test('vor 3 Std at 01:00 is yesterday 22:00', () {
      expect(
        QuickTime.threeHoursAgo.value(DateTime(2026, 11, 29, 1)),
        DateTime(2026, 11, 28, 22),
      );
    });

    test('Gestern across a month boundary', () {
      expect(
        QuickTime.yesterday.value(DateTime(2026, 12, 1, 9, 5)),
        DateTime(2026, 11, 30, 9, 5),
      );
    });

    test('no zone math: vor 1 Std is plain wall-clock arithmetic', () {
      // Host-zone independent: only checks the arithmetic, not a DST zone.
      expect(
        QuickTime.oneHourAgo.value(DateTime(2026, 6, 1, 0, 15)),
        DateTime(2026, 5, 31, 23, 15),
      );
    });

    test('a normal clock keeps all four chips', () {
      expect(
        visibleQuickTimes(DateTime(2026, 11, 29, 14, 30)).map((e) => e.q),
        QuickTime.values,
      );
    });

    test('filterQuickTimes drops a chip within 1 min of an earlier one', () {
      // What a nonexistent local hour yields: vor 1 Std lands on Jetzt.
      final now = DateTime(2026, 3, 29, 3, 15);
      final kept = filterQuickTimes([
        (q: QuickTime.now, value: now),
        (q: QuickTime.oneHourAgo, value: now),
        (q: QuickTime.threeHoursAgo, value: DateTime(2026, 3, 29, 0, 15)),
      ], now);
      expect(kept.map((e) => e.q), [QuickTime.now, QuickTime.threeHoursAgo]);
    });
  });

  group('QuickTimeChips', () {
    final now = DateTime(2026, 11, 29, 14, 30);

    testWidgets('shows the four labels', (tester) async {
      await tester.pumpWidget(_host(now, now, (_) {}));
      for (final l in ['Jetzt', 'vor 1 Std', 'vor 3 Std', 'Gestern']) {
        expect(find.text(l), findsOneWidget);
      }
    });

    testWidgets('tapping sets the value', (tester) async {
      DateTime? got;
      await tester.pumpWidget(_host(now, now, (d) => got = d));
      await tester.tap(find.text('vor 3 Std'));
      expect(got, DateTime(2026, 11, 29, 11, 30));
      await tester.tap(find.text('Gestern'));
      expect(got, DateTime(2026, 11, 28, 14, 30));
    });

    testWidgets('a tap takes the time of the tap, not of the last build', (
      tester,
    ) async {
      var clock = now;
      DateTime? got;
      await tester.pumpWidget(
        _host(now, now, (d) => got = d, clock: () => clock),
      );
      // The screen stays open for a while without rebuilding.
      clock = now.add(const Duration(minutes: 20));
      await tester.tap(find.text('Jetzt'));
      expect(got, DateTime(2026, 11, 29, 14, 50));
      await tester.tap(find.text('vor 1 Std'));
      expect(got, DateTime(2026, 11, 29, 13, 50));
    });

    testWidgets('the chip matching the value (±1 min) is selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(DateTime(2026, 11, 29, 13, 31), now, (_) {}),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('vor 1 Std')),
        matchesSemantics(
          label: 'vor 1 Std',
          isButton: true,
          isSelected: true,
          isEnabled: true,
          hasEnabledState: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );
      final other = tester.getSemantics(find.bySemanticsLabel('Jetzt'));
      expect(other.flagsCollection.isSelected, isNot(true));
      handle.dispose();
    });

    testWidgets('a value 2 min off selects nothing', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(DateTime(2026, 11, 29, 14, 28), now, (_) {}),
      );
      for (final l in ['Jetzt', 'vor 1 Std', 'vor 3 Std', 'Gestern']) {
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(l))
              .flagsCollection
              .isSelected,
          isNot(true),
        );
      }
      handle.dispose();
    });

    testWidgets('tap targets are at least 48 high', (tester) async {
      await tester.pumpWidget(_host(now, now, (_) {}));
      for (final l in ['Jetzt', 'vor 1 Std', 'vor 3 Std', 'Gestern']) {
        final size = tester.getSize(
          find
              .ancestor(of: find.text(l), matching: find.byType(ConstrainedBox))
              .first,
        );
        expect(size.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('chips before yesterday 00:00 or in the future are hidden', (
      tester,
    ) async {
      // Filter is on the computed value; exercised through the helper.
      expect(isQuickTimeAllowed(DateTime(2026, 11, 28), now), isTrue);
      expect(isQuickTimeAllowed(DateTime(2026, 11, 27, 23, 59), now), isFalse);
      expect(isQuickTimeAllowed(now, now), isTrue);
      expect(
        isQuickTimeAllowed(now.add(const Duration(minutes: 1)), now),
        isFalse,
      );
    });
  });

  group('DateTimeChips quick times', () {
    testWidgets('shown by default, hidden with showQuickTimes: false', (
      tester,
    ) async {
      final v = DateTime(2026, 11, 29, 14, 30);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DateTimeChips(value: v, onChanged: (_) {}),
          ),
        ),
      );
      expect(find.text('Jetzt'), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DateTimeChips(
              value: v,
              onChanged: (_) {},
              showQuickTimes: false,
            ),
          ),
        ),
      );
      expect(find.text('Jetzt'), findsNothing);
    });
  });
}
