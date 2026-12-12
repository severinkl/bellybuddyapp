import 'dart:math';

import '../../providers/buddy_provider.dart' show BuddyAnnouncement;
import '../../widgets/buddy/buddy_pose.dart';
import '../journey/journey_copy.dart';
import 'daily_care.dart';

/// German copy pools for the Buddy. Placeholders: `{name}`, `{streak}`.
/// Every line the dashboard's Buddy says (his resting lines, the moods',
/// [announcementLine]s, JourneyCopy's lines for Home) fits three lines of
/// his bubble (about 60 characters with a 20-character name), so it is
/// never cut or drawn smaller.
class BuddyCopy {
  const BuddyCopy._();

  /// After a meal without the analysis' own line (no photo, an older
  /// server, or none came back).
  static const meal = [
    'Endlich Futter! Ich hab schon am Teppich geknabbert.',
    'Nom nom nom! Genau mein Geschmack.',
    'Mmmh! Den Rest nehm ich auch noch, ja?',
    'Danke! Mein Magen hat schon Beschwerdebriefe geschrieben.',
    'Lecker! Teilen ist übrigens nicht so meins.',
    'Genau das hab ich gebraucht. Woher wusstest du das?',
    'Futter! Du weißt echt, wie man mich glücklich macht.',
    'Ich hab nicht gebettelt. Ich hab nur laut gedacht.',
    'Mampf! Genau zur richtigen Zeit.',
    'Ein Bissen für dich, einer für mich. Deal?',
    'Krümel? Welche Krümel? Hab ich längst weggeputzt.',
    'Schmatz! Kompliment an die Küche!',
  ];

  static const drink = [
    'Glucks, glucks – ahh! Ich war schon ganz knusprig.',
    'Prost! 💧 Auf uns zwei.',
    'Endlich! Ich dachte schon, ich werd zur Rosine.',
    'Schlürf! Das hat richtig gezischt.',
    'Danke! Mein Bauch plätschert vor Freude.',
    'Frisch gezapft, frisch getrunken! Noch eine Runde?',
    'Ahh! Ich fühl mich wie ein frisch gegossenes Pflänzchen.',
    'Durst gelöscht. Du bist mein Lieblingskellner.',
    'Wasser marsch! 💧 Jetzt bin ich wieder frisch.',
    'Gluck. Gluck. Gluck. So, jetzt bin ich wieder da.',
    'Das war Rettung in letzter Sekunde. Fast jedenfalls.',
    'Schluck! Äh, ich meine: Danke schön!',
  ];

  /// After a Klo entry that went fine or so-so (a hard one gets
  /// [toiletBad]).
  static const relief = [
    'Klo-Eintrag? Wir zwei haben echt keine Geheimnisse mehr.',
    'Puh, Erleichterung! Für uns beide.',
    'Geschafft! Mein Bauch macht ein kleines Tänzchen.',
    'Notiert. Ich hab natürlich diskret weggeschaut.',
    'Ein Klo-Bericht! Du weißt, wie man mit mir redet.',
    'Steht im Protokoll. Und jetzt: Händewaschen!',
    'Platz geschaffen! Ich sag nur: Teamarbeit.',
    'Ich frag nicht nach Details. Steht ja eh alles drin.',
    'Bauch sagt Danke – und ich auch!',
    'Ab ins Protokoll damit. Ich führ hier gründlich Buch.',
    'Wir sind ein Team. Ja, auch hier.',
  ];

  static const toiletBad = [
    'Oh nein … ich drück dich. Danke, dass du es eingetragen hast.',
    'Das klingt nicht so schön. Ich bin bei dir.',
    'Kopf hoch – ich bin da. Gut, dass du es notierst.',
  ];

  static const gutGood = [
    'Juhu, guter Bauchtag! Ich tanz schon.',
    "Bauchglück! Ich hab's ja gewusst.",
    "Dein Bauch ist gut drauf? Dann bin ich's auch!",
    'Yeah! Das nenn ich Bauchgefühl deluxe.',
    'Gute Laune im Bauch – ich mach gleich eine Rolle.',
    'Ha! Heute sind wir zwei unschlagbar.',
    'So mag ich das. Genau so!',
    'Guter Bauch, guter Buddy. Ganz einfach.',
    'Ich wusste, heute wird gut. Ich bin quasi Hellseher.',
    'Wohlfühlbauch! Ich kuschel mich gleich rein.',
    'Jackpot! Bauch zufrieden, Buddy zufrieden.',
    'Das freut mich so, ich wackle schon mit allem.',
  ];

