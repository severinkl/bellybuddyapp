# UX round T4 — First week and account Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A new user reaches the first entry after about 6 screens; profile questions come later, optional and honest, and are used (Trinkziel; tips context after the bump); Home's first week is one guide card with one next action; „Ich" is grouped; users can download their data and withdraw consent in the app; „Was ist neu" exists; dietitian tips are visible on Home and in Entdecken.

**Architecture:** Core: one additive migration (`drink_goal_ml`), an export endpoint streaming a ZIP, consent checks on the AI routes, an age/sex line in the tips prompt gated on the new consent version. App: the wizard loses five steps (T1's `registered_at` gate already decouples completeness), two Buddy cues ask the rest, a pure hydration rule, a first-week card that collapses other Home cards, regrouped Ich and settings.

**Tech Stack:** Flutter, Riverpod, GoRouter, share_plus, path_provider (direct dependency, already transitive); FastAPI streaming response, stdlib `zipfile`, pytest.

**Spec:** `docs/superpowers/specs/2026-11-29-ux-round-design.md` §2, §4, §10, §12.

## Repos and commands
| Repo | Branch | Base |
|---|---|---|
| core | `feat/ux-first-week` | `origin/develop` after T1-core; migration number = next free (planned 0033) |
| app | `feat/ux-first-week` | `origin/develop` after T1 (needs `registered_at`, `ErrorCopy`) and T5 (dietitian push switch lives there) |
- Commands as in T1.

## Global Constraints
- German „du"; design-system rules; vocabulary test incl. T1's bans; `ErrorCopy`.
- Profile questions are optional everywhere, never pre-filled, with the spec's helper texts; no BMI, no judgement of weight; height is not asked in any new flow (R17).
- Age band and sex go only into the weekly-tips prompt, only with consent to the new policy version, never into pattern evaluation, tests or other AI calls; no cohort logic.
- Do not bump the policy; the bump is the round's last task (controller).
- Plus on and off: first-week copy and Muster note differ; tests cover both.
- A11y harness covers: the short wizard, the „Über dich" sheets, the first-week card with „Mehr für heute", grouped Ich, Tipps & KI, Meine Daten, Was ist neu; tap targets ≥ 48.
- Core: additive; `mypy --strict`; no health data in logs (export logs only sizes and counts).
- Conventional commits, trailer per lead brief; PRs to `develop`; stop at `gh pr create` after the routine.

## Review Focus
1. **Export for a user with 300 meal photos, one of them missing in storage.** The ZIP still arrives with all other photos and `LIESMICH.txt` lists the missing one; memory stays flat (streamed). Test in Task C2.
2. **„Einwilligung widerrufen", then the user opens the camera on the meal tracker.** The consent screen comes first; `analyze-meal` refuses with 403 if called anyway. Tests in Task C3 and Task 7.
3. **User answers „Keine Angabe" for sex and skips birth year.** Prompt has neither line; Profil shows „Keine Angabe"; the cue does not come back. Tests in Task C3 and Task 3.
4. **First-week day with review, tips row and a test card due.** Only the guide card shows them as „Mehr für heute (3)"; expanding shows all three in the usual order. Test in Task 5.
5. **A user with weight 140 kg, and one with 40 kg.** Trinkziel 2,5 l and 1,5 l (clamped); a self-chosen 3,0 l stays when the weight changes. Test in Task 4.

---

## Core

### Task C1: Migration — Trinkziel
**Files:** Create `backend/migrations/versions/0033_drink_goal.py`. Test `backend/tests/migrations/test_0033_drink_goal.py`.
`profiles.drink_goal_ml integer null check (drink_goal_ml between 500 and 6000)`; per-column INSERT/UPDATE grant to `authenticated`.
- [ ] TDD (owner can set, out of range refused); commit `feat(db): own drink goal`.

### Task C2: Data export
**Files:** Create `backend/app/routes/export_user_data.py`, `backend/app/domain/export.py`; register in the api router; test `backend/tests/routes/test_export_user_data.py`.

**Interfaces — Produces:** `POST /functions/v1/export-user-data` (current user) → `200 application/zip`, `Content-Disposition: attachment; filename="belly-buddy-daten-YYYY-MM-DD.zip"` (Europe/Vienna date). Contents: `daten.json` = `{ "erstellt_am", "profil", "mahlzeiten", "getraenke", "eigene_getraenke", "bauchgefuehl", "klo", "vertraeglichkeits_tests", "alternativen", "tipps", "tipps_von_beraterinnen", "buddy", "freigaben" (without token/code hashes), "eigene_rezepte", "gemerkte_rezepte", "feedback", "meide_ich" (if the T3 table exists), "zyklus" (if the T9 table exists) }` (German keys, ISO dates, `tracked_at` verbatim), `fotos/<meal_id>.<ext>` from storage, `LIESMICH.txt` (German: what each file is; missing photos listed). Rate limit: one per user per 10 minutes (in-memory, like the shares limiter) → `429 {"code":"too_soon","error":"Du hast deine Daten gerade erst geladen. Versuch es in ein paar Minuten nochmal."}`. Requires sign-in only (export is a right, also without consent).
- [ ] **Step 1: Failing tests** — synthetic user with one row of each kind gets every key; another user's rows never appear; hashes absent; missing photo listed; second call within 10 min → 429; Review Focus 1 via a fake storage. **Step 2–4.** **Step 5: Commit** `feat(api): download all of your data`.

### Task C3: Consent on AI routes; age and sex in the tips
**Files:** Modify `backend/app/routes/analyze_meal.py`, `adapt_recipe.py`, `diet_recommendations.py` (403 `NO_CONSENT` without `has_accepted_consent`), `backend/app/domain/tips_context.py` (`about_section`), `backend/app/domain/recommendation_core.py` (`_USER_PROMPT` gets `{about_section}`). Tests in the matching test files.

**Interfaces — Produces:** `def age_band(birth_year: int | None, today: date) -> str | None` („unter 18", „18–29", „30–39", …, „70+"); `about_section(profile) -> str`: „Über die Person: Altersgruppe 30–39, Geschlecht weiblich. Nutze das nur, wenn es für einen Tipp wirklich wichtig ist, und erwähne es nicht ausdrücklich." — only parts that are set, empty when neither, empty unless `has_current_consent(profile)` (the NEW version after the bump; until then always empty). Weight and height are never in any prompt.
- [ ] TDD incl. Review Focus 2–3 and „weight never in prompt"; commit `feat(tips): age band and sex as context after consent; AI routes need consent`.
- [ ] **Task C4:** gates and PR.

## App

### Task 1: Short wizard, kept answers, faster welcome
**Files:** Modify `lib/screens/registration/registration_wizard_screen.dart:72-81,248-256,546-670`, `lib/screens/registration/steps/auth_step.dart:211-213`, `lib/screens/welcome/welcome_screen.dart:54-61,113-148`; keep `birth_year_step.dart`, `gender_step.dart`, `height_weight_step.dart`, `symptoms_step.dart`, `intolerances_step.dart` as reusable step widgets for Task 3. Tests `test/screens/registration/registration_wizard_screen_test.dart`, `test/screens/welcome/welcome_screen_test.dart`.
Wizard steps: `BuddyNameStep`, `HealthConsentStep`, `DietStep`, `AuthStep` (+ `EmailCaptureStep`). Escape hatches use `push` so back returns with answers. „Los geht's" appears after the first line or 2,5 s after the wake tap.
- [ ] TDD (4 steps; profile written without birth year/gender/height/weight; back from auth keeps name and diet; button timing); commit `feat(onboarding): four steps to the first entry`.

### Task 2: Profile fields optional in the model and Profil
**Files:** `lib/models/user_profile.dart` (`isComplete` removed — T1 made `registeredAt` the marker), `lib/screens/settings/widgets/settings_profile_screen.dart`, `gender_step.dart` (options „Weiblich", „Männlich", „Divers", „Keine Angabe"; helper texts per spec §10). Tests `test/screens/settings/settings_profile_screen_test.dart`.
- [ ] TDD (each field clearable; helper texts exact; „Biologisches Geschlecht" gone); commit `feat(profile): optional questions with honest reasons`.

### Task 3: „Über dich" cues
**Files:** Create `lib/screens/dashboard/widgets/about_you_sheet.dart`, `lib/providers/about_you_provider.dart`; modify `lib/screens/dashboard/widgets/buddy_hero.dart` (`_Cue.aboutYou1`, `_Cue.aboutYou2` after `journeyReward`), `lib/providers/buddy_offers_provider.dart`. Test `test/providers/about_you_provider_test.dart`, `test/screens/dashboard/widgets/about_you_sheet_test.dart`.

**Interfaces — Produces:** `enum AboutYouStep { symptoms, body }`; `AboutYouStep? aboutYouDue({required int activeDays, required UserProfile p, required AboutYouPrefs prefs, required DateTime today})` — `symptoms` from active day 2 while symptoms and intolerances are both empty and not answered; `body` from active day 3 (not on a visit where another sheet played) while birth year, sex and weight are all null and not answered; „Später" re-asks once after 3 days, then never; prefs keys `about_you_<step>_<userId>` (`asked_on`, `answered`). The cycle offer is T9's own Home card, not part of these sheets.
- [ ] TDD; commit `feat(onboarding): ask about you later, optionally`.

### Task 4: Trinkziel
**Files:** Create `lib/services/drinks/drink_goal.dart`; modify `lib/models/user_profile.dart` (`drinkGoalMl`), `lib/screens/trackers/drink/widgets/drink_today_card.dart`, `glass_meter.dart`, `lib/utils/drink_helpers.dart`, `settings_profile_screen.dart` (row + sheet), `lib/config/constants.dart`. Test `test/services/drinks/drink_goal_test.dart`, `test/screens/trackers/drink/widgets/drink_today_card_test.dart`.

**Interfaces — Produces:**
```dart
const drinkGoalPerKgMl = 30, drinkGoalMinMl = 1500, drinkGoalMaxMl = 2500, drinkGoalDefaultMl = 2000, drinkGoalStepMl = 250;
enum DrinkGoalSource { weight, standard, own }
({int ml, DrinkGoalSource source}) drinkGoal({int? weightKg, int? ownMl}); // own wins; weight → clamp(round(weightKg*30 / 250)*250, 1500, 2500); else 2000
String litres(int ml); // „2,0 l", „1,25 l"
```
Copy per spec §10 („Heute getrunken: 1,25 l von 2,0 l", row subtitles, sheet helper, „Automatisch berechnen").
- [ ] TDD incl. Review Focus 5; commit `feat(drinks): a personal drink goal`.

### Task 5: „Deine erste Woche" and „Mehr für heute"
**Files:** Create `lib/screens/dashboard/widgets/first_week_card.dart`, `lib/screens/dashboard/widgets/more_for_today.dart`, `lib/services/journey/first_week.dart`; modify `lib/screens/dashboard/dashboard_screen.dart:215-284`, `lib/screens/dashboard/widgets/insight_card.dart` (the journey branch moves out), `lib/services/journey/journey_copy.dart`. Tests `test/services/journey/first_week_test.dart`, `test/screens/dashboard/dashboard_screen_test.dart`.

**Interfaces — Produces:** `enum FirstWeekAction { logMeal, logGutFeeling, openReward, whatsNext }`; `FirstWeekAction firstWeekAction({required bool mealToday, required bool gutToday, required bool rewardPending})` (spec order); `String? nextMilestoneLine(int journeyDay, {required bool plusLocked})`; the card shows while `journeyProvider == true && !insights.everUnlocked`; `MoreForToday(children: List<Widget>)` renders „Mehr für heute (n)" collapsed, absent at 0. Labels: „Mahlzeit eintragen", „Bauchgefühl eintragen", „Belohnung ansehen", „Was kommt noch?".
- [ ] TDD incl. Review Focus 4; commit `feat(home): first-week guide with one next step`.

### Task 6: Ich in three groups; Tipps & KI; Akuthilfe teaser
**Files:** Modify `lib/screens/me/me_screen.dart:272-353`, `lib/screens/settings/settings_screen.dart:30-67`, `lib/screens/settings/widgets/settings_notifications_screen.dart:424-431` (remove the tips section), create `lib/screens/settings/widgets/settings_tips_screen.dart`, route in `lib/router/route_names.dart`; `lib/screens/discover/discover_screen.dart:132-137`. Tests me/settings/discover screen tests.
Groups and rows exactly as spec §10. „Tipps & KI": `WeeklyTipsSwitch` + line „Die Fotoanalyse und „Für mich anpassen" nutzen ebenfalls unseren KI-Dienst – nur, wenn du sie verwendest." Entdecken: no teaser while `reliefEnabledProvider` is false.
- [ ] TDD; commit `feat(me): grouped Ich, Tipps & KI`. (Conflict note: the privacy track changed `weekly_tips_switch.dart`'s sentence — keep its text.)

### Task 7: Meine Daten — download and withdraw
**Files:** Create `lib/screens/settings/widgets/my_data_screen.dart`, `lib/services/export_service.dart`; modify `pubspec.yaml` (`path_provider`), `lib/providers/health_consent_provider.dart` (`withdrawHealthConsent`). Tests `test/services/export_service_test.dart`, `test/screens/settings/my_data_screen_test.dart`.

**Interfaces — Produces:** `Future<XFile> ExportService.download()` (POST via the functions client's HTTP with the session token; writes to the temp dir; 429 → `ExportTooSoon` with the server's text); `Future<void> withdrawHealthConsent(WidgetRef ref)` sets `health_consent_at` and `privacy_policy_version` to null (the existing gate then shows the consent screen). Copy per spec §10; „Daten herunterladen" shows progress „Ich pack deine Daten zusammen …"; share via `SharePlus.instance.share(ShareParams(files: [file]))`.
- [ ] TDD (too-soon text; withdraw dialog → gate; cancel does nothing); commit `feat(me): download your data, withdraw consent`.

### Task 8: „Was ist neu" and the update dialog in the queue
**Files:** Create `lib/config/whats_new.dart`, `lib/screens/me/whats_new_screen.dart`; modify `buddy_hero.dart` (`_Cue.whatsNew` last before `ratingAsk`; the update dialog becomes `_Cue.updateAvailable`, first), `lib/screens/dashboard/dashboard_screen.dart:79,112-116,188-191`. Tests.

**Interfaces — Produces:** `const whatsNew = <String, List<String>>{'<this release version>': [...]}` — three bullets for this release: „Schneller eintragen: „Alles gut" und „Nochmal" mit einem Tipp", „Dein Wochenrückblick jeden Montag", „Ruhezeiten und weniger Erinnerungen"; the cue shows once per version after an update (not on first install), `prefs whats_new_seen_<userId>`.
- [ ] TDD; commit `feat(app): what's new`.

### Task 9: Dietitian tips on Home and in the Entdecken dot
**Files:** Modify `lib/providers/dietitian_tips_provider.dart`, `lib/providers/discover_news_provider.dart:104-108`, `lib/screens/dashboard/dashboard_screen.dart`, create `lib/screens/dashboard/widgets/dietitian_tip_row.dart`. Tests.
Row „Neuer Tipp von ${senderName}" (two or more: „${n} neue Tipps von deiner Berater:in") → `/discover` scrolled to the section; badge counts unseen (`seenAt == null`). Loaded on Home start (not only on Entdecken).
- [ ] TDD; commit `feat(dietitian): tips visible on Home`.

### Task 10: Gates and PR
- [ ] Gates, full suite, a11y harness additions. Push, routine, `gh pr create --base develop` (names core PR; „age/sex in tips only after the round's bump").

## Privacy
- Within `2026-12-15`: Trinkziel and optional profile answers („Profil und Einstellungen"); export and withdrawal (section 12 rights); AI routes now require consent (stricter).
- Behind the round's bump (spec §12 „Angaben über dich"): age band and sex in the weekly-tips prompt — gated server-side on the new consent version, so nothing changes until users accept it.

## Size and device checks
Size **L** (3 core + 9 app tasks). Device checks: a full new registration on iOS and Android (count the screens); the export ZIP opens in Files/Downloads and contains photos; withdrawing consent and consenting again; the first-week card on days 1, 3 and 7 with Plus on and off; Ich groups at 200 % text.
**Susi:** helper texts, Trinkziel rule and helper, how age/sex may shape tips. **Lawyer:** withdrawal copy (what stays stored), export completeness.
