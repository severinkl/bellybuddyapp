import 'dart:math';

import 'buddy_copy.dart';

/// The words of the streak celebration: its headline, button and the
/// Buddy's line. Cheeky and loving, never about body or weight; after a
/// hard moment ([celebrationLine]'s `calm`) gentle instead.
abstract final class StreakCopy {
  /// „Tag 1!" on the first day, else „5 Tage am Stück!".
  static String headline(int day) =>
      day == 1 ? 'Tag 1!' : '$day Tage am Stück!';

  /// The celebration's button.
  static const continueLabel = 'Weiter so!';

  /// The streak goal's question right after a celebration.
  static const goalAskTitle = 'Wie viele Tage schaffen wir zusammen?';

  /// Skips the goal question (it is not asked again).
  static const goalAskLater = 'Später';

  /// The streak-lost page's headline for a [run]-day streak that broke.
  static String lostHeadline(int run) => 'Unser $run-Tage-Streak ist weg.';

  /// The Buddy's bubble on the streak-lost page.
  static const lostLine =
      'Egal – dein Bauch geht vor. Ich bin nicht beleidigt. Okay, ein bisschen.';

  /// The record that stays after a break.
  static String record(int days) => 'Rekord bleibt: $days Tage';

  /// The streak-lost page's button.
  static const restartLabel = 'Neuer Anlauf';

  /// Day 1: a streak starts.
  static const first = [
    'Tag 1. Ich hab schon mal die Kerze angezündet.',
    'Tag 1! Ab heute sind wir offiziell ein Team.',
    'Da ist er, Tag 1! Ich hab extra mein bestes Lächeln aufgesetzt.',
    'Tag 1. Ich schreib das in mein Tagebuch. Mit Herzchen.',
    'Unser erster Tag! Ich bin ganz aufgeregt.',
    'Tag 1! Klein anfangen, groß angeben. So machen wir das.',
    'Funke gezündet! Ab jetzt pass ich auf das Feuer auf.',
    'Morgen wieder? Ich frag für einen Freund. Mich.',
    'Ein Anfang! Ich hab dafür extra meine Kuschelsocken an.',
    'Tag 1 geschafft. Ich glaub, das wird was mit uns zwei.',
    'Hallo Tag 1! Ich hab dich schon erwartet.',
  ];

  /// Days 2 to 6.
  static const early = [
    '{streak} Tage! Ich glaub, ich hab mich an dich gewöhnt.',
    'Schon {streak} Tage! Langsam werd ich anhänglich.',
    '{streak} Tage am Stück. Ich tu cool, bin aber stolz.',
    'Du kommst wieder! Ich hab’s gewusst. Na gut, gehofft.',
    '{streak} Tage! Mein Feuer brennt, mein Herz auch.',
    'Tag {streak}. Wir zwei sind echt eingespielt.',
    '{streak} Tage! Ich hab’s dem Sofa erzählt. Es war beeindruckt.',
    'Schon wieder du! Mein liebster Moment heute.',
    '{streak} Tage. Ich mach gleich ein Tänzchen. Schau nicht hin.',
    'Tag {streak}! Ohne dich wär’s hier echt langweilig.',
    '{streak} Tage am Stück. Ich merk mir das. Für immer.',
  ];

  /// How a line only day 7 gets starts (the first week).
  static const firstWeekOnly = 'Eine Woche!';

  /// Every full week (day 7, 14, 21, …); lines starting with
  /// [firstWeekOnly] only on day 7.
  static const milestone = [
    'Eine Woche! Ich erzähl das allen. Also dem Kühlschrank.',
    '{streak} Tage! Das ist offiziell eine Gewohnheit.',
    '{streak} Tage am Stück! Ich bin so stolz, ich platz gleich.',
    'Wieder eine Woche voll! Konfetti hab ich keins, aber Liebe.',
    '{streak} Tage! Ich glaub, wir zwei sind unschlagbar.',
    'Eine Woche mehr! Ich hab extra die Flamme poliert.',
    '{streak} Tage! Das feiern wir. Mit einem Tänzchen.',
    'Woche geschafft! Ich lass dich heute nicht mehr los.',
    '{streak} Tage! Andere sammeln Briefmarken, wir sammeln Tage.',
    'Wieder sieben Tage! Ich bin ganz gerührt. Nur kurz.',
    '{streak} Tage! Ich hab mir einen Orden gebastelt. Für dich.',
  ];

  /// Other days from 8 on.
  static const long = [
    '{streak} Tage! Ich hör gar nicht mehr auf zu grinsen.',
    'Tag {streak}. Du bist zuverlässiger als mein Wecker.',
    '{streak} Tage am Stück! Ich bin dein größter Fan.',
    'Tag {streak}! Wer hätte das gedacht? Ich. Ich hab’s gedacht.',
    '{streak} Tage. Unser Feuer wird langsam richtig groß.',
    'Schon {streak} Tage! Ich bin ein bisschen verliebt.',
    'Tag {streak}! Ich hab aufgehört zu zählen. Nein, hab ich nicht.',
    '{streak} Tage! Ich wärm mich gern an unserem Feuer.',
    'Tag {streak}. So ein Team wie uns gibt’s nur einmal.',
    '{streak} Tage! Dein Bauch und ich sagen Danke.',
    'Tag {streak} und kein bisschen müde. Also du. Ich gähn schon.',
  ];

  /// After a hard moment (a bad Bauchgefühl or Klo): gentle, any day.
  static const calm = [
    'Auch an zähen Tagen: du bleibst dran. Ich auch.',
    'Heute war nicht leicht. Schön, dass du trotzdem da bist.',
    'Tag {streak}. Ich bin bei dir, auch wenn’s grad schwer ist.',
    'Danke, dass du’s aufschreibst. Das hilft uns beiden.',
    'Schwerer Tag? Wir zwei schaffen das.',
    'Du bleibst dran, auch wenn’s grad mies ist. Respekt.',
    'Tag {streak}. Ganz in Ruhe. Ich halt die Flamme warm.',
    'Nicht jeder Tag ist leicht. Aber du bist da. Das zählt.',
    'Ich drück dich mal ganz fest. Tag {streak} ist geschafft.',
    'Heute einfach durchatmen. Ich pass auf unser Feuer auf.',
    'Danke fürs Ehrlichsein. Morgen schauen wir weiter.',
  ];

  /// Every pool, for tests and fit checks.
  static const pools = [first, early, milestone, long, calm];

  /// The Buddy's line for day [day] of the streak (filled with [name] and
  /// [day]), picked by [rnd]: [calm] after a hard moment, else by the day.
  static String celebrationLine(
    int day, {
    required String name,
    required Random rnd,
    bool calm = false,
  }) {
    final pool = [
      for (final line in calm ? StreakCopy.calm : poolFor(day))
        if (day == 7 || !line.startsWith(firstWeekOnly)) line,
    ];
    return BuddyCopy.fill(
      pool[rnd.nextInt(pool.length)],
      name: name,
      streak: day,
    );
  }

  /// The pool of a not-calm [day].
  static List<String> poolFor(int day) => switch (day) {
    <= 1 => first,
    < 7 => early,
    _ when day % 7 == 0 => milestone,
    _ => long,
  };
}
