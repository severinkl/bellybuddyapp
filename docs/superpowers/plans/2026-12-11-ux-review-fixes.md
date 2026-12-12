# UX Review Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the findings of the 2026-12-11 UX review, except the streak wording and the registration wizard (review point 6).

**Architecture:** Small, independent UI changes across trackers, Home, Muster, Entdecken, Ich, settings and recipes. One new shared behaviour: `DateTimePill` opens a „Wann?" sheet and becomes the only time control in the five trackers.

**Tech Stack:** Flutter, Riverpod, GoRouter, flutter_test widget tests.

**Spec:** UX review artifact https://claude.ai/artifact/PsPCx8oF5sjQ1c6XrTi9vF (top items 1–5, 7, 8 and polish items 1–16; the streak-wording item and top item 6 are out of scope).

## Global Constraints

- All user-facing copy is German. The mascot is „Belly Buddy“, never translated.
- No hardcoded colours, font sizes, spacing or radii in widget files. Use `AppTheme` / `AppConstants`, and add new constants there first.
- `dart format` clean, `flutter analyze` 0 issues, and every touched test file passes.
- Conventional commit prefixes (`fix:` / `feat:` / `refactor:` / `test:`). Each commit ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Change existing tests that pin the old behaviour, and say so in the commit body. Never delete a test just to make the suite pass.
- Keep existing widget keys where a widget survives. New tappable things get a `static const ...Key`.
- Branch: `fix/ux-review-round` (already created from `origin/develop`).
- Open PR #150 rewrites parts of `patterns_screen.dart`. Keep the Muster change in Task 2 a pure reorder so a later merge conflict stays trivial.

## Review Focus

1. **Time sheet near midnight / dismissal.** When the user picks a date and then dismisses the time picker, the day is kept and the time is unchanged. Picks are clamped to now. A quick chip closes the sheet.
2. **Large text (textScale 1.5–2).** The new gut-tracker row titles, the Ich section headers, the toilet chips and the log-sheet tiles must not overflow on a 320 pt wide screen.
3. **Collapsed Stimmung with values.** When editing an entry whose mood values are not at the default, the section starts expanded.
4. **Alternativen without a chosen alternative.** If an ingredient has no alternative yet, the card shows just the ingredient. No dangling arrow.
5. **Daily review that only reports counts but asks for a gut feeling.** It must still show, because the ask is actionable.

---

### Task 1: One time control for all trackers

**Files:**
- Modify: `lib/widgets/common/date_time_chips.dart` (`DateTimePill`)
- Modify: `lib/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart` (pill out of the app bar, into the body like the meal tracker)
- Modify: `lib/screens/trackers/drink/drink_tracker_screen.dart`; delete `lib/screens/trackers/drink/widgets/drink_time_line.dart`
- Modify: `lib/screens/trackers/toilet/toilet_tracker_screen.dart`, `lib/screens/trackers/note/note_tracker_screen.dart` (replace `DateTimeChips` with `DateTimePill`)
- Test: `test/widgets/date_time_chips_test.dart`, plus the tracker tests that tap the old controls (`drink_tracker_test.dart` uses `DrinkTimeLine.toggleKey`; gut and meal tests use `DateTimePill.tapKey`)

**Interfaces:**
- Produces: `DateTimePill` (same constructor). A tap now opens a bottom sheet titled „Wann?" with `DateTimeChips(showQuickTimes: true)` bound to a sheet-local value, plus a „Fertig" button.
  - A quick chip applies its time and closes the sheet.
  - The date or time pills apply the pick at once and keep the sheet open.
  - „Fertig" closes the sheet. Dismissing it keeps whatever was applied.
  - Each change calls `onChanged` (still clamped, and a same-minute pick is no change).
  - New keys: `DateTimePill.sheetKey`, `DateTimePill.doneKey`.
- `DateTimeChips` stays unchanged for the diary edit sheets.

- [ ] Step 1: Tests in `date_time_chips_test.dart`, then run them and watch them fail:
  - `pill opens Wann sheet with quick chips`: tap `DateTimePill.tapKey`. Expect `find.byKey(DateTimePill.sheetKey)` and `find.text('vor 1 Std')`.
  - `quick chip sets time and closes sheet`: tap 'vor 1 Std'. Expect `onChanged` got now−1h and the sheet is gone.
  - `Fertig closes without change`: `onChanged` never called.
