import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/product.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/product_ingredients_hint.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

/// A picked photo held in memory (a path-less [XFile] has no name here).
class _MemoryXFile implements XFile {
  _MemoryXFile(this._bytes, this.name);

  final Uint8List _bytes;

  @override
  final String name;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('similar: typical-ingredients text and the photo button', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        ProductIngredientsHint(
          source: ProductIngredientSource.similar,
          busy: false,
          onPhoto: (_, _) async {},
        ),
      ),
    );
    expect(find.text('Typische Zutaten – bitte prüfen'), findsOneWidget);
    expect(find.text('Zutatenliste fotografieren'), findsOneWidget);
    expect(find.byIcon(Icons.camera_alt), findsOneWidget);
  });

  testWidgets('none: asks to add ingredients', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ProductIngredientsHint(
          source: ProductIngredientSource.none,
          busy: false,
          onPhoto: (_, _) async {},
        ),
      ),
    );
    expect(find.text('Zutaten bitte ergänzen'), findsOneWidget);
    expect(find.text('Typische Zutaten – bitte prüfen'), findsNothing);
  });

  testWidgets('a picked photo goes to onPhoto with bytes and name', (
    tester,
  ) async {
    Uint8List? gotBytes;
    String? gotName;
    ImageSource? asked;
    await tester.pumpWidget(
      _wrap(
        ProductIngredientsHint(
          source: ProductIngredientSource.similar,
          busy: false,
          pickImage: (source) async {
            asked = source;
            return _MemoryXFile(Uint8List.fromList([1, 2]), 'liste.jpg');
          },
          onPhoto: (bytes, name) async {
            gotBytes = bytes;
            gotName = name;
          },
        ),
      ),
    );
    await tester.tap(find.text('Zutatenliste fotografieren'));
    await tester.pumpAndSettle();
    expect(asked, ImageSource.camera);
    expect(gotBytes, Uint8List.fromList([1, 2]));
    expect(gotName, 'liste.jpg');
  });

  testWidgets('gallery fallback picks from the gallery', (tester) async {
    ImageSource? asked;
    await tester.pumpWidget(
      _wrap(
        ProductIngredientsHint(
          source: ProductIngredientSource.similar,
          busy: false,
          pickImage: (source) async {
            asked = source;
            return null;
          },
          onPhoto: (_, _) async => fail('cancelled'),
        ),
      ),
    );
    await tester.tap(find.text('Aus der Galerie'));
    await tester.pumpAndSettle();
    expect(asked, ImageSource.gallery);
  });

  testWidgets('busy: a spinner shows, no buttons', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ProductIngredientsHint(
          source: ProductIngredientSource.similar,
          busy: true,
          onPhoto: (_, _) async {},
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Zutatenliste fotografieren'), findsNothing);
    expect(find.text('Aus der Galerie'), findsNothing);
  });

  testWidgets('disabled: both buttons rest', (tester) async {
    var picks = 0;
    await tester.pumpWidget(
      _wrap(
        ProductIngredientsHint(
          source: ProductIngredientSource.similar,
          busy: false,
          enabled: false,
          pickImage: (_) async {
            picks++;
            return null;
          },
          onPhoto: (_, _) async {},
        ),
      ),
    );
    await tester.tap(find.text('Zutatenliste fotografieren'));
    await tester.tap(find.text('Aus der Galerie'));
    await tester.pump();
    expect(picks, 0);
  });
}
