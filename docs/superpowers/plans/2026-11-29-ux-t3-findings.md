# UX round T3 — From finding to action Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every finding leads somewhere: test results change what the app shows (tolerated → quiet for 60 days, not tolerated → „Erstmal meiden"), a running test is guided from Home, findings get „Testen"/„Alternativen", „Probiere ich" gets a follow-up, alternatives and recipes say why, FODMAP words are explained, free users get one finding as a taste (variant B), and a firmer finding gets a calm cue.

**Architecture:** A pure `LearnedRecord` built on the device from pattern-stats `tested`, alternative verdicts, the new avoid list and intolerances; every consumer (Home pick, „Fällt mir auf", review card, recipe ranking, alternative ranking) asks it. The only new stored data is `avoided_foods` (core table, PostgREST + RLS). Test results stay computed (policy).

**Tech Stack:** Flutter, Riverpod; Postgres migration, FastAPI (tips context), pytest.

**Spec:** `docs/superpowers/specs/2026-11-29-ux-round-design.md` §2, §4, §9, §12.

## Repos and commands
| Repo | Branch | Base |
|---|---|---|
| core | `feat/ux-findings` | `origin/develop` after T1-core (and T5-core if merged; renumber the migration to the next free number) |
| app | `feat/ux-findings` | `origin/develop` after T1 and T5 (T5 provides the test start reminder) |
- Commands as in T1's table (core tests with `worker` stopped; app gates by hand, `--no-verify`).

## Global Constraints
- German „du"; design-system rules; vocabulary test incl. T1's bans; `ErrorCopy` for errors.
- Never diagnosis: test texts stay relative („in diesem Test", „könnte"); „Erstmal meiden" is the user's choice, the app never says „verträgst du nicht".
- „Meide ich gerade" is never written into `profiles.intolerances`.
- Results are never stored; only `avoided_foods` rows are.
- Plus on and off: with the paywall off everything is open; with it on and locked, variant B (Task 8). Tests cover both.
- Server-side, the avoid list reaches the tips prompt only for users with consent to the NEW policy version (`has_current_consent` after the round's bump); until the bump the section is empty. Do not bump the policy here.
- A11y harness covers the Home test card, the avoid list, the jargon sheet and the locked Muster page; tap targets ≥ 48.
- Core: additive migration; `mypy --strict`; synthetic data; fixtures delete profiles + auth users.
- Conventional commits, trailer per lead brief; PRs to `develop`; stop at `gh pr create` after the routine.

## Review Focus
1. **A tolerated FODMAP-group test (Fruktane, `better`) and a meal with Zwiebel (Fruktane + nothing else) and Knoblauch (Fruktane + Fruktose).** Zwiebel is not flagged for 60 days, Knoblauch still is. Test in Task 2.
2. **The test ended 61 days ago.** Flagging returns; the badge still shows „getestet: kein Problem". Test in Task 2.
3. **„Erstmal meiden" tapped twice / on two devices.** One row (unique key); removing it on one device removes it everywhere. Tests in Task C1 and Task 3.
4. **Plus on, user locked, three „Fällt mir auf" items.** Home shows exactly the first with its next steps and „+ 2 weitere mit Belly Buddy Plus"; recipe ranking uses only that item; no rating ask on the day-7 celebration day. Test in Task 8.
5. **„Heute nicht" on the review card at 23:50, review opened again at 00:10.** The pair may be offered again (new day, wall clock). Test in Task 5.

---

## Core

### Task C1: `avoided_foods` and the tips section

**Files:** Create `backend/migrations/versions/0032_avoided_foods.py`; modify `backend/app/routes/delete_account.py` (`USER_ID_TABLES`), `backend/app/domain/tips_context.py` (new `avoided_section`), `backend/app/domain/recommendation_core.py` (`_USER_PROMPT` slot). Tests `backend/tests/migrations/test_0032_avoided_foods.py`, `backend/tests/domain/test_tips_context.py`, `backend/tests/routes/test_delete_account.py`.

**Interfaces — Produces:**
```sql
create table public.avoided_foods (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  subject_kind text not null check (subject_kind in ('group','ingredient')),
  subject_key text not null check (char_length(subject_key) between 1 and 80),
  subject_name text not null check (char_length(subject_name) between 1 and 80),
  source text not null check (source in ('test','manual')),
  test_id uuid null references public.tolerance_tests(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (user_id, subject_kind, subject_key)
);
-- group keys as tolerance_tests; RLS on; owner select/insert/delete (auth.uid() = user_id); no update; grants select, insert(user_id, subject_kind, subject_key, subject_name, source, test_id), delete
```
`avoided_section(session, user_id, profile) -> str`: „Meidet gerade: Zwiebel (nach Test), Laktose." — empty unless `has_current_consent(profile)`; T4's export lists the table (coordinate: whichever lands second adds it).
- [ ] **Step 1: Failing tests** — RLS owner-only; duplicate insert → unique violation; delete-account removes rows; section empty without current consent, filled with it; no `user_id` or ids in the prompt text.
- [ ] **Step 2–4.** **Step 5: Commit** `feat(db): avoided foods, in the tips context after consent`.
- [ ] **Task C2: gates and PR** (full suite, mypy, ruff, black; `gh pr create --base develop`).

## App

### Task 1: Avoid list service and model
**Files:** Create `lib/models/avoided_food.dart`, `lib/services/avoided_food_service.dart`, `lib/providers/avoided_foods_provider.dart`. Test `test/providers/avoided_foods_provider_test.dart`.

**Interfaces — Produces:** `class AvoidedFood { String id; TestSubject subject; AvoidSource source; String? testId; DateTime createdAt; }`; `enum AvoidSource { test, manual }` (wire 'test'/'manual'); `AvoidedFoodsNotifier extends AsyncNotifier<List<AvoidedFood>>` with `Future<void> avoid(TestSubject s, {AvoidSource source, String? testId})` (upsert ignore-duplicates) and `Future<void> stopAvoiding(String id)`; user-scoped refresh like `alternativeChoicesProvider`.
- [ ] TDD steps (add, duplicate no-op, remove, signed-out empty); commit `feat(learned): avoid list`.

### Task 2: LearnedRecord
**Files:** Create `lib/services/learned/learned_record.dart`, `lib/providers/learned_record_provider.dart`. Test `test/services/learned/learned_record_test.dart`.

**Interfaces — Produces:**
```dart
class LearnedRecord {
  bool quiet(String ingredientKey, {required Set<String> highGroups, required DateTime today}); // tolerated test of the ingredient, or of its ONLY high group, ended ≤ 60 days ago
  bool avoided(String ingredientKey, {required Set<String> highGroups});                       // avoid list has the ingredient or any of its high groups, or it is an intolerance
  TestedItem? testOf(TestSubject s);
  AvoidedFood? avoidOf(TestSubject s);
}
LearnedRecord buildLearnedRecord({required List<TestedItem> tested, required List<AvoidedFood> avoided, required List<String> intolerances});
const toleratedQuietDays = 60;   // AppConstants
```
Tolerated = `better`, `noDifference`. `learnedRecordProvider` combines `patternStatsProvider` (open users), `avoidedFoodsProvider`, profile intolerances; with Plus locked `tested` is empty (pattern-stats is Plus-gated) — the avoid list still applies.
- [ ] TDD with Review Focus 1–2; commit `feat(learned): one record of tests and choices`.

### Task 3: Result effects and „Meide ich gerade"
**Files:** Modify `lib/screens/patterns/tolerance_test_screen.dart:225-251`, `lib/services/insights/test_copy.dart`, `lib/screens/patterns/widgets/patterns_unlocked.dart`, `lib/screens/settings/widgets/settings_profile_screen.dart`; create `lib/screens/patterns/widgets/avoid_list_section.dart`, `lib/screens/patterns/widgets/avoid_picker_sheet.dart`. Tests `test/screens/patterns/tolerance_test_screen_test.dart`, `test/screens/patterns/widgets/avoid_list_section_test.dart`.

Copy: result `worse`/`slightlyWorse` → buttons „Erstmal meiden" / „Nicht meiden"; after avoiding „Okay. Ich markiere ${name} jetzt in Rezepten und zeig dir Alternativen." ; `unclear` → „Nochmal testen" only; links „Alternativen zu ${name}" and „Rezepte ohne ${name}" (collection filter „Passt zu dir"). Section „Meide ich gerade": rows „${name} · seit ${d. MMM}" + „ · nach deinem Test" for source test; × semantics „${name} nicht mehr meiden"; „Etwas hinzufügen" → picker (FODMAP groups + ingredient search). Same section in Profil under Unverträglichkeiten.
- [ ] TDD (buttons per outcome, avoid called with `source: test, testId`, list render/remove/add); commit `feat(tests): act on a test result`.

### Task 4: Consumers follow the record
**Files:** Modify `lib/services/recipes/recipe_ranking.dart:109`, `lib/providers/recipe_collection_provider.dart:152-180`, `lib/services/recipes/recipe_fit.dart`, `lib/services/recipes/recipe_copy.dart` (marks „meidest du" from T1), `lib/services/alternatives/alternative_ranking.dart:136-157`, `lib/screens/dashboard/widgets/insight_card.dart`, `lib/screens/patterns/widgets/noticed_list.dart`, `lib/services/daily_review/daily_review_rules.dart:89-130`. Tests the matching `_test.dart` files.

Rules: quiet items are skipped as Home pick and review proposal and get no ranking penalty; avoided items mark recipes and rank them like intolerances; alternatives of avoided subjects sort first in Alternativen and are eligible review proposals; the running test's subject is never a review proposal. „Fällt mir auf" shows quiet items muted with `TestCopy.badge(outcome)`.
- [ ] TDD per consumer; commit `feat(learned): recipes, alternatives, Home and review follow what was learned`.

### Task 5: Review card „Heute nicht" and honest skip
**Files:** Modify `lib/screens/dashboard/widgets/daily_review_card.dart:216-288`, `lib/services/daily_review/daily_review_copy.dart`, `lib/providers/daily_review_provider.dart`. Test `test/screens/dashboard/widgets/daily_review_card_test.dart`, `test/services/daily_review/daily_review_rules_test.dart`.

**Interfaces — Produces:** prefs key `daily_review_not_today_<userId>` = `{date, pairs: [ingredientId|replacementId]}`; `DailyReviewCopy.notToday = 'Heute nicht'`; `DailyReviewCopy.skipped(y, x) = 'Okay, ich schlag dir $y statt $x nicht mehr vor.'` with undo (deletes the `skip` choice).
- [ ] TDD incl. Review Focus 5; commit `feat(review): „Heute nicht" and undo for „Passt nicht für mich"`.

### Task 6: Guided test on Home
**Files:** Create `lib/screens/dashboard/widgets/test_day_card.dart`, `lib/services/insights/test_day.dart`; modify `lib/screens/dashboard/dashboard_screen.dart:215-284` (card order: hero, first-week card (T4) or test card, review, insight, tips), `lib/screens/patterns/tolerance_test_screen.dart` (same chips while running), `lib/services/insights/test_copy.dart`. Tests `test/services/insights/test_day_test.dart`, `test/screens/dashboard/widgets/test_day_card_test.dart`.

**Interfaces — Produces:**
```dart
class TestDay { int dayIndex; int totalDays; int leaveOutDays; TestPhase phase; List<String> avoidChips; bool eveningNudge; }
TestDay? testDayFor(ToleranceTestView? t, {required List<MealEntry> last30Days, required DateTime now, required bool gutFeelingToday});
  // avoidChips: ingredient → [name]; group → up to 4 distinct ingredient names from the user's meals with that group high, else TestCopy.groupExamples[key]
  // eveningNudge: now.hour >= 18 && !gutFeelingToday && phase != done
```
Copy per spec §9 („Heute ohne:", „Was kann ich stattdessen essen?", „Heute wieder mit: ${name}", nudge). Dots: two groups `leaveOutDays` + `reintroDays`, filled up to yesterday, today ringed; semantics „Tag 2 von 8, Phase ohne ${name}". `TestCopy.groupExamples` (Susi): fructans „Weizenbrot, Zwiebel, Knoblauch", gos „Linsen, Kichererbsen", lactose „Milch, Joghurt", fructose „Apfel, Honig", sorbitol „Steinobst, zuckerfreier Kaugummi", mannitol „Pilze, Blumenkohl".
- [ ] TDD; commit `feat(tests): Home test card`.

### Task 7: Next steps, follow-up, why lines, jargon
**Files:** Modify `noticed_list.dart`, `insight_card.dart`, `lib/screens/ingredient_suggestions/widgets/tried_alternatives_section.dart`, `lib/screens/ingredient_suggestions/widgets/suggestion_detail_modal.dart`, `lib/screens/recipes/widgets/*` (recipe card reason line), `lib/screens/dashboard/widgets/buddy_hero.dart` (`_Cue.triedFollowUp`), `lib/providers/buddy_offers_provider.dart`; create `lib/services/learned/why_line.dart`, `lib/widgets/common/fodmap_info_sheet.dart`. Tests per file.

**Interfaces — Produces:** `String? alternativeWhy({required String ingredient, required LearnedRecord r, required bool noticed, required bool intolerance})` (spec §9 order: avoided > noticed > intolerance); `String? recipeWhy(Recipe r, LearnedRecord rec, AlternativeVerdicts v)`; `showFodmapInfo(BuildContext, {String? groupKey})` with the spec's six texts and three badge texts (constants in `TestCopy.groupExplain`/`StatsCopy.badgeExplain`); follow-up cue due when a `try` choice is ≥ 3 days old, the replacement was eaten since, and no follow-up was shown for that pair (prefs).
- [ ] TDD; commit `feat(findings): next steps, follow-up, why lines and plain words`.

### Task 8: Free-user taste (variant B, A3, A14)
**Files:** Modify `insight_card.dart:60-134,267-321`, `lib/screens/patterns/patterns_screen.dart:41,57-58`, `lib/screens/patterns/widgets/patterns_plus_locked.dart`, `lib/screens/patterns/patterns_unlocked_screen.dart`, `lib/services/plus/plus_copy.dart:64-72`, `lib/providers/recipe_collection_provider.dart:152` (`rankingSignalsProvider` uses only the taste item while locked), `lib/providers/rating_provider.dart:65-89`, `lib/screens/patterns/tolerance_test_screen.dart` (locked users get the Plus card, closing the leak), `lib/providers/daily_review_provider.dart:44-55`. Tests per file, with paywall on/off.

**Interfaces — Produces:** `NoticedPick? tastePick(Insights i)` (first „Fällt mir auf" item); `PlusCopy.moreFindings(int n) = '+ $n weitere mit Belly Buddy Plus'`; locked day-7 line per spec §9; rating: `_patternsCelebrated` false on the celebration's calendar day while `plusLocked`.
- [ ] TDD incl. Review Focus 4; commit `feat(plus): one finding as a taste, honest day 7`.

### Task 9: Calm cue when a finding firms up
**Files:** Create `lib/services/insights/firmer_finding.dart`; modify `buddy_hero.dart` (`_Cue.findingFirmed`, after `testDone`), `lib/providers/buddy_offers_provider.dart`. Test `test/services/insights/firmer_finding_test.dart`.

**Interfaces — Produces:** `FirmerFinding? firmerFinding({required Insights now, required Map<String, int> lastSeenHard, PatternStats? stats, required Map<String, DateTime> shown, required DateTime today})` — an item whose hard count went from 2 to ≥ 3 since the stored snapshot, or a 90-day row newly `auffällig`; at most one per subject per 30 days; snapshot and shown-map in prefs per user. Copy spec §9; buttons „Ansehen" / „Testen".
- [ ] TDD; commit `feat(insights): a calm note when a finding firms up`.

### Task 10: Gates and PR
- [ ] Gates, full suite, a11y harness (test card, avoid section, info sheet, locked Muster with taste). Push, routine, `gh pr create --base develop` (names core PR; „avoid list in tips only after the round's policy bump").

## Privacy
- Within `2026-12-15`: computed test effects, the review's „Heute nicht" (device), follow-ups (device), why lines: no new stored data or recipient.
- Needs the round's bump (spec §12 „Was du gerade meidest"): storing `avoided_foods` and sending it with the weekly tips. Until the bump is live the server leaves it out of the prompt; the app ships the list with the same release as the bump. If the bump slips, hold this PR's avoid-list UI (Tasks 1, 3) behind the release — flag it in the PR body.

## Size and device checks
Size **L** (1 core + 9 app tasks). Device checks: Home test card on day 1, 6 and the result day; „Was kann ich stattdessen essen?" lands on the right alternatives; the variant-B Home and Muster with Plus switched on in a test build; the follow-up cue appears 3 days after „Probiere ich"; FODMAP sheet readable at 200 % text.
**Susi:** the rule (60 days, group coverage, „Erstmal meiden"), group examples and explanations, badge texts, the nudge.
