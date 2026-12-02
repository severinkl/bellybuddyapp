import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/product.dart';
import 'package:belly_buddy/screens/trackers/meal/widgets/product_ingredients_hint.dart';
import 'package:belly_buddy/services/photo_picker.dart';

import '../../../../helpers/fake_photo_picker.dart';

Widget _hint({
  required ProductIngredientSource source,
  bool busy = false,
  bool enabled = true,
  FakePhotoPicker? picker,
  Future<void> Function(Uint8List, String)? onPhoto,
}) => ProviderScope(
  overrides: [
    photoPickerProvider.overrideWithValue(picker ?? FakePhotoPicker()),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: ProductIngredientsHint(
        source: source,
        busy: busy,
        enabled: enabled,
        onPhoto: onPhoto ?? (_, _) async {},
      ),
    ),
  ),
);

void main() {
  testWidgets('similar: typical-ingredients text and the photo button', (
    tester,
  ) async {
    await tester.pumpWidget(_hint(source: ProductIngredientSource.similar));
    expect(find.text('Typische Zutaten – bitte prüfen'), findsOneWidget);
    expect(find.text('Zutatenliste fotografieren'), findsOneWidget);
    expect(find.byIcon(Icons.camera_alt), findsOneWidget);
  });

  testWidgets('none: asks to add ingredients', (tester) async {
    await tester.pumpWidget(_hint(source: ProductIngredientSource.none));
    expect(find.text('Zutaten bitte ergänzen'), findsOneWidget);
    expect(find.text('Typische Zutaten – bitte prüfen'), findsNothing);
  });

  testWidgets('a picked photo goes to onPhoto, taken at label resolution', (
    tester,
  ) async {
    final picker = FakePhotoPicker(
      result: MemoryXFile(Uint8List.fromList([1, 2]), 'liste.jpg'),
    );
    Uint8List? gotBytes;
    String? gotName;
    await tester.pumpWidget(
      _hint(
        source: ProductIngredientSource.similar,
        picker: picker,
        onPhoto: (bytes, name) async {
          gotBytes = bytes;
          gotName = name;
        },
      ),
    );
    await tester.tap(find.text('Zutatenliste fotografieren'));
    await tester.pumpAndSettle();
    expect(picker.picks.single.source, ImageSource.camera);
    expect(picker.picks.single.maxWidth, PhotoPicker.labelMaxWidth);
    expect(PhotoPicker.labelMaxWidth, greaterThan(PhotoPicker.mealMaxWidth));
    expect(gotBytes, Uint8List.fromList([1, 2]));
    expect(gotName, 'liste.jpg');
  });

  testWidgets('gallery fallback picks from the gallery', (tester) async {
    final picker = FakePhotoPicker();
    await tester.pumpWidget(
      _hint(
        source: ProductIngredientSource.similar,
        picker: picker,
        onPhoto: (_, _) async => fail('cancelled'),
      ),
    );
    await tester.tap(find.text('Aus der Galerie'));
    await tester.pumpAndSettle();
    expect(picker.picks.single.source, ImageSource.gallery);
  });

  testWidgets('busy: a spinner shows, no buttons', (tester) async {
    await tester.pumpWidget(
      _hint(source: ProductIngredientSource.similar, busy: true),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Zutatenliste fotografieren'), findsNothing);
    expect(find.text('Aus der Galerie'), findsNothing);
  });

  testWidgets('disabled: both buttons rest', (tester) async {
    final picker = FakePhotoPicker();
    await tester.pumpWidget(
      _hint(
        source: ProductIngredientSource.similar,
        enabled: false,
        picker: picker,
      ),
    );
    await tester.tap(find.text('Zutatenliste fotografieren'));
    await tester.tap(find.text('Aus der Galerie'));
    await tester.pump();
    expect(picker.picks, isEmpty);
  });

  testWidgets('denied camera access names the label as the purpose', (
    tester,
  ) async {
    final picker = FakePhotoPicker(
      error: PlatformException(code: 'camera_access_denied'),
    );
    await tester.pumpWidget(
      _hint(source: ProductIngredientSource.similar, picker: picker),
    );
    await tester.tap(find.text('Zutatenliste fotografieren'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('um die Zutatenliste zu fotografieren'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aus der Galerie'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('ein Bild der Zutatenliste auszuwählen'),
      findsOneWidget,
    );
  });
}