- [ ] Step 2: Implement the sheet in `DateTimePill`, reusing `_pickDay` / `_pickClockTime` through `DateTimeChips`.
- [ ] Step 3: Gut tracker: remove the pill from the AppBar `actions` and put `DateTimePill` centred under the app bar, as in `meal_tracker_screen.dart:628`. The AppBar title is centred again.
- [ ] Step 4: Drink tracker: replace `DrinkTimeLine` with `DateTimePill` bound to `drinkTrackerProvider` `trackedAt`, using the same setter `DrinkTimeLine` used. Delete the file.
- [ ] Step 5: Toilet and note trackers: `DateTimeChips(...)` → `DateTimePill(value:, onChanged:, enabled:)`, with the same value and handler.
- [ ] Step 6: Update the tracker tests that drove the old controls so they go through the pill and its sheet. Run `flutter test test/widgets test/screens/trackers`. Expect PASS.
- [ ] Step 7: Commit `fix(trackers): one time pill with a „Wann?" sheet in every tracker`.

### Task 2: „kein Befund" off the cards, and the finding first on Muster

**Files:**
- Modify: `lib/screens/dashboard/widgets/insight_card.dart` (around line 362; drop the `InsightCopy.noFinding` label), `lib/services/insights/insight_copy.dart` (delete `noFinding` if it is now unused)
- Modify: `lib/screens/patterns/patterns_screen.dart` (and its section widgets in `lib/screens/patterns/widgets/`): move the „Fällt mir auf" section so it comes directly after the calendar and legend, before „Deine guten und schweren Tage". Reorder only.
- Test: `test/screens/dashboard/widgets/insight_card_test.dart`, `test/screens/patterns/patterns_screen_test.dart`

- [ ] Step 1: Tests:
  - The insight card shows no `'kein Befund'`.
  - On Muster with a finding, the dy offset of the `'Fällt mir auf'` header (any casing the screen uses) is smaller than that of the good/hard-days header.
  - Run them and watch them fail.
