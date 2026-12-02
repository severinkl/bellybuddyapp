import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:belly_buddy/models/data_share.dart';
import 'package:belly_buddy/screens/shares/share_terms_copy.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE', null));

  const all = ShareCategories(
    meals: true,
    drinks: true,
    gut: true,
    toilet: true,
    patterns: true,
    photos: false,
  );
  final jan1 = DateTime(2027, 1, 1, 14, 30);

  group('germanList', () {
    test('one, two and more words', () {
      expect(germanList(['A']), 'A');
      expect(germanList(['A', 'B']), 'A und B');
      expect(germanList(['A', 'B', 'C']), 'A, B und C');
    });
  });

  group('shareWindowCaption', () {
    test('a rolling window counts back from today', () {
      expect(
        shareWindowCaption(SharePeriod.days14),
        'wandert mit: neue Tage kommen dazu, ältere als 14 Tage fallen raus',
      );
      expect(
        shareWindowCaption(SharePeriod.days30),
        'wandert mit: neue Tage kommen dazu, ältere als 30 Tage fallen raus',
      );
    });

    test('everything since the start', () {
      expect(
        shareWindowCaption(SharePeriod.all),
        'alle Einträge seit deinem Start',
      );
    });
  });

  group('shareEndLine', () {
    test('a link and a connection', () {
      expect(shareEndLine(jan1, link: true), 'Link endet am 1. Jan.');
      expect(
        shareEndLine(DateTime(2027, 2, 24), link: false),
        'Verbindung endet am 24. Feb.',
      );
    });
  });

  group('sharedCategoryWords', () {
    test('every switch on, photos with the meals', () {
      expect(sharedCategoryWords(all), [
        'Mahlzeiten',
        'Getränke',
        'Bauchgefühl',
        'Klo-Einträge',
        'Muster',
      ]);
      expect(
        sharedCategoryWords(all.copyWith(photos: true)).first,
        'Mahlzeiten mit Fotos',
      );
    });

    test('patterns without meals are only the profile', () {
      expect(sharedCategoryWords(all.copyWith(meals: false)), [
        'Getränke',
        'Bauchgefühl',
        'Klo-Einträge',
        'deine Angaben zu Ernährung und Unverträglichkeiten',
      ]);
    });

    test('switched-off categories are left out', () {
      expect(
        sharedCategoryWords(
          all.copyWith(drinks: false, toilet: false, patterns: false),
        ),
        ['Mahlzeiten', 'Bauchgefühl'],
      );
    });
  });

  group('notSharedCategoryWords', () {
    test('lists what is off', () {
      expect(notSharedCategoryWords(all), ['Fotos']);
      expect(
        notSharedCategoryWords(
          all.copyWith(drinks: false, toilet: false, patterns: false),
        ),
        ['Getränke', 'Klo-Einträge', 'Muster', 'Fotos'],
      );
      expect(notSharedCategoryWords(all.copyWith(photos: true)), isEmpty);
    });
  });

  group('shareSummaryText', () {
    test('30 days, a link until 1 Jan., the default switches', () {
      expect(
        shareSummaryText(
          viewer: null,
          period: SharePeriod.days30,
          endsAt: jan1,
          categories: all,
        ),
        'Bis 1. Jan. sieht deine Berater:in immer deine letzten 30 Tage: '
        'Mahlzeiten, Getränke, Bauchgefühl, Klo-Einträge und Muster. Ältere '
        'Einträge fallen raus. Du kannst die Freigabe jederzeit beenden.',
      );
    });

    test('14 days: patterns still come from 30 days', () {
      expect(
        shareSummaryText(
          viewer: 'Anna Berger',
          period: SharePeriod.days14,
          endsAt: jan1,
          categories: all.copyWith(photos: true),
        ),
        'Bis 1. Jan. sieht Anna Berger immer deine letzten 14 Tage: '
        'Mahlzeiten mit Fotos, Getränke, Bauchgefühl, Klo-Einträge und '
        'Muster. Ältere Einträge fallen raus. Muster kommen immer aus den '
        'letzten 30 Tagen. Du kannst die Freigabe jederzeit beenden.',
      );
    });

    test('all entries, open-ended', () {
      expect(
        shareSummaryText(
          viewer: 'Anna Berger',
          period: SharePeriod.all,
          endsAt: null,
          categories: all.copyWith(patterns: false),
        ),
        'Solange ihr verbunden seid, sieht Anna Berger alle deine Einträge '
        'seit deinem Start, auch neue: Mahlzeiten, Getränke, Bauchgefühl und '
        'Klo-Einträge. Du kannst die Freigabe jederzeit beenden.',
      );
    });

    test('all entries with patterns until a date', () {
      expect(
        shareSummaryText(
          viewer: '  ',
          period: SharePeriod.all,
          endsAt: jan1,
          categories: all,
        ),
        'Bis 1. Jan. sieht deine Berater:in alle deine Einträge seit deinem '
        'Start, auch neue: Mahlzeiten, Getränke, Bauchgefühl, Klo-Einträge '
        'und Muster. Muster kommen immer aus den letzten 30 Tagen. Du kannst '
        'die Freigabe jederzeit beenden.',
      );
    });

    test('one category, open-ended, 30 days', () {
      expect(
        shareSummaryText(
          viewer: null,
          period: SharePeriod.days30,
          endsAt: null,
          categories: const ShareCategories(
            meals: false,
            drinks: false,
            gut: false,
            toilet: true,
            patterns: false,
            photos: false,
          ),
        ),
        'Solange ihr verbunden seid, sieht deine Berater:in immer deine '
        'letzten 30 Tage: Klo-Einträge. Ältere Einträge fallen raus. Du '
        'kannst die Freigabe jederzeit beenden.',
      );
    });

    test('profile only: no pattern line', () {
      expect(
        shareSummaryText(
          viewer: null,
          period: SharePeriod.days14,
          endsAt: jan1,
          categories: all.copyWith(meals: false, drinks: false, toilet: false),
        ),
        'Bis 1. Jan. sieht deine Berater:in immer deine letzten 14 Tage: '
        'Bauchgefühl und deine Angaben zu Ernährung und Unverträglichkeiten. '
        'Ältere Einträge fallen raus. Du kannst die Freigabe jederzeit '
        'beenden.',
      );
    });

    test('nothing shared says so', () {
      expect(
        shareSummaryText(
          viewer: null,
          period: SharePeriod.days30,
          endsAt: jan1,
          categories: const ShareCategories(
            meals: false,
            drinks: false,
            gut: false,
            toilet: false,
            patterns: false,
            photos: false,
          ),
        ),
        'Wähle mindestens eine Kategorie, die deine Berater:in sehen soll.',
      );
    });
  });

  group('shareSwitchSubtitle', () {
    test('what each switch includes', () {
      expect(
        shareSwitchSubtitle(ShareCategory.meals, all),
        'Name, Zutaten, Uhrzeit und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.drinks, all),
        'Art, Menge und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.gut, all),
        'Bauchgefühl, Beschwerden, Stimmung und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.toilet, all),
        'Konsistenz, Uhrzeit und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.patterns, all),
        'Häufige Auslöser, immer aus den letzten 30 Tagen berechnet, und '
        'deine Angaben zu Unverträglichkeiten',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.photos, all),
        'Deine Mahlzeitfotos',
      );
    });

    test('the switches that need another', () {
      expect(
        shareSwitchSubtitle(ShareCategory.patterns, all.copyWith(gut: false)),
        'Braucht Bauchgefühl',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.patterns, all.copyWith(meals: false)),
        'Ohne Mahlzeiten nur deine Angaben zu Ernährung und '
        'Unverträglichkeiten',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.photos, all.copyWith(meals: false)),
        'Braucht Mahlzeiten',
      );
    });
  });

  group('shareWindowFirstDay', () {
    test('today minus N-1 days; none for all', () {
      final now = DateTime(2026, 12, 2, 9);
      expect(
        shareWindowFirstDay(SharePeriod.days14, now),
        DateTime(2026, 11, 19),
      );
      expect(
        shareWindowFirstDay(SharePeriod.days30, now),
        DateTime(2026, 11, 3),
      );
      expect(shareWindowFirstDay(SharePeriod.all, now), isNull);
    });
  });

  group('connectionEnd', () {
    test('90 days from now, or none', () {
      final now = DateTime(2026, 12, 2, 9);
      expect(
        connectionEnd(ShareDuration.days90, now),
        now.add(const Duration(days: 90)),
      );
      expect(connectionEnd(ShareDuration.open, now), isNull);
    });
  });
}
