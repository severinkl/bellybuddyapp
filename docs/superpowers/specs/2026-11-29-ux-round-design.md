# UX round — Design

**Status:** scope and the product calls marked „Severin" are the owner's (2026-11-29, verbatim in §2). Everything marked
„Claude's call" is the planner's ruling, with what it costs if wrong. Built after the combined release (privacy policy
`2026-12-15`), shipped as the next release together with ONE policy bump (§12).
**Input:** `.superpowers/tracks/ux-review-2026-11-29.md` (findings A1–A25, B, C1–C15), re-verified against the code at app
`origin/develop` 170f3b1 and core `origin/develop` 16909b6 (corrections in §3).
**Repos:** app `bellybuddyapp` (public), core `bellybuddy-core` (private), web `bellybuddy-connect` (private; T9 only).
**Plans:** `docs/superpowers/plans/2026-11-29-ux-*.md`, overview `2026-11-29-ux-round-overview.md`.

## 1. Intent

The app logs well but slowly, finds things but leaves the user alone with them, and its first week asks a lot before it
gives anything. This round makes logging take one or two taps, turns every finding into a next step, makes the first week
honest about what comes when (and what needs Plus), makes notifications respectful (fewer, never after the entry exists,
never at night), and fixes the defects that lose data or mislead.

**Success:** „Blähungen jetzt" in 4 taps instead of 6; a repeat meal in 3 taps; no reminder for a meal already logged; a
test result that changes what the app shows; a new user's first entry after about 6 screens instead of 11; no user data
lost by a tap, a photo or a race.
**Anti-goals:** wording that reads as diagnosis; nudges that pile up on a bad day; a feature that only works with Plus on or
only with Plus off; anything sent to the AI provider that the policy does not name.

## 2. Decisions

### 2.1 Severin (verbatim, 2026-11-29)
- Scope: ALL findings (A, B) and ALL larger ideas (C), incl. offline drafts/queue, home-screen widget/quick actions, weekly
  recap, data export, notification centre with quiet hours. Built AFTER the combined release, as the next release.
- Profile questions (gender, birth year, height, weight): KEEP, he wants them used. … optional + honest helper text, asked on
  day 2–3 instead of before the first entry; first uses = hydration goal from weight, age/sex as context for weekly tips
  (needs a privacy-policy line → next bump), cohort priors later.
- Own drink delete: drink disappears from the picker, past entries stay.
- Muster after a break: once unlocked stays unlocked, with a hint how old the patterns are.
- Free users + Muster: variant B = one finding as a taste, rest behind Plus; honest day-7 celebration text; no rating ask on
  that visit.
- Test result effects: after "tolerated" not flagged for 60 days; after "not tolerated" offer to avoid, recipes/alternatives
  follow. Flag the rule for Susi.
- Symptoms: notes field yes; new symptoms only after Susi's selection.
- Reminder defaults: meals 12:30 and 18:30, Bauchgefühl 20:00 merged with the evening review into one notification.
- Decided by the reviewer (he did not object): all clear defects, logging friction fixes, clarity fixes, reminder rules,
  glossary for terms/error texts (he strikes what he dislikes).

