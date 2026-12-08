import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/widgets/common/bb_tap_area.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

void main() {
  const tapKey = Key('tap');

  testWidgets('a child narrower than the area is centred, or sits at '
      'tapAlignment', (tester) async {
    Widget area(AlignmentGeometry? alignment) => SizedBox(
      width: 200,
      child: alignment == null
          ? BbTapArea(onTap: () {}, child: const Text('x'))
          : BbTapArea(
              onTap: () {},
              tapAlignment: alignment,
              child: const Text('x'),
            ),
    );

    await tester.pumpWidget(_host(area(null)));
    final left = tester.getTopLeft(find.byType(BbTapArea)).dx;
    expect(tester.getTopLeft(find.text('x')).dx, greaterThan(left + 50));

    await tester.pumpWidget(_host(area(AlignmentDirectional.centerStart)));
    expect(tester.getTopLeft(find.text('x')).dx, left);
  });

  testWidgets('one named, selected button with a 48×48 hit area', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      _host(
        BbTapArea(
          tapKey: tapKey,
          label: 'Wasser',
          value: 'neu',
          selected: true,
          exclusive: true,
          excludeChild: true,
          onTap: () => taps++,
          child: const SizedBox(width: 16, height: 16, child: Text('x')),
        ),
      ),
    );

    expect(
      tester.getSize(find.byKey(tapKey)),
      const Size.square(AppConstants.minTapTarget),
    );
    expect(
      tester.getSemantics(find.byType(BbTapArea)),
      isSemantics(
        label: 'Wasser',
        value: 'neu',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
      ),
    );
    // The hit area's edge counts too, not just the child.
    await tester.tapAt(
      tester.getTopLeft(find.byKey(tapKey)) + const Offset(1, 1),
    );
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('is named by its text unless excluded; disabled without onTap', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const BbTapArea(
          tapTarget: false,
          expanded: false,
          onTap: null,
          child: Text('Passwort ändern'),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(BbTapArea)),
      isSemantics(
        label: 'Passwort ändern',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasExpandedState: true,
        isExpanded: false,
        isInMutuallyExclusiveGroup: false,
      ),
    );
    // Without the tap target the hit area is just the text.
    expect(
      tester.getSize(find.byType(GestureDetector)).height,
      lessThan(AppConstants.minTapTarget),
    );
    handle.dispose();
  });

  testWidgets('hint reaches the semantics node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const BbTapArea(
          label: 'Glas, 250 ml',
          hint: 'Wähle zuerst ein Getränk.',
          onTap: null,
          child: SizedBox(width: 16, height: 16),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(BbTapArea)),
      isSemantics(
        label: 'Glas, 250 ml',
        hint: 'Wähle zuerst ein Getränk.',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    handle.dispose();
  });
}
