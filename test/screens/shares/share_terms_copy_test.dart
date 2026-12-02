import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:belly_buddy/models/data_share.dart';
import 'package:belly_buddy/screens/shares/share_terms_copy.dart';
import 'package:belly_buddy/screens/shares/widgets/share_terms.dart';

/// The switches, all on but photos unless given.
ShareCategories cats({
  bool meals = true,
  bool drinks = true,
  bool gut = true,
  bool toilet = true,
  bool patterns = true,
  bool photos = false,
}) => ShareCategories(
  meals: meals,
  drinks: drinks,
  gut: gut,
  toilet: toilet,
  patterns: patterns,
  photos: photos,
);

void main() {
  setUpAll(() => initializeDateFormatting('de_DE', null));

  final jan1 = DateTime(2027, 1, 1, 14, 30);
  final none = cats(
    meals: false,
    drinks: false,
    gut: false,
    toilet: false,
    patterns: false,
  );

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
    test('a link, a connection, none', () {
      expect(shareEndLine(jan1, link: true), 'Link endet am 1. Jan.');
      expect(
        shareEndLine(DateTime(2027, 2, 24), link: false),
        'Verbindung endet am 24. Feb.',
      );
      expect(shareEndLine(null, link: true), isNull);
    });
  });

  group('sharedCategoryWords', () {
    test('every switch on, photos with the meals', () {
      expect(sharedCategoryWords(cats()), [
        'Mahlzeiten',
        'Getränke',
        'Bauchgefühl',
        'Klo-Einträge',
        'Muster',
        'deine Angaben zu Ernährung, Unverträglichkeiten und Symptomen',
      ]);
      expect(
        sharedCategoryWords(cats(photos: true)).first,
        'Mahlzeiten mit Fotos',
      );
    });

    test('patterns without meals are only the profile', () {
      expect(sharedCategoryWords(cats(meals: false)), [
        'Getränke',
        'Bauchgefühl',
        'Klo-Einträge',
        'deine Angaben zu Ernährung, Unverträglichkeiten und Symptomen',
      ]);
    });

    test('switched-off categories are left out', () {
      expect(
        sharedCategoryWords(
          cats(drinks: false, toilet: false, patterns: false),
        ),
        ['Mahlzeiten', 'Bauchgefühl'],
      );
    });
  });

  group('notSharedCategoryWords', () {
    test('lists what is off', () {
      expect(notSharedCategoryWords(cats()), ['Fotos']);
      expect(
        notSharedCategoryWords(
          cats(drinks: false, toilet: false, patterns: false),
        ),
        ['Getränke', 'Klo-Einträge', 'Muster', 'Fotos'],
      );
      expect(notSharedCategoryWords(cats(photos: true)), isEmpty);
      // Patterns on but no meals: only the profile goes, the patterns not.
      expect(notSharedCategoryWords(cats(meals: false)), [
        'Mahlzeiten',
        'Muster',
        'Fotos',
      ]);
    });
  });

  group('shareSummaryText', () {
    test('30 days, a link until 1 Jan., the default switches', () {
      expect(
        shareSummaryText(
          viewer: null,
          period: SharePeriod.days30,
          endsAt: jan1,
          categories: cats(),
          pointToShares: false,
        ),
        'Bis 1. Jan. sieht deine Berater:in immer deine letzten 30 Tage: '
        'Mahlzeiten, Getränke, Bauchgefühl, Klo-Einträge, Muster und deine '
        'Angaben zu Ernährung, Unverträglichkeiten und Symptomen. Ältere '
        'Einträge fallen raus. Du kannst die Freigabe jederzeit beenden.',
      );
    });

    test('14 days: patterns still come from 30 days; a connection says '
        'where to end it', () {
      expect(
        shareSummaryText(
          viewer: 'Anna Berger',
          period: SharePeriod.days14,
          endsAt: jan1,
          categories: cats(photos: true),
          pointToShares: true,
        ),
        'Bis 1. Jan. sieht Anna Berger immer deine letzten 14 Tage: '
        'Mahlzeiten mit Fotos, Getränke, Bauchgefühl, Klo-Einträge, Muster '
        'und deine Angaben zu Ernährung, Unverträglichkeiten und Symptomen. '
        'Ältere Einträge fallen raus. Muster kommen immer aus den '
        'letzten 30 Tagen. Du kannst die Freigabe jederzeit unter „Deine '
        'Freigaben" beenden.',
      );
    });

    test('all entries, open-ended', () {
      expect(
        shareSummaryText(
          viewer: 'Anna Berger',
          period: SharePeriod.all,
          endsAt: null,
          categories: cats(patterns: false),
          pointToShares: true,
        ),
        'Solange ihr verbunden seid, sieht Anna Berger alle deine Einträge '
        'seit deinem Start, auch neue: Mahlzeiten, Getränke, Bauchgefühl und '
        'Klo-Einträge. Du kannst die Freigabe jederzeit unter „Deine '
        'Freigaben" beenden.',
      );
    });

    test('all entries with patterns until a date, a blank viewer', () {
      expect(
        shareSummaryText(
          viewer: '  ',
          period: SharePeriod.all,
          endsAt: jan1,
          categories: cats(),
          pointToShares: false,
        ),
        'Bis 1. Jan. sieht deine Berater:in alle deine Einträge seit deinem '
        'Start, auch neue: Mahlzeiten, Getränke, Bauchgefühl, Klo-Einträge, '
        'Muster und deine Angaben zu Ernährung, Unverträglichkeiten und '
        'Symptomen. Muster kommen immer aus den letzten 30 Tagen. Du kannst '
        'die Freigabe jederzeit beenden.',
      );
    });

    test('one category, open-ended, 30 days', () {
      expect(
        shareSummaryText(
          viewer: null,
          period: SharePeriod.days30,
          endsAt: null,
          categories: cats(
            meals: false,
            drinks: false,
            gut: false,
            patterns: false,
          ),
          pointToShares: true,
        ),
        'Solange ihr verbunden seid, sieht deine Berater:in immer deine '
        'letzten 30 Tage: Klo-Einträge. Ältere Einträge fallen raus. Du '
        'kannst die Freigabe jederzeit unter „Deine Freigaben" beenden.',
      );
    });

    test('profile only: no pattern line', () {
      expect(
        shareSummaryText(
          viewer: null,
          period: SharePeriod.days14,
          endsAt: jan1,
          categories: cats(meals: false, drinks: false, toilet: false),
          pointToShares: false,
        ),
        'Bis 1. Jan. sieht deine Berater:in immer deine letzten 14 Tage: '
        'Bauchgefühl und deine Angaben zu Ernährung, Unverträglichkeiten und '
        'Symptomen. '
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
          categories: none,
          pointToShares: false,
        ),
        'Wähle mindestens eine Kategorie, die deine Berater:in sehen soll.',
      );
    });
  });

  group('shareSwitchSubtitle', () {
    test('what each switch includes', () {
      expect(
        shareSwitchSubtitle(ShareCategory.meals, cats()),
        'Name, Zutaten, Uhrzeit und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.drinks, cats()),
        'Art, Menge und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.gut, cats()),
        'Bauchgefühl, Beschwerden, Stimmung und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.toilet, cats()),
        'Konsistenz, Uhrzeit und Notizen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.patterns, cats()),
        'Häufige Auslöser, immer aus den letzten 30 Tagen berechnet, und '
        'deine Angaben zu Ernährung, Unverträglichkeiten und Symptomen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.photos, cats()),
        'Deine Mahlzeitfotos',
      );
    });

    test('the switches that need another', () {
      expect(
        shareSwitchSubtitle(ShareCategory.patterns, cats(gut: false)),
        'Braucht Bauchgefühl',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.patterns, cats(meals: false)),
        'Ohne Mahlzeiten nur deine Angaben zu Ernährung, '
        'Unverträglichkeiten und Symptomen',
      );
      expect(
        shareSwitchSubtitle(ShareCategory.photos, cats(meals: false)),
        'Braucht Mahlzeiten',
      );
    });
  });

  group('core-mirroring rules', () {
    final now = DateTime(2026, 12, 2, 9);

    test('SharePeriod.firstDay: today minus N-1 days; none for all', () {
      expect(SharePeriod.days14.firstDay(now), DateTime(2026, 11, 19));
      expect(SharePeriod.days30.firstDay(now), DateTime(2026, 11, 3));
      expect(SharePeriod.all.firstDay(now), isNull);
    });

    test('ShareDuration.endFrom: 90 days from now, or none', () {
      expect(
        ShareDuration.days90.endFrom(now),
        now.add(const Duration(days: 90)),
      );
      expect(ShareDuration.open.endFrom(now), isNull);
    });
  });

  test('ShareTermsController.termsChanged skips the name', () {
    final c = ShareTermsController();
    addTearDown(c.dispose);
    var terms = 0;
    var all = 0;
    c.termsChanged.addListener(() => terms++);
    c.addListener(() => all++);
    c.name.text = 'Maria';
    expect((terms, all), (0, 1));
    c.drinks = false;
    c.period = SharePeriod.all;
    expect((terms, all), (2, 3));
  });
}
