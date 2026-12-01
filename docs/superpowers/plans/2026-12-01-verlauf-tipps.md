# Tipps-Fix + Verlauf-Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tipps screen shows only sets with tips and says which week; Entdecken's card lists the tips; „Dein Verlauf" gets the columns + raster layout; gut/mittel/schwer lose their smileys app-wide.

**Architecture:** Pure Flutter changes. A shared day look (solid fills) in `day_class_look.dart` feeds Muster + Verlauf. The Verlauf headline is a pure function over `Progress`. Tipps filtering is a derived provider over `recommendationProvider`.

**Tech Stack:** Flutter, Riverpod 3, flutter_test.

**Spec:** `docs/superpowers/specs/2026-12-01-verlauf-tipps-design.md` (mockups linked there; artboards T1, T3, VerlaufNeu).

## Global Constraints

- German UI; colours only as `static const Color` in `AppTheme`, font sizes `AppTheme.fontSize*`, spacing/radii `AppConstants` (add new values there first).
- `dart format` clean, `flutter analyze` zero issues, all touched tests green.
- Conventional commits (`feat:`/`fix:`/`refactor:`/`test:`), end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Pre-commit hook fails in worktrees: run `dart format` + `flutter analyze` yourself, then `git commit --no-verify`.
- Never commit `android/app/google-services.json` or `ios/Runner/GoogleService-Info.plist` (gitignored copies are present).
- Remove code that becomes unused; no compat shims.

## Review Focus

1. A user whose only sets have no tips → Tipps screen shows the empty state, not a blank page (Task 2 test).
2. A set list with exactly 1 set → no position line and no dots (Task 2 test).
3. Verlauf for a user who started this week (1 week, current) → headline „Deine ersten Wochen", columns render 1 column, no crash (Task 3 test).
4. A run of empty weeks at the very start and in the middle → each run collapses to one line with its own range (Task 4 test).
5. Muster calendar day number on the dark good fill stays readable (text colour from the look, ≥ 4.5:1) (Task 1 test asserts the text colour).

---

### Task 1: Day look without smileys (Muster + shared)

**Files:**
- Modify: `lib/config/app_theme.dart` (new colours), `lib/screens/patterns/widgets/day_class_look.dart`, `lib/screens/patterns/widgets/insight_calendar.dart`, `lib/screens/patterns/widgets/day_columns.dart`, `lib/screens/patterns/widgets/test_phase_dots.dart`, `lib/screens/progress/widgets/progress_weeks.dart` (cell only; Task 4 rewrites the rest)
- Test: existing tests under `test/screens/patterns/` (update), plus `test/screens/patterns/widgets/day_class_look_test.dart` (create)

**Interfaces:**
- Produces: `typedef DayClassLook = ({Color fill, Color onFill});` and `DayClassLook? dayClassLook(DayClass c)`; `AppTheme.dayGood = Color(0xFF3F8F3F)`, `AppTheme.dayMedium = Color(0xFFF2C94C)`, `AppTheme.dayHard = Color(0xFFE07A6B)`, `AppTheme.dayLoggedNoFeeling = Color(0xFFE8E4DF)`; onFill: good → `Colors.white`, medium/hard → `AppTheme.foreground`. `dayNoneBorder` stays. `NoGutFeelingDot` is deleted; a day with entries but no gut feeling is a `dayLoggedNoFeeling` fill. New `DayClassSwatch({required DayClass? dayClass, bool logged = false, double size})` widget in `day_class_look.dart`: a small rounded square in the class fill / logged fill / outline — used by legends and the „gute/schwere Tage" card headers.

