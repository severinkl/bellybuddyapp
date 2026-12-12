import 'dart:ui' show SemanticsFlag;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:belly_buddy/config/constants.dart';
import 'package:belly_buddy/models/diary_entry.dart';
import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/screens/diary/widgets/detail_sheets/gut_feeling_detail.dart';
import 'package:belly_buddy/screens/diary/widgets/detail_sheets/gut_feeling_edit_state.dart';
import 'package:belly_buddy/screens/diary/widgets/diary_entry_card.dart';
import 'package:belly_buddy/widgets/buddy/need_icon.dart';
import 'package:belly_buddy/services/buddy/daily_care.dart';
import 'package:belly_buddy/utils/gut_feeling_rating.dart';

import '../../../../helpers/riverpod_helpers.dart';

GutFeelingEntry _gut({
  int bloating = 1,
  int gas = 1,
  int cramps = 1,
  int fullness = 1,
  int? stress,
}) => GutFeelingEntry(
  id: 'gut-1',
  trackedAt: DateTime(2026, 11, 22, 12),
  bloating: bloating,
  gas: gas,
  cramps: cramps,
  fullness: fullness,
  stress: stress,
);

GutFeelingEditState _editState(GutFeelingEntry gut) =>
    GutFeelingEditState.fromEntry(
      gut,
      onBloatingChanged: (_) {},
      onGasChanged: (_) {},
      onCrampsChanged: (_) {},
      onFullnessChanged: (_) {},
      onStressChanged: (_) {},
      onHappinessChanged: (_) {},
      onEnergyChanged: (_) {},
      onFocusChanged: (_) {},
      onBodyFeelChanged: (_) {},
      onNotesChanged: (_) {},
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE', null);
  });

  Future<void> pumpDetail(
    WidgetTester tester,
    GutFeelingEntry gut, {
    GutFeelingEditState? editState,
  }) => tester.pumpWithProviders(
    Scaffold(
      body: SingleChildScrollView(
        child: GutFeelingDetail(
          gut: gut,
          isEditing: editState != null,
          editState: editState,
        ),
      ),
    ),
  );

  group('GutFeelingDetail', () {
    testWidgets('editing: VoiceOver reads each slider by its name and as '
        '„N von 5"', (tester) async {
      final semantics = tester.ensureSemantics();
      final gut = _gut(bloating: 3);
      await pumpDetail(tester, gut, editState: _editState(gut));
      await tester.pumpAndSettle();

      final node = find.semantics
          .byFlag(SemanticsFlag.isSlider)
          .evaluate()
          .first;
      expect(node.label, AppConstants.gutFeelingSymptoms[0]);
      expect(node.value, '3 von 5');
      expect(node.value, isNot(contains('%')));
      semantics.dispose();
    });

    testWidgets(
      'one screen: no tab selector, the symptoms and a Stimmung row',
      (tester) async {
        final gut = _gut(bloating: 3);
        await pumpDetail(tester, gut, editState: _editState(gut));

        expect(find.text('Bauchgefühl'), findsNothing);
        expect(find.text('Stimmung'), findsNothing);
        expect(find.byType(Slider), findsNWidgets(4));
        expect(find.text('Stimmung (optional)'), findsOneWidget);
      },
    );

    testWidgets('editing an entry with a mood opens the Stimmung row', (
      tester,
    ) async {
      final gut = _gut(stress: 2);
      await pumpDetail(tester, gut, editState: _editState(gut));
      await tester.pump();

      expect(find.byType(Slider), findsNWidgets(9));
    });

    testWidgets('editing an entry without a mood keeps the Stimmung row '
        'closed', (tester) async {
      final gut = _gut();
      await pumpDetail(tester, gut, editState: _editState(gut));
      await tester.pump();

      expect(find.byType(Slider), findsNWidgets(4));
      await tester.tap(find.text('Stimmung (optional)'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Slider), findsNWidgets(9));
    });

    testWidgets('viewing an entry with a mood shows its values', (
      tester,
    ) async {
      await pumpDetail(tester, _gut(stress: 4));
      expect(find.text('4 / 5'), findsOneWidget);
    });

    testWidgets('viewing an entry without a mood keeps the row closed', (
      tester,
    ) async {
      await pumpDetail(tester, _gut());
      await tester.pump();
      expect(find.text('Keine Stimmungsdaten eingetragen'), findsNothing);
      expect(find.text('Stimmung (optional)'), findsOneWidget);
    });

    testWidgets('shows the level and the strongest symptom, no average', (
      tester,
    ) async {
      await pumpDetail(tester, _gut(bloating: 3));

      expect(find.text('Mittel'), findsOneWidget);
      expect(find.text('Stärkstes Symptom: 3 von 5'), findsOneWidget);
      expect(find.textContaining('5.0'), findsNothing);
      expect(find.textContaining('5,0'), findsNothing);
    });

    testWidgets('Krämpfe 5 and Völlegefühl 5 read as Schlecht', (tester) async {
      await pumpDetail(tester, _gut(cramps: 5, fullness: 5));

      expect(find.text('Schlecht'), findsOneWidget);
      expect(find.text('Stärkstes Symptom: 5 von 5'), findsOneWidget);
    });

    testWidgets('no symptom reads as Sehr gut, without complaints', (
      tester,
    ) async {
      await pumpDetail(tester, _gut(stress: 5));

      expect(find.text('Sehr gut'), findsOneWidget);
      expect(find.text('Keine Beschwerden'), findsOneWidget);
    });

    testWidgets('while editing, the rating follows the edited values', (
      tester,
    ) async {
      final stored = _gut();
      await pumpDetail(
        tester,
        stored,
        editState: _editState(stored.copyWith(gas: 4)),
      );

      expect(find.text('Schlecht'), findsOneWidget);
      expect(find.text('Stärkstes Symptom: 4 von 5'), findsOneWidget);
    });

    testWidgets('while editing, an unset mood reads „nicht eingestellt"', (
      tester,
    ) async {
      final stored = _gut(stress: 2);
      await pumpDetail(tester, stored, editState: _editState(stored));
      await tester.pump();

      expect(find.text('2 / 5'), findsOneWidget);
      expect(find.text('nicht eingestellt'), findsNWidgets(4));
    });

    testWidgets('the edit rows fit the sheet of a 402 pt phone', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(354, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final stored = _gut(cramps: 3);
      await pumpDetail(tester, stored, editState: _editState(stored));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Stimmung (optional)'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('nicht eingestellt'), findsNWidgets(5));
    });
  });

  group('DiaryEntryCard', () {
    testWidgets('a hard day shows the sad belly icon', (tester) async {
      final gut = _gut(cramps: 5, fullness: 5);
      await tester.pumpWithProviders(
        Scaffold(
          body: DiaryEntryCard(
            entry: DiaryEntry(
              id: gut.id,
              type: DiaryEntryType.gutFeeling,
              trackedAt: gut.trackedAt,
              title: 'Bauchgefühl',
              subtitle: '',
              data: GutFeelingDiaryData(gut),
            ),
            onTap: () {},
          ),
        ),
      );

      final icon = tester.widget<NeedIcon>(find.byType(NeedIcon));
      expect(icon.need, CareNeed.gutFeeling);
      expect(icon.gutFeeling, GutFeelingRatingLevel.schlecht);
    });
  });
}
