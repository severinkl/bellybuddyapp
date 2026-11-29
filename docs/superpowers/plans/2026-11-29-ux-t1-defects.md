# UX round T1 — Defects and safety Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix every defect of the UX review that loses data, misleads or breaks a gate (A1, A2, A4, A5, A6, A13, A15, A18–A22, A24, A25, account and Buddy copy), and apply the round's glossary and error pattern everywhere, so later tracks build on clean copy.

**Architecture:** Core gets one additive migration (drink archive, registration and unlock markers) and loses the push `force` flag. The app fixes each defect where it lives, adds a registration gate to the router, and gets one error-copy helper that every screen uses; the vocabulary test enforces the glossary.

**Tech Stack:** Flutter, Riverpod, GoRouter, Supabase client; FastAPI, SQLAlchemy async, alembic, pytest.

**Spec:** `docs/superpowers/specs/2026-11-29-ux-round-design.md` (branch `docs/plan-ux-round`), §2, §3, §4, §5, §7.

## Repos and commands

| Repo | Branch (from `origin/develop`) | Where |
|---|---|---|
| core | `fix/ux-defects` | `~/projects/bellybuddy-core` (single shared checkout: only when the track prompt allows; leave it clean on your branch) |
| app | `fix/ux-defects` | `~/projects/bellybuddy/.worktrees/ux-t1` |

- Core tests: `cd ~/projects/bellybuddy-core && set -a; . ./.env; set +a; cd backend && TEST_DATABASE_URL="postgresql://postgres:$POSTGRES_PASSWORD@127.0.0.1:54322/postgres" uv run pytest <path>` with the `worker` service stopped; `uv run mypy app` (strict), `uv run ruff check app tests`, `uv run black --check app tests`.
- App: `flutter test <path>`; gates `dart format --set-exit-if-changed . && flutter analyze`; the pre-commit hook fails in worktrees: run gates by hand, commit with `--no-verify`. Fresh worktree: copy untracked config (`env.json`) from the main checkout, `flutter pub get`, `dart run build_runner build --delete-conflicting-outputs`.
- No simulator or emulator here.
- Order: core first (the server ships before the app); the app PR names the core PR.

## Global Constraints

- App UI strings German, „du"; colours only `static const Color` in `AppTheme`; font sizes only `AppTheme.fontSize*`; spacing/radii only from `AppConstants`; `CachedNetworkImage`; Riverpod `AsyncNotifier`; GoRouter paths in `lib/router/`; `AppLogger`, never `print()`.
- Vocabulary test rules (`test/utils/vocabulary_test.dart`): no „Empfehlung", „Stuhlgang", „tracken", „erfassen", „Speise", „Logbuch", „Serie", „durchschnittlich", „Diagnose", „Behandlung", „Therapie"; this track adds the bans of spec §4 and §5.
- Mascot „Belly Buddy" / „Buddy". `tracked_at` is wall clock in the UTC slot: never `toLocal()`/`astimezone`.
- Core: additive migrations only (the server ships first and must work with the current app); `mypy --strict`; per-user CRUD via PostgREST + RLS; synthetic test data; fixtures delete `profiles` and `auth.users` rows; no health data, tokens or user text in logs.
- Wording never reads as diagnosis. No privacy-policy change in this track.
- Plus on and off (remote config `paywall_enabled`) both work; tests cover both where a task touches Plus.
- Every new screen or dialog is covered by `test/accessibility/a11y_screens.dart`; tap targets ≥ 48.
- Conventional commits, trailer per the lead brief; PRs to `develop`; never merge; stop at `gh pr create` after the owner's routine (simplify → code review high → fix).

## Review Focus

