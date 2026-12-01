# Streak & frecher Buddy Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the first entry of each day a full-screen streak moment, give the Buddy a cheeky voice (an AI line per meal, cheekier copy everywhere), mark a lost streak, and count down to the first Muster; a home-screen widget follows as a separate release.

**Architecture:** A pending-celebration provider is filled by `EntryLogger.logEntry` when today's first counting entry lands (`LogMoment.ignitesDay`). An app-level gate pushes the new `/streak-celebration` route once no tracker, gate route or popup is on top. The celebration and the new `/streak-lost` page share one Home-style composition: `BuddyFlameStage`, extracted from `CareRing`/`HomeFlame`. Core's `analyze-meal` returns an extra `buddyLine` that the meal success page says. A fixed pool is the fallback.

**Tech Stack:** Flutter (Riverpod 3 `Notifier`/`AsyncNotifier`, go_router 18, shared_preferences), Dart tests (`flutter test`); core: FastAPI + pydantic structured outputs (`call_claude`), pytest via docker compose; Stage 2: `home_widget`, WidgetKit (Swift), Android AppWidget (Kotlin).

**Spec:** `docs/superpowers/specs/2026-12-01-streak-cheeky-buddy-design.md` (read it fully). Approved look: artboard „FeierEcht" in the mockup artifact linked from the spec; reference spike (do NOT ship or copy wholesale): `/Users/sevi/projects/bellybuddy/.worktrees/streak-spike/lib/spike/streak_celebration_spike.dart`.

**Repos / worktrees:**
- App: `/Users/sevi/projects/bellybuddy/.worktrees/streak-round`, branch `feat/streak-round` (off `develop`; the PR targets `develop`).
- Core: create once in Task 1: `git -C /Users/sevi/projects/bellybuddy-core fetch origin && git -C /Users/sevi/projects/bellybuddy-core worktree add ../bellybuddy-core-streak-wt -b feat/buddy-line origin/develop`. Core PRs target `develop` (core CLAUDE.md: feature → `develop` → `main`).

## Global Constraints