- [ ] Step 1: Test `dayClassLook` values (fill + onFill per class, null for none) and that `DayClassLegend` renders no `Icon` with `sentiment_*`.
- [ ] Step 2: Run, see fail.
- [ ] Step 3: Implement: look = fill + onFill; calendar cell = fill with the day number in `onFill` (no icon; keep row heights equal); `DayClassLegend` uses `DayClassSwatch`; with `withNoGutFeeling` the legend entry is the logged swatch („ohne Bauchgefühl"); day columns header icon → `DayClassSwatch`; test-phase dot = fill colour, no icon; Verlauf `_DayCell` = fill / logged fill / outline, no icon.
- [ ] Step 4: `flutter test test/screens/patterns test/screens/progress` green (update expectations that looked for smiley icons).
- [ ] Step 5: Commit `feat(muster): gut/mittel/schwer as colour fills instead of smileys`.

### Task 2: Tipps — only sets with tips, week title, card with tip lines

**Files:**
- Modify: `lib/providers/recommendation_provider.dart`, `lib/screens/recommendations/recommendations_screen.dart`, `lib/screens/recommendations/widgets/recommendation_summary_card.dart`, `lib/screens/discover/widgets/discover_tips_card.dart`, `lib/models/recommendation.dart` (labels)
- Test: `test/screens/recommendations/recommendations_screen_test.dart`, `test/screens/discover/widgets/discover_tips_card_test.dart` (create or extend), model label tests

**Interfaces:**
- Produces: `final tipSetsProvider = Provider<AsyncValue<List<Recommendation>>>` — `recommendationProvider` with sets whose `recommendations` is empty removed (newest first, same order). `newestTipSetProvider` derives from it. `RecommendationItem.headline` getter: `'$ingredient → $alternative'` when `isSubstitute` and `alternative` non-empty, else `ingredient`. `RecommendationLabels.positionLabel(int index, int count)` static or extension → `'neueste von $count'` for the newest, else `'${index + 1} von $count'` (index 0 = oldest); `null` when count == 1.

- [ ] Step 1: Tests: (a) screen with [broadcast without tips (newest), set with 3 tips] opens on the set with tips, title „Woche N", no empty page reachable (next chevron disabled); (b) only tip-less sets → empty state; (c) 1 set → no subtitle, no dots; 3 sets → „neueste von 3" on open, „2 von 3" after one chevron back; dots shown for ≤ 8 sets, hidden above; (d) card shows „Alle 3 lesen", the focus tip under „TIPP DER WOCHE" and the others as lines, at most 3 lines; headline „Knoblauch → Knoblauch-Öl" for a substitute with alternative.
- [ ] Step 2: Run, see fail.
- [ ] Step 3: Implement. Screen's PageView, title, chevrons and `_maybeAnchor` read `tipSetsProvider`; marking seen keeps using the unfiltered newest id (`recommendationProvider`) as today. AppBar title: column of `weekLabel` (fallback „Tipps") + position line (`fontSizeCaption`, muted). Page dots row (active dot wider, `AppTheme.foreground`; others `AppTheme.border`) directly under the AppBar, hidden for 1 or > 8 sets. Summary card: drop the „Erstellt vor …" line, keep „Analysiert: …". Card: header row (Neu-pill when unseen, `weekLabel`, „Alle N lesen" + chevron), then for a letter the focus item in a white rounded box with label „TIPP DER WOCHE" (`StepFieldLabel` style is fine) + headline, then the remaining items (max 3 in total) as bullet lines; an older set without focus: all as bullet lines; no summary text.
- [ ] Step 4: Tests green (`flutter test test/screens/recommendations test/screens/discover test/models test/providers`).
- [ ] Step 5: Commit `fix(tipps): open the week the card shows, skip sets without tips; card lists the tips`.

### Task 3: Verlauf headline + summary (columns, totals, streak card)

**Files:**
- Modify: `lib/services/progress/progress_copy.dart`, `lib/models/progress.dart` (only if a getter helps), `lib/screens/progress/widgets/progress_summary.dart` (rewrite)
- Create: `lib/services/progress/progress_headline.dart`, `lib/screens/progress/widgets/progress_columns.dart`
- Test: `test/services/progress/progress_headline_test.dart`, `test/screens/progress/progress_screen_test.dart` (update)

**Interfaces:**
- Produces: `String progressHeadline(Progress p)` with the spec's rules (current week = last of `p.weeks`, excluded; recent = 2 weeks before it, before = the 2 before those; threshold 0.15; relaxed share ≥ 0.6; ≥ 3 rated per pair; < 7 rated in total → „Deine ersten Wochen"). Exact strings: „Deine ersten Wochen", „Mehr gute Tage als vorher", „Gerade holpert's – das wird wieder", „Dein Bauch ist eher entspannt", „Mal so, mal so – ich bleib dran". `ProgressColumns({required List<ProgressWeek> weeks, required int? selected, required ValueChanged<int> onSelect})` — oldest left; each column a stacked bar (good bottom, then medium, then hard; empty rest; 7 slots), tappable, `Semantics(label: '<weekLabel>: N gut, N mittel, N schwer', button: true)`, selected column has an `AppTheme.secondary` background; month labels under it (first column of each month gets its short month; last says „jetzt").
- `ProgressSummary` now: headline (`fontSizeHeadline`-ish, w800), subline `'${ProgressCopy.header-ish since} · an X von Y Tagen eingetragen'` (reuse `_since`/`loggedTotal`), `ProgressColumns`, totals row with `DayClassSwatch` dots („31 gut · 17 mittel · 8 schwer"), one card with streak (flame icon `Icons.local_fire_department`, `AppTheme` flame colour that exists or a new `AppTheme.streakFlame`) and Rekord. Delete `_ClassTile`, `_StreakTile`, `moreGoodDays`, `classTotal`, `longestSub` if unused, and `Progress.moreGoodDaysLastWeek` if unused.

- [ ] Step 1: Headline tests for each branch incl. a single current week and exactly-at-threshold values; screen test finds the headline, a column per week, totals, „Rekord".
- [ ] Step 2: Run, see fail.
- [ ] Step 3: Implement. Selection state lives in `ProgressScreen` (make it a `ConsumerStatefulWidget` or a small `StatefulWidget` wrapper around summary + weeks) so Task 4's raster can highlight it; default selected = current week.
- [ ] Step 4: Tests green.
- [ ] Step 5: Commit `feat(verlauf): trend headline, week columns and one streak card`.

### Task 4: Verlauf raster („Woche für Woche")

**Files:**
- Modify: `lib/screens/progress/widgets/progress_weeks.dart` (rewrite), `lib/screens/progress/progress_screen.dart`, `lib/services/progress/progress_copy.dart`, `lib/models/progress_rules.dart` (drop `weeksPerPage` if unused)
- Test: `test/screens/progress/progress_screen_test.dart`, `test/screens/progress/progress_weeks_test.dart` (create)

**Interfaces:**
- Consumes: Task 1 look/swatch, Task 3 `selected` index (index into `Progress.weeks`, oldest = 0).
- Produces: `ProgressWeeks({required weeks, required today, required int? selected})` — heading „Woche für Woche", weekday header, newest first: per week a label column (`ProgressCopy.weekLabel`, compact; highlighted with `AppTheme.secondary` + w700 when selected) and 7 cells; consecutive weeks with `activeDays == 0` collapse into one muted row `'${range}: nichts eingetragen'` (range from first Monday to last Sunday of the run, e.g. „31. Aug–6. Sep"); legend: logged swatch „eingetragen, ohne Bauchgefühl" + outline „nichts eingetragen". No „Weitere anzeigen". Per-week count text lines removed (`weekCounts`, `weekLogged` deleted if unused; keep `daySemantics`).

- [ ] Step 1: Tests: empty run at start and in the middle → two collapsed rows with correct ranges; selected week label highlighted; no „Weitere anzeigen"; day semantics unchanged.
- [ ] Step 2: Run, see fail.
- [ ] Step 3: Implement; wire into `ProgressScreen` order: summary (headline, columns, totals, streak) → gap → weeks → gap → `SymptomTrend` (unchanged) → footers.
- [ ] Step 4: `flutter test test/screens/progress test/services/progress` green; `flutter analyze` clean.
- [ ] Step 5: Commit `feat(verlauf): calm week raster, empty weeks collapsed`.
