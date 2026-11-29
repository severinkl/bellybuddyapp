import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/screens/trackers/meal/widgets/entry_way_tiles.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: SizedBox(width: 360, child: child)),
);

/// The tiles: each fills one [Expanded] slot of the row.
final _tiles = find.descendant(
  of: find.byType(EntryWayTiles),
  matching: find.byType(Expanded),
);

void main() {
  testWidgets('four equal tiles „Foto", „Galerie", „Rezept", „Barcode"; '
      'each fires its own action', (tester) async {
    final tapped = <String>[];
    await tester.pumpWidget(
      _wrap(
        EntryWayTiles(
          onPhoto: () => tapped.add('foto'),
          onGallery: () => tapped.add('galerie'),
          onRecipe: () => tapped.add('rezept'),
          onBarcode: () => tapped.add('barcode'),
        ),
      ),
    );
    for (final label in ['Foto', 'Galerie', 'Rezept', 'Barcode']) {
      await tester.tap(find.text(label));
    }
    expect(tapped, ['foto', 'galerie', 'rezept', 'barcode']);

    final widths = {
      for (final tile in tester.widgetList<Expanded>(_tiles))
        tester.getSize(find.byWidget(tile)).width,
    };
    expect(widths, hasLength(1), reason: 'equal tiles');
    expect(widths.single, closeTo(360 / 4, 8));
  });

  testWidgets('without saved recipes the row reflows to three', (tester) async {
    await tester.pumpWidget(
      _wrap(EntryWayTiles(onPhoto: () {}, onGallery: () {}, onBarcode: () {})),
    );
    expect(find.text('Rezept'), findsNothing);
    expect(_tiles, findsNWidgets(3));
    final width = tester.getSize(_tiles.first).width;
    expect(width, greaterThan(360 / 4 + 8));
    expect(width, closeTo(360 / 3, 8));
  });

  testWidgets('each tile is a named button, at least 48 × 48; disabled ones '
      'say so', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _wrap(
        EntryWayTiles(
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