  static const gutNeutral = [
    'Okay, notiert. Geht ja schon mal!',
    'So mittel? Kenn ich. Danke fürs Eintragen!',
    'Ein ganz normaler Bauchtag – und du hast dran gedacht. Stark!',
    'Nicht wow, nicht autsch. Notiert!',
    'Auch Mittel-Tage helfen mir beim Rätseln. Danke!',
    'Geht so? Dann bleib ich heute extra nah bei dir.',
    'Notiert. Ich bin Bauch-Detektiv, jedes Detail zählt.',
    'Halb gut ist besser als gar nicht gut.',
    'Ehrlich eingetragen – genau so mag ich das.',
    'Unspektakulär? Für mich trotzdem spannend.',
  ];

  static const gutBad = [
    'Oh nein … ich drück dich. Danke, dass du es eingetragen hast.',
    'Das tut mir leid. Du bist nicht allein, ich bin da.',
    'Schwerer Bauchtag? Ich bleib bei dir.',
  ];

  static const Map<BuddyMood, List<String>> mood = {
    BuddyMood.happy: [
      "Mir geht's richtig gut. Du darfst stolz auf dich sein.",
      'Schön, dass du da bist! Ich hab dich vermisst.',
      'Heute läuft es rund – {streak} Tage in Folge!',
      'Alles bestens hier. Wollt ich nur mal sagen.',
      'Ich bin zufrieden. Selten, aber wahr.',
    ],
    BuddyMood.nervous: [
      'Ich bin ein bisschen aufgeregt …',
      'Kribbelt irgendwie im Bauch. Bei dir auch?',
      'Puh, tief durchatmen – wir schaffen das.',
    ],
    BuddyMood.inLove: [
      'Ich hab dich so lieb! Ja, schon wieder.',
      'Mein Lieblingsmensch bist du. Ohne Konkurrenz.',
      'Herzchen im Bauch, überall Herzchen!',
      'Ich schmelz gleich. Hör auf, so nett zu sein.',
    ],
    // Also after a „mittel" Bauchgefühl: calm, never „alles gut".
    BuddyMood.zen: [
      'Ganz entspannt … ommm.',
      'Wir lassen es heute ruhig angehen.',
      'Atme ein, atme aus. Ich bin da.',
    ],
    BuddyMood.energetic: [
      'Wir sind heute ein Top-Team! Vor allem ich.',
      'Wow, so viel Power heute – {streak} Tage am Stück!',
      'Ich könnte Bäume ausreißen! Kleine. Mit Hilfe.',
      'So viel Energie – ich renn gleich im Kreis.',
    ],
    BuddyMood.hungry: [
      'Hallo? Hier verhungert gerade jemand. Ich.',
      'Mein Magen knurrt – was gibt es heute?',
      'Fütterst du mich? Ich guck auch ganz lieb.',
      'Hast du schon was gegessen? Ich nämlich nicht!',
    ],
    BuddyMood.sleepy: [
      'Guten Morgen … *gähn*',
      'Ich bin noch müde … fünf Minuten, ja?',
      'Zzz … oh, du bist da! Ich war gar nicht weg!',
      'Schon Morgen? Wer hat das erlaubt? *gähn*',
    ],
    BuddyMood.asleep: [
      '*schnarch* … zzZ',
      'Zzz … nur noch fünf Minuten …',
      'Zzz … ich träum gerade vom Frühstück …',
      'Zzz … nein, die Pizza gehört mir … zzZ',
    ],
    BuddyMood.empathetic: [
      'Ich bin für dich da.',
      'Ich drück dich ganz fest.',
      'Du musst nicht alles allein tragen.',
    ],
  };

  /// The dashboard's resting line for what he needs next
  /// ([nextCareAction]); [CareAction.feed] when no meter is low.
  static const care = <CareAction, List<String>>{
    CareAction.breakfast: [
      "Guten Morgen! Was gab's zum Frühstück? 🍳",
      'Frühstück? Ich bin bereit. Seit Stunden. ☕',
      'Ich hab Frühstückslaune. Du auch? ☕',
    ],
    CareAction.lunch: [
      "Mahlzeit! Was gab's bei dir zu Mittag?",
      'Mittag! Mein Magen hat schon die Glocke geläutet. 🍝',
      'Lust auf Mittagessen? Ich frag für einen Freund. 🍝',
    ],
    CareAction.snack: [
      'Ein kleiner Snack? Ich sag nicht nein. 🍎',
      'Snackpause? Ich hätte da eine Idee …',
    ],
    CareAction.dinner: [
      "Was gab's zum Abendessen? 🍲",
      'Abendessen! Ich hab den Löffel schon bereit. 🍲',
    ],
    CareAction.drink: [
      'Hast du Durst? Ich nämlich schon! 💧',
      'Schluck für Schluck: Was hast du getrunken?',
      'Ich bin trocken wie ein Keks. Trinken? 💧',
    ],
    CareAction.gutFeeling: [
      "Wie geht's deinem Bauch heute? 🙂",
      'Erzähl mal: Wie fühlt sich dein Bauch an?',
      'Bauch-Check! Wie ist die Lage da drin?',
    ],
    CareAction.feed: [
      "Mir geht's richtig gut, danke dir! 💚",
      'Du hast toll für uns gesorgt!',
      'Satt, glücklich, verwöhnt. Weiter so!',
      'Rundum zufrieden. Ich schnurr gleich.',
    ],
  };