- [ ] Step 2: Implement the change. The Muster footnote („Beobachtung aus deinen Einträgen, kein medizinischer Befund.") stays as it is.
- [ ] Step 3: Run the tests (PASS), then commit `fix(insights): drop „kein Befund" from the cards, finding first on Muster`.

### Task 3: Home hides a daily review that has nothing to do

**Files:**
- Modify: `lib/providers/daily_review_provider.dart` and/or `lib/screens/dashboard/widgets/daily_review_card.dart`
- Test: `test/providers/daily_review_provider_test.dart` or `test/screens/dashboard/widgets/daily_review_card_test.dart`

**Decision:** The review is shown on Home only when it carries something actionable:
- an alternative pick (or the locked hint / Plus line that stands in for one), or
- the ask to log a gut feeling (no gut feeling yet that day), or
- a stored „Probiere ich" for that card's life.

A review that would only restate the meal count and the last gut feeling is hidden. The rest of Home is unchanged.

- [ ] Step 1: Tests (fail first):
  - A review with meals, a logged gut feeling and no suggestion → the card is not shown.
  - Meals and no gut feeling → shown (the gut ask).
  - With an alternative → shown.
- [ ] Step 2: Implement (an `actionable` getter on the review, read where Home decides to show the card). Run the tests and commit `fix(home): show the daily review only when it has something to do`.

### Task 4: Bauchgefühl tracker: row titles, Stimmung collapsed

**Files:**
- Modify: `lib/screens/trackers/gut_feeling/widgets/bauchgefuehl_tab.dart`, `stimmung_tab.dart`, `gut_feeling_tracker_screen.dart`
- Test: `test/screens/trackers/gut_feeling/gut_feeling_tracker_test.dart`

**Decisions:**
- Each symptom row gets its name as a title above the slider, left-aligned in the cardTitle style: „Blähbauch", „Blähungen", „Krämpfe", „Völlegefühl". The end labels become „gar nicht" … „stark". The mood rows keep their pole labels (entspannt … gestresst) and get no title.
- „Stimmung" becomes a collapsible section, labelled „Stimmung (optional)" as in the diary detail sheet. It starts collapsed for a new entry and expanded when an edited or proposed entry has any mood value off its default. The note field stays below it.
- New key: `GutFeelingTrackerScreen.moodToggleKey`.

- [ ] Step 1: Tests (fail first):
  - New entry: the text 'Blähbauch' is left of the first slider, the 'entspannt' label is not visible, and tapping the toggle shows it.
  - Editing an entry with stress 3: the mood section is already open.
  - Saving a new entry without opening mood keeps the default mood values.
- [ ] Step 2: Implement, run the tests (also at textScale 2, using the existing helpers in `test/helpers/layout_checks.dart`), and commit `fix(gut-feeling): symptom titles, Stimmung collapsed by default`.

### Task 5: Welcome: say what the app does, start right away

**Files:**
- Modify: `lib/screens/welcome/welcome_screen.dart`
- Test: `test/screens/welcome/welcome_screen_test.dart` and `integration_test/helpers/welcome_driver.dart` (`finishWelcomeStory` must still work: if the button is already there, it just returns)

**Decisions:**
- Under the Buddy, from the first frame, show the tagline „Finde heraus, was deinem Bauch guttut.“ in body style, centred.
- `WelcomeScreen.registrationButtonKey` („Los geht's") is shown from the first frame, above „Ich habe schon ein Konto".
- The wake hint („Tippe, um ihn zu wecken") stays, so the story is an optional bonus.
- „Tipp mich an, dann geht's los" (`startHintKey`) is removed. If the key ends up unused, delete it.

- [ ] Step 1: Test (fail first): after the first pump, `registrationButtonKey` is hit-testable and the tagline is found. Tapping it reaches the registration route.
- [ ] Step 2: Implement, update the tests that waited for the story, run them, and commit `fix(welcome): tagline and „Los geht's" from the start`.

### Task 6: Alternativen show the swap

**Files:**
- Modify: `lib/screens/discover/widgets/discover_alternatives_section.dart`, `lib/screens/ingredient_suggestions/ingredient_suggestions_screen.dart`, `lib/screens/ingredient_suggestions/widgets/suggestion_card.dart`
- Test: the matching tests under `test/screens/discover/` and `test/screens/ingredient_suggestions/`

**Decisions:**
- A row or card reads „Zwiebel → Schnittlauch, Lauchgrün". It lists up to two alternative names from the group's suggestions, in the existing order; with more than two, add „ …".
- With no alternative, show only the ingredient (Review Focus 4).
- The count line becomes „1 Zutat" / „N Zutaten" instead of „N Alternative(n)".
- Use the → glyph in a `Text`.

- [ ] Step 1: Tests (fail first):
  - With a group Zwiebel and alternatives [Schnittlauch, Lauchgrün]: the Discover section and the list both show 'Zwiebel → Schnittlauch, Lauchgrün', and the list shows '1 Zutat'.
  - A group without alternatives shows 'Zwiebel' and no '→'.
- [ ] Step 2: Implement, run, and commit `fix(alternativen): show the swap where the ingredient is listed`.

### Task 7: One background rule: white for reading pages

**Files:** `lib/screens/recipes/recipes_screen.dart` (Meine Rezepte), `recipe_detail_screen.dart`, `collection_recipe_screen.dart`

**Decision:**
- Pink `AppTheme.screenBackground` stays for capture and edit flows: trackers, chat, recipe editor, adapt, settings, shares, Plus, consent, streak moments.
- Reading pages use `AppTheme.background`: Meine Rezepte list, Rezept detail (own and collection).
- On white, the cards on those pages switch from `AppTheme.background` to `AppTheme.card`, as on the collection screen, so they keep their contrast.

- [ ] Step 1: Test: each of the three screens' `Scaffold.backgroundColor` is `AppTheme.background` (fails first). Implement, run, and commit `fix(recipes): reading pages on white like the collection`.

### Task 8: Ich in groups

**Files:** `lib/screens/me/me_screen.dart`; test `test/screens/me/me_screen_test.dart`

**Decision:**
- Keep the header (Buddy avatar and name) as it is.
- Group the rows under small section headers, in the muted caption style used on Muster:
  - „Dein Fortschritt": Streak & Ziel, Dein Verlauf
  - „Dein Belly Buddy": Was Buddy über mich weiß, Erinnerungen (if shown)
  - „Teilen": Mit Berater:in teilen, Freund:innen einladen
  - „App": Einstellungen, Plus (if shown), Tutorial wiederholen, Belly Buddy bewerten, Feedback geben
- All existing `MeScreen.*Key`s stay.

- [ ] Step 1: Test (fail first): the four headers are found, in order, and `inviteKey` sits below the 'Teilen' header and above 'App'. Implement, run, and commit `fix(me): group the Ich rows`.

### Task 9: Paywall copy

**Files:** `lib/services/plus/plus_copy.dart` and its test.

**Copy:**
- Benefit line: „Jeden Tag mit dem Belly Buddy schreiben" (Plus also has a daily limit)
- Free line: „Immer gratis: Mahlzeiten, Getränke, Bauchgefühl und Klo eintragen, dein Tagebuch, Streaks und ein paar Nachrichten zum Ausprobieren an den Belly Buddy."
- Do not use „die Reise" in this line.

First check that the free chat limit is real: `ChatQuota` with `plus:false` has `dayLeft`. If it is not, keep „Mit dem Belly Buddy schreiben" and only drop „Belly Buddy" and „die Reise" from the free line. Update the tests that pin the copy, then commit `fix(plus): paywall copy no longer contradicts itself`.

### Task 10: Tagebuch: one colour per category, no repeated line, date once

**Files:** `lib/screens/diary/widgets/diary_entry_card.dart`, `lib/screens/diary/diary_screen.dart`; tests under `test/screens/diary/`

**Decisions:**
- Entry tiles use the Home care colours and icons:
  - Essen: `careFood` / `careFoodSoft`
  - Trinken: `careWater` / `careWaterSoft`
  - Klo: `careLoo` / `careLooSoft`
  - Bauchgefühl: `careGut` / `careGutSoft`, with an icon tile like the others instead of the mascot
  - Notiz: `noteEntry`

  Take the icon assets from the Home care rings (`lib/screens/dashboard/widgets/care_ring.dart` / `assets/images/icons/needs/`). Meals with a photo keep the photo thumbnail.
- The Bauchgefühl row's subtitle drops the repeated last line. It shows only „Gut · Völlegefühl 2 von 5", or the note when there is one.
- Header:
  - The big label stays („Heute" / „Gestern" / date).
  - The calendar row below shows only the date when the label is „Heute" or „Gestern" („11.12.2026", without the weekday), and is hidden when the label is already the date.
  - The next-day button on today is rendered visibly disabled, with the icon in `AppTheme.foregroundInactive` and the circle in `AppTheme.muted`.

- [ ] Step 1: Tests (fail first):
  - The gut-feeling row text 'Völlegefühl' appears once inside its card.
  - The next button on today has the inactive colour.
  - The entry icon background for a drink is `AppTheme.careWaterSoft`.
- [ ] Step 2: Implement, run, and commit `fix(diary): Home's category colours, no repeated line, clear day header`.

### Task 11: Detail sheets and the Klo scale

**Files:**
- `lib/screens/diary/widgets/detail_sheets/meal_detail_sheet.dart` and `detail_sheet_scaffold.dart`: the meal sheet's „Bearbeiten" moves to the top-right text link, as on the other sheets. „Nochmal eintragen" and „Eintrag löschen" stay below.
- `lib/screens/trackers/toilet/toilet_tracker_screen.dart`: replace the consistency slider with the five labelled step chips the toilet detail sheet uses (1 Sehr hart … 5 Flüssig, Bristol colours). Extract that widget from `lib/screens/diary/widgets/detail_sheets/toilet_detail.dart` into `lib/widgets/common/consistency_scale.dart` (`ConsistencyScale({required int value, ValueChanged<int>? onChanged})`, with `onChanged == null` meaning read-only) and use it in both places. Keep the tracker's existing value range mapping.
- Tests: the meal detail sheet test and the toilet tracker test.

- [ ] Step 1: Tests (fail first):
  - Meal sheet: 'Bearbeiten' is above the title baseline (top row).
  - Toilet tracker: tapping '4' / 'Weich' sets consistency 4 and saving stores it.
- [ ] Step 2: Implement, run, and commit `fix(diary,toilet): Bearbeiten in one place, five-step Klo scale`.

### Task 12: Settings, share and profile copy

**Files:** `settings_notifications_screen.dart`, `share_create_screen.dart`, `settings_profile_screen.dart`, `lib/config/symptom_options.dart`, the wizard symptom step (`lib/screens/registration/steps/symptoms_step.dart`, copy only); tests for each.

**Copy and decisions:**
- Notifications:
  - „Mahlzeiten" gets the subtitle „Erinnert dich ans Eintragen, wenn du noch nichts gegessen hast".
  - „Am Abend" becomes „Abend-Check" with the subtitle „Fragt nach deinem Bauchgefühl".
  - „Neue Tipps" gets the subtitle „Wenn deine Wochen-Tipps da sind".
  - „Wochenrückblick" gets „Montag 09:00 · deine Woche in Zahlen".
  - In the Tipps section, „Wöchentliche Tipps" keeps its switch and text.

  Read what each switch actually does before writing the subtitle. If a line above is wrong, write the accurate one in the same style.
- Share create:
  - While „Link erstellen" is disabled because the name is empty, show the muted hint „Gib zuerst deinen Namen ein." above the button, in the same pattern as the meal tracker's hint.
  - Rename „Link gültig für" to „Link läuft ab nach".
- Profile and wizard:
  - Symptom options get short hints: „Blähungen" → „Gase", „Blähbauch" → „aufgeblähter Bauch". In the wizard, show them as the subtitle in the option tile. In the profile, show them as chip tooltip plus semantics.
  - Profile symptom chips are left-aligned like the intolerance chips (`WrapAlignment.start`).

Commit `fix(settings): clearer notification and share copy, symptom hints`.

### Task 13: Test picker, tips feedback, recipe fit badges

**Files:**
- `lib/services/insights/test_copy.dart` and the group picker widget in `lib/screens/patterns/` (find it with `grep -rn "Was magst du testen" lib`):
  - Each group gets a subtitle with example foods:
    - Fruktane – Weizen, Zwiebel, Knoblauch
    - GOS – Bohnen, Linsen, Kichererbsen
    - Laktose – Milch, Joghurt, Frischkäse
    - Fruktose – Apfel, Honig, Mango
    - Sorbit – Steinobst, Pilze, Kaugummi
    - Mannit – Blumenkohl, Pilze, Süßkartoffel
  - The intro becomes „Such dir eine FODMAP-Gruppe aus. Einzelne Zutaten testest du direkt bei einem Muster über „Testen"."
- `lib/screens/recommendations/widgets/recommendation_feedback_view.dart` and the recommendations screen:
  - If the rating is per set (check the model), the question becomes „Waren diese Tipps hilfreich?" when the set has more than one tip, and stays singular otherwise.
  - The back button uses the standard AppBar back arrow, without the grey circle.
- `lib/screens/recipes/widgets/fit_badge_view.dart` and its callers:
  - The positive „Passt zu dir" badge is no longer shown on list cards or the detail page. Exceptions (contains an avoided or intolerant ingredient) keep their badge.
  - The ingredient table's amount column gets a fixed min width so „1 Handvoll" fits on one line at textScale 1. Use an `AppConstants` value, adding one if needed.
- Tests for each. Commit `fix: example foods in the test picker, tips feedback copy, fit badge only for exceptions`.

### Task 14: Eintragen grid and meal title

**Files:** `lib/widgets/log_sheet/log_sheet.dart`, `lib/screens/trackers/meal/meal_tracker_screen.dart` (AppBar title); tests `test/widgets/log_sheet_test.dart` (or wherever log sheet tests live) and `meal_tracker_screen_test.dart`.

**Decisions:**
- Log sheet: all four tiles in the 2×2 grid have equal height (`IntrinsicHeight` per row, or a fixed `AppConstants` tile height). The Bauchgefühl „Alles gut" chip stays inside its tile.
- Meal tracker:
  - The AppBar title (meal name) wraps to 2 lines (`maxLines: 2`, ellipsis after) instead of 1.
  - The whole title area is the tap target that opens `meal_title_sheet`, not only the pencil. Keep the pencil icon.

Tests: the tiles' heights are equal, and tapping the title text opens the title sheet. Commit `fix: even Eintragen grid, meal title tappable and wrapping`.

### Task 15: Whole-branch verification

- [ ] Run `dart format --set-exit-if-changed lib test integration_test` and `flutter analyze`.
- [ ] Run the full `flutter test` in chunks (`flutter test test/screens`, `test/widgets`, `test/providers`, then the rest). All must PASS.
- [ ] Re-render the UX tour harness from `/tmp/claude-1000/s/211909383439/scratchpad/harness/ux_tour_test.dart` (copy it into `test/ux_tour/`, run it, then delete it again) and look at the changed screens.
