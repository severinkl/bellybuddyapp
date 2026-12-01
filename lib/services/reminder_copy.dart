import 'dart:math';

import 'buddy/buddy_copy.dart';

enum TimeSlot { morning, midday, evening }

/// Maps a 24-hour clock hour to a [TimeSlot]. Hours 23 and 0–4 wrap into
/// [TimeSlot.evening] — we don't ship a separate "night" pool because the
/// volume doesn't justify it, and evening copy reads fine at 23:30.
TimeSlot timeSlotForHour(int hour) {
  if (hour >= 5 && hour <= 10) return TimeSlot.morning;
  if (hour >= 11 && hour <= 16) return TimeSlot.midday;
  return TimeSlot.evening;
}

class ReminderCopy {
  static const mealPools = <TimeSlot, List<String>>{
    TimeSlot.morning: [
      "🥐 Frühstück schon drin? Trag's ein, ich will's wissen.",
      '🍳 Was hat dein Bauch zum Frühstück bekommen? Er fragt für sich.',
      "☕ Kaffee zählt nicht als Frühstück. Was gab's dazu?",
      '🥄 Erster Bissen des Tages – schon notiert?',
      "💨 Frühstück oder nur Luft? Sag's mir.",
      '🍞 Guten Morgen! Dein Tagebuch hat auch Hunger.',
    ],
    TimeSlot.midday: [
      '🍽️ Mittagspause! Was lag auf dem Teller?',
      '🥗 Was hat dein Bauch zu Mittag bekommen? Er ist neugierig.',
      '🍪 Snack oder richtige Mahlzeit? Beides darf ins Tagebuch.',
      "📓 Mittag im Tagebuch? Sonst vergisst du's. Ich nicht.",
      '🍴 Zwischendurch gefuttert? Kurz notieren, ich petz auch nicht.',
      '✍️ Zeit zum Eintragen! Was hast du gegessen?',
      "📖 Dein Tagebuch fühlt sich vernachlässigt. Was gab's mittags?",
    ],
    TimeSlot.evening: [
      '🌙 Abendessen notieren, bevor der Tag sich verdrückt.',
      "🍲 Was hat's heute Abend gegeben? Ich bin ganz Ohr.",
      "🍕 Pizza, Pasta oder Resteverwertung? Trag's ein.",
      '🌆 Letzte Mahlzeit des Tages schon im Kasten?',
      '🍽️ Was hat dein Bauch heute Abend abbekommen?',
      '📝 Psst: Dein Abendessen will noch ins Tagebuch!',
      '🥘 Was gab es heute Abend? Trag es ein!',
    ],
  };

  /// Buddy-voiced meal lines; `{name}` is replaced by the Buddy's name.
  static const buddyMealPools = <TimeSlot, List<String>>{
    TimeSlot.morning: [
      '🥄 {name} wartet aufs Frühstück. Ungeduldig.',
      '🥐 {name} hat Frühstückshunger. Was gab es bei dir?',
      '☕ {name} fragt: Was hast du heute früh gegessen?',
      '🍳 {name} knurrt der Magen. Trag dein Frühstück ein!',
      "🥣 {name} sitzt schon mit Lätzchen da. Was gab's zum Frühstück?",
      '🍞 Guten Morgen von {name}! Erst Frühstück, dann Eintrag, okay?',
    ],
    TimeSlot.midday: [
      "🍽️ {name} sagt: Hey. Ich verhungere hier. Nur so als Info. Was gab's?",
      '🥗 {name} würde gern wissen, was auf deinem Teller lag.',
      '🍴 {name} wartet auf deinen Mittags-Eintrag. Und wartet. Und wartet.',
      '📓 {name} schaut ins Tagebuch: Was hast du gegessen?',
      '🥪 {name} hat am Tellerrand geschnuppert. Was gab es mittags?',
      "🍝 {name} fragt höflich, aber hungrig: Was gab's zu Mittag?",
    ],
    TimeSlot.evening: [
      '🌙 {name} möchte wissen, was es heute Abend gab.',
      "🍲 {name} sitzt schon mit Löffel da. Was gibt's zum Abendessen?",
      '🌆 {name} fragt: Schon die letzte Mahlzeit eingetragen?',
      '📝 {name} wartet auf deinen Eintrag zum Abendessen. Geduldig. Fast.',
      '🍕 {name} tippt auf Pizza. Was gab es heute Abend wirklich?',
      '🌛 {name} kann nicht schlafen, ohne dein Abendessen zu kennen.',
    ],
  };

  /// The evening reminder today before a Bauchgefühl (spec §6).
  static const eveningGutFeeling =
      "Bauch-Check! Wie geht's ihm heute? Trag kurz dein Bauchgefühl ein.";

  /// The evening reminder today once the Bauchgefühl is in.
  static const eveningReview = 'Dein Tagesrückblick ist da.';

  /// The evening reminder on the days ahead (today's state not known yet).
  static const eveningAhead =
      'Wie war dein Tag? Erzähl mal, ich bin ganz Bauch.';

  /// The Monday notice of the Wochenrückblick.
  static const weeklyRecap =
      'Dein Wochenrückblick ist da. Magst du reinschauen?';

  static String _withName(String line, String name) =>
      BuddyCopy.fill(line, name: name);

  static String pickMealBody(int hour, Random random, {String? buddyName}) {
    if (buddyName != null) {
      final pool = buddyMealPools[timeSlotForHour(hour)]!;
      return _withName(pool[random.nextInt(pool.length)], buddyName);
    }
    final pool = mealPools[timeSlotForHour(hour)]!;
    return pool[random.nextInt(pool.length)];
  }

  /// A fixed sample of the Buddy's meal reminder at [hour], for previews.
  static String previewMealBody(int hour, String buddyName) {
    final pool = buddyMealPools[timeSlotForHour(hour)]!;
    return _withName(pool[1 % pool.length], buddyName);
  }
}