  /// Right after a log, when what he asks for next is more of the same
  /// (a drink logged for earlier leaves Trinken the lowest): he thanks for
  /// it first instead of the [care] line („Hast du Durst?" just after a
  /// drink).
  static const careAfterLog = <CareAction, List<String>>{
    CareAction.drink: [
      'Danke fürs Trinken! 💧',
      'Ahh, das tat gut! Noch einen? 💧',
    ],
  };

  /// What the dashboard's Buddy says for [announcement]: a streak-saver
  /// used or earned, new tips, a failed first tip (whether
  /// the weekly tips stay on, [weeklyTipsOn]); null for those that end in
  /// a sheet or page instead.
  static String? announcementLine(
    BuddyAnnouncement announcement, {
    required bool weeklyTipsOn,
  }) => switch (announcement) {
    BuddyAnnouncement.saverUsed => saverUsed,
    BuddyAnnouncement.saverEarned => saverEarned,
    BuddyAnnouncement.tipsArrived => tipsArrived,
    BuddyAnnouncement.firstTipFailed => JourneyCopy.firstTipFailed(
      weeklyTipsOn: weeklyTipsOn,
    ),
    BuddyAnnouncement.goalReached ||
    // The streak-lost page says it.
    BuddyAnnouncement.streakBroken ||
    BuddyAnnouncement.weeklyTipsOffer ||
    BuddyAnnouncement.firstTipOffer ||
    BuddyAnnouncement.day3Recipe ||
    BuddyAnnouncement.journeyReward ||
    BuddyAnnouncement.patternsUnlocked ||
    // The test's cues name their subject: the hero says them.
    BuddyAnnouncement.testOffer ||
    BuddyAnnouncement.testReintro ||
    BuddyAnnouncement.testDone ||
    // In its own sheet, naming the finding.
    BuddyAnnouncement.findingFirmed ||
    // In its own sheet, naming the pair.
    BuddyAnnouncement.triedFollowUp => null,
  };

  static const saverUsed =
      'Puh! Der Streak-Saver hat uns gestern gerettet. Knapp! 🛡';
  static const saverEarned =
      'Streak-Saver verdient! 🛡 Ich pass gut drauf auf.';
  static const tipsArrived =
      'Neue Tipps sind da! ✨ Ich hab schon reingeschielt.';

  /// His ask on a device without the OS permission, while the user wants
  /// notifications (a new phone, a reinstall): its sheet's line (his bubble
  /// holds no more), with why below him, [deviceOptInBody].
  static const deviceOptInAsk = 'Soll ich dich hier auch erinnern? 🔔';
  static const deviceOptInBody =
      'Auf diesem Handy sind Benachrichtigungen noch aus.';

  /// His thanks once they are on.
  static const remindersOn = 'Danke! Ich sag dir Bescheid 🔔';

  /// Home's thanks for today's first counted entry, with the [streak].
  static String streakThanks(int streak) =>
      'Danke! 🔥 $streak ${streak == 1 ? 'Tag' : 'Tage'}';

  /// The dashboard's next-action button's label (its need's sticker icon
  /// leads it): the meal the time of day asks for, logging a need
  /// („Trinken eintragen") or „Essen eintragen".
  static String careButton(CareAction action) => switch (action) {
    CareAction.breakfast => 'Frühstück eintragen',
    CareAction.lunch => 'Mittagessen eintragen',
    CareAction.snack => 'Snack eintragen',
    CareAction.dinner => 'Abendessen eintragen',
    CareAction.drink => CareNeed.drink.logLabel,
    CareAction.gutFeeling => CareNeed.gutFeeling.logLabel,
    CareAction.feed => CareNeed.food.logLabel,
  };

  /// Sleepy lines outside the morning: late evening and night.
  static const sleepyNight = [
    'Schon spät … *gähn* Gute Nacht bald?',
    'Mir fallen die Augen zu … *gähn*',
    '{name} geht jetzt schlafen … *gähn*',
  ];

  static String pick(List<String> pool, Random rnd) =>
      pool[rnd.nextInt(pool.length)];

  static String fill(String s, {required String name, int streak = 0}) =>
      s.replaceAll('{name}', name).replaceAll('{streak}', '$streak');
}
