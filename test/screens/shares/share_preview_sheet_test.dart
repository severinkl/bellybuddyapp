import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:belly_buddy/models/data_share.dart';
import 'package:belly_buddy/models/drink_entry.dart';
import 'package:belly_buddy/models/gut_feeling_entry.dart';
import 'package:belly_buddy/models/meal_entry.dart';
import 'package:belly_buddy/models/toilet_entry.dart';
import 'package:belly_buddy/providers/buddy_provider.dart';
import 'package:belly_buddy/providers/share_preview_provider.dart';
import 'package:belly_buddy/screens/shares/share_preview_lines.dart';
import 'package:belly_buddy/screens/shares/widgets/share_terms.dart';
import 'package:belly_buddy/screens/shares/widgets/share_preview_sheet.dart';
import 'package:belly_buddy/services/entry_query_service.dart';
import 'package:belly_buddy/utils/diary_helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE', null));

  const everything = ShareCategories(
    meals: true,
    drinks: true,
    gut: true,
    toilet: true,
    patterns: true,
    photos: true,
  );
  final day = DateTime(2026, 11, 25);

  final entries = DiaryHelpers.buildEntries(
    EntryQueryResult(
      meals: [
        MealEntry(
          id: 'm1',
          trackedAt: DateTime(2026, 11, 25, 12),
          title: 'Pasta',
          ingredients: const ['Nudeln', ' '],
          imageUrl: 'u1/pasta.jpg',
        ),
      ],
      toiletEntries: [
        ToiletEntry(
          id: 't1',
          trackedAt: DateTime(2026, 11, 25, 7),
          stoolType: 4,
        ),
      ],
      gutFeelings: [
        GutFeelingEntry(
          id: 'g1',
          trackedAt: DateTime(2026, 11, 25, 12),
          bloating: 3,
          gas: 1,
          cramps: 2,
          fullness: 1,
          stress: 2,
          focus: 4,
          notes: '  ',
        ),
      ],
      drinks: [
        DrinkEntry(
          id: 'd1',
          trackedAt: DateTime(2026, 11, 25, 7, 30),
          drinkId: 'x',
          drinkName: 'Tee',
          amountMl: 250,
          notes: 'heiß',
        ),
      ],
    ),
  );

  group('sharePreviewLines', () {
    test('by time, meal before gut at one time, like core', () {
      final lines = sharePreviewLines(entries, everything);
      expect(
        [for (final l in lines) '${l.time} ${l.kind}'],
        ['07:00 Klo', '07:30 Getränk', '12:00 Mahlzeit', '12:00 Bauchgefühl'],
      );
      expect(lines[0].detail, 'Weich');
      expect(lines[1].detail, 'Tee, 250 ml');
      expect(lines[1].notes, 'heiß');
      expect(lines[2].detail, 'Pasta\nNudeln');
      expect(lines[2].imageUrl, 'u1/pasta.jpg');
      expect(
        lines[3].detail,
        'Mittel · Blähbauch (3/5) · Krämpfe (2/5) · Stimmung: Stress 2/5, '
        'Fokus 4/5',
      );
      expect(lines[3].notes, isNull);
    });

    test('switched-off categories and photos are left out', () {
      final lines = sharePreviewLines(
        entries,
        const ShareCategories(
          meals: true,
          drinks: true,
          gut: false,
          toilet: false,
          patterns: true,
          photos: false,
        ),
      );
      expect([for (final l in lines) l.kind], ['Getränk', 'Mahlzeit']);
      expect(lines[1].imageUrl, isNull);
    });
  });

  Future<void> pumpSheet(
    WidgetTester tester, {
    required SharePreviewDay? preview,
    SharePeriod period = SharePeriod.days30,
    ShareCategories categories = everything,
  }) async {
    tester.view.physicalSize = const Size(393, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharePreviewDayProvider.overrideWith((_) async => preview),
          buddyClockProvider.overrideWithValue(
            () => DateTime(2026, 12, 20, 12),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SharePreviewSheet(
              period: period,
              categories: categories,
              displayName: 'Maria',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('without entries it says so', (tester) async {
    await pumpSheet(tester, preview: null);
    expect(find.textContaining('Du hast noch keine Einträge.'), findsOneWidget);
    expect(find.text('Angezeigt als: Maria'), findsOneWidget);
  });

  testWidgets('a day before the window is not seen', (tester) async {
    // 30 days back from 20 Dec. start on 21 Nov.; 14 days on 7 Dec.
    await pumpSheet(
      tester,
      preview: (day: day, entries: entries),
      period: SharePeriod.days14,
    );
    expect(
      find.text(
        'Dieser Tag liegt vor dem Zeitraum: deine Berater:in sieht ihn nicht.',
      ),
      findsOneWidget,
    );
    expect(find.text('Tee, 250 ml'), findsNothing);
  });

  testWidgets('a day of only hidden categories shows nothing shared', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      preview: (day: day, entries: entries),
      categories: const ShareCategories(
        meals: false,
        drinks: false,
        gut: true,
        toilet: false,
        patterns: false,
        photos: false,
      ),
    );
    expect(find.textContaining('Mittel · Blähbauch'), findsOneWidget);
    expect(
      find.text(
        'nicht geteilt: Mahlzeiten, Getränke, Klo-Einträge, Muster, '
        'Fotos',
      ),
      findsOneWidget,
    );
  });

  testWidgets('patterns without meals are the profile only', (tester) async {
    await pumpSheet(
      tester,
      preview: (day: day, entries: const []),
      categories: const ShareCategories(
        meals: false,
        drinks: true,
        gut: true,
        toilet: true,
        patterns: true,
        photos: false,
      ),
    );
    expect(
      find.text('An diesem Tag gibt es nichts, das du teilst.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Dazu: deine Angaben zu Ernährung, Unverträglichkeiten und Symptomen.',
      ),
      findsOneWidget,
    );
  });
}
