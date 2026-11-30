import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/alternative_choice.dart';
import 'package:belly_buddy/models/replacement_ingredient.dart';
import 'package:belly_buddy/providers/alternative_choices_provider.dart';
import 'package:belly_buddy/screens/dashboard/widgets/tried_follow_up_sheet.dart';
import 'package:belly_buddy/screens/ingredient_suggestions/widgets/alternative_feedback_sheet.dart';

import '../../../helpers/riverpod_helpers.dart';

final _kiwi = AlternativeChoice(
  id: 'c1',
  ingredientId: 'i-banane',
  ingredientName: 'Banane',
  replacementId: 'r-kiwi',
  replacementName: 'Kiwi',
  kind: AlternativeChoiceKind.tryIt,
  createdAt: DateTime.utc(2026, 11, 18),
  chosenAt: DateTime.utc(2026, 11, 18),
);

class _Choices extends AlternativeChoicesNotifier {
  _Choices({this.ok = true});

  final bool ok;
  final chosen = <(String, String, String, AlternativeChoiceKind)>[];

  @override
  Future<List<AlternativeChoice>> build() async => [_kiwi];

  @override
  Future<bool> choose({
    required String ingredientId,
    required String ingredientName,
    required ReplacementIngredient replacement,
    required AlternativeChoiceKind kind,
  }) async {
    chosen.add((ingredientId, replacement.id, replacement.name, kind));
    return ok;
  }
}

Future<_Choices> _pump(WidgetTester tester, {bool ok = true}) async {
  final choices = _Choices(ok: ok);
  await tester.pumpWithProviders(
    Scaffold(
      body: Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => followUpTried(context, ref, choice: _kiwi),
          child: const Text('ask'),
        ),
      ),
    ),
    overrides: [alternativeChoicesProvider.overrideWith(() => choices)],
  );
  await tester.tap(find.text('ask'));
  await tester.pumpAndSettle();
  return choices;
}

void main() {
  testWidgets('the Buddy asks with the pair; three answers, 48 tall', (
    tester,
  ) async {
    await _pump(tester);
    expect(
      find.text('Du hast Kiwi statt Banane probiert. Wie war\'s?'),
      findsWidgets,
    );
    for (final key in [
      TriedFollowUpSheet.fitsKey,
      TriedFollowUpSheet.skipKey,
      TriedFollowUpSheet.notYetKey,
    ]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
    }
    expect(find.text('Passt für mich'), findsOneWidget);
    expect(find.text('Passt nicht für mich'), findsOneWidget);
    expect(find.text('Weiß noch nicht'), findsOneWidget);
  });

  for (final (key, kind) in [
    (TriedFollowUpSheet.fitsKey, AlternativeChoiceKind.fits),
    (TriedFollowUpSheet.skipKey, AlternativeChoiceKind.skip),
  ]) {
    testWidgets('$kind is stored for the pair', (tester) async {
      final choices = await _pump(tester);
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      expect(choices.chosen, [('i-banane', 'r-kiwi', 'Kiwi', kind)]);
      expect(find.byType(TriedFollowUpSheet), findsNothing);
    });
  }

  testWidgets('„Weiß noch nicht" stores nothing', (tester) async {
    final choices = await _pump(tester);
    await tester.tap(find.byKey(TriedFollowUpSheet.notYetKey));
    await tester.pumpAndSettle();
    expect(choices.chosen, isEmpty);
    expect(find.byType(TriedFollowUpSheet), findsNothing);
  });

  testWidgets('a failed write says so', (tester) async {
    await _pump(tester, ok: false);
    await tester.tap(find.byKey(TriedFollowUpSheet.fitsKey));
    await tester.pumpAndSettle();
    expect(find.text(AlternativeVerdictCopy.failed), findsOneWidget);
  });

  testWidgets('at 200 % text nothing overflows', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(TriedFollowUpSheet), findsOneWidget);
  });
}
