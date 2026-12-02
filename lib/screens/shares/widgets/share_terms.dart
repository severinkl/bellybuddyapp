import 'package:material_ui/material_ui.dart';

import '../../../models/data_share.dart';

/// The six switches of a share, in the form's order: the switch's label
/// and the one word the summary and the preview use.
enum ShareCategory {
  meals('Mahlzeiten und Zutaten', 'Mahlzeiten'),
  drinks('Getränke', 'Getränke'),
  gut('Bauchgefühl und Symptome', 'Bauchgefühl'),
  toilet('Klo-Einträge', 'Klo-Einträge'),
  patterns('Muster und Unverträglichkeiten', 'Muster'),
  photos('Fotos der Mahlzeiten', 'Fotos');

  const ShareCategory(this.label, this.word);

  /// The switch's label (the toilet one is also the tile's „Sieht …").
  final String label;
  final String word;
}

/// What a share shows: its six switches, as core's share view reads them
/// (`bellybuddy-core` `domain/share_view.py`).
class ShareCategories {
  const ShareCategories({
    required this.meals,
    required this.drinks,
    required this.gut,
    required this.toilet,
    required this.patterns,
    required this.photos,
  });

  final bool meals;
  final bool drinks;
  final bool gut;
  final bool toilet;
  final bool patterns;
  final bool photos;

  /// Core computes patterns only with meals and gut; with patterns alone
  /// it shows the profile (diet, intolerances, symptoms).
  bool get showsPatterns => patterns && meals && gut;

  /// One of the five data switches is on (photos alone are none).
  bool get any => meals || drinks || gut || toilet || patterns;
}

/// The name, period and switches of a share, with the stage 1 rules:
/// photos need meals, patterns need gut, and one of the five data switches
/// must stay on. Notifies on every change, the name's included;
/// [termsChanged] only on a change of the period or a switch.
class ShareTermsController extends ChangeNotifier {
  ShareTermsController({
    String name = '',
    SharePeriod period = SharePeriod.days30,
    bool meals = true,
    bool drinks = true,
    bool gut = true,
    bool toilet = true,
    bool patterns = true,
    bool photos = false,
  }) : name = TextEditingController(text: name),
       _period = period,
       _meals = meals,
       _drinks = drinks,
       _gut = gut,
       _toilet = toilet,
       _patterns = patterns && gut,
       _photos = photos && meals {
    this.name.addListener(notifyListeners);
  }

  /// What [share] shares now.
  ShareTermsController.fromShare(DataShare share)
    : this(
        name: share.displayName,
        period: share.period,
        meals: share.shareMeals,
        drinks: share.shareDrinks,
        gut: share.shareGut,
        toilet: share.shareToilet,
        patterns: share.sharePatterns,
        photos: share.sharePhotos,
      );

  final TextEditingController name;
  SharePeriod _period;
  bool _meals;
  bool _drinks;
  bool _gut;
  bool _toilet;
  bool _patterns;
  bool _photos;

  SharePeriod get period => _period;
  bool get meals => _meals;
  bool get drinks => _drinks;
  bool get gut => _gut;
  bool get toilet => _toilet;
  bool get patterns => _patterns;
  bool get photos => _photos;

  String get trimmedName => name.text.trim();

  /// The six switches as they stand.
  ShareCategories get categories => ShareCategories(
    meals: _meals,
    drinks: _drinks,
    gut: _gut,
    toilet: _toilet,
    patterns: _patterns,
    photos: _photos,
  );

  /// A trimmed name and at least one of the five data switches.
  bool get isValid =>
      trimmedName.isNotEmpty &&
      (_meals || _drinks || _gut || _toilet || _patterns);

  set period(SharePeriod value) => _set(() => _period = value);

  /// Switching meals off takes the photos with it.
  set meals(bool value) => _set(() {
    _meals = value;
    if (!value) _photos = false;
  });

  set drinks(bool value) => _set(() => _drinks = value);

  /// Switching gut off takes the patterns with it.
  set gut(bool value) => _set(() {
    _gut = value;
    if (!value) _patterns = false;
  });

  set toilet(bool value) => _set(() => _toilet = value);

  /// Only while gut is on.
  set patterns(bool value) => _set(() => _patterns = value && _gut);

  /// Only while meals is on.
  set photos(bool value) => _set(() => _photos = value && _meals);

  final _terms = _Revision();

  /// Notifies when the period or a switch changes, not on the name.
  Listenable get termsChanged => _terms;

  void _set(void Function() change) {
    change();
    _terms.bump();
    notifyListeners();
  }

  /// The terms of a connection that lasts [duration].
  DietitianShareTerms dietitianTerms(ShareDuration duration) =>
      DietitianShareTerms(
        displayName: trimmedName,
        period: _period,
        duration: duration,
        meals: _meals,
        drinks: _drinks,
        gut: _gut,
        toilet: _toilet,
        patterns: _patterns,
        photos: _photos,
      );

  /// A new link share valid for [validDays].
  NewShare newShare(int validDays) => NewShare(
    displayName: trimmedName,
    period: _period,
    validDays: validDays,
    meals: _meals,
    drinks: _drinks,
    gut: _gut,
    toilet: _toilet,
    patterns: _patterns,
    photos: _photos,
  );

  @override
  void dispose() {
    _terms.dispose();
    name.dispose();
    super.dispose();
  }
}

class _Revision extends ChangeNotifier {
  void bump() => notifyListeners();
}
