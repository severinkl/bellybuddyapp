import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/screens/settings/widgets/quiet_hours_sheet.dart';

import '../../helpers/time_picker.dart';

void main() {
  ({String start, String end})? result;
  var closed = false;

  Future<void> open(
    WidgetTester tester, {
    String start = '22:00',
    String end = '07:00',
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    result = null;
    closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await showQuietHoursSheet(
                    context,
                    start: start,
                    end: end,
                  );
                  closed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows „Ruhezeiten" with its start and end', (tester) async {
    await open(tester);

    expect(find.text('Ruhezeiten'), findsOneWidget);
    expect(find.text('Von'), findsOneWidget);
    expect(find.text('Bis'), findsOneWidget);
    expect(find.text('22:00'), findsOneWidget);
    expect(find.text('07:00'), findsOneWidget);
    expect(
      find.text('In dieser Zeit erinnern wir dich nicht.'),
      findsOneWidget,
    );
  });

  testWidgets('picks start and end; „Speichern" returns both', (tester) async {
    await open(tester);

    await tester.tap(find.byKey(QuietHoursSheet.startKey));
    await tester.pumpAndSettle();
    await enterTimeInPicker(tester, 21, 30, confirm: 'OK');
    await tester.tap(find.byKey(QuietHoursSheet.endKey));
    await tester.pumpAndSettle();
    await enterTimeInPicker(tester, 6, 45, confirm: 'OK');
    expect(find.text('21:30'), findsOneWidget);
    expect(find.text('06:45'), findsOneWidget);

    await tester.tap(find.byKey(QuietHoursSheet.saveKey));
    await tester.pumpAndSettle();

    expect(closed, isTrue);
    expect(result, (start: '21:30', end: '06:45'));
  });

  testWidgets('dismissed: nothing returned', (tester) async {
    await open(tester);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(closed, isTrue);
    expect(result, isNull);
  });

  testWidgets('meets the tap target, label and contrast guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    expect(
      tester.getSemantics(find.byKey(QuietHoursSheet.startKey)),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        label: 'Von',
        value: '22:00',
      ),
    );
    handle.dispose();
  });
}
