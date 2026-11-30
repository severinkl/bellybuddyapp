import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/config/app_theme.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/entry_way_options.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 360, child: child)),
);

/// The options: each fills one [Expanded] slot of the row.
final _options = find.descendant(
  of: find.byType(EntryWayOptions),
  matching: find.byType(Expanded),
);

/// The round fill behind [label]'s icon.
Color? _fillOf(WidgetTester tester, String label) {
  final option = find.ancestor(
    of: find.text(label),
    matching: find.byType(Expanded),
  );
  final circle = tester
      .widgetList<Container>(
        find.descendant(of: option, matching: find.byType(Container)),
      )
      .map((c) => c.decoration)
      .whereType<BoxDecoration>()
      .firstWhere((d) => d.shape == BoxShape.circle);
  return circle.color;
}

void main() {
  testWidgets('one row of four equal round options „Kamera", „Galerie", '
      '„Barcode", „Rezept"; each fires its own action', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      _wrap(
        EntryWayOptions(
          onPhoto: () => tapped.add('kamera'),
          onGallery: () => tapped.add('galerie'),
          onRecipe: () => tapped.add('rezept'),
          onBarcode: () => tapped.add('barcode'),
        ),
      ),
    );
    final labels = ['Kamera', 'Galerie', 'Barcode', 'Rezept'];
    for (final label in labels) {
      await tester.tap(find.text(label));
    }
    expect(tapped, ['kamera', 'galerie', 'barcode', 'rezept']);

    // One row, left to right in that order.
    final tops = {for (final l in labels) tester.getCenter(find.text(l)).dy};
    expect(tops, hasLength(1));
    final xs = [for (final l in labels) tester.getCenter(find.text(l)).dx];
    expect(xs, orderedEquals([...xs]..sort()));

    final widths = {
      for (final option in tester.widgetList<Expanded>(_options))
        tester.getSize(find.byWidget(option)).width,
    };
    expect(widths, hasLength(1), reason: 'equal options');
    expect(widths.single, closeTo(360 / 4, 1));
  });

  testWidgets('„Kamera" is the primary green; the others share the neutral '
      'fill', (tester) async {
    await tester.pumpWidget(
      _wrap(
        EntryWayOptions(
          onPhoto: () {},
          onGallery: () {},
          onRecipe: () {},
          onBarcode: () {},
        ),
      ),
    );
    expect(_fillOf(tester, 'Kamera'), AppTheme.primary);
    for (final label in ['Galerie', 'Barcode', 'Rezept']) {
      expect(_fillOf(tester, label), AppTheme.muted, reason: label);
    }
  });

  testWidgets('without saved recipes the row spreads three evenly', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        EntryWayOptions(onPhoto: () {}, onGallery: () {}, onBarcode: () {}),
      ),
    );
    expect(find.text('Rezept'), findsNothing);
    expect(_options, findsNWidgets(3));
    expect(tester.getSize(_options.first).width, closeTo(360 / 3, 1));
  });

  testWidgets('each option is a named button, at least 48 × 48; disabled '
      'ones say so', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        EntryWayOptions(
          onPhoto: () {},
          onGallery: () {},
          onRecipe: () {},
          onBarcode: () {},
          enabled: false,
        ),
      ),
    );
    for (final label in [
      'Foto aufnehmen',
      'Foto aus der Galerie',
      'Rezept wählen',
      'Barcode scannen oder suchen',
    ]) {
      final node = find.bySemanticsLabel(label);
      expect(node, findsOneWidget, reason: label);
      final size = tester.getSize(node);
      expect(size.width, greaterThanOrEqualTo(48), reason: label);
      expect(size.height, greaterThanOrEqualTo(48), reason: label);
      expect(
        tester.getSemantics(node),
        isSemantics(
          label: label,
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
    }
    handle.dispose();
  });
}