- All UI text German, `du`. The mascot is „Belly Buddy"/„Buddy", never „Bauch-Buddy".
- Design system: colors only as `static const Color` in `AppTheme`, font sizes only `AppTheme.fontSize*`, spacing/radii/durations only via `AppConstants`. A missing value is added there first. No `Color(0x…)`, `fontSize: 28` or `EdgeInsets.fromLTRB(24, …)` in widget files (the spike does this; the real code must not).
- `dart format` clean, `flutter analyze` zero issues (info counts), `AppLogger` instead of `print`.
- Conventional commits (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`). Every commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Use `git commit --no-verify` only when the pre-commit hook fails with the Flutter SDK version error.
- Tone „frech-liebevoll": a loving pet with attitude. Never mean, never about body or weight, never a medical claim. Lines after a hard moment (bad Bauchgefühl, bad Klo, `LogSentiment.bad`) stay gentle and empathetic. They are not made cheeky.
- Anti-goals: no buying back a streak, no coins, no countdown offers, no paywall tricks, no share button on the celebration.
- Moving pieces, not icons: screens use the real `AnimatedBuddy` (+ `HomeFlame`/`StreakFlame`), which keeps living after the entrance.
- Reduced motion (`MediaQuery.disableAnimationsOf`): no entrance and no loops; the end state shows at once.
- Celebration: every day, on the first counting entry only, never twice a day (also offline/outbox entries, celebrated when accepted locally). Tapping skips the entrance. Button „Weiter so!". No count badge. Headline „n Tage am Stück!". Entrance ~3.5 s: ember glows → flame ignites + Buddy `celebrate` → headline ticks n-1 → n → today's box in the week row fills → bubble line → button.
- Streak lost: only for broken runs ≥ 2 (the engine's `_minRunToProtect`). Exact copy from the spec: „Unser 12-Tage-Streak ist weg. Egal – dein Bauch geht vor. Ich bin nicht beleidigt. Okay, ein bisschen.", „Rekord bleibt: 12 Tage", button „Neuer Anlauf" → Buddy `hug`.
- Meal `buddy_line`: ≤ 90 characters, German, du, cheeky-loving, about the concrete food. No body or weight judgement, no medical claims. Optional: the app tolerates its absence.
- Goal: asked once, right after a celebration while no goal is set (7/14/30/50/100, tip 14, „Später"). Removed from the Buddy onboarding. Changing it stays in „Dein Streak".
- Countdown: 7 boxes (`InsightRules.daysNeeded`); „Noch N Tage, dann sehe ich erste Muster in deinem Bauch."; Home teaser „Muster in N Tagen".
- Stage 2 (widget) is its own release: separate branch and PR, after Stage 1 has shipped.

## Review Focus

1. **The celebration pops the wrong route.** It must never appear while a tracker (or its success page), a gate route (loading, onboarding, consent, auth, registration) or a sheet is on top. The page it lands on (Home, Tagebuch, a deep-linked tracker's dashboard) must still close correctly. Owner: Task 6 (`streakCelebrationMayShow` tests + gate widget test with the meal → „Trinken eintragen" chain).
2. **Undo right after a one-tap log.** „Alles gut" or the meal's „Nochmal" with „Rückgängig" tapped before the celebration shows: the celebration is withdrawn, and the day can celebrate again with the next first entry. Owner: Task 3 (`withdraw` test) + Task 6 (`offerUndo` calls it).
3. **Second device / app restart on the same day.** The celebrated flag is per user and local day in SharedPreferences. A restart after the celebration never shows it again, and a second entry never triggers it. Owner: Task 3.
4. **AI line that's too long, empty, or off-tone (or the server is old).** Over 90 characters or empty → `null`. An old server without the key → the fallback pool. A photo removed or replaced after analysis → its line is dropped. Owner: Task 2 (core sanitising) + Task 9 (app parsing + generation reset).
5. **A hard moment as the day's first entry** (bad Bauchgefühl/Klo). The celebration still counts the day but plays calm: no `celebrate` jump, Buddy `nodYes` in `empathetic`, a gentle line pool. Owner: Task 4 (calm variant test).

---

## File Structure

App (`lib/`):
- `widgets/buddy/buddy_flame_stage.dart` (new): shared Home-style composition. `OverBuddyLayout` and `buddyPlacesIn` are extracted from `CareRing`; `BuddyFlameStage` builds flame + Buddy + bubble.
- `services/buddy/streak_celebration.dart` (new): `StreakCelebration`, `StreakLoss` value classes.
- `services/buddy/streak_copy.dart` (new): all celebration / lost / goal-ask copy.
- `providers/streak_celebration_provider.dart` (new): pending celebration, per-day flag, goal-ask flag.
- `screens/streak/streak_celebration_screen.dart`, `screens/streak/streak_lost_screen.dart`, `screens/streak/streak_celebration_gate.dart` (new).
- `widgets/buddy/smoke_wisp.dart` (new), `widgets/common/countdown_boxes.dart` (new).
- Modified: `services/buddy/streak_engine.dart`, `providers/buddy_provider.dart`, `screens/trackers/entry_logger.dart`, `providers/log_moment.dart`, `services/buddy/log_moment.dart`, `widgets/buddy/log_success.dart`, `widgets/buddy/log_success_hero.dart`, `screens/dashboard/widgets/care_ring.dart`, `screens/dashboard/widgets/buddy_hero.dart`, `providers/home_cover_provider.dart`, `router/route_names.dart`, `router/app_router.dart`, `app.dart`, `screens/buddy/buddy_onboarding_screen.dart`, `screens/buddy/streak_goal_picker.dart`, `providers/meal_tracker_provider.dart`, `screens/trackers/meal/meal_tracker_screen.dart`, `services/buddy/buddy_mood_logic.dart`, `services/buddy/buddy_copy.dart`, `services/reminder_copy.dart`, empty-state screens, `services/insights/insight_copy.dart`, `screens/patterns/widgets/patterns_locked.dart`, `screens/dashboard/widgets/insight_card.dart`, `config/app_theme.dart`, `config/constants.dart`.

Core (`backend/`): `app/routes/analyze_meal.py`, `tests/routes/test_analyze_meal.py`, `tests/fixtures/ai/analyze-meal/expected_shape.json`.

---

## Stage 1

### Task 1 (core): Core worktree

- [ ] **Step 1:** Create the worktree (command above under *Repos / worktrees*). Then confirm: `git -C /Users/sevi/projects/bellybuddy-core-streak-wt status` shows branch `feat/buddy-line`, clean.
- [ ] **Step 2:** Bring up the test stack as CI does, from `/Users/sevi/projects/bellybuddy-core-streak-wt`: `COMPOSE_FILE=docker-compose.yml COMPOSE_ENV_FILES=versions.env,environment/ci/config.env,environment/ci/.env.ci sh -c 'scripts/dev-certs.sh && docker compose up -d --wait --build db auth storage migrate'`. Then run `cd backend && ~/.local/bin/uv run pytest tests/routes/test_analyze_meal.py -q`. Expected: all pass (baseline). This is a local dev stack, not prod.

(No commit; Task 2 is the first core change.)

### Task 2 (core): `analyze-meal` returns `buddyLine`

**Files:**
- Modify: `backend/app/routes/analyze_meal.py`
- Modify: `backend/tests/fixtures/ai/analyze-meal/expected_shape.json`
- Test: `backend/tests/routes/test_analyze_meal.py`

**Interfaces:**
- Produces (HTTP contract the app relies on, Task 9): the 200 body always has `"buddyLine": str | null`, next to `title`, `ingredients`, `ingredientsWithFodmap`. It is `null` for the fallback reply, an empty line, or a line over 90 characters after `strip()`.
- `MealAnalysis.buddy_line: str = Field(default="", description=…)`. It has a default, so a reply without it still validates (older mocked replies, a model that leaves it out).
- `BUDDY_LINE_MAX = 90`; `def buddy_line_or_none(raw: str) -> str | None` (module level, pure).

- [ ] **Step 1: Write the failing tests** in `test_analyze_meal.py`:
  - `test_happy_path`: extend the mocked AI reply with `"buddy_line": "Pizza! Ich hab extra Platz gelassen. Also überall."` and assert `body["buddyLine"] == "Pizza! Ich hab extra Platz gelassen. Also überall."`.
  - `test_buddy_line_is_null_when_missing_empty_or_too_long` (parametrised over the reply's `buddy_line`: absent, `""`, `"   "`, `"x" * 91`) → `body["buddyLine"] is None`. Also `"  Lecker!  "` → `"Lecker!"`.
  - `test_ai_error_mapping` fallback rows (`refusal`, `truncated`, `invalid`) → `body["buddyLine"] is None`.
  - `test_the_prompt_asks_for_a_cheeky_buddy_line`: `system_text(...)` of the sent request contains `"buddy_line"`, `"höchstens 90 Zeichen"`, `"Körper"` and `"Gewicht"` (the guard rule), and is still the same for two different users (the existing one-prompt test keeps passing).
  - Unit: `buddy_line_or_none("a" * 90) == "a" * 90`, `buddy_line_or_none("a" * 91) is None`.
- [ ] **Step 2:** Run `cd backend && ~/.local/bin/uv run pytest tests/routes/test_analyze_meal.py -q`. Expected: the new tests FAIL (`KeyError: 'buddyLine'` / prompt assertions).
- [ ] **Step 3: Implement.**
  - Add the field to `MealAnalysis`. Add a section to `_MEAL_SYSTEM_TEMPLATE` after „Regeln für Titel". It stays constant per route, so caching still works. Fixed wording:

    ```text
    Regeln für buddy_line:
    - Ein kurzer Satz (höchstens 90 Zeichen), den Belly Buddy, das freche, liebevolle Bauch-Maskottchen der App, zu genau dieser Mahlzeit sagt
    - Auf Deutsch, sprich die Person mit "du" an, frech-liebevoll wie ein Haustier mit Attitüde, gern mit Bezug auf das konkrete Essen (z.B. "Pizza! Ich hab extra Platz gelassen. Also überall.")
    - Niemals gemein, niemals über Körper, Gewicht, Kalorien oder Portionsgröße, keine Bewertung als gesund oder ungesund, keine medizinischen Aussagen
    - Kein Emoji-Spam (höchstens ein Emoji)
    - Ist auf dem Bild keine Mahlzeit zu erkennen, gib einen leeren String zurück
    ```
    Also extend `MEAL_USER_PROMPT` with „… und schreib eine buddy_line.".
  - `buddy_line_or_none`: strip; `None` if empty or `len(...) > BUDDY_LINE_MAX`. It never truncates: a cut line reads broken.
  - The response adds `"buddyLine": buddy_line_or_none(meal.buddy_line)`. The fallback `MealAnalysis(title=FALLBACK_TITLE, ingredients=[])` gives `None`.
  - Update the module docstring: response shape and a line on `buddyLine`.
  - `expected_shape.json`: `ai_output` gets `"buddy_line": "string"`, `response` gets `"buddyLine": "string|null"`.
- [ ] **Step 4:** Run the same pytest command. Expected: PASS. Then from `backend/`: `~/.local/bin/uv run ruff check app tests && ~/.local/bin/uv run black --check app tests && ~/.local/bin/uv run mypy --strict app`. Expected: clean.
- [ ] **Step 5: Commit** (in the core worktree):
  ```bash
  git add backend/app/routes/analyze_meal.py backend/tests/routes/test_analyze_meal.py backend/tests/fixtures/ai/analyze-meal/expected_shape.json
  git commit -m "feat(analyze-meal): a cheeky buddyLine for the concrete meal" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
  ```
- [ ] **Step 6 (manual, Severin):** The prompt changed, so re-run `scripts/ai_eval.py` and `scripts/ai_fixture_check.py` for analyze-meal against the real model (docs/ai-eval-2026-11-23/README.md). They need the real API key, which is not on the dev box. Note this in the PR body as an open check, including a tone sample of ~10 lines.

### Task 3 (app): Celebration value + provider (pending, per-day flag, goal-ask flag)

**Files:**
- Create: `lib/services/buddy/streak_celebration.dart`
- Create: `lib/providers/streak_celebration_provider.dart`
- Modify: `lib/config/constants.dart` (keys)
- Test: `test/providers/streak_celebration_provider_test.dart`

**Interfaces:**
- Produces:
  ```dart
  class StreakCelebration {
    const StreakCelebration({required this.day, required this.today, required this.weekBefore, this.calm = false});
    final int day;                  // LogMoment.ignitesDay: the streak today's first entry makes
    final DateTime today;           // local midnight
    final Set<DateTime> weekBefore; // BuddyStatus.weekDays without today
    final bool calm;                // the entry was LogSentiment.bad
    Set<DateTime> get weekAfter;    // weekBefore ∪ {today}
  }
  class StreakLoss { const StreakLoss({required this.run, required this.record}); final int run; final int record; }

  class StreakCelebrationNotifier extends Notifier<StreakCelebration?> {
    Future<void> offer(StreakCelebration c); // no-op when today already celebrated/flagged or one is pending
    StreakCelebration? take();               // returns and clears the pending one, marks its day celebrated (memory now, prefs fire-and-forget, logged on failure)
    void withdraw();                         // clears the pending one, sets no flag
    bool celebratedOn(DateTime day);         // in-memory: taken or marked this session
    Future<void> markCelebrated(DateTime day);
    Future<bool> goalAskDue(BuddyStatus? status, int day); // no goal set && streakGoalChoices(day).isNotEmpty && flag unset
    Future<void> markGoalAsked();
  }
  final streakCelebrationProvider = NotifierProvider<StreakCelebrationNotifier, StreakCelebration?>(StreakCelebrationNotifier.new);
  ```
- Keys in `AppConstants`: `keyStreakCelebratedPrefix = 'streak_celebrated_'` (+ `<userId>_<yyyy-MM-dd>`, `formatIsoDate`), `keyStreakGoalAskedPrefix = 'streak_goal_asked_'` (+ `<userId>`).
- `build()` watches `currentUserIdProvider`, so a user change drops the pending celebration and the in-memory set. While signed out, every method is a no-op and returns false/null.

- [ ] **Step 1: Write the failing tests** (`SharedPreferences.setMockInitialValues`, a `ProviderContainer` overriding `currentUserIdProvider`; follow `test/providers/buddy_provider_test.dart` for setup):
  - `offer then take returns it once and flags the day`: after `take()`, `state == null`, `celebratedOn(today)` is true, the prefs key `streak_celebrated_u1_2026-12-01` is true, and a second `offer` for the same day leaves `state == null`.
  - `a flag from an earlier run blocks the offer` (prefs preset) → `state == null`.
  - `withdraw drops it unflagged`: after `withdraw()`, the key is absent and a new `offer` is pending again.
  - `a pending one is not replaced`: two offers → the first stays.
  - `another user starts empty`: switching the user id → `state == null`.
  - `goalAskDue`: true with `streakGoal == null`, day 1 and no flag; false after `markGoalAsked()`; false with a goal set; false when `streakGoalChoices(day)` is empty (day ≥ 100).
- [ ] **Step 2:** Run `flutter test test/providers/streak_celebration_provider_test.dart`. Expected: FAIL (missing files).
- [ ] **Step 3:** Implement both files and the constants as specified.
- [ ] **Step 4:** Run the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(streak): pending streak celebration with a per-day flag`.

### Task 4 (app): Shared `BuddyFlameStage` + celebration screen + route

**Files:**
- Create: `lib/widgets/buddy/buddy_flame_stage.dart`
- Modify: `lib/screens/dashboard/widgets/care_ring.dart` (use the extracted layout; behaviour unchanged)
- Create: `lib/services/buddy/streak_copy.dart`
- Create: `lib/screens/streak/streak_celebration_screen.dart`
- Modify: `lib/widgets/buddy/streak_week_row.dart` (a day that becomes active while shown pops: becomes a `StatefulWidget`, scale 0.6 → 1.1 → 1 over `AppConstants.streakWeekPop`, none under reduced motion and none on first build)
- Modify: `lib/router/route_names.dart`, `lib/router/app_router.dart`, `lib/config/app_theme.dart`, `lib/config/constants.dart`
- Test: `test/widgets/buddy/buddy_flame_stage_test.dart`, `test/services/buddy/streak_copy_test.dart`, `test/screens/streak/streak_celebration_screen_test.dart`, `test/widgets/buddy/streak_week_row_test.dart` (`a day added while shown pops once; the first build and reduced motion don't`); existing `test/screens/dashboard/widgets/care_ring_test.dart` and `home_flame_test.dart` must stay green.

**Interfaces:**
- Consumes: `StreakCelebration` (Task 3).
- Produces:
  - `({Rect buddy, Rect middle}) buddyPlacesIn(Size size, double buddySide, {double sideColumn = 0})`: `CareRing._placesIn` moved here, where `sideColumn` = the bubbles' column width (`CareRing` passes `careNeedWidth + 2 * careNeedGlow`).
  - `class OverBuddyLayout extends SingleChildLayoutDelegate`: `CareRing._OverBuddyLayout` moved here unchanged (`head`, `room`).
  - `class BuddyFlameStage extends StatelessWidget { const BuddyFlameStage({required BuddyController controller, required int streak, required bool lit, required double diameter, double headroom = AppConstants.homeHeadroom, Widget? behindFlame}); }`. A `diameter`-tall box at full width: `HomeFlame` behind, `AnimatedBuddy(interactive: false)` in a `CareRing.buddySideFor(diameter)` square centred in the middle, and the `BuddyBubbleSlot` (`height: null`, `maxWidth: AppConstants.buddyBubbleOverlayMaxWidth`, `scaleWidthWithText: true`) placed with `OverBuddyLayout`. `behindFlame` lets the lost page add the smoke wisp (Task 8).
  - `StreakCopy` (pure): `headline(int day)` → `'Tag 1!'` for 1, else `'$day Tage am Stück!'`; `continueLabel = 'Weiter so!'`; `celebrationLine(int day, {required String name, required Random rnd, bool calm = false})`; `goalAskTitle = 'Wie viele Tage schaffen wir zusammen?'`. Lost copy is added in Task 8.
  - `class StreakCelebrationScreen extends StatefulWidget { const StreakCelebrationScreen({required StreakCelebration celebration}); static const continueKey = Key('streak_celebration_continue'); static const headlineKey = Key('streak_celebration_headline'); }`. „Weiter so!" calls `onDone` (constructor param `VoidCallback? onDone`, default `context.popOrGoDashboard`). Task 7 hooks the goal ask in there.
  - Routes: `RouteNames.streakCelebration = 'streak-celebration'`, `RoutePaths.streakCelebration = '/streak-celebration'`. A top-level `GoRoute` with a fade `CustomTransitionPage` reads `state.extra as StreakCelebration?`; null (cold start / deep link) redirects to `/dashboard`.
  - New tokens: `AppTheme.celebrationGlowWarm` (0xFFFFF3D6), `AppTheme.celebrationGlowPink` (0xFFFBE9EC), `AppTheme.celebrationRay` (0x55FFC46E); headline uses `AppTheme.fontSizeDisplay`. `AppConstants`: `streakCelebrationIgniteAt = Duration(milliseconds: 1000)`, `…CountAt = 1600`, `…WeekAt = 2300`, `…LineAt = 2700`, `…ButtonAt = 3500`, `streakCelebrationRaysTurn = Duration(seconds: 24)`, `streakCelebrationStageMaxDiameter = 330.0`, `streakCelebrationTopInset` (the spike's 110 → named constant), plus any spacing the layout needs.

Copy pools in `StreakCopy.celebrationLine` (write 10–15 per pool, tone per Global Constraints; each fits the Home bubble at a 20-char name). Pools: `first` (day 1), `early` (2–6), `milestone` (`day % 7 == 0`), `long` (other ≥ 8), `calm` (any day, gentle: e.g. „Auch an zähen Tagen: du bleibst dran. Ich auch."). Seed lines: „Fünf Tage! Ich glaub, ich hab mich an dich gewöhnt.", „Tag 1. Ich hab schon mal die Kerze angezündet.", „Eine Woche! Ich erzähl das allen. Also dem Kühlschrank.". `{streak}`/`{name}` fill via `BuddyCopy.fill`.

- [ ] **Step 1: Write the failing tests.**
  - `buddy_flame_stage_test.dart`: `buddyPlacesIn(Size(300, 300), 222)` centres a 222×222 square in a 300-wide middle; with `sideColumn: 60` the middle is `Rect.fromLTRB(60, 0, 240, 300)` and the square narrows to 180 wide. `BuddyFlameStage` pumps with one `HomeFlame`, one `AnimatedBuddy` and the bubble bottom on the Buddy's head (`BuddyLayout(buddy.size).headTop`) after `controller.say('Hallo')`.
  - `streak_copy_test.dart`: `headline(1) == 'Tag 1!'`, `headline(5) == '5 Tage am Stück!'`; every pool has ≥ 10 lines; no line contains „Gewicht", „dick", „Kalorien"; every filled line fits the Home bubble. Reuse the fit check of `test/screens/dashboard/widgets/home_bubble_lines_test.dart` (add the celebration pools to `_homeLines()` there instead of duplicating the font machinery).
  - `streak_celebration_screen_test.dart` (fake async with `tester.pump(duration)`):
    - `the entrance runs in order`: at 0 ms the headline reads `'4 Tage am Stück!'` for `day: 5` and the button is invisible (`Opacity` 0 / not hit-testable); at 1600 ms the headline reads `'5 Tage am Stück!'`; at 2300 ms the week row shows today active (`StreakWeekRow.activeDays` contains `today`); at 2700 ms a bubble line from `StreakCopy` pools is visible; at 3500 ms `continueKey` is tappable.
    - `day 1 ticks 0 → Tag 1!`.
    - `a tap skips the entrance`: tapping the page at 300 ms shows the end state at once (headline n, today filled, button shown).
    - `reduced motion shows the end state at once` (use `test/helpers/reduce_motion.dart`): first frame has headline n, today filled, button tappable, flame `lit`.
    - `calm plays no celebrate`: `calm: true` → the controller never plays `BuddyAction.celebrate`; mood `empathetic`, action `nodYes`, line from the calm pool.
    - `no badge, no share`: no `HomeStreakBadge`, no widget with the text „Teilen".
    - `„Weiter so!" calls onDone once` (a double tap calls it once).
    - Semantics: the headline is a header; the button has the label „Weiter so!".
  - Existing `care_ring_test.dart`, `care_ring_bold_text_test.dart`, `home_flame_test.dart` and `buddy_hero_test.dart` are unchanged and pass.
- [ ] **Step 2:** Run `flutter test test/widgets/buddy/buddy_flame_stage_test.dart test/services/buddy/streak_copy_test.dart test/screens/streak/streak_celebration_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Extract first (CareRing now calls `buddyPlacesIn`/`OverBuddyLayout`), then the stage, copy, screen and route. The screen is a `Scaffold` with the radial background (`celebrationGlowWarm` → `celebrationGlowPink` → `AppTheme.screenBackground`) and the slow rays (opacity 0 until ignite). Below that come `BuddyFlameStage` (diameter `min(width, streakCelebrationStageMaxDiameter)`), the headline (`AnimatedSwitcher`), `StreakWeekRow(activeDays: …, today: …)` and a full-width „Weiter so!" (`BbButton` if it matches the look, else a `FilledButton` styled from `AppTheme`). The timeline runs from `Timer`s cancelled in `dispose`; a tap anywhere jumps to the end state. The Buddy line is said with `duration: null` (stays). The rays and the Buddy keep living; under reduced motion the rays don't turn.
- [ ] **Step 4:** Run the Step 2 command plus `flutter test test/screens/dashboard`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(streak): full-screen streak celebration on the shared flame stage`.

### Task 5 (app): Trigger: `logEntry` offers the celebration

**Files:**
- Modify: `lib/screens/trackers/entry_logger.dart`
- Test: `test/screens/trackers/entry_logger_celebration_test.dart` (new)

**Interfaces:**
- Consumes: `streakCelebrationProvider` (Task 3), `LogMoment.ignitesDay`/`sentiment`, `buddyProvider` (`weekDays`), `buddyClockProvider`.
- Produces: after a successful `logEntry` (including `WriteResult.queued`) whose captured `logMoment.ignitesDay != null`, `streakCelebrationProvider` holds `StreakCelebration(day: ignitesDay, today: startOfDay(clock()), weekBefore: weekDays minus today, calm: sentiment == LogSentiment.bad)`. `offerUndo`'s `onUndo` calls `streakCelebrationProvider.notifier.withdraw()` before deleting.

- [ ] **Step 1: Write the failing tests** (a minimal `ConsumerStatefulWidget with EntryLogger` host; fake Buddy status with `todayCounted: false, streak: 4`; follow existing tracker tests for the fakes in `test/helpers/fakes.dart`):
  - `today's first entry offers day 5` → `state.day == 5`, `weekBefore` excludes today.
  - `a later entry offers nothing` (`todayCounted: true`) → `state == null`.
  - `a back-dated entry for yesterday offers nothing`.
  - `a failed save offers nothing`.
  - `a queued (offline) entry offers it`.
  - `a bad Bauchgefühl offers it calm` → `calm == true`.
  - `undo withdraws it`: `logAllGood` then the SnackBar's „Rückgängig" → `state == null`.
- [ ] **Step 2:** `flutter test test/screens/trackers/entry_logger_celebration_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement in `logEntry` (right where the `BuddyLogEvent` is emitted) and in `offerUndo`.
- [ ] **Step 4:** Same command + `flutter test test/screens/trackers`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(streak): today's first entry queues the celebration`.

### Task 6 (app): Gate: show it once the stack is settled; the success page stops igniting

**Files:**
- Create: `lib/screens/streak/streak_celebration_gate.dart`
- Modify: `lib/app.dart` (wrap the router child), `lib/providers/home_cover_provider.dart` (expose popups), `lib/widgets/buddy/log_success.dart`, `lib/widgets/buddy/log_success_hero.dart`, `lib/screens/dashboard/widgets/buddy_hero.dart` (follow-up), `lib/config/constants.dart`
- Test: `test/screens/streak/streak_celebration_gate_test.dart`, updates in `test/widgets/buddy/log_success_test.dart`, `log_success_hero_test.dart`, `test/screens/dashboard/widgets/buddy_hero_test.dart`

**Interfaces:**
- Consumes: Tasks 3–5.
- Produces:
  - `bool streakCelebrationMayShow({required String path, required bool popupOpen})`: false for any tracker path (`/meal-tracker` and its sub-paths, `/drink-tracker`, `/toilet-tracker`, `/gut-feeling-tracker`), for `/loading`, `/welcome`, `/auth`, `/registration`, `/health-consent`, `/buddy-onboarding`, `/upgrade-required`, `/streak-celebration`, `/streak-lost`, and while `popupOpen`; true otherwise.
  - `HomeCoverNotifier.popupOpen` (bool getter over its tracked popups).
  - `class StreakCelebrationGate extends ConsumerStatefulWidget { const StreakCelebrationGate({required Widget child}); }`. It listens to `streakCelebrationProvider`, `homeCoveredProvider` and the router delegate. It reads the top location the way `BuddyHero` does (`router.routerDelegate.currentConfiguration.lastOrNull?.matchedLocation`, falling back to `currentConfiguration.uri.path`). On any change it waits `AppConstants.streakCelebrationSettle` (400 ms, so a closing tracker or sheet finishes popping) and checks again. If a celebration is pending, the splash is gone and `streakCelebrationMayShow` allows it: `take()` and `router.push(RoutePaths.streakCelebration, extra: celebration)`. It is placed in `app.dart`'s `builder` around `child` and is idle while `_showSplash`.
  - `LogSuccess.overlay`: `autoClose` no longer depends on `ignitesDay`. `LogSuccessHero` drops the ignite row: flame + „Tag n" and `igniteKey` go, and the celebration owns that moment.
  - `BuddyHero._sayFollowUp`: when `streakCelebrationProvider.notifier.celebratedOn(today)`, it says the mood line instead of `BuddyCopy.streakThanks`.

- [ ] **Step 1: Write the failing tests.**
  - Pure: a table test for `streakCelebrationMayShow` covering every listed path, `/dashboard`, `/diary`, `/patterns` and `popupOpen: true`.
  - Gate widget test (use `test/helpers/app_host.dart` with a real `GoRouter`):
    - `pending on Home → celebration pushed after the settle delay`.
    - `pending while a tracker's success page is up → nothing; after it pops → pushed`.
    - `meal success → „Trinken eintragen" → drink success → closes both → pushed once on Home` (extend `test/screens/trackers/meal/meal_tracker_drink_handoff_test.dart` instead if its harness is simpler).
    - `a sheet open over Home → waits until it closes`.
    - `„Weiter so!" returns to the page it covered` (Home stays, nothing else popped).
    - `never twice`: a second pending offer the same day (blocked by Task 3) → one push.
  - `log_success_test.dart`: the first entry of the day now auto-closes (`autoClose` true); `log_success_hero_test.dart`: no `igniteKey` (adapt or delete the ignite tests).
  - `buddy_hero_test.dart`: after a log whose day was celebrated, the follow-up is not „Danke! 🔥 …".
- [ ] **Step 2:** `flutter test test/screens/streak test/widgets/buddy/log_success_test.dart test/widgets/buddy/log_success_hero_test.dart test/screens/dashboard/widgets/buddy_hero_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement as specified.
- [ ] **Step 4:** Same command + `flutter test test/screens/trackers test/router`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(streak): show the celebration once the trackers have closed`.

### Task 7 (app): Goal after the first streak day; out of the onboarding

**Files:**
- Modify: `lib/screens/streak/streak_celebration_screen.dart` (route-level `onDone`), `lib/router/app_router.dart` (the route's `onDone`), `lib/screens/buddy/streak_goal_picker.dart` (`showStreakGoalSheet` gets „Später"), `lib/screens/buddy/buddy_onboarding_screen.dart`
- Test: `test/screens/streak/streak_celebration_screen_test.dart`, `test/screens/buddy/buddy_onboarding_screen_test.dart`, `test/screens/buddy/streak_goal_picker_test.dart`

**Interfaces:**
- Consumes: `goalAskDue`/`markGoalAsked`/`markCelebrated` (Task 3), `saveStreakGoal(ref, goal)` (existing, `streak_sheet.dart`), `StreakCopy.goalAskTitle`.
- Produces:
  - `showStreakGoalSheet(context, {required int currentStreak, required String title, String? laterLabel})`. With `laterLabel` (`'Später'`), a text button under „Ziel festlegen" closes with `null`. Key: `StreakGoalChooser.laterKey = Key('streak_goal_later')`.
  - Celebration „Weiter so!": if `goalAskDue(status, day)`, then `markGoalAsked()` (on show, so „Später" and a dismissal both count as asked), the sheet, then `saveStreakGoal` on a pick, then close. Otherwise close at once.
  - `BuddyOnboardingStep.streakGoal`, `goalConfirmKey`, `_confirmGoal`, `_selectedGoal` and the `StreakGoalWhyCard` use are removed. `StreakGoalWhyCard` moves into the goal sheet above the chooser, if it fits; otherwise it is deleted.
  - Onboarding: when its streak moment shows a lit flame (today counts), it calls `markCelebrated(today)`, so the same day gets no second full-screen moment. The goal is then asked after the next day's celebration.

- [ ] **Step 1: Write the failing tests.**
  - Celebration: `no goal yet → „Weiter so!" opens the goal sheet titled „Wie viele Tage schaffen wir zusammen?" with 14 preselected`; `picking 30 saves 30 and closes`; `„Später" saves nothing, closes, and the next celebration does not ask again`; `with a goal set → closes without a sheet`.
  - Onboarding: the step lists in the `buddyOnboardingSteps` table test no longer contain `streakGoal` (e.g. `(gate, true, true): [_Step.streakMoment]`); flows that called `pickGoal` go straight from the streak moment to the reminder (or finish). `the lit streak moment marks today celebrated`.
- [ ] **Step 2:** `flutter test test/screens/streak test/screens/buddy`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(streak): ask for the goal after the first celebration, not in the onboarding`.

### Task 8 (app): Streak-lost moment

**Files:**
- Modify: `lib/services/buddy/streak_engine.dart`, `lib/providers/buddy_provider.dart`, `lib/services/buddy/streak_copy.dart`, `lib/screens/dashboard/widgets/buddy_hero.dart`, `lib/services/buddy/buddy_copy.dart` (`announcementLine(streakBroken)` → null), `lib/router/route_names.dart`, `lib/router/app_router.dart`, `lib/config/constants.dart`
- Create: `lib/widgets/buddy/smoke_wisp.dart`, `lib/screens/streak/streak_lost_screen.dart`
- Test: `test/services/buddy/streak_engine_test.dart`, `test/providers/buddy_provider_test.dart`, `test/widgets/buddy/smoke_wisp_test.dart`, `test/screens/streak/streak_lost_screen_test.dart`, `test/screens/dashboard/widgets/buddy_hero_test.dart`, `test/services/buddy/buddy_copy_test.dart`

**Interfaces:**
- Produces:
  - `StreakEvaluation.brokenRun` (`int?`): the length of the run ending at `brokenAfter` (`_runLength(brokenAfter, counted)`); null exactly when `brokenAfter` is null.
  - `BuddyStatus.brokenRun` (`int?`), copied from the evaluation in `_sync` (and kept by `copyWith`).
  - `StreakCopy.lostHeadline(int run)` → `'Unser $run-Tage-Streak ist weg.'`; `StreakCopy.lostLine = 'Egal – dein Bauch geht vor. Ich bin nicht beleidigt. Okay, ein bisschen.'` (the Buddy's bubble); `StreakCopy.record(int days)` → `'Rekord bleibt: $days Tage'`; `StreakCopy.restartLabel = 'Neuer Anlauf'`.
  - `class SmokeWisp extends StatefulWidget { const SmokeWisp({double height = AppConstants.smokeWispHeight}); }`: a thin grey curl rising and fading over the ember, looping. Still (one frame, mid-rise) under reduced motion. New `AppTheme.smoke` color.
  - `class StreakLostScreen extends StatefulWidget { const StreakLostScreen({required StreakLoss loss, VoidCallback? onDone}); static const restartKey = Key('streak_lost_restart'); }`. It shows `BuddyFlameStage(streak: 0, lit: false, behindFlame: SmokeWisp())` with the Buddy mood `sad` and his bubble `lostLine`. Below come the headline `lostHeadline(run)`, the record line and „Neuer Anlauf". The tap plays `BuddyAction.hug`, then closes after `buddyActionDuration(hug)`; under reduced motion it closes at once.
  - Route `RoutePaths.streakLost = '/streak-lost'` (name `streak-lost`), extra `StreakLoss`; null extra → `/dashboard`.
  - Home: `_Cue.streakBroken` becomes `endsInSheet: true`. It plays `_openStreakLost` like `_openPatternsUnlocked`: `context.push(RoutePaths.streakLost, extra: StreakLoss(run: status.brokenRun!, record: max(status.brokenRun!, progress?.longestStreak ?? 0)))`, with `progress` = `ref.read(progressProvider).settledValue`. Without `brokenRun` it ends unshown.
- [ ] **Step 1: Write the failing tests.**
  - Engine: `a broken 12-day run reports brokenRun 12` (activity on 12 consecutive days ending 3 days ago, 0 savers) → `streakBroken`, `brokenRun == 12`; `a run of 1 is never reported` → `brokenRun == null`; `a gap covered by savers` → null; `while the window is reached` → null.
  - Provider: `BuddyStatus.brokenRun` carries it.
  - Copy: `lostHeadline(12) == 'Unser 12-Tage-Streak ist weg.'`; `record(12) == 'Rekord bleibt: 12 Tage'`; `lostLine` fits the Home bubble (add it to `_homeLines()`).
  - Screen: shows the headline, the record, „Neuer Anlauf" and one `SmokeWisp`; the Buddy is `sad`; tap → `hug` played, then `onDone` once; reduced motion → `onDone` at once and no loops (`tester.binding.hasScheduledFrame` false after settle).
  - Home: a pending `streakBroken` pushes `/streak-lost` with `StreakLoss(run: 12, record: 15)` when progress says 15. The line „Neuer Anlauf — ich bin dabei!" is no longer said. `announcementLine(streakBroken)` is null (update `buddy_copy_test`'s „ending in a sheet" list).
- [ ] **Step 2:** `flutter test test/services/buddy test/providers/buddy_provider_test.dart test/widgets/buddy/smoke_wisp_test.dart test/screens/streak test/screens/dashboard/widgets/buddy_hero_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(streak): a streak-lost moment with the record kept`.

### Task 9 (app): The meal's Buddy line end to end

**Files:**
- Modify: `lib/providers/meal_tracker_provider.dart`, `lib/screens/trackers/meal/meal_tracker_screen.dart`, `lib/screens/trackers/entry_logger.dart` (`logEntry` param), `lib/providers/log_moment.dart`, `lib/services/buddy/log_moment.dart`, `lib/services/buddy/buddy_mood_logic.dart` (meal `moodAfter`), `lib/config/constants.dart`
- Test: `test/providers/meal_tracker_provider_test.dart`, `test/services/buddy/log_moment_test.dart`, `test/services/buddy/buddy_mood_logic_test.dart`, `test/screens/trackers/meal/meal_tracker_screen_test.dart`

**Interfaces:**
- Consumes: the core response key `buddyLine` (`String?`, Task 2).
- Produces:
  - `MealTrackerState.buddyLine` (`String?`), set from the analysis via `String? mealBuddyLine(Object? raw)` (top-level in `meal_tracker_provider.dart`): a trimmed `String` of 1–`AppConstants.mealBuddyLineMaxLength` (90) characters, else null. It is cleared by `_newGeneration()` (photo removed, replaced or re-analysed), by a failed analysis and by `reset`. It survives title and ingredient edits.
  - `logEntry(..., String? buddyLine)` → `captureLogMoment(..., buddyLine:)` → `logMomentFor(..., String? buddyLine)`: `LogMoment.buddyLine = buddyLine ?? <the existing Bauchgefühl journey line>`.
  - `reactionFor(EntryKind.meal, …)` → `BuddyReaction(BuddyAction.eat, <BuddyCopy.meal pick>, moodAfter: BuddyMood.inLove)`. `BuddyCopy.meal` is the fallback pool (rewritten cheeky in Task 10).
- [ ] **Step 1: Write the failing tests.**
  - `mealBuddyLine`: `'  Lecker!  '` → `'Lecker!'`, `''`/`'   '`/`42`/`null` → null, 91 chars → null, 90 → kept.
  - Provider: an analysis with `buddyLine` sets it; removing the photo clears it; a second photo whose analysis has none → null; a failed analysis → null.
  - `logMomentFor(kind: meal, buddyLine: 'X')` → `buddyLine == 'X'`; without it → null for meals; the Bauchgefühl journey line still works.
  - `reactionFor(meal)` has `moodAfter == BuddyMood.inLove` and a line from `BuddyCopy.meal`.
  - Screen: saving a meal whose analysis returned `buddyLine: 'Pizza! Ich hab extra Platz gelassen.'` shows that text in the success page's bubble. Without a photo, a `BuddyCopy.meal` line shows.
- [ ] **Step 2:** `flutter test test/providers/meal_tracker_provider_test.dart test/services/buddy test/screens/trackers/meal`. Expected: FAIL.
- [ ] **Step 3:** Implement. The meal screen passes `state.buddyLine` to its `logEntry` calls: the form save and „Nochmal". The repeat path has no analysis, so it passes null.
- [ ] **Step 4:** Same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(meal): the Buddy says the analysis' line about the meal`.

### Task 10 (app): Cheekier Buddy: reactions, Home bubble, announcements

**Files:**
- Modify: `lib/services/buddy/buddy_copy.dart`, `lib/config/buddy_reactions.dart` (tap lines, only where they are neutral/happy)
- Test: `test/services/buddy/buddy_copy_test.dart`, `test/screens/dashboard/widgets/home_bubble_lines_test.dart`

**Interfaces:** copy only; pool names and types unchanged (`BuddyCopy.meal`, `drink`, `relief`, `gutGood`, `gutNeutral`, `mood[...]`, `care[...]`, `careAfterLog`, `saverUsed`, `saverEarned`, `tipsArrived`, `streakThanks`).

Rules: `meal` (the AI fallback), `drink`, `relief`, `gutGood`, `gutNeutral`: 10–15 lines each, cheeky. `toiletBad`, `gutBad`, `mood[empathetic]` stay gentle: wording polished at most, never joking. `mood[happy|energetic|hungry|sleepy|asleep|inLove]` and `care[...]` get attitude, and care lines still never say a meal is missing (existing test). Spec seeds: „Endlich Futter! Ich hab schon am Teppich geknabbert." (meal), „Klo-Eintrag? Wir zwei haben echt keine Geheimnisse mehr." (relief).

- [ ] **Step 1: Write the failing test** in `buddy_copy_test.dart`: `the cheeky pools have at least 10 lines` (meal, drink, relief, gutGood, gutNeutral); `the spec's seed lines are in` (the two above); `no line mentions Gewicht, dick, Kalorien, abnehmen`. The existing fit tests (`care lines fit the dashboard bubble`, `home_bubble_lines_test`) must still pass for all new lines.
- [ ] **Step 2:** `flutter test test/services/buddy/buddy_copy_test.dart`. Expected: FAIL (pool sizes, seeds).
- [ ] **Step 3:** Write the lines (~10–15 per context, read them aloud for tone).
- [ ] **Step 4:** `flutter test test/services/buddy test/screens/dashboard/widgets/home_bubble_lines_test.dart test/widgets/buddy`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(buddy): cheekier lines on the success pages and Home`.

### Task 11 (app): Cheekier reminders and empty states

**Files:**
- Modify: `lib/services/reminder_copy.dart`, `lib/screens/diary/diary_screen.dart:277-278`, `lib/screens/recipes/my_recipes_tab.dart` (`_EmptyState`), `lib/screens/trackers/meal/widgets/recipe_selector_sheet.dart:125`, `lib/screens/ingredient_suggestions/widgets/alternatives_empty_note.dart`
- Test: `test/services/reminder_copy_test.dart`, the screens' existing tests (update expected strings)

**Interfaces:** `ReminderCopy` pool names, types and `{name}` handling unchanged; `previewMealBody` stays deterministic (`pool[1 % len]`). If the onboarding preview test pins its text, update it there.

Rules: `buddyMealPools` and `mealPools` per slot: ≥ 6 lines, cheeky, each still asks for an entry. `eveningGutFeeling`, `eveningAhead`: cheekier, still clear. `eveningReview`, `weeklyRecap` stay informative. Push bodies stay ≤ 100 characters with a 20-char name. Empty states: diary today („Noch keine Einträge für heute." → e.g. „Heute noch nix? Ich lausche schon an deinem Bauch."), diary past day, my recipes, recipe selector, alternatives. The search state „Keine Treffer" stays plain.

- [ ] **Step 1: Write the failing test** in `reminder_copy_test.dart`: `every slot has at least 6 lines`; `every body fits 100 characters with a 20-character name`; `no line mentions Gewicht, dick, Kalorien`. In each touched screen test, assert the new empty-state text.
- [ ] **Step 2:** `flutter test test/services/reminder_copy_test.dart test/screens/diary test/screens/recipes test/screens/ingredient_suggestions test/screens/buddy/widgets/reminder_preview_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Write the copy.
- [ ] **Step 4:** Same command + `flutter test test/services/notifications test/providers/notification_sync_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(copy): cheekier reminders and empty states`.

### Task 12 (app): Muster countdown on the Muster page

**Files:**
- Create: `lib/widgets/common/countdown_boxes.dart`
- Modify: `lib/services/insights/insight_copy.dart`, `lib/screens/patterns/widgets/patterns_locked.dart`, `lib/config/constants.dart`, `lib/config/app_theme.dart` (only if a box color is missing)
- Test: `test/widgets/common/countdown_boxes_test.dart`, `test/services/insights/insight_copy_test.dart`, `test/screens/patterns/patterns_screen_test.dart` (+ `widgets/` tests for `PatternsLocked`)

**Interfaces:**
- Produces:
  - `int? countdownTodayIndex(InsightProgress p, {required bool loggedToday})`: `loggedToday ? min(activeDays, 7) - 1 : (activeDays < 7 ? activeDays : null)`; never negative (`activeDays == 0 && loggedToday` cannot happen; return null).
  - `class CountdownBoxes extends StatefulWidget { const CountdownBoxes({required int ticked, int? todayIndex, int slots = InsightRules.daysNeeded, double boxSize = AppConstants.countdownBoxSize}); static Key boxKey(int i); }`. Ticked boxes draw their check one after another (`AppConstants.countdownCheckStagger`, 120 ms; each draw `countdownCheckDraw`, 300 ms). The box at `todayIndex` pulses (scale loop `countdownPulse`). Reduced motion: all checks drawn, no pulse. It is silent to screen readers (the line speaks).
  - `InsightCopy.countdownLine(int daysLeft)` → `'Noch $n Tage, dann sehe ich erste Muster in deinem Bauch.'` (`n == 1`: `'Noch 1 Tag, dann …'`). `InsightCopy.countdownGutLine(int g)` → `'Und ich brauch noch $g× dein Bauchgefühl.'` (null when `g == 0`). With `daysLeft == 0`, the existing `lockedLine` text is used.
  - `PatternsLocked`: the card holds a small `AnimatedBuddy` (`AppConstants.countdownBuddySize`; plays `BuddyAction.think` once on mount, idle after) beside `lockedTitle`. Below it come `CountdownBoxes`, `countdownLine` and `countdownGutLine`. The `InsightProgressBars` go from this page (the hint and the preview stay).
- [ ] **Step 1: Write the failing tests.**
  - `countdownTodayIndex`: (3, loggedToday false) → 3; (3, true) → 2; (7, true) → 6; (7, false) → null.
  - `CountdownBoxes`: 7 boxes; with `ticked: 3` the checks of boxes 0–2 appear at 0/120/240 ms (check painter progress) and box 3 pulses; reduced motion: all 3 checks complete on the first frame and `hasScheduledFrame` is false.
  - Copy: `countdownLine(5)`, `countdownLine(1)`, `countdownGutLine(2) == 'Und ich brauch noch 2× dein Bauchgefühl.'`, `countdownGutLine(0) == null`.
  - Page: locked with 3 active days and 1 Bauchgefühl → 7 boxes, „Noch 4 Tage, dann sehe ich erste Muster in deinem Bauch.", „Und ich brauch noch 2× dein Bauchgefühl.", one `AnimatedBuddy`, no `InsightProgressBars`.
- [ ] **Step 2:** `flutter test test/widgets/common/countdown_boxes_test.dart test/services/insights test/screens/patterns`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(patterns): count down the days to the first Muster`.

### Task 13 (app): Home teaser card

**Files:**
- Modify: `lib/screens/dashboard/widgets/insight_card.dart`, `lib/services/insights/insight_copy.dart`
- Test: `test/screens/dashboard/widgets/insight_card_test.dart`

**Interfaces:**
- Consumes: `CountdownBoxes`, `countdownTodayIndex` (Task 12).
- Produces: `InsightCopy.teaserTitle(InsightProgress p)` → `'Muster in $n Tagen'` / `'Muster in 1 Tag'`. With `daysLeft == 0`: `'Muster nach $g× Bauchgefühl'`. Locked, off the journey (`_Locked`): the title is `teaserTitle`, and the progress bars are replaced by `CountdownBoxes(boxSize: AppConstants.countdownBoxSizeCompact)`. Locked, on the journey (`_Journey`): only the title changes to `teaserTitle`; `JourneyDots` stay, since they already count the same 7 days and carry the rewards. A tap still opens Muster.
- [ ] **Step 1: Write the failing tests:** locked off-journey with 2 active days → „Muster in 5 Tagen" and 7 `CountdownBoxes.boxKey`s, no progress bars; on-journey → the title „Muster in 5 Tagen" + `JourneyDots`; unlocked → unchanged.
- [ ] **Step 2:** `flutter test test/screens/dashboard/widgets/insight_card_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `flutter test test/screens/dashboard`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(home): Muster teaser with the countdown boxes`.

### Task 14: Stage 1 verification

- [ ] **Step 1:** App, from the app worktree: `dart format --set-exit-if-changed lib test && flutter analyze && flutter test`. Expected: no changes, „No issues found!", all tests pass.
- [ ] **Step 2:** Core, from `backend/` in the core worktree: `~/.local/bin/uv run pytest -q && ~/.local/bin/uv run ruff check app tests && ~/.local/bin/uv run mypy --strict app`. Expected: green. Then stop the compose stack: `docker compose down` (local dev only).
- [ ] **Step 3:** Run the app on a simulator against a local core (the `run` skill) and walk through:
  - first meal of the day with a photo → success page with the AI line → celebration → goal sheet → Home;
  - a second entry → no celebration;
  - „Alles gut" from the log sheet → celebration over Home (next day / reset flag);
  - reduced motion on;
  - a 2-day break with no saver → lost page;
  - Muster page and Home teaser while locked.

  Record a short video of the celebration and compare it with the „FeierEcht" artboard.
- [ ] **Step 4:** Hand back to the controller for the usual routine (`/simplify`, `/code-review`, fix, PRs to `develop` in both repos; never auto-merge). The core PR must be deployed before or with the app release; the app tolerates a core without `buddyLine`.

---

## Stage 2: Home-screen widget (separate release)

Starts after Stage 1 has shipped, on a new branch `feat/home-widget` off `develop`, with its own PR and release. These are short tasks. Before starting, re-plan them in detail with the then-current code (`superpowers:writing-plans`).

### Task W1: Widget data from the app

**Files:** `pubspec.yaml` (`home_widget`, latest stable), `lib/services/home_widget/home_widget_sync.dart` (new), `lib/app.dart` or a provider listener; test `test/services/home_widget/home_widget_sync_test.dart`.

**Interfaces:** `enum WidgetBuddyState { hungry, content, asleep }`. `WidgetBuddyState widgetStateFor(BuddyMood mood)`: `hungry` → hungry; `sleepy`/`asleep` → asleep; else content. `class HomeWidgetData { final WidgetBuddyState buddy; final int streak; final bool lit; }`. `HomeWidgetSync.push(HomeWidgetData)` writes `buddy`, `streak` and `lit` via `HomeWidget.saveWidgetData`, then `HomeWidget.updateWidget(iOSName: 'BellyBuddyWidget', androidName: 'BellyBuddyWidgetProvider')`. Triggers: every `buddyProvider` value change (a new entry refreshes it) and `todayProvider` (midnight). The app also asks the OS for a midnight timeline reload (W2/W3).

- [ ] Tests for `widgetStateFor` (every `BuddyMood`) and that a Buddy status change calls a fake `HomeWidgetSync` with the right data; implement; `flutter test`; commit `feat(widget): share the Buddy's state with the home-screen widget`.

### Task W2: iOS widget (WidgetKit)

**Files:** a new Widget Extension target `BellyBuddyWidget` in `ios/` (SwiftUI, `.systemSmall` only), App Group `group.at.bellybuddy.app` on both targets (entitlements; provisioning must be updated in the Apple Developer account, **Severin**), and three Buddy PNGs (hungry / content / asleep) in the extension's asset catalog. The PNGs are rendered once from `BuddyPainter` by a dev-only golden test (`test/tools/render_widget_buddies_test.dart`, writes to `ios/BellyBuddyWidget/Assets.xcassets` and `android/app/src/main/res/drawable-nodpi`).

**Behaviour:** 2×2: the Buddy image by state, the flame (lit / ember) + streak count, and a „+" `Link` to `bellybuddy://widget/log` (opens „Eintragen"); a tap elsewhere goes to `bellybuddy://widget/home`. The timeline reloads at the next local midnight; the app calls `updateWidget` after entries.

- [ ] Build in Xcode (DeviceHub simulator), add the widget, log an entry, and verify the streak/flame update and midnight rollover (set the device clock); commit `feat(widget): iOS home-screen widget`.

### Task W3: Android widget (AppWidget)

**Files:** `android/app/src/main/kotlin/.../BellyBuddyWidgetProvider.kt` (`HomeWidgetProvider`), `res/layout/belly_buddy_widget.xml`, `res/xml/belly_buddy_widget_info.xml` (2×2, `updatePeriodMillis` 0 + an `AlarmManager` midnight update), and a manifest receiver. The „+" and body `PendingIntent`s carry the same two URIs as W2.

- [ ] Run on an emulator, add the widget, and verify as in W2; commit `feat(widget): Android home-screen widget`.

### Task W4: Widget deep links

**Files:** `lib/router/app_router.dart` (handle `/widget/log`, `/widget/home`), `lib/widgets/log_sheet/log_sheet.dart` opener via a one-shot pending-action provider (like `pendingRouteProvider`); `ios/Runner/Info.plist` / `AndroidManifest.xml` URL scheme `bellybuddy` (check whether one exists first); test `test/router/widget_routes_test.dart` (cold start and warm start: `/widget/log` lands on Home with the log sheet open; signed out → the normal auth gate).

- [ ] TDD as above; commit `feat(widget): „+" opens Eintragen, the rest opens Home`.
- [ ] Stage 2 verification as Task 14 (format, analyze, test, both platforms by hand), then the usual routine and a PR to `develop`.
