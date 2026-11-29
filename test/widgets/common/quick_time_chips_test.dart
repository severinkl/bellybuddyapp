import 'package:belly_buddy/widgets/common/quick_time_chips.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(DateTime value, DateTime now, ValueChanged<DateTime> on) =>
    MaterialApp(
      home: Scaffold(
        body: QuickTimeChips(value: value, onChanged: on, now: now),
      ),
    );

void main() {
  group('quickTimeValue', () {
    final now = DateTime(2026, 11, 29, 14, 30);

    test('now, 1 h, 3 h, yesterday', () {
      expect(quickTimeValue(QuickTime.now, now), now);
      expect(
        quickTimeValue(QuickTime.oneHourAgo, now),
        DateTime(2026, 11, 29, 13, 30),
      );
      expect(
        quickTimeValue(QuickTime.threeHoursAgo, now),
        DateTime(2026, 11, 29, 11, 30),
      );
      expect(
        quickTimeValue(QuickTime.yesterday, now),
        DateTime(2026, 11, 28, 14, 30),
      );
    });

    test('Gestern at 00:30 is yesterday 00:30, not two days back', () {
      expect(
        quickTimeValue(QuickTime.yesterday, DateTime(2026, 11, 29, 0, 30)),
        DateTime(2026, 11, 28, 0, 30),
      );
    });

    test('vor 3 Std at 01:00 is yesterday 22:00', () {
      expect(
        quickTimeValue(QuickTime.threeHoursAgo, DateTime(2026, 11, 29, 1)),
        DateTime(2026, 11, 28, 22),
      );
    });

    test('Gestern across a month boundary', () {
      expect(
        quickTimeValue(QuickTime.yesterday, DateTime(2026, 12, 1, 9, 5)),
        DateTime(2026, 11, 30, 9, 5),
      );
    });

    test('DST day: vor 1 Std is wall-clock minus one hour', () {
      // 2026-03-29 is the spring-forward day in Europe; no zone math.
      expect(
        quickTimeValue(QuickTime.oneHourAgo, DateTime(2026, 3, 29, 3, 15)),
        DateTime(2026, 3, 29, 2, 15),
      );
      expect(
        quickTimeValue(QuickTime.yesterday, DateTime(2026, 3, 29, 12)),
        DateTime(2026, 3, 28, 12),
      );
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
}
