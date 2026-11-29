import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/widgets/common/bb_slider.dart';

import '../helpers/riverpod_helpers.dart';

void main() {
  group('BbSlider', () {
    testWidgets('renders Slider widget', (tester) async {
      await tester.pumpWithProviders(
        Scaffold(body: BbSlider(value: 3, onChanged: (_) {})),
      );
      expect(find.byType(Slider), findsOneWidget);
    });

    testWidgets('renders leftLabel, centerLabel and rightLabel', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        Scaffold(
          body: BbSlider(
            value: 3,
            onChanged: (_) {},
            leftLabel: 'Wenig',
            centerLabel: 'Mittel',
            rightLabel: 'Viel',
          ),
        ),
      );
      expect(find.text('Wenig'), findsOneWidget);
      expect(find.text('Mittel'), findsOneWidget);
      expect(find.text('Viel'), findsOneWidget);
    });

    testWidgets('slider has correct initial value', (tester) async {
      await tester.pumpWithProviders(
        Scaffold(body: BbSlider(value: 4, onChanged: (_) {})),
      );
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 4.0);
    });

    testWidgets('does not show label text when no labels provided', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        Scaffold(body: BbSlider(value: 2, onChanged: (_) {})),
      );
      // The Padding widget for labels should not appear when all labels are null
      expect(find.text('Wenig'), findsNothing);
      expect(find.text('Mittel'), findsNothing);
      expect(find.text('Viel'), findsNothing);
    });

    testWidgets('an unset value shows no knob and says nicht eingestellt', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        Scaffold(
          body: BbSlider(
            value: null,
            variant: SliderVariant.danger,
            onChanged: (_) {},
          ),
        ),
      );
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 1.0);
      final theme = tester.widget<SliderTheme>(find.byType(SliderTheme));
      expect(theme.data.thumbShape, isNot(isA<RoundSliderThumbShape>()));
      expect(find.text('nicht eingestellt'), findsOneWidget);
    });

    testWidgets('set and unset thumbs both take sliderThumbRadius, so the '
        'track keeps its length', (tester) async {
      for (final value in [null, 3]) {
        await tester.pumpWithProviders(
          Scaffold(
            body: BbSlider(value: value, onChanged: (_) {}),
          ),
        );
        final shape = tester
            .widget<SliderTheme>(find.byType(SliderTheme))
            .data
            .thumbShape!;
        expect(
          shape.getPreferredSize(true, false),
          const Size.fromRadius(AppConstants.sliderThumbRadius),
          reason: '$value',
        );
      }
    });

    testWidgets('a set value shows the knob and no caption', (tester) async {
      await tester.pumpWithProviders(
        Scaffold(body: BbSlider(value: 1, onChanged: (_) {})),
      );
      final theme = tester.widget<SliderTheme>(find.byType(SliderTheme));
      expect(theme.data.thumbShape, isA<RoundSliderThumbShape>());
      expect(find.text('nicht eingestellt'), findsNothing);
    });

    testWidgets('an unset slider is spoken as nicht eingestellt', (
      tester,
    ) async {
      await tester.pumpWithProviders(
        Scaffold(
          body: BbSlider(
            value: null,
            onChanged: (_) {},
            semanticLabel: 'traurig',
          ),
        ),
      );
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.semanticFormatterCallback!(1), 'nicht eingestellt');
      expect(slider.semanticFormatterCallback!(3), '3 von 5');
    });

    testWidgets('an unset value reports even the start value', (tester) async {
      int? changed;
      await tester.pumpWithProviders(
        Scaffold(
          body: SizedBox(
            width: 300,
            child: BbSlider(value: null, onChanged: (v) => changed = v),
          ),
        ),
      );
      await tester.tapAt(
        tester.getTopLeft(find.byType(Slider)) + const Offset(24, 24),
      );
      await tester.pump();
      expect(changed, 1);
    });
  });
}