### 2.2 Severin, follow-up (via the controller, 2026-11-29)
1. Profile questions confirmed. Weight → personal hydration goal (about 30–35 ml per kg; a defensible rule, capped, a default
   for users without weight, never BMI or any judgement; optional question). Age and sex → context for the weekly tips,
   behind the next privacy-policy bump. No use of these factors in the pattern evaluation itself: cohort-style priors
   („people like you") are OUT for now.
2. NEW track T9: cycle tracking and cycle-aware tips (roadmap F4), designed in §11.
3. Mockups for approval where a visual decision is his; tracks without open visual decisions start first (overview).
4. „bau die Empfehlungen": every recommended visual direction is approved for building; mockups are shown to him next to the
   built screens. The directions (verbatim from the controller): Home first week = compact „Deine erste Woche" guide card with
   7 day dots under the Buddy, one next-action button, other cards collapsed into „Mehr für heute (n)"; test day = a Home test
   card with avoid-chips, „Was kann ich stattdessen essen?" and 5+3 progress dots; meal tracker = „Zuletzt gegessen" rows with
   one-tap „Nochmal" on top, the four entry ways as tiles, quick time chips; Bauchgefühl = one screen, „Alles gut" one-tap
   save, sliders below, „Speichern" always visible, mood and note as optional collapsed rows; „Ich" = three groups „Mein
   Fortschritt", „Teilen", „App"; notifications = one list of all types with time + switch, quiet hours row, „Wir erinnern
   dich nicht, wenn du schon eingetragen hast."; weekly recap = one scroll with 4 short cards; cycle = opt-in card, „Periode"
   tracker sheet (begonnen/geendet/läuft, optional strength), a thin band above the wellbeing chart in Verlauf with one neutral
   line; Muster without Plus = one finding in full with next steps, further rows locked, calm Plus card, honest day-7
   celebration; widget = small (Buddy + Trinken, Bauchgefühl, Klo) and medium (adds today's glasses and „Wie zuletzt").
   The sections below follow these directions; where the code needs something extra it says so.

### 2.3 Claude's calls (the important ones; smaller ones sit with their topic)

| # | Call | Cost if wrong |
|---|---|---|
| R1 | One policy bump for the whole round, written last from what merged (§12); features that need it are gated on the new consent version server-side and ship in the same release. | If the bump slips, T3's avoid list, T4's tips context and T9 wait; everything else ships. |
| R2 | Future times are refused (more than 5 min ahead) in all four trackers (A22). | Someone who pre-logs a planned meal can't; they log it later. |
| R3 | „Muster stays unlocked" is stored server-side as `profiles.patterns_unlocked_at`, set by the app the first time the 30-day rule unlocks. | Users who unlocked before this release and are on a break now re-lock once until they reach 7 days again (no history to backfill from). |
| R4 | Registration completeness becomes `profiles.registered_at`, set by the wizard; no longer „all five profile fields set". | None known; core's `app_registered()` accepts either during the transition. |
| R5 | Reminders become one-shot notifications planned 7 days ahead and re-planned on every entry, app start and day change, instead of daily repeats. | A user who does not open the app for 7 days gets no reminders after day 7 (arguably right). |
| R6 | Skip-if-logged has no switch: a meal reminder is skipped when a meal was logged in the 3 h before it; the evening one when both Bauchgefühl and the review are done. | Someone who wants reminders regardless can't have them. |
| R7 | Push goes to every registered device (`push_tokens`), not the single `profiles.fcm_token`. | — (fixes „last device wins"). |
| R8 | Quiet hours default ON 22:00–07:00; server pushes inside them wait in a queue until the end; reminder times cannot be set inside them. | A user who wants a 22:30 reminder must change quiet hours first. |
| R9 | „Meide ich gerade" is a separate, stored list (new table), never written into „Unverträglichkeiten" (that list means „ärztlich festgestellt"). | One more concept; the glossary carries it. |
| R10 | Test results stay computed, never stored (the policy says so); only the user's choice „Erstmal meiden" is stored. | — |
| R11 | Undo replaces the diary delete confirm: the delete commits 5 s later unless „Rückgängig". | An app kill within 5 s keeps the entry. |
| R12 | Offline queue on device (connectivity_plus + files in the app's documents dir); meal drafts are never auto-analysed. | A photo-only meal saved offline needs one more tap later. |
| R13 | Home-screen widget buttons are deep links (no logging and no auth inside the widget); „Wie zuletzt" opens the app, which saves the last drink with „Rückgängig"; the medium widget's glasses come from a day total the app writes to the widget store (date-stamped, shown as 0 on another day). The glasses need an iOS App Group (owner steps in the overview). | If the App Group setup is not done, iOS ships the small widget only. |
| R14 | Weekly recap is computed on the device and free; its notification exists but defaults OFF. | Fewer people find the recap. |
| R15 | The doctor summary is a PDF built on the device (`pdf` package), shared through the share sheet; it lives with the recap in T6 (shared period-summary builder). | One new app dependency. |
| R16 | Cycle data is never sent to the AI provider in this round; cycle-aware „tips" are fixed, Susi-approved lines chosen on the device. | Less personal cycle tips until a later bump. |
| R17 | Height is not asked anywhere new (no use exists); it stays editable in Profil. Listed for the owner in the overview. | Owner wanted it asked; re-adding is one field. |
| R18 | Hydration rule: 30 ml × kg, rounded to 250 ml, clamped 1,5–2,5 l; without weight 2,0 l; the user can set an own goal. | Susi may want 35 ml or other caps: constants. |

## 3. What the code says (corrections to the review)

Verified TRUE as written: A1, A2, A3, A4, A5, A10, A12, A13, A14, A15, A19, A20, A21, A22, A23, A24, A25, B (all friction items
except where noted), C2 (nothing exists), C4 (no Home card; only two test reminders at 09:00), C11, C14, C15.

Corrected:
- **A6** is worse than reported: if the router disposes the wizard before `_createProfile` runs, every wizard answer is lost
  and the user ends as in A5. If the stale empty fetch lands last, the user stays on the consent screen.
- **A7:** Home's opt-in dialog has no „Später" (it closes with ×); „Später" is the Buddy onboarding's reminder step. Both call
  `postponeReminders`, which writes every notification flag off server-side when the new device has no permission yet.
- **A8:** a verdict is not permanent: Alternativen › Alternative › „Zurücksetzen" removes it. True: on the review card „Passt
  nicht für mich" is the only „no" (× closes the whole review for the day), and a skip pushes every sibling (same name before
  „ (") to tier 3, which the review never offers again.
- **A9:** partly: the server already does not propose a retest for 60 days (`NO_RETEST_DAYS`) and sends tests to the weekly
  tips. True for the app: recipes, alternatives, „Fällt mir auf", Home and the review card ignore results; the review can
  propose replacing the running test's food.
- **A11:** the app model's defaults are one meal time 18:00 and Bauchgefühl 20:00 (not 18:00/20:00 meals); new users get the
  DB defaults 11:55, 18:00 and 07:15 because `createProfile` strips the times. Reminder flags default ON before any OS
  permission, contradicting the model comment.
- **A16:** partly: the four fields are used, but only as the completeness check (Buddy gate, core `app_registered()`), never
  for analysis. The wizard pre-fills 1985 / 170 cm / 70 kg, so stored values may not be real.
- **A18:** the server resolves an exact shared name („Ei") through `ensure_ingredient`, so short words are entered blind, not
  always as private rows.
- **Welcome „8 s":** the button needs a tap on the Buddy first, then about 7 s (5 s with reduced motion).
- **Home worst case:** at most 3 cards under the hero (review, insight, tips), not 4.
- **C1:** a recent-meals picker exists, but only in Rezepte (meal → recipe), not for logging.
- **B undo:** the diary already confirms deletes; the change is confirm → undo.
- **Klo scale:** the slider shows three labels (sehr hart / normal / flüssig) over 1–5; the DB allows 1–7.

New findings while verifying (planned in T1 unless noted): deleting an own ingredient has no try/catch and no confirm;
removing the meal photo resets a typed title; `ToleranceTestScreen` and the review's test line stay reachable while Muster
are locked; recipe ranking uses „Fällt mir auf" items without a Plus check (T3 variant B); one `fcm_token` per user, so the
last device wins (T5); the `sad` Buddy pool is unreachable.

## 4. Glossary (one user-facing term per concept)

| Concept | Term | Strings to change |
|---|---|---|
| A recipe without anything the user avoids or doesn't tolerate | „Passt zu dir" | `collection_screen.dart:130` „Passt zu mir" → „Passt zu dir" |
| The user's own verdict on an alternative | „Passt für mich" / „Probiere ich" / „Passt nicht für mich" (first person: they are the user's answers) | none |
| Ingredients the user stated (diagnosed) | „Unverträglichkeiten" | none |
| Things the user chose to leave out for now (new, T3) | „Meide ich gerade" (list), „meidest du" (marks) | `recipe_copy.dart:13,14,25,40,83`, `collection_screen.dart:131`: „kritisch" → „1 Zutat, die du meidest" / „$n Zutaten, die du meidest" / „— meidest du" / „meidest du" / „Ich tausche, was du meidest …" / „Nur Rezepte ohne Zutaten, die du meidest" (marks cover Unverträglichkeiten and the avoid list) |
| Diet | „Ernährungsform" | `recipe_copy.dart:61` „Passt nicht zu deiner Ernährungsweise ($diet)" → „Nicht für deine Ernährungsform ($diet)" |
| Belly Buddy's weekly AI texts | „Tipps" (set), „Tipp" (one), switch „Wöchentliche Tipps" | `recommendation_summary_card.dart:17` „Dein Wochenbrief" → „Zusammenfassung"; `recommendation_card.dart:155` „Fokus der Woche" → „Tipp der Woche"; `recommendations_screen.dart:185` → §5 pattern |
| Texts from a connected professional | „Tipps von deiner Berater:in" | `dietitian_tips_section.dart:144` „Von deiner Berater:in" → „Tipps von deiner Berater:in" |
| The connected professional | „Berater:in"; examples only as „z. B. Diätolog:in oder Ärzt:in" | `me_screen.dart:301` → „Tagebuch freigeben, z. B. für Diätolog:in oder Ärzt:in"; `shares_screen.dart:228`, `plus_copy.dart:17` likewise; `dietitian_card.dart:9` stays (a profession) |
| Ingredient swaps | „Alternativen" (never „Vorschläge") | `ingredient_suggestions_screen.dart:114` → „Alternativen werden geladen …", `:116` → §5, `:160` → „Noch keine Alternativen.", `:178` → „1 Alternative" / „$n Alternativen" |
| The tolerance test | „Verträglichkeits-Test", short „Test", verb „testen" — only for it | Plus trial loses „Test": `plus_copy.dart:31` „${_days(n)} gratis testen" → „${_days(n)} gratis ausprobieren"; `:117` „Gratis-Test" → „Gratis-Zeitraum"; `:118` → „Gratis bis $date"; `:119` → „Gratis-Zeitraum endet am $date" |
| A day classed hard | „schwerer Tag" | `plus_copy.dart:13,66` „schwierigen" → „schweren" |
| A pattern finding | „auffällig" / „unauffällig" (never „kritisch") | see „meidest du" row |
| 30-day item seen on exactly 2 hard days | „erst 2-mal dabei" | `insight_copy.dart:231` „noch unsicher" → „erst 2-mal dabei" („noch unsicher" stays only for the 90-day level) |
| The toilet | „Klo" | consent copy „Toiletten-Einträge" → „Klo-Einträge" in the bump task (§12) |
| Evening summary card | „Tagesrückblick" | none |
| Monday summary (new, T6) | „Wochenrückblick" | none („Wochenbrief" disappears) |
| Scheduled local notices | „Erinnerungen"; all notices incl. push: „Benachrichtigungen" | §6 |
| The doctor PDF (T6) | „Zusammenfassung zum Mitnehmen" | new |
| A not-yet-sent entry (T7) | „noch nicht gesendet"; an unfinished meal: „Entwurf" | new |

The vocabulary test (`test/utils/vocabulary_test.dart`) gets the new bans: `\bkritisch`, `Wochenbrief`, `Fokus der Woche`,
`Gratis-Test`, `gratis testen`, `schwierige[nr]? Tag`, `Toilette`, `Vorschläge?\b` (outside `ingredient_suggestion*` model
names, which are identifiers, not literals), plus the error bans in §5.

## 5. Error messages: one pattern

| Situation | Text | Action |
|---|---|---|
| An action failed (save, delete, send) | „{Was} hat nicht geklappt. Versuch es bitte nochmal." e.g. „Speichern hat nicht geklappt. Versuch es bitte nochmal." | SnackBar; with „Nochmal" when the action can be repeated as is |
| Loading failed | „{Was} konnte gerade nicht geladen werden." / „{Was} konnten gerade nicht geladen werden." | inline, button „Nochmal versuchen" |
| Offline (T7) | „Du bist gerade offline. Ich speichere das und schick es, sobald du wieder online bist." | none |
| Too many requests / server busy | „Gerade ist viel los. Versuch es in ein paar Minuten nochmal." | none |
| Signed out by the server (T7) | „Du wurdest abgemeldet. Melde dich wieder an – deine Einträge sind sicher." | on the sign-in screen |
| Something the user must change | say what to change: „Diese Uhrzeit liegt in der Zukunft. Wähl bitte eine Zeit bis jetzt." | inline or SnackBar |

Banned in literals (vocabulary test): `Fehler beim`, `Fehler bei der`, `fehlgeschlagen`, `Ein Fehler ist aufgetreten`,
`Erneut versuchen`, `versuche es erneut`, `Bitte erneut`, `später noch einmal`. One helper owns the strings:
`lib/utils/error_copy.dart` (`ErrorCopy.actionFailed(String what)`, `ErrorCopy.loadFailed(String what, {bool plural})`,
`ErrorCopy.retry = 'Nochmal versuchen'`, `ErrorCopy.busy`, `ErrorCopy.offline`, `ErrorCopy.signedOut`) and
`showErrorSnack(BuildContext, String message, {VoidCallback? onRetry})`. `saveWithFeedback`'s default becomes
`ErrorCopy.actionFailed('Speichern')`; `BbErrorState`'s defaults become `ErrorCopy.loadFailed('Das')`-style „Das konnte
gerade nicht geladen werden." and „Nochmal versuchen". Every string in the review's error inventory (about 60) is mapped by
T1's copy task; product-specific texts that already say what happened („Der Kauf hat nicht geklappt. Du wurdest nicht
belastet.") stay.

## 6. Notification model

| # | Type | Delivery | Default | Switch (profile column) | Skip-if-logged | Text |
|---|---|---|---|---|---|---|
| 1 | Mahlzeiten-Erinnerung | local, 12:30 and 18:30 (up to 4 times) | on | „Mahlzeiten" (`reminders_enabled`, times `meal_reminder_times`) | a meal logged in the 3 h before | existing slot pools (`ReminderCopy`) |
| 2 | Abend-Erinnerung (Bauchgefühl + Tagesrückblick merged) | local, 20:00 (`daily_review_time`) | on | „Am Abend" (`daily_summary_enabled`) | both done: a Bauchgefühl today AND the review closed or empty | no Bauchgefühl today: „Wie geht's deinem Bauch heute? Trag kurz dein Bauchgefühl ein." → Bauchgefühl tracker; Bauchgefühl done: „Dein Tagesrückblick ist da." → Home; days ahead (not yet known): „Wie war dein Tag? Ich bin gespannt." → Home |
| 3 | Verträglichkeits-Test | local, 09:00 on start, reintroduction and result day | on | „Verträglichkeits-Test" (`test_reminders`) | — | start (new): „Heute geht dein Test los: ${leaveOut} Tage ohne ${name}." / group „… ohne Lebensmittel mit ${mit}."; reintro and result: existing `TestCopy` |
| 4 | Neue Tipps (weekly job and admin send) | server push | off until the user allows notifications, then on | „Neue Tipps" (`push_enabled`) | — | existing |
| 5 | Tipps von deiner Berater:in | server push | on once allowed | „Tipps von deiner Berater:in" (`dietitian_tip_push`, new) | — | existing `TIP_PUSH` |
| 6 | Wochenrückblick (T6) | local, Monday 09:00 | **off** | „Wochenrückblick" (`weekly_recap_reminder`, new) | recap already opened | „Dein Wochenrückblick ist da. Magst du reinschauen?" |
| 7 | Zyklus (T9) | none | — | — | — | — |

- **Master switch** „Benachrichtigungen" (`notifications_enabled`, new, default true) pauses everything without changing the
  per-type switches; turning it on restores them. Server pushes need master AND type AND a device token; local ones need
  master AND type AND the device's OS permission.
- **Per device vs. per user:** the switches are the user's wishes (server, all devices). The OS permission is per device. A
  device without permission never writes a switch off. `notification_opt_in_at` (new) records that the user answered the
  opt-in once; a new device then does not show the big dialog, only the Buddy's light ask „Auf diesem Handy sind
  Benachrichtigungen noch aus. Soll ich dich hier auch erinnern?" [Einschalten] [Nicht auf diesem Handy] — the second
  remembers per device (prefs) and changes nothing on the server. Reinstall = new device.
- **Quiet hours** „Ruhezeiten" (`quiet_hours_enabled` true, `quiet_start` '22:00', `quiet_end` '07:00'): no local
  notification is planned inside them (times picked inside are refused: „Das liegt in deinen Ruhezeiten (22:00–07:00)."; a
  09:00 test reminder inside a late quiet end moves to the end); server pushes inside them wait in `push_queue` and go out at
  the end in the user's `timezone` (dropped after 24 h).
- **One sheet per Home visit** stays: the first-run opt-in dialog becomes a cue of the Buddy's queue.
- **Defaults migration:** new rows get `{12:30,18:30}` and '20:00'; existing rows still holding the untouched old defaults
  (`{11:55,18:00}`, `{07:15}`, '19:30') are moved to the new ones; changed values stay. `mood_reminder_times` and
  `daily_review_reminder` are no longer read (columns stay; additive).

## 7. T1 — Defects and safety (design)

- **A1 own drink:** the trash icon becomes „Aus der Liste entfernen" (tooltip) and opens „${name} aus deiner Liste
  entfernen?" / „Deine bisherigen Einträge mit ${name} bleiben im Tagebuch." [Abbrechen] [Entfernen]; afterwards SnackBar
  „${name} entfernt." [Rückgängig]. It sets `drinks.archived_at`; the picker, search and quick grid hide archived drinks; old
  entries keep showing the name. Creating a drink with the name of an own archived one un-archives it.
- **A2 photo after typing:** a typed title (anything but „Neue Mahlzeit") stays; ingredients merge (typed first, then the
  photo's, no duplicates by `ingredientKey`); SnackBar „Ich hab ${n} Zutaten vom Foto ergänzt." when typed ones existed.
  Removing the photo keeps a typed title.
- **A3, A13, A14:** see T3 (A3, A14 belong to variant B) and here A13: while Plus is locked the day-3 offer reads „Ich hab
  genug für deinen ersten Tipp! Soll ich ihn dir machen? ✨" / „Den ersten Tipp mach ich dir gratis. Jeden Montag neue Tipps
  gibt's mit Belly Buddy Plus. Dafür schicke ich deine Einträge der letzten Wochen, die Muster daraus und deine Bewertungen
  meiner Tipps an unseren KI-Dienst." and „Ja, gern" makes the first tip without switching weekly tips on.
- **A4 stays unlocked:** unlocked = the 30-day rule OR `patterns_unlocked_at` set. While the 30-day counts are below the rule
  the Muster page shows on top: „Deine Muster stützen sich gerade auf wenige Einträge: ${n} Tage mit Einträgen in den letzten
  30 Tagen. Je mehr du einträgst, desto genauer werden sie." and, if the last entry is more than 7 days ago, „Dein letzter
  Eintrag ist ${k} Tage her." The 7-dot journey card never returns once unlocked.
- **A5, A6 registration:** a registration gate: signed in, profile loaded, `registered_at` null → `/registration?resume=1`
  (the wizard without the sign-in step; consent step only if not consented). While the wizard runs the consent and Buddy
  gates leave `/registration` alone. Right after sign-up the wizard writes all answers, consent and `registered_at` in one
  upsert, then the Buddy name, then navigates. A new account from „Ich habe schon ein Konto" lands in the resumed wizard.
- **A15:** admin pushes respect the user's switch (the `force` flag is removed).
- **A18 ingredient search:** searches from 2 characters (trimmed); a failed search shows „Die Suche geht gerade nicht. Du
  kannst „${typed}" trotzdem hinzufügen."; deleting an own ingredient asks „${name} löschen?" / „Die Zutat verschwindet
  aus deiner Liste. Mahlzeiten, in denen sie vorkommt, bleiben." and reports failure (§5).
- **A19:** under a disabled „Speichern": „Füg mindestens eine Zutat hinzu, dann kannst du speichern."; a failed analysis shows
  inline „Die Analyse hat gerade nicht geklappt." [Nochmal versuchen]; an analysis with no ingredients: „Auf dem Foto hab ich
  nichts erkannt. Trag die Zutaten bitte selbst ein."
- **A20:** „Deine Getränke konnten gerade nicht geladen werden." [Nochmal versuchen].
- **A21:** Klo, Bauchgefühl and Trinken ask like the meal: „Änderungen verwerfen?" / „Deine Änderungen gehen verloren."
  [Weiter bearbeiten] [Verwerfen] — when something differs from the screen's start state.
- **A22:** today's time picker stops at now; saving more than 5 min ahead: „Diese Uhrzeit liegt in der Zukunft. Wähl bitte
  eine Zeit bis jetzt."; Home's meters ignore entries later than now.
- **A24:** the dead `/reset-password` route and screen go.
- **A25:** „So geht's: ${leaveOut} Tage lässt du ${name} weg, danach isst du ${name} ${reintro} Tage wieder ganz normal. …"
  (groups unchanged); the empty Tipps screen: switch off → „Wöchentliche Tipps sind aus. Schalte sie ein, dann bekommst du
  jeden Montag 2–3 Tipps." with the switch; on → „Deine Tipps kommen jeden Montag, sobald du in der Woche mindestens 5
  Mahlzeiten eingetragen hast."
- **Account:** „Gefahrenzone" → „Konto löschen" (section); „Abmelden" asks „Abmelden?" / „Deine Einträge bleiben gespeichert.
  Du kannst dich jederzeit wieder anmelden." [Abbrechen] [Abmelden].
- **Buddy on bad days:** after a „Schlecht" Bauchgefühl or a hard Klo today, the resting mood is `empathetic` for the rest of
  the day; `energetic` („Ich könnte Bäume ausreißen!") and `hungry` lines never show that day; the unreachable `sad` pool is
  removed.
- **Copy sweep:** §4 and §5 applied everywhere.

## 8. T2 — Faster logging (design)

- **Bauchgefühl (one screen):** the tabs go. Top: time chips; then a large one-tap button „Alles gut" (all four symptoms 1,
  saves at the chosen time); then the four symptom sliders; then two collapsed optional rows „Stimmung (optional)" (opens the
  existing mood sliders inline) and „Notiz (optional)"; „Speichern" pinned and always visible. The Log sheet's „Bauchgefühl"
  tile gets an „Alles gut" chip that saves without opening the tracker, then SnackBar „Bauchgefühl eingetragen."
  [Rückgängig]. „Blähungen jetzt": + → Bauchgefühl → slider → Speichern = 4 taps; „alles gut": 2 taps from the Log sheet.
  (Claude's call: no „Wie zuletzt" chip for symptoms — the approved direction has one big button only.)
- **Ingredient field** stays open and focused after each add; „Fertig" or tapping outside closes it.
- **Drink amount** is preselected: that drink's last amount, else 250 ml.
- **Success overlay** closes by itself after 2,5 s unless it carries an action pill or the day's first streak flame.
- **Time chips** in every tracker above the date/time chips: „Jetzt", „vor 1 Std", „vor 3 Std", „Gestern" (yesterday, same
  clock time); a chip that would land before 00:00 of yesterday or in the future is not shown.
- **Consistency:** titles „Was hast du gegessen?" (placeholder of the editable meal title stays „Neue Mahlzeit"), „Was hast du
  getrunken?", „Wie geht's deinem Bauch?", „Wie war's am Klo?"; time row at the top; primary button pinned at the bottom,
  label „Speichern" (the drink's summary „250 ml Wasser" moves above it); success headline „Eingetragen!" (calm: „Eingetragen.")
  with sub-line „${Was} ist in deinem Tagebuch." (Mahlzeit / Getränk / Bauchgefühl / Klo-Eintrag); every diary sheet has a
  labelled „Bearbeiten" button; a drink entry can change its drink.
- **Meal tracker layout:** on top „Zuletzt gegessen": up to 3 rows of recent distinct meals (title + ingredients summary),
  ordered by how often they were eaten in this time slot (morning 5–10, midday 11–16, evening) in the last 14 days; a meal
  eaten ≥ 3 times in this slot is labelled „Oft um diese Zeit". Each row has a one-tap „Nochmal" that saves the meal at the
  chosen time right away (title + ingredients, no photo) with SnackBar „${title} eingetragen." [Rückgängig]; tapping the row
  itself fills the tracker for editing. Below: the four entry ways as equal tiles „Foto", „Galerie", „Rezept", „Barcode"
  (today's camera/gallery buttons, the recipe picker and the product finder; „Rezept" shows only with saved recipes, the grid
  reflows to three), then the quick time chips, title and ingredients. The diary's meal sheet gets „Nochmal eintragen"
  (tracker filled, time now). Repeat meal: + → Mahlzeit → „Nochmal" = 3 taps.
- **Notes:** „+ Notiz" on all four trackers and diary sheets (max 500 characters, hint „Was dir sonst auffällt, z. B. Stress
  oder ein Restaurantbesuch"). Notes appear in shares (policy §5 already says so) and never go to the AI provider (already true;
  T1 adds a guard test).
- **Undo:** diary delete removes the entry at once with SnackBar „Eintrag gelöscht." [Rückgängig] (5 s), then commits.
- Not now: more symptoms and the Bristol scale (Severin: only after Susi's selection).

## 9. T3 — From finding to action (design)

- **Learned record** (computed on the device, nothing new stored except the avoid list): per subject (ingredient or FODMAP
  group) whether it was tested (outcome, end day), whether the user avoids it, and the user's alternative verdicts.
- **Tolerated** (`better`, `no_difference`): for 60 days after the test's end the subject is not a Home pick, not a review
  proposal and not ranked down in recipes; in „Fällt mir auf" it shows muted with „getestet: kein Problem" / „getestet: kein
  klarer Unterschied". For a group, an ingredient counts as covered only if that group is its only high FODMAP group.
- **Not tolerated** (`worse`, `slightly_worse`): the result screen offers „Erstmal meiden" / „Nicht meiden". Avoided subjects
  mark recipes („meidest du"), rank them down, put their alternatives first in Alternativen and in the review. Result text for
  `slightly_worse` keeps the repeat suggestion. `unclear` offers only „Nochmal testen". The rule goes to Susi (§13).
- **„Meide ich gerade"** list on the Muster page and in Profil: rows „${name} · seit ${date}" (+ „nach deinem Test") with ×
  „Nicht mehr meiden"; „Etwas hinzufügen" lets the user add an ingredient or group by hand.
- **Guided test:** a Home test card while a test runs (under the hero): „Verträglichkeits-Test · Tag ${i} von ${n}", progress
  dots for the test's own phases (5 + 3 by default; leave-out dots and reintroduction dots in two groups, today ringed), the
  phase line, in the leave-out phase „Heute ohne:" with avoid-chips (the subject; for a group, its foods from the user's own
  meals, up to 4, else catalogue examples) and the button „Was kann ich stattdessen essen?" (→ Alternativen for the subject);
  in the reintroduction phase „Heute wieder mit: ${name}"; after 18:00 without a Bauchgefühl today: „Trag heute Abend noch dein
  Bauchgefühl ein, dann zählt der Tag." [Bauchgefühl eintragen]. The start reminder is T5's. The running test screen shows the
  same chips.
- **Review card:** a second „no": „Heute nicht" (this pair not again today, device only); „Passt nicht für mich" confirms
  „Okay, ich schlag dir ${y} statt ${x} nicht mehr vor." [Rückgängig]; it never proposes replacing the running test's food or
  a tolerated one.
- **Next steps:** each „Fällt mir auf" row gets [Testen] (no test running, testing allowed) and [Alternativen]; the Home pick
  the same; the result screen links „Alternativen zu ${name}" and „Rezepte ohne ${name}".
- **„Probiere ich" follow-up:** tried rows get [Passt für mich] [Passt nicht]; three days after „Probiere ich", if the
  alternative was eaten since, a Buddy cue: „Du hast ${y} statt ${x} probiert. Wie war's?" [Passt für mich] [Passt nicht für
  mich] [Weiß noch nicht].
- **Why lines** (one per item, like Wissen's „Weil …"): alternatives „Weil ${x} bei dir auffällt" / „Weil du ${x} meidest" /
  „Weil du ${x} angegeben hast"; recipes „Weil ${y} bei dir gut ankam" (a „Passt für mich" alternative) / „Ohne ${x}, das du
  meidest".
- **Jargon:** an „Was heißt das?" sheet from every FODMAP group name and badge: Fruktane „stecken z. B. in Weizen, Roggen,
  Zwiebel und Knoblauch."; GOS „stecken vor allem in Hülsenfrüchten wie Linsen, Kichererbsen und Bohnen."; Laktose „ist
  Milchzucker, z. B. in Milch, Joghurt und Frischkäse."; Fruktose „ist Fruchtzucker, z. B. in Äpfeln, Mango und Honig."; Sorbit
  „ist ein Zuckeralkohol, z. B. in Steinobst und zuckerfreiem Kaugummi."; Mannit „ist ein Zuckeralkohol, z. B. in Pilzen und
  Blumenkohl."; badges „auffällig: war an schweren Tagen deutlich öfter dabei", „noch unsicher: noch zu wenige Tage für eine
  Aussage", „unauffällig: kein Unterschied zu anderen Tagen". All Susi.
- **Variant B (free users, Plus on):** Home shows the top „Fällt mir auf" finding in full plus „+ ${n} weitere mit Belly Buddy
  Plus"; the Muster page shows that finding, the rest as blurred rows and the Plus card; recipe ranking uses only that one
  finding. Day 7 locked: „Muster frei!" / „7 Tage und 3× Bauchgefühl: Ich hab mir deine Einträge angeschaut. Eine erste
  Beobachtung zeig ich dir gleich, alle Muster gibt's mit Belly Buddy Plus." [Ansehen]; no rating ask on that visit (and
  for locked users never on the celebration day). Plus off: unchanged.
- **Firmer finding:** when an item moves from „erst 2-mal dabei" to ≥ 3 hard days, or a 90-day row reaches „auffällig", one calm
  cue per subject per 30 days: „Bei ${name} bin ich mir jetzt sicherer: Es war an ${hard} von ${hardDays} schweren Tagen
  dabei." [Ansehen] [Testen]. No confetti: it's an observation, not a win.

## 10. T4 — First week and account (design)

- **Shorter start:** wizard = Name → Gesundheitsdaten → Ernährung → Konto (→ E-Mail). Then the Buddy onboarding's first meal.
  About 6 screens to the first entry. Wizard escape hatches push instead of replace, so answers survive „Zur Anmeldung" and
  back. „Los geht's" appears after the first Buddy line (or 2,5 s).
- **„Über dich" cues** (optional, „Später" re-asks once after 3 days, then only Profil):
  - active day 2: „Magst du mir ein bisschen mehr über dich erzählen? Dann passen meine Tipps besser zu dir." → Beschwerden,
    Unverträglichkeiten (existing steps as sheets).
  - the next visit with no other sheet from day 3: „Noch drei kurze Fragen – alle freiwillig." → Geburtsjahr („Freiwillig. Ich
    nutze nur deine Altersgruppe, damit deine Tipps besser zu dir passen."), Geschlecht (Weiblich / Männlich / Divers / Keine
    Angabe; „Freiwillig. Damit deine Tipps besser zu dir passen."), Gewicht („Freiwillig. Daraus berechne ich dein Trinkziel.");
    no pre-filled values.
  - Profil shows the same fields with the same helper texts; height stays there with „Freiwillig." (R17).
- **Trinkziel:** §2.3 R18. Drink today card „Heute getrunken: ${x} l von ${goal} l", glasses up to the goal; Profil row
  „Trinkziel" · „${goal} l am Tag · aus deinem Gewicht" / „· Standard" / „· selbst gewählt"; sheet with 250-ml steps
  (1,0–4,0 l), „Automatisch berechnen", helper „Etwa 30 ml pro kg Körpergewicht, mindestens 1,5 l und höchstens 2,5 l. Hat dir
  deine Ärztin oder dein Arzt eine andere Menge gesagt, stell sie hier ein." Never BMI, never „zu viel/zu wenig".
- **Tips context (behind the bump):** the weekly-tips prompt gets „Altersgruppe" (decades „18–29" … „70+", „unter 18") and
  „Geschlecht" when set, only with consent to the new policy; not in pattern evaluation; not in any other AI call.
- **First-week guide:** while the journey runs (days 1–7, until the Muster unlock), the journey card becomes a compact „Deine
  erste Woche" card directly under the Buddy: the 7 day dots (today ringed, logged days filled), one line for the next
  milestone (day 3 „In ${n} Tagen: dein erster Tipp", day 7 „In ${n} Tagen: deine ersten Muster"; with Plus on and locked
  „Eine Beobachtung gratis, alle Muster mit Belly Buddy Plus."), and ONE next-action button chosen in this order: no meal
  today → „Mahlzeit eintragen"; no Bauchgefühl today → „Bauchgefühl eintragen"; a reward to open → „Belohnung ansehen";
  else „Was kommt noch?" (the reward list sheet). All other Home cards (review, insight, tips, dietitian, test) collapse into
  one row „Mehr für heute (${n})" that expands in place; n = number of hidden cards; the row is absent when n = 0. After the
  first week Home is as today. The update dialog joins the cue queue (first cue; not while the Buddy onboarding or the
  tutorial runs).
- **Ich grouped (three groups):** „Mein Fortschritt" (Streak & Ziel, Dein Verlauf, Wochenrückblick from T6), „Teilen" (Mit
  Berater:in teilen, Zusammenfassung zum Mitnehmen from T6, Freund:innen einladen), „App" (Einstellungen, Belly Buddy Plus
  when the paywall is on, Was ist neu, Tutorial wiederholen, Belly Buddy bewerten, Feedback geben, then the version line).
  The reminders-off row stays above the groups. Einstellungen keeps its hub with: Mein Profil, Benachrichtigungen, Tipps & KI
  (new: the weekly-tips switch moved out of Benachrichtigungen, with the sentence what goes to the AI), Meine Daten (new),
  Konto & Sicherheit, Datenschutzerklärung, Produktdaten. Entdecken hides the Akuthilfe teaser while Akuthilfe is off.
- **Meine Daten:** „Daten herunterladen" (ZIP: `daten.json`, `fotos/`, `LIESMICH.txt`; file `belly-buddy-daten-${date}.zip`
  through the share sheet; at most once per 10 minutes: „Du hast deine Daten gerade erst geladen. Versuch es in ein paar
  Minuten nochmal.") and „Einwilligung widerrufen": „Einwilligung widerrufen?" / „Dann verarbeite ich deine Gesundheitsdaten
  nicht mehr: keine Muster, keine Tipps, keine Fotoanalyse, Freigaben ruhen. Deine Einträge bleiben gespeichert, bis du sie
  oder dein Konto löschst. Du kannst jederzeit wieder zustimmen." [Abbrechen] [Widerrufen] → consent gate. Server: AI routes
  (`analyze-meal`, `adapt-recipe`, `diet-recommendations`) require accepted consent. Lawyer (§13).
- **„Was ist neu":** 3 bullets per release in `lib/config/whats_new.dart`, a cue once after an update, a row in Ich.
- **Dietitian tips:** Home row „Neuer Tipp von ${sender_name}" while one is unseen → Entdecken's section; Entdecken's dot
  counts unseen ones; own push switch (T5).

## 10a. T5 — Notifications (design)
§6 is the model. The screen „Benachrichtigungen" becomes the notification centre, one list: master switch on top with the
status line „Auf diesem Handy erlaubt" / „Auf diesem Handy aus" [Einschalten]; then one row per type with its time(s) and a
switch: „Mahlzeiten" (time chips „12:30", „18:30", „+ Zeit", up to 4), „Am Abend" (time), „Verträglichkeits-Test" („09:00
an Test-Tagen"), „Neue Tipps", „Tipps von deiner Berater:in", „Wochenrückblick" („Montag 09:00"); then the row „Ruhezeiten"
(switch, „22:00 – 07:00", tap to change); footer „Wir erinnern dich nicht, wenn du schon eingetragen hast." The test screen
shows „Erinnerungen für deinen Test sind auf diesem Handy aus." [Einschalten] when the OS forbids them.

## 10b. T6 — Wochenrückblick and Zusammenfassung zum Mitnehmen (design)
- **Wochenrückblick** for the last Monday–Sunday, from Monday 00:00 for 7 days: a Home cue (Monday, first visit; the Buddy:
  „Deine Woche ist rum – magst du sehen, wie sie war?" [Ansehen]) and a screen `/weekly-recap`: one scroll with 4 short cards:
  1 „Deine Tage": „${good} gute, ${medium} mittlere, ${hard} schwere Tage" with the week's day dots and, only when both weeks
  have ≥ 4 classed days, „${d} schwere Tage weniger als letzte Woche" / „… mehr …" / „Gleich viele schwere Tage wie letzte
  Woche" (no praise or blame words); 2 „Deine Einträge": counts per kind and the streak; 3 „Dein Test": „Tag ${i} von ${n}"
  or its result line, or (none) „Kein Test diese Woche."; 4 „Deine Alternativen": „Probiert: ${y} statt ${x}" with the T3
  verdict buttons, or „Diese Woche nichts Neues probiert."; under the cards „Dein Verlauf ›" and, if a tip set exists, „Deine
  Tipps dieser Woche ›". Free; computed on the device. Past recaps open from Verlauf's weeks. Empty week (< 2 days with
  entries): no cue.
- **Zusammenfassung zum Mitnehmen** (Ich › Teilen): period 14 / 30 / 90 days; checkboxes (default on: Bauchgefühl und
  Symptome, Mahlzeiten, Klo, Getränke; Verträglichkeits-Tests, Meide ich gerade; default off: Notizen, Periode (T9)); Muster
  only while Plus is open for the user. A4 PDF on the device: title „Belly Buddy – Zusammenfassung", name line (display name
  field, default empty), period, profile basics (Ernährungsform, Unverträglichkeiten, Beschwerden), one row per day, tests with
  their result lines, footer on every page „Selbst eingetragene Beobachtungen, kein medizinischer Befund. Erstellt mit Belly
  Buddy am ${date}." Shared via the share sheet as `belly-buddy-zusammenfassung-${date}.pdf`.

## 10c. T7 — Offline drafts and save queue (design)
- Saves try the server first; on a network failure the entry goes into an on-device outbox and shows at once in Home and the
  diary with a small cloud icon and „noch nicht gesendet"; success sub-line „Gespeichert auf deinem Handy. Ich schick's, sobald
  du wieder online bist." The outbox sends on reconnect, app start and every 5 minutes while the app runs; inserts are
  idempotent (client UUID + upsert ignore-duplicates). Edits and deletes queue too, in order.
- Meal photos taken offline are stored with the outbox item and uploaded first; a meal without ingredients cannot be queued
  (it needs the analysis) — it becomes an „Entwurf". Leaving the meal tracker with changes offers „Entwurf behalten"
  besides „Verwerfen"; Home shows „Entwurf: Mahlzeit von ${time} – fertig machen" which reopens the tracker (one draft).
- A server-side sign-out shows §5's „Du wurdest abgemeldet …" on the sign-in screen; the outbox belongs to its user id and is
  sent only after that same user signs in again. Items of another user older than 30 days are dropped (logged without content).
  Claude's call: no connectivity banner app-wide; the cloud icon and the success line say enough.

## 10d. T8 — Quick actions and home-screen widget (design)
- **Quick actions** (long press on the app icon, iOS and Android): „Mahlzeit eintragen", „Getränk eintragen", „Bauchgefühl
  eintragen", „Klo eintragen" → the trackers (through the normal gates; signed out → sign-in, then the tracker).
- **Widget** (R13): small = the Buddy and three buttons „Trinken", „Bauchgefühl", „Klo"; medium = the same plus today's
  glasses („${n} Gläser heute", one per 250 ml, as in the drink tracker) and „Wie zuletzt: ${drink}, ${ml} ml". Buttons are
  deep links `bellybuddy://log/drink|gut|toilet` and `bellybuddy://log/drink-last` (the app saves the last drink at now and
  shows „${drink} eingetragen." [Rückgängig]); signed out → sign-in first, then nothing is saved automatically. The app
  writes `{date, drunkMl, lastDrinkName, lastDrinkMl}` to the widget store after every drink save/delete and on start; a
  stored date other than today shows 0 glasses. Nothing else (no symptoms, no streak). Android first-class; iOS needs the
  WidgetKit extension and an App Group (owner steps in the overview).

## 11. T9 — Cycle tracking (design)

- **Who and how:** nobody is opted in; never inferred. An opt-in card appears once on Home (inside „Mehr für heute" during the
  first week, otherwise as a card under the hero) from active day 10, for everyone who did not answer „Männlich" (incl.
  „Divers", „Keine Angabe" and skipped); it is always available to everyone in Profil › „Zyklus eintragen". Card: „Hast du
  einen Zyklus? Manche merken, dass sich ihr Bauch im Lauf des Zyklus verändert. Wenn du magst, trägst du deine Periode mit
  ein." [Ja, mit eintragen] [Nein, danke] (× = „Nein, danke"; never shown again either way). Remote flag `cycle_enabled`
  (app_config, default off) hides all of it until legal sign-off.
- **Own consent:** a screen before the first entry: „Deine Periode eintragen" / „Wann deine Periode beginnt und endet, ist eine
  besonders sensible Gesundheitsangabe. Ich speichere nur diese Tage und, wenn du sie angibst, die Stärke. Sie gehen nicht an unseren KI-Dienst und nicht an
  Berater:innen oder Freigaben, außer du schaltest das bei einer Freigabe ausdrücklich ein. Du kannst das jederzeit
  ausschalten und deine Einträge löschen." + checkbox „Ich willige ein, dass Belly Buddy meine Periodentage speichert und mir
  in der App anzeigt, wie es meinem Bauch rund um die Periode geht." [Einschalten]. Stored as `profiles.cycle_consent_at` and
  `cycle_consent_version`.
- **What is logged:** period start and end days and, optionally, one strength per period („leicht", „mittel", „stark"; the
  approved direction's „optional strength"). Left out: per-day flow, pain or PMS symptoms (the four gut symptoms already
  exist), ovulation, fertile days, contraception, pregnancy, cycle-length statistics, predictions, Health-app sync.
- **Logging loop:** a fifth Log-sheet tile „Periode" (only when on) opens the „Periode" sheet with three states: none open →
  „Periode hat begonnen" with „Heute", „Gestern", „Datum wählen"; open → status „Läuft seit ${date} (Tag ${n})", „Periode hat
  geendet" (same chips) and „Doch nicht – Eintrag löschen"; both → optional „Stärke" chips. An open period older than 10 days
  shows „Ist deine Periode vorbei?" first. No notifications.
- **Display:** diary day header „Periode · Tag ${n}"; Verlauf: a thin band above the wellbeing chart over the days with a
  period, with one neutral line under it: „Periodentage sind markiert, damit du sie neben deinem Bauchgefühl siehst.";
  Muster (Plus as all Muster): after ≥ 2 periods with Bauchgefühl, „Rund um deine Periode" — „An Periodentagen ging es dir
  an ${a} von ${b} Tagen schwer, an anderen Tagen an ${c} von ${d}." + „ⓘ Beobachtung aus deinen Einträgen, kein
  medizinischer Befund." No phases beyond „Periode" and „nicht Periode"; nothing predicted.
- **Tips:** fixed lines, on the device, Susi-approved: in the Tagesrückblick on period days „Periode, Tag ${n}. Manche merken
  ihren Bauch in diesen Tagen stärker – sei nachsichtig mit dir." and a „Für dich" reason „Weil du deinen Zyklus einträgst"
  for Wissen articles tagged Zyklus/Periode. Not in the weekly AI tips (R16).
- **Sharing:** link shares and Berater:in connections get „Periode" (switch, default off, hint „Zeigt die Tage deiner
  Periode im Tagebuch."); the Connect view shows „Periode" on those days only when on. Export always includes them. The PDF
  (T6) gets a checkbox „Periode", default off.
- **Off:** „Zyklus nicht mehr eintragen?" / „Ich lösche dann auch deine bisherigen Periodentage." [Abbrechen] [Ausschalten
  und löschen] (export first if you want them).

## 12. Privacy

Within policy `2026-12-15` (no bump needed; quoted sentence):
- Drink archive, registration marker, unlock marker, notification switches, quiet hours, opt-in marker, push tokens per
  device, Trinkziel: „**Profil und Einstellungen:** z. B. Ernährungsform, Erinnerungszeiten, Zeitzone,
  Benachrichtigungs-Einstellungen." / „**Geräte- und Push-Daten:** ein Push-Token, damit wir dir Benachrichtigungen senden
  können." / „**Selbst eingetragene Zutaten und Getränke:** … bleiben deine eigenen Einträge."
- Notes in shares: „Freitext-Notizen werden mit den Einträgen angezeigt, zu denen sie gehören."
- Export, consent withdrawal: „Du hast das Recht auf Auskunft, … Datenübertragbarkeit … sowie das Recht, erteilte
  Einwilligungen jederzeit … zu widerrufen."
- Test effects computed on the device; weekly recap; PDF built on the device and shared by the user (we learn nothing): no
  new recipient, no new stored data.

**One bump for the round** (version proposed `2027-01-15`, set by the controller; three places: core
`backend/app/domain/privacy.py`, core `frontend/src/pages/legal/privacyPolicy.ts`, app `AppConstants.privacyPolicyVersion`;
core's `ACCEPTED_CONSENT_VERSIONS` keeps `2026-12-15` for the transition). German text to add:

- Section 2, new item: „**Angaben über dich (freiwillig):** Geburtsjahr, Geschlecht, Größe und Gewicht, wenn du sie angibst.
  Aus deinem Gewicht berechnet die App auf deinem Gerät dein Trinkziel. Deine Altersgruppe (z. B. „30–39") und dein Geschlecht
  schicken wir mit den wöchentlichen Tipps an Anthropic (siehe Punkt 4). Für Muster und Verträglichkeits-Tests verwenden wir
  diese Angaben nicht."
- Section 2, new item: „**Was du gerade meidest:** Legst du nach einem Verträglichkeits-Test oder selbst fest, dass du eine
  Zutat oder FODMAP-Gruppe gerade meidest, speichern wir das (was, seit wann und ob nach einem Test). Die App markiert damit
  Rezepte und zeigt dir Alternativen; mit den wöchentlichen Tipps geht diese Liste an Anthropic."
- Section 2, new item: „**Zyklus (nur wenn du ihn einschaltest):** Beginn und Ende deiner Periode und, wenn du sie angibst, ihre Stärke. Das ist eine Gesundheitsangabe
  der besonderen Kategorie, für die wir deine eigene, ausdrückliche Einwilligung einholen. Wir zeigen dir damit in der App, wie
  es dir an Periodentagen ging. Diese Angaben gehen nicht an Anthropic. Berater:innen und Personen mit einem Freigabe-Link sehen
  sie nur, wenn du das für diese Freigabe ausdrücklich einschaltest. Schaltest du den Zyklus aus, löschen wir die Einträge."
- Section 2, „Geräte- und Push-Daten" becomes: „ein Push-Token je Gerät, damit wir dir Benachrichtigungen senden können.
  Benachrichtigungen, die in deine Ruhezeiten fielen, halten wir bis zu deren Ende zurück; Titel und Text speichern wir dafür
  höchstens 24 Stunden."
- Section 3, new row: „Zyklus eintragen und anzeigen (siehe Punkt 2)" — „Art. 9 Abs. 2 lit. a DSGVO (eigene ausdrückliche
  Einwilligung), jederzeit widerrufbar".
- Section 4, weekly-tips paragraph: add „…, deine Altersgruppe und dein Geschlecht, wenn du sie angegeben hast, die Liste,
  was du gerade meidest, …" and the sentence „Deine Zyklus-Einträge schicken wir nicht mit."
- Section 9 „Was nur auf deinem Gerät bleibt", add: „Einträge, die du ohne Internetverbindung speicherst, bleiben auf deinem
  Gerät, bis die App sie an uns senden kann. Die „Zusammenfassung zum Mitnehmen" erstellt die App auf deinem Gerät; wohin du
  sie schickst, erfahren wir nicht."
- Section 11: add „Was du gerade meidest" and „Zyklus-Einträge" to the deletion list; „Zyklus-Einträge: bis du den Zyklus
  ausschaltest oder dein Konto löschst."
- Section 12, add: „In der App kannst du unter Ich › Meine Daten eine Kopie deiner Daten herunterladen und deine Einwilligung
  widerrufen."
- App consent copy: „Toiletten-Einträge" → „Klo-Einträge"; „Du kannst deine Einwilligung jederzeit widerrufen, indem du dein
  Konto in den Einstellungen löschst." → „Du kannst deine Einwilligung jederzeit unter Ich › Meine Daten widerrufen."; the
  `policyNews` bullets: „Freiwillige Angaben über dich für bessere Tipps", „Eine Liste, was du gerade meidest", „Zyklus
  eintragen, nur wenn du ihn einschaltest", „Deine Daten herunterladen und Einwilligung widerrufen in der App".

Gating: the server uses age/sex, the avoid list in prompts and accepts cycle rows only for users whose consent is the new
version (`has_current_consent`) — and, for cycle, `cycle_consent_at` set. Nothing new goes to Anthropic before that.

## 13. Needs sign-off

**Susi (dietitian):** the test-result rule (60 days „not flagged" after tolerated; „Erstmal meiden" after worse/slightly
worse; group coverage rule); FODMAP explanations and badge texts (§9); the test-day avoid line and the evening nudge; the
hydration rule (R18); how age/sex may shape tips (prompt instruction); cycle lines (§11) and whether period days should be
compared at all; the PDF's content for practitioners; later: the new-symptom selection and Bristol scale.
**Lawyer:** the bump text (§12) as a whole; cycle tracking's own consent, its deletion on switch-off and its share opt-in;
sending age band and sex to Anthropic; the consent-withdrawal flow (what keeps being stored after withdrawal); the export's
completeness for Art. 15/20; offline storage on the device.

## 14. Non-goals
Cohort priors („people like you"); new symptoms and the Bristol scale (Susi first); cycle predictions, fertility or
contraception; cycle or notes in any AI prompt; a notification inbox/history; logging inside the widget; auto-analysis of
offline meal photos; storing test results.

## 15. Manual checks for Severin (per track; also in each plan)
Listed in each plan's last section; the overview collects them.