1. **A new Google/Apple account made from „Ich habe schon ein Konto" on a slow network.** Lands in the resumed wizard, never on Home with an empty profile, never stuck on consent. Tests in Task A7 (router + race with a fake trigger row).
2. **Typing two ingredients, then taking a photo whose analysis returns one of them in other case („tomate").** Three ingredients max, typed order first, no duplicate. Test in Task A2.
3. **Archiving a drink that is the „Wie zuletzt" drink and is selected.** Selection clears, the row disappears, the diary still shows the old entry with the name; „Rückgängig" brings it back. Test in Task A1.
4. **A user with `patterns_unlocked_at` set and no entries for 40 days opens Muster with Plus on and locked.** Plus lock shows (not the 7-day lock), and with Plus open the thin-data banner shows with „Dein letzter Eintrag ist 40 Tage her." Test in Task A6.
5. **An admin broadcast to a user with „Neue Tipps" off.** No push, counted as „Push aus" in the admin result; other users still get theirs. Test in Task C2.

---

## Core

### Task C1: Migration 0030 — drink archive, registration and unlock markers

**Files:**
- Create: `backend/migrations/versions/0030_ux_markers.py`
- Modify: `backend/app/domain/dietitians.py` (`app_registered`)
- Test: `backend/tests/migrations/test_0030_ux_markers.py`, `backend/tests/domain/test_dietitians.py`

**Interfaces — Produces:**
- `public.drinks.archived_at timestamptz null`; `grant update (archived_at) on public.drinks to authenticated`; policy `"Users can archive their own drinks"` FOR UPDATE USING/WITH CHECK `added_by_user_id = auth.uid()`.
- `public.profiles.registered_at timestamptz null`, `public.profiles.patterns_unlocked_at timestamptz null`; per-column INSERT/UPDATE grants to `authenticated` (as 0009/0020 do).
- Backfill: `update public.profiles set registered_at = created_at where birth_year is not null and gender is not null and height is not null and weight is not null and diet is not null and registered_at is null`.
- `app_registered()` SQL: `registered_at is not null or (birth_year, gender, height, weight, diet all not null)` (the second branch is for apps without this release; comment says remove after the next release).

- [ ] **Step 1: Write the failing tests** — `test_owner_can_archive_own_drink` (PostgREST-role session sets `archived_at`, row updated), `test_cannot_archive_others_drink` (0 rows), `test_cannot_rename_own_drink` (update of `name` → permission denied), `test_registered_backfill` (a complete profile gets `registered_at = created_at`, an empty one stays null), `test_app_registered_accepts_marker_or_legacy_fields`.
- [ ] **Step 2: Run** `uv run pytest tests/migrations/test_0030_ux_markers.py tests/domain/test_dietitians.py -v` — expected FAIL (no revision 0030).
- [ ] **Step 3: Implement** the migration in the `UPGRADE`/`DOWNGRADE` list style of 0029 (`revision = "0030"`, `down_revision = "0029"`; renumber if taken) and the `app_registered` change.
- [ ] **Step 4: Run** the tests, then `uv run mypy app` — expected PASS.
- [ ] **Step 5: Commit** `feat(db): drink archive, registration and unlock markers`.

### Task C2: Admin pushes respect the user's switch

**Files:**
- Modify: `backend/app/push.py` (`send_push`), `backend/app/domain/recommendation_core.py:620-645` (`push_new_recommendations`), `backend/app/routes/admin_send_recommendation.py`, `backend/app/routes/admin_broadcast_recommendation.py`
- Test: `backend/tests/test_push.py`, `backend/tests/routes/test_admin_send_recommendation.py`, `backend/tests/routes/test_admin_broadcast_recommendation.py`, `backend/tests/domain/test_tips_context.py`

**Interfaces — Produces:** `async def send_push(user_id: uuid.UUID, title: str, body: str, data: dict[str, str] | None = None) -> PushResult` (no `force`); the admin responses keep their shape and count `push_disabled` results separately (existing `PushResult.error` value), so the admin toast can say „Push aus".

- [ ] **Step 1: Write the failing tests** — `test_send_push_has_no_force_parameter` (`inspect.signature`), `test_admin_send_skips_push_disabled_user` (FCM fake not called; response lists the user under push disabled), `test_broadcast_mixed_users` (2 users, one off → one FCM call), and the guard `test_prompt_never_contains_entry_notes` (a meal and a gut entry with `notes='GEHEIM-NOTIZ'`; `build_user_prompt(...)` output does not contain it).
- [ ] **Step 2: Run** them — expected FAIL on the first three; the guard may already pass (keep it).
- [ ] **Step 3: Implement**: drop `force` and its branch; update the two callers.
- [ ] **Step 4: Run** the four test files and `mypy` — PASS.
- [ ] **Step 5: Commit** `fix(push): admin tip pushes respect the user's push switch`.

### Task C3: Core gates and PR
- [ ] Full backend suite, `mypy`, `ruff`, `black --check`; admin frontend `bun run test` only if a toast text changed (`frontend/src/pages/admin/shared/sendResult.ts`: „${n}× Push aus" for disabled).
- [ ] Push, run the owner's routine, then `gh pr create --base develop` (body: what, tests, „additive; app PR follows").

## App

### Task A1: Own drink leaves the list, entries stay (A1)

**Files:**
- Modify: `lib/models/drink.dart` (`archivedAt`), `lib/services/drink_service.dart:108-117`, `lib/repositories/drink_repository.dart`, `lib/providers/drink_tracker_provider.dart:272-301`, `lib/screens/trackers/drink/widgets/drink_search.dart:90-101,186-197`
- Test: `test/providers/drink_tracker_provider_test.dart`, `test/screens/trackers/drink/widgets/drink_search_test.dart`

**Interfaces — Produces:**
```dart
// DrinkService / DrinkRepository
Future<void> archiveDrink(String drinkId);    // update drinks set archived_at = now() where id
Future<void> restoreDrink(String drinkId);    // archived_at = null
// all picker queries add .isFilter('archived_at', null); entry joins do not
// DrinkTrackerNotifier
Future<void> archiveDrink(Drink drink);       // replaces deleteDrink; removes it from allDrinks/quickDrinks/suggestions, clears a selection of it, reloads lastDrink
Future<void> restoreDrink(Drink drink);
```
Creating a drink whose name (case-insensitive, trimmed) equals an own archived drink restores that one instead of inserting.

- [ ] **Step 1: Failing tests** — `archive keeps entries` (fake repo: no delete on `drink_entries`; `archiveDrink` called once), `archived drink disappears from quick grid, search and lastDrink`, `restore brings it back`, `re-adding the name restores the archived drink`; widget: tapping the trailing icon (tooltip „Aus der Liste entfernen") opens the dialog with title „Wasser mit Zitrone aus deiner Liste entfernen?", body „Deine bisherigen Einträge mit Wasser mit Zitrone bleiben im Tagebuch.", buttons „Abbrechen"/„Entfernen"; after „Entfernen" a SnackBar „Wasser mit Zitrone entfernt." with action „Rückgängig".
- [ ] **Step 2: Run** — FAIL.
- [ ] **Step 3: Implement**; the old `deleteDrink` paths are deleted.
- [ ] **Step 4: Run** — PASS. **Step 5: Commit** `fix(drinks): removing an own drink keeps its entries`.

### Task A2: Photo analysis merges with what was typed (A2)

**Files:**
- Modify: `lib/providers/meal_tracker_provider.dart:199-217` and `onClearImage` handling, `lib/utils/meal_helpers.dart`, `lib/screens/trackers/meal/meal_tracker_screen.dart:429-446`
- Test: `test/utils/meal_helpers_test.dart`, `test/providers/meal_tracker_provider_test.dart`

**Interfaces — Produces:**
```dart
// meal_helpers.dart (pure)
({String title, List<String> ingredients, int added}) mergeAnalysis({
  required String currentTitle,      // kDefaultMealTitle means "not typed"
  required List<String> current,
  String? aiTitle,
  List<String>? aiIngredients,
});  // title: currentTitle unless it is kDefaultMealTitle (then aiTitle ?? currentTitle);
     // ingredients: current, then aiIngredients not already present by ingredientKey(); added = count appended
```
The notifier shows „Ich hab ${added} Zutaten vom Foto ergänzt." (1: „Ich hab 1 Zutat vom Foto ergänzt.") through a one-shot state field only when `current` was non-empty and `added > 0`. Removing the photo keeps a typed title.

- [ ] **Step 1: Failing tests** — `typed title survives`, `default title takes the AI title`, `typed ingredients first, AI ones appended, duplicates by key dropped ('Tomate' vs 'tomate')`, `added counts only new ones`, `clearing the photo keeps a typed title`.
- [ ] **Step 2–4:** run (FAIL) → implement → run (PASS). **Step 5: Commit** `fix(meal): photo analysis no longer replaces what was typed`.

### Task A3: Ingredient search and own ingredients (A18)

**Files:**
- Modify: `lib/providers/ingredient_autocomplete_provider.dart:37,56,81`, `lib/widgets/common/ingredient_search.dart`, `lib/config/constants.dart`
- Test: `test/providers/ingredient_autocomplete_provider_test.dart`, `test/widgets/common/ingredient_search_test.dart`

**Interfaces — Produces:** `static const int ingredientSearchMinChars = 2;` (trimmed length); `IngredientSearch` renders `searchError` as the row text „Die Suche geht gerade nicht. Du kannst „Ei" trotzdem hinzufügen." above the „„Ei" hinzufügen" row; `deleteUserIngredient` is wrapped (failure → `ErrorCopy.actionFailed('Löschen')` from Task A11) and confirmed by „${name} löschen?" / „Die Zutat verschwindet aus deiner Liste. Mahlzeiten, in denen sie vorkommt, bleiben." [Abbrechen] [Löschen].

- [ ] **Step 1: Failing tests** — `'Ei' searches`, `' E ' does not`, `a thrown search shows the error row and keeps the add row`, `delete asks first and reports a failure`.
- [ ] **Step 2–4** as usual. **Step 5: Commit** `fix(ingredients): search from two letters, show search errors, confirm deletes`.

### Task A4: Meal save explains itself; drinks show load errors (A19, A20)

**Files:**
- Modify: `lib/providers/meal_tracker_provider.dart` (`analysisOutcome`), `lib/screens/trackers/meal/meal_tracker_screen.dart:174-178,429-442,495-500`, `lib/providers/drink_tracker_provider.dart:102-132`, `lib/screens/trackers/drink/drink_tracker_screen.dart`
- Test: `test/screens/trackers/meal/meal_tracker_screen_test.dart`, `test/screens/trackers/drink/drink_tracker_screen_test.dart`

**Interfaces — Produces:** `enum AnalysisOutcome { none, failed, empty }` on `MealTrackerState` (`analysisOutcome`, reset on a new photo or an added ingredient); `DrinkTrackerState.loadFailed` and `DrinkTrackerNotifier.retryLoad()`.

Copy: hint under the disabled button „Füg mindestens eine Zutat hinzu, dann kannst du speichern."; failed: „Die Analyse hat gerade nicht geklappt." + button „Nochmal versuchen" (re-runs `analyzeImage` with the kept bytes); empty: „Auf dem Foto hab ich nichts erkannt. Trag die Zutaten bitte selbst ein."; drinks: „Deine Getränke konnten gerade nicht geladen werden." + „Nochmal versuchen". The old SnackBar „Fehler bei der Analyse." goes.

- [ ] **Step 1: Failing tests** for each string and for retry calling the notifier again. **Step 2–4.** **Step 5: Commit** `fix(trackers): say why saving is not possible and when loading failed`.

### Task A5: Discard guard everywhere; no future times (A21, A22)

**Files:**
- Create: `lib/widgets/common/discard_guard.dart`
- Modify: `lib/screens/trackers/meal/meal_tracker_screen.dart:208-220,380-399` (use the shared dialog), `lib/screens/trackers/drink/drink_tracker_screen.dart`, `lib/screens/trackers/toilet/toilet_tracker_screen.dart`, `lib/screens/trackers/gut_feeling/gut_feeling_tracker_screen.dart:218`, `lib/widgets/common/date_time_chips.dart:38-48`, `lib/screens/trackers/entry_logger.dart`, `lib/services/buddy/care_meters.dart:45-51,96`, `lib/utils/date_format_utils.dart`, `lib/config/constants.dart`
- Test: `test/widgets/common/discard_guard_test.dart`, `test/utils/date_format_utils_test.dart`, `test/services/buddy/care_meters_test.dart`, the three tracker screen tests

**Interfaces — Produces:**
```dart
Future<bool> confirmDiscard(BuildContext context);   // „Änderungen verwerfen?" / „Deine Änderungen gehen verloren." / „Weiter bearbeiten" (false) / „Verwerfen" (true)
class DiscardGuard extends StatelessWidget { const DiscardGuard({required bool dirty, required Widget child}); } // PopScope + confirmDiscard
static const Duration futureEntryTolerance = Duration(minutes: 5);
String? futureTimeError(DateTime trackedAt, DateTime now); // > now + tolerance → 'Diese Uhrzeit liegt in der Zukunft. Wähl bitte eine Zeit bis jetzt.'
```
Dirty = differs from the screen's start state: Klo slider or time changed; Bauchgefühl any slider, mood or time changed; Drink a drink or amount chosen. `EntryLogger.logEntry` refuses with `futureTimeError` before saving. Today's time picker is limited to now (show an error if a later time is picked). `meterLevel`/`CareLog.fromEntries` ignore entries after `now`. Both compare wall-clock values without `toLocal()`.

- [ ] **Step 1: Failing tests** — each tracker: back with changes asks, back without changes pops; `futureTimeError` at +4 min null, +6 min the string; a meal at 23:00 while now is 12:00 does not fill the food meter.
- [ ] **Step 2–4.** **Step 5: Commit** `fix(trackers): ask before discarding, refuse future times`.

### Task A6: Muster stay unlocked (A4)

**Files:**
- Modify: `lib/models/user_profile.dart` (`patternsUnlockedAt`, `registeredAt`), `lib/models/insights.dart:251`, `lib/providers/insights_provider.dart`, `lib/providers/journey_provider.dart`, `lib/screens/patterns/widgets/patterns_unlocked.dart`, `lib/services/insights/insight_copy.dart`
- Test: `test/models/insights_test.dart`, `test/providers/insights_provider_test.dart`, `test/screens/patterns/patterns_screen_test.dart`

**Interfaces — Produces:**
- `Insights.unlocked => progress.unlocked || everUnlocked;` `bool get thin => everUnlocked && !progress.unlocked;` (`everUnlocked` from `profile.patternsUnlockedAt != null`).
- When `progress.unlocked` is first true and `patternsUnlockedAt == null` (or the local `JourneyRewards.patternsFreed` is true), the provider writes `patterns_unlocked_at = now` once (errors logged, retried next load).
- `InsightCopy.thinBanner(int activeDays)` = „Deine Muster stützen sich gerade auf wenige Einträge: $activeDays Tage mit Einträgen in den letzten 30 Tagen. Je mehr du einträgst, desto genauer werden sie."; `InsightCopy.lastEntryAgo(int days)` = „Dein letzter Eintrag ist $days Tage her." (only when > 7).
- The journey card (7 dots) is not shown once `everUnlocked`.

- [ ] **Step 1: Failing tests** — unlocked via marker with 0 active days; `thin` true; banner strings; marker written exactly once; journey card hidden; Plus on + locked still shows the Plus lock (not the 7-day lock).
- [ ] **Step 2–4.** **Step 5: Commit** `fix(patterns): once unlocked, Muster stay unlocked`.

### Task A7: Registration gate and race (A5, A6)

**Files:**
- Create: `lib/providers/registration_gate_provider.dart`
- Modify: `lib/router/app_router.dart:59-136`, `lib/router/route_names.dart`, `lib/providers/health_consent_provider.dart:10-48`, `lib/providers/buddy_onboarding_gate_provider.dart:28-31`, `lib/providers/profile_provider.dart:36-83,194-206`, `lib/repositories/profile_repository.dart`, `lib/screens/registration/registration_wizard_screen.dart:292-460`, `lib/screens/auth/auth_screen.dart:45-103`
- Test: `test/router/registration_gate_test.dart`, `test/router/health_consent_gate_test.dart`, `test/screens/registration/registration_wizard_screen_test.dart`, `test/helpers/fakes.dart` (fake trigger row)

**Interfaces — Produces:**
```dart
final registrationInProgressProvider = NotifierProvider<RegistrationInProgress, bool>(...); // set by the wizard from its first step until navigation away
String? registrationRedirect({required bool authenticated, required UserProfile? profile, required bool profileLoaded, required bool inProgress, required String path});
  // authenticated && profileLoaded && profile?.registeredAt == null && !inProgress && path != registration → '${RoutePaths.registration}?resume=1'
Future<void> ProfileNotifier.completeRegistration(UserProfile draft); // one upsert incl. health_consent_at, privacy_policy_version, registered_at; then fetch
```
- Router order: upgrade gate → signed out → **registration gate** → consent gate (skips `/registration` while `inProgress`) → Buddy gate (`_profileReady` = `registeredAt != null && !needsHealthConsent`).
- `?resume=1`: the wizard hides the auth and e-mail steps (already signed in) and the consent step when consent is current.
- Wizard after sign-up: read every notifier before the first `await`; `completeRegistration`, then Buddy name save, then `inProgress = false`, then navigate. `hasCompletedRegistrationProvider` and `hasProfileProvider` are deleted.
- The fake profile repository gets `simulateTriggerRow` (an empty row exists right after sign-up).

- [ ] **Step 1: Failing tests** — `new social account from auth screen lands in /registration?resume=1`; `trigger row arriving mid-wizard does not redirect to consent`; `stale empty fetch after completeRegistration does not win` (fetch generation counter); `buddy name is saved after a slow upsert`; `resume hides auth and consent steps`; `an old complete user (registeredAt set) goes straight to Home`.
- [ ] **Step 2–4.** **Step 5: Commit** `fix(onboarding): new accounts always finish registration; no consent race`.

### Task A8: First tip offer honest while Plus is locked (A13)

**Files:** Modify `lib/providers/first_tip_provider.dart:72-101`, `lib/screens/dashboard/widgets/first_tip_offer_sheet.dart:25-31`. Test `test/providers/first_tip_provider_test.dart`, `test/screens/dashboard/widgets/first_tip_offer_sheet_test.dart`.

Locked copy (spec §7 A13) replaces the second paragraph; `_accept` skips `setWeeklyTips(true)` while `plusLockedProvider` is true. Plus off: unchanged.

- [ ] **Step 1: Failing tests** — locked: text, no `setWeeklyTips` call, first tip requested; unlocked: unchanged. **Step 2–4.** **Step 5: Commit** `fix(tips): first-tip offer is honest while Plus is locked`.

### Task A9: Dead reset route, test grammar, empty Tipps, account (A24, A25, B)

**Files:**
- Delete: `lib/screens/auth/reset_password_screen.dart`, its route in `lib/router/app_router.dart:148-152` and `RoutePaths.resetPassword` (if unused elsewhere), its tests
- Modify: `lib/services/insights/test_copy.dart:20-28`, `lib/screens/recommendations/recommendations_screen.dart:235`, `lib/screens/settings/widgets/settings_account_screen.dart:25-28,92-116`
- Test: `test/services/insights/test_copy_test.dart`, `test/screens/recommendations/recommendations_screen_test.dart`, `test/screens/settings/settings_account_screen_test.dart`

Strings (spec §7): `introBody` ingredient form „So geht's: 5 Tage lässt du Zwiebel weg, danach isst du Zwiebel 3 Tage wieder ganz normal. Trag jeden Abend dein Bauchgefühl ein – dann vergleiche ich die beiden Phasen."; empty Tipps off/on texts; „Konto löschen" section title; sign-out dialog.

- [ ] **Step 1: Failing tests** (exact strings; sign-out only after „Abmelden" in the dialog; reset route gives the router's not-found). **Step 2–4.** **Step 5: Commit** `fix: remove dead reset route, fix test grammar, honest empty Tipps, confirm sign-out`.

### Task A10: The Buddy on hard days

**Files:** Modify `lib/services/buddy/buddy_mood_logic.dart:30,119`, `lib/services/buddy/buddy_copy.dart:71-73`, `lib/screens/dashboard/widgets/buddy_hero.dart:440,682`. Test `test/services/buddy/buddy_mood_logic_test.dart`.

**Interfaces — Produces:** `BuddyMood deriveBuddyMood(CareLog log, DateTime now, {required bool hardDay})`; `hardDay` = today (wall-clock date) has a gut entry with level `schlecht` or a Klo entry with sentiment bad. With `hardDay` the resting mood is `empathetic`; `energetic` and `hungry` never. The `sad` pool is removed with `BuddyMood.sad` if nothing else uses it.

- [ ] **Step 1: Failing tests** — all meters full + hard day → empathetic; no hard day → energetic; yesterday 23:59 hard entry does not count. **Step 2–4.** **Step 5: Commit** `fix(buddy): no cheering on a hard day`.

### Task A11: One error pattern

**Files:**
- Create: `lib/utils/error_copy.dart`
- Modify: `lib/utils/save_helper.dart`, `lib/widgets/common/bb_async_state.dart:44-53`, every file in the spec's error inventory (the strings listed under „Fehler beim …", „fehlgeschlagen", „konnte nicht", retry labels), `test/utils/vocabulary_test.dart`
- Test: `test/utils/error_copy_test.dart`, `test/utils/vocabulary_test.dart`, affected screen tests (update expected strings)

**Interfaces — Produces:**
```dart
class ErrorCopy {
  static String actionFailed(String what);              // '$what hat nicht geklappt. Versuch es bitte nochmal.'
  static String loadFailed(String what, {bool plural = false}); // '$what konnte gerade nicht geladen werden.' / 'konnten'
  static const retry = 'Nochmal versuchen';
  static const busy = 'Gerade ist viel los. Versuch es in ein paar Minuten nochmal.';
  static const offline = 'Du bist gerade offline. Ich speichere das und schick es, sobald du wieder online bist.';
  static const signedOut = 'Du wurdest abgemeldet. Melde dich wieder an – deine Einträge sind sicher.';
}
void showErrorSnack(BuildContext context, String message, {VoidCallback? onRetry}); // SnackBar, action 'Nochmal' when onRetry
```
Mapping rules: „Fehler beim Laden der X" → `loadFailed('Deine X' / 'Die X')`; „Fehler beim Speichern/Löschen/Senden/Ändern/Zurücksetzen" → `actionFailed('Speichern'|'Löschen'|'Senden'|'Ändern'|'Zurücksetzen')`; „…-Anmeldung fehlgeschlagen." → `actionFailed('Die Anmeldung mit Google'|'… mit Apple')`; „Registrierung fehlgeschlagen." → `actionFailed('Die Registrierung')`; „Zu viele Anfragen …" → `ErrorCopy.busy`; „Ich bin gerade ausgelastet …" → `busy`; retry labels → `ErrorCopy.retry`. Leave alone: texts that already say the consequence („Der Kauf hat nicht geklappt. Du wurdest nicht belastet."), the consent screen file (privacy track, bump task), `buddy_copy.dart`.
Vocabulary bans added: `Fehler beim`, `Fehler bei der`, `fehlgeschlagen`, `Ein Fehler ist aufgetreten`, `Erneut versuchen`, `[Vv]ersuche es erneut`, `Bitte erneut`, `später noch einmal`.

- [ ] **Step 1: Failing tests** — `error_copy_test` exact strings; the vocabulary test with the new bans fails on today's code.
- [ ] **Step 2: Run** — FAIL listing the offending files.
- [ ] **Step 3: Implement** the helper and replace every hit (one commit per area is fine: settings, trackers, recipes, discover, auth).
- [ ] **Step 4: Run** the vocabulary test and the full test suite (`flutter test --concurrency=2`) — PASS.
- [ ] **Step 5: Commit** `refactor(copy): one error message pattern`.

### Task A12: Glossary sweep

**Files:** the strings in spec §4's table (`recipe_copy.dart`, `collection_screen.dart`, `recommendation_summary_card.dart`, `recommendation_card.dart`, `dietitian_tips_section.dart`, `me_screen.dart`, `shares_screen.dart`, `plus_copy.dart`, `ingredient_suggestions_screen.dart`, `insight_copy.dart`), `test/utils/vocabulary_test.dart`.

Vocabulary bans added: `\bkritisch`, `Wochenbrief`, `Fokus der Woche`, `Gratis-Test`, `gratis testen`, `schwierige[nr]? Tag`, `Toilette` (the consent content file is already exempt), `\bVorschl(ag|äge)\b`.

- [ ] **Step 1: Failing test** — vocabulary test with the bans. **Step 2: Run** — FAIL. **Step 3: Implement** the replacements exactly as spec §4. **Step 4: Run** full suite — PASS. **Step 5: Commit** `refactor(copy): one word per concept`.

### Task A13: App gates and PR
- [ ] `dart format --set-exit-if-changed . && flutter analyze`; full `flutter test --concurrency=2` (check `uptime`/`free -m` first); a11y harness passes (the new dialogs are reached from covered screens; add the resumed wizard `/registration?resume=1` to `a11y_screens.dart`).
- [ ] Push, owner's routine, `gh pr create --base develop`; body names the core PR („merge and deploy core first").

## Privacy
No new data category, recipient or AI content. Markers and the drink archive are settings/own entries („Profil und Einstellungen", „Selbst eingetragene Zutaten und Getränke … bleiben deine eigenen Einträge"). No bump.

## Size and device checks
Size **L** (3 core + 13 app tasks, mostly S). Device checks for Severin: Google and Apple sign-in from „Ich habe schon ein Konto" with a fresh account lands in the short wizard; e-mail registration on a slow network keeps the Buddy name; archiving a drink on both platforms; photo after typed ingredients; back gesture on Klo/Bauchgefühl/Trinken asks; time picker stops at now.
