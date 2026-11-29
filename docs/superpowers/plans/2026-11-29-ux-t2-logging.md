# UX round T2 — Faster logging Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Logging takes one to four taps: one-screen Bauchgefühl with „Alles gut", „Zuletzt gegessen" with one-tap „Nochmal", quick time chips, preselected drink amounts, a self-closing success overlay, notes, undo on delete, and one consistent tracker layout.

**Architecture:** App only. Shared widgets (time chips, notes row, undo snack) live in `lib/widgets/common/`; each tracker adopts them. History-based ordering is a pure function over recent meals. All saves go through `EntryLogger` (and, once T7 is merged, its outbox), so one-tap saves get the same success, Buddy and offline behaviour as tracker saves.

**Tech Stack:** Flutter, Riverpod, GoRouter.

**Spec:** `docs/superpowers/specs/2026-11-29-ux-round-design.md` §2.2 item 4, §4, §8.

## Repos and commands
- App only: branch `feat/ux-logging` from `origin/develop` **after T1 and T7 are merged** (both change the trackers' save path and copy); worktree `~/projects/bellybuddy/.worktrees/ux-t2`.
- `flutter test <path>`; gates `dart format --set-exit-if-changed . && flutter analyze`; commit `--no-verify` after running gates by hand; fresh worktree: copy `env.json`, `flutter pub get`, `build_runner`. No simulator.

## Global Constraints
- German „du" strings; design-system rules (`AppTheme`, `AppConstants`, no literals); Riverpod; GoRouter; `AppLogger`.
- Vocabulary test incl. T1's bans; error texts only through `ErrorCopy` (T1).
- `tracked_at` wall clock in the UTC slot; no `toLocal()`; quick chips compute from `DateTime.now()` as wall clock exactly like `buildTrackedAt`.
- Future times refused (T1's `futureTimeError`); chips never produce one.
- Symptoms stay the four existing ones, 1–5; mood optional; no new symptom.
- Notes: max 500 characters; never sent to the AI (core guard test from T1).
- Every changed screen stays in the a11y harness; tap targets ≥ 48; the one-tap buttons have semantics labels („Alles gut eintragen", „${title} nochmal eintragen").
- Plus on/off irrelevant here (logging is always free) — tests run with the paywall off.
- Conventional commits, trailer per lead brief, PR to `develop`, stop at `gh pr create` after the routine.

## Review Focus
1. **„Nochmal" tapped twice quickly.** Exactly one entry; the second tap is ignored while saving. Test in Task 4.
2. **„Alles gut" from the Log sheet, then „Rückgängig" after the success snack.** No entry remains, Home's meter returns, the Buddy line does not claim an entry. Test in Task 2.
3. **„Gestern" chip at 00:30.** Yields yesterday 00:30 (not two days back); „vor 3 Std" at 01:00 yields yesterday 22:00 and the date chip shows „Gestern". Test in Task 1.
4. **Undo delete, then leaving the diary before 5 s.** The delete still commits once (or is restored if „Rückgängig" was tapped); never twice, never lost on a day swipe. Test in Task 7.
5. **Editing a drink entry to another drink.** The diary shows the new name and amount; Home's day total stays right. Test in Task 6.

---

### Task 1: Quick time chips

**Files:** Create `lib/widgets/common/quick_time_chips.dart`; modify `lib/widgets/common/date_time_chips.dart`, `lib/screens/trackers/drink/widgets/drink_time_line.dart`, the four tracker screens. Test `test/widgets/common/quick_time_chips_test.dart`.

**Interfaces — Produces:**
```dart
enum QuickTime { now, oneHourAgo, threeHoursAgo, yesterday }
DateTime quickTimeValue(QuickTime q, DateTime now);   // now; now-1h; now-3h; same clock time yesterday (calendar day - 1)
class QuickTimeChips extends StatelessWidget { const QuickTimeChips({required DateTime value, required ValueChanged<DateTime> onChanged}); }
// labels: 'Jetzt', 'vor 1 Std', 'vor 3 Std', 'Gestern'; the chip matching value (±1 min) is selected
```
- [ ] **Step 1: Failing tests** — values incl. the 00:30/01:00 cases above; selected state; DST day: „vor 1 Std" is wall-clock minus one hour (no zone math).
- [ ] **Step 2–4** run/implement/run. **Step 5: Commit** `feat(trackers): quick time chips`.

### Task 2: Bauchgefühl on one screen with „Alles gut"

**Files:** Modify `lib/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart` (drop `MoodTabSelector`/`PageView`), `widgets/bauchgefuehl_tab.dart`, `widgets/stimmung_tab.dart` (becomes an inline collapsible), delete `widgets/mood_tab_selector.dart`; `lib/widgets/log_sheet/log_sheet.dart`. Create `lib/widgets/common/optional_row.dart`, `lib/widgets/common/undo_snack.dart`. Test `test/screens/trackers/gut_feeling/gut_feeling_tracker_screen_test.dart`, `test/widgets/log_sheet/log_sheet_test.dart`.

**Interfaces — Produces:**
```dart
class OptionalRow extends StatefulWidget { const OptionalRow({required String label, required Widget child, bool initiallyOpen = false}); } // „Stimmung (optional)", „Notiz (optional)"
void showUndoSnack(BuildContext context, {required String message, required Future<void> Function() onUndo}); // action 'Rückgängig', 5 s
// GutFeelingTrackerScreen: static const allGoodKey; LogSheet: static const allGoodChipKey
```
Layout top-down: title „Wie geht's deinem Bauch?", `QuickTimeChips` + `DateTimeChips`, big button „Alles gut" (saves all symptoms 1, no mood), the four sliders, `OptionalRow('Stimmung (optional)')`, `OptionalRow('Notiz (optional)')` (Task 5's field), pinned „Speichern". Log sheet: chip „Alles gut" in the Bauchgefühl tile saves at now through the same logger and shows `showUndoSnack(message: 'Bauchgefühl eingetragen.')`; undo deletes the entry.
- [ ] **Step 1: Failing tests** — no „Weiter" anywhere; „Speichern" visible without scrolling at text scale 1.0 and reachable at 2.0; „Alles gut" saves `bloating=gas=cramps=fullness=1`, mood null; Log-sheet chip saves without opening the tracker; undo removes it; edit mode of an entry with mood opens the Stimmung row.
- [ ] **Step 2–4.** **Step 5: Commit** `feat(gut-feeling): one screen, one-tap „Alles gut"`.

### Task 3: Ingredient field stays open; drink amount preselected; overlay closes itself

**Files:** Modify `lib/widgets/common/ingredient_search.dart:122-134`, `lib/providers/drink_tracker_provider.dart` (`select`), `lib/services/drink_service.dart` (`fetchLastAmountFor`), `lib/widgets/common/bb_success_overlay.dart:114-121`, `lib/widgets/common/tracker_screen_scaffold.dart`. Tests: `test/widgets/common/ingredient_search_test.dart`, `test/providers/drink_tracker_provider_test.dart`, `test/widgets/common/bb_success_overlay_test.dart`.

**Interfaces — Produces:** `Future<int?> DrinkService.fetchLastAmountFor(String drinkId)`; selecting a drink sets `selectedAmount = last ?? 250`. `BbSuccessOverlay` closes after `AppConstants.successAutoCloseDuration = Duration(milliseconds: 2500)` unless it has action pills or `logMoment.firstFlameToday`; a tap still closes at once. After an add the ingredient field is cleared and keeps focus; „Fertig" (suffix button) or focus loss closes it.
- [ ] **Step 1: Failing tests** for the three behaviours. **Step 2–4.** **Step 5: Commit** `feat(logging): faster repeat input`.

### Task 4: Meal tracker — „Zuletzt gegessen", „Nochmal", entry-way tiles

**Files:** Create `lib/services/meals/recent_meals.dart`, `lib/screens/trackers/meal/widgets/recent_meals_section.dart`, `lib/screens/trackers/meal/widgets/entry_way_tiles.dart`; modify `lib/screens/trackers/meal/meal_tracker_screen.dart`, `lib/screens/trackers/meal/widgets/meal_image_section.dart`, `lib/providers/meal_tracker_provider.dart` (`prefillFromRecent`, `saveRecent`), `lib/repositories/entry_repository.dart` (`fetchRecentMeals` exists), `lib/screens/diary/widgets/detail_sheets/meal_detail_sheet.dart`, `lib/router/route_names.dart` (`mealTrackerRepeatFor(id)`). Tests: `test/services/meals/recent_meals_test.dart`, `test/screens/trackers/meal/meal_tracker_screen_test.dart`, `test/screens/diary/meal_detail_sheet_test.dart`.

**Interfaces — Produces:**
```dart
enum MealSlot { morning, midday, evening }        // 5–10, 11–16, else (as ReminderCopy.timeSlotForHour)
class RecentMeal { final String title; final List<String> ingredients; final int slotCount; bool get usual => slotCount >= 3; }
List<RecentMeal> rankRecentMeals(List<MealEntry> last14Days, DateTime now, {int max = 3});
  // distinct by (title lower, sorted ingredient keys); order: slotCount in now's slot desc, then last eaten desc
Future<void> MealTrackerNotifier.prefillFromRecent(RecentMeal m);   // title + ingredients, no photo
Future<void> MealTrackerNotifier.saveRecent(RecentMeal m, DateTime at); // through EntryLogger; returns after save
```
UI (spec §8): section „Zuletzt gegessen" at the top (hidden when empty), rows title + ingredient summary (`germanList` of the first 3) + label „Oft um diese Zeit" when `usual`, trailing button „Nochmal" → `saveRecent` + `showUndoSnack('${title} eingetragen.')`; row tap → `prefillFromRecent`. Tiles „Foto", „Galerie", „Rezept" (only with saved recipes), „Barcode" (opens `product_finder_sheet`). Diary meal sheet: „Nochmal eintragen" → tracker prefilled, time now.
- [ ] **Step 1: Failing tests** — ranking (slot frequency beats recency; distinctness; max 3), „Nochmal" saves once (double tap guard), undo deletes, tiles reflow without „Rezept", diary „Nochmal eintragen" opens a prefilled tracker with now.
- [ ] **Step 2–4.** **Step 5: Commit** `feat(meal): „Zuletzt gegessen" and one-tap „Nochmal"`.

### Task 5: Notes on all entries

**Files:** Create `lib/widgets/common/note_field.dart`; modify the four trackers, the four diary detail sheets (`lib/screens/diary/widgets/detail_sheets/*`), `lib/providers/entries_provider.dart` (`updateGutFeelingById`, `updateToiletById` take `notes`), the toilet/gut/drink tracker providers or screens holding state. Tests: `test/widgets/common/note_field_test.dart`, tracker and detail-sheet tests.

**Interfaces — Produces:** `NoteField({String? initial, required ValueChanged<String?> onChanged})`: hint „Was dir sonst auffällt, z. B. Stress oder ein Restaurantbesuch", counter at 450+, `AppConstants.entryNoteMaxLength = 500`; empty/whitespace → null. Meal uses the existing `setNotes`.
- [ ] **Step 1: Failing tests** — note saved and shown in the diary sheet for all four kinds; trimmed to null; 501st char refused. **Step 2–4.** **Step 5: Commit** `feat(entries): notes on every entry`.

### Task 6: One tracker layout; drink entries can change their drink

**Files:** Modify the four tracker screens (titles, pinned „Speichern", success copy), `lib/widgets/common/tracker_screen_scaffold.dart:50`, `lib/screens/trackers/entry_logger.dart` (success headline), `lib/utils/drink_helpers.dart` (`saveLabel` → summary line), detail sheets (labelled „Bearbeiten"), `lib/screens/diary/widgets/detail_sheets/drink_detail_sheet.dart:57-78`, `lib/providers/entries_provider.dart:311`. Tests: tracker tests, `test/screens/diary/drink_detail_sheet_test.dart`.

**Interfaces — Produces:** `Future<void> EntriesNotifier.updateDrinkById(String id, {required int amountMl, String? drinkId, String? notes, DateTime? trackedAt})`; `SuccessCopy.headline(bool calm)` → „Eingetragen!" / „Eingetragen."; `SuccessCopy.sub(EntryKind k)` → „Mahlzeit ist in deinem Tagebuch." / „Getränk …" / „Bauchgefühl …" / „Klo-Eintrag …". Titles per spec §8. Drink detail sheet: drink row opens `DrinkSearch` in pick mode.
- [ ] **Step 1: Failing tests** — exact titles and success strings; „Speichern" label on all four; drink change persists `drink_id`. **Step 2–4.** **Step 5: Commit** `feat(trackers): one consistent layout`.

### Task 7: Undo instead of confirm on diary delete

**Files:** Modify `lib/screens/diary/widgets/detail_sheets/detail_sheet_scaffold.dart:56-88`, `lib/providers/entries_provider.dart` (`hide`, `commitDelete`, `restore`), `lib/providers/diary_provider.dart`. Test `test/screens/diary/detail_sheet_scaffold_test.dart`, `test/providers/entries_provider_test.dart`.

**Interfaces — Produces:** `void EntriesNotifier.hideForDelete(EntryType t, String id)` (removes from state, remembers), `Future<void> commitDelete(String id)`, `void restore(String id)`. Sheet: „Eintrag löschen" closes the sheet, hides the entry, `showUndoSnack('Eintrag gelöscht.')`; after the snack closes without undo → `commitDelete` (once; a pending delete commits on dispose of the notifier's owner too). Failure → `ErrorCopy.actionFailed('Löschen')` and restore.
- [ ] **Step 1: Failing tests** — Review Focus 4; failure restores. **Step 2–4.** **Step 5: Commit** `feat(diary): undo instead of confirm`.

### Task 8: Gates and PR
- [ ] Gates, full suite (`--concurrency=2`, check load first), a11y harness covers the one-screen Bauchgefühl and the meal tracker with recent meals (add seeds). Push, routine, `gh pr create --base develop`.

## Privacy
Notes are already stored and shown in shares (policy §5: „Freitext-Notizen werden mit den Einträgen angezeigt …"); they do not go to Anthropic. Nothing new. No bump.

## Size and device checks
Size **L** (7 tasks, S–M). Device checks: one-hand reach of „Speichern" and „Alles gut" on a small iPhone and a large Android; „Nochmal" + „Rückgängig" timing; keyboard behaviour of the open ingredient field; success overlay auto-close feels right; time chips at midnight.
