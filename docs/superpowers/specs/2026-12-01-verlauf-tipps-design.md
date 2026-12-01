# Tipps-Fix + Verlauf-Redesign — design

Date: 2026-12-01 · Mockups: https://claude.ai/artifact/H1eLkxe6xXZ6o8torauwE3 (T1, T3; „★ Gewählt: Säulen + Raster" =
VerlaufNeu). Approved by Severin with go for build + release.

## Why

1. **Tipps:** Entdecken's card shows the newest set *with* tips („Woche 16 · 3 Tipps"), but tapping it opens the
   swipe screen anchored on the newest set of all — for Severin an old admin broadcast without tips (summary
   „https://orf.at/", title „Montag, 01.06", empty „Tipps" list). Card and screen name the week differently.
2. **Verlauf:** feels clunky: three smiley tiles, two bordered streak tiles, 12 week rows each with 7 outlined boxes and
   a text line, also for empty weeks.

## Decisions (Severin)

| Topic | Decision |
|---|---|
| Tipps screen | Swipe stays (T3). Only sets **with tips** are pages (a broadcast without tips is never a page; core already never announces those). AppBar: title „Woche 48" (ISO week, `weekLabel`), below it a small line „neueste von 4" on the newest page, else „2 von 4" (1 = oldest); page dots under the AppBar (hidden above 8 sets). Chevrons stay. |
| Tipps card on Entdecken | T1: header „Neu"-pill (unseen) + „Woche 48" + „Alle N lesen ›"; then the set's tips as lines instead of the summary: a letter's focus tip in a white box with the „TIPP DER WOCHE" label, the rest as bullet lines; at most 3 tips shown. Tip line = `ingredient → alternative` for a Tausch-Tipp with an alternative, else `ingredient`. |
| Verlauf layout | VerlaufNeu: trend headline → subline („Seit 7. September · an 58 von 86 Tagen eingetragen") → 12-week stacked columns (good bottom, medium, hard, rest empty; tap selects a week) → month labels → totals with colour dots („31 gut · 17 mittel · 8 schwer") → one card Streak (flame) + Rekord → „Woche für Woche" raster → „Beschwerden pro Woche" (unchanged chart). |
| Headline | Trend sentence from fixed rules (no AI), see below. |
| Raster | Weekday header; per week a short label left (+ highlighted when selected) and 7 colour cells; no per-week text line; consecutive weeks without any entry collapse into one muted line „31. Aug–6. Sep: nichts eingetragen" (range over the run). No „Weitere anzeigen" (max 12 rows are compact). Legend only for the two non-class marks (eingetragen ohne Bauchgefühl / nichts eingetragen). |
| Day look everywhere | No smileys: gut/mittel/schwer are solid colour fills that differ in lightness too (good dark green, medium light yellow, hard coral). Applies to Verlauf, Muster calendar + legend, gute/schwere Tage cards, Testphase dots. „Eingetragen ohne Bauchgefühl" = muted fill (no dot); „nichts" = outline. |

## Headline rules (builder may tune copy, not the logic's spirit)

Over `Progress.weeks`, the current week excluded. `recent` = the last 2 complete weeks, `before` = the 2 weeks before
those. Good share = good / rated.

- fewer than 7 rated days in the whole window → „Deine ersten Wochen"
- fewer than 4 complete weeks, or `recent` or `before` with < 3 rated days → no comparison: go to the share rules
  below using all complete weeks' good share
- share(recent) ≥ share(before) + 0.15 → „Mehr gute Tage als vorher"
- share(recent) ≤ share(before) − 0.15 → „Gerade holpert's – das wird wieder"
- else share(recent) ≥ 0.6 → „Dein Bauch ist eher entspannt"
- else → „Mal so, mal so – ich bleib dran"

## Constraints

German UI, AppTheme/AppConstants only (new colours: `dayGood`, `dayMedium`, `dayHard`, `dayLoggedNoFeeling`, text-on-
fill colours with ≥ 4.5:1 for the Muster calendar's day numbers). Semantics per day/column as today. Tests + analyze
clean. No core change.

## Approaches

- Tipps: A. one week + list of earlier weeks (T2) vs **B. keep swipe, fix + orientation (T3, chosen)**.
- Verlauf: V-A calm raster, V-B month calendar, V-C columns; **V-C columns + V-A raster (chosen)**.

## Left to the builder

Exact sizes, column tap affordance, copy polish (tone „frech-liebevoll" where the Buddy speaks; headline is neutral-warm),
test strategy. Remove code that becomes unused (smiley icons in `DayClassLook`, `ProgressSummary` tiles, pagination).
