# UX round — Overview

Spec: `docs/superpowers/specs/2026-11-29-ux-round-design.md`. Plans in this folder, prefix `2026-11-29-ux-`. All tracks ship as ONE release after the combined release (policy `2026-12-15`), together with the round's policy bump (P). Every recommended visual direction is approved for building (Severin, „bau die Empfehlungen"); no track waits for mockups.

## Tracks

| Track | Plan | Repos | Core migration | Size | Privacy |
|---|---|---|---|---|---|
| T1 Defects and safety | `ux-t1-defects.md` | core, app | 0030 drink archive, `registered_at`, `patterns_unlocked_at` | L | within `2026-12-15` |
| T5 Notifications | `ux-t5-notifications.md` | core, app | 0031 switches, quiet hours, new defaults, `push_queue` | L | within (bump adds a clarity sentence) |
| T7 Offline queue and drafts | `ux-t7-offline.md` | app | — | L | within (bump adds a clarity sentence) |
| T2 Faster logging | `ux-t2-logging.md` | app | — | L | within |
| T3 Finding to action | `ux-t3-findings.md` | core, app | 0032 `avoided_foods` | L | avoid list behind the bump |
| T4 First week and account | `ux-t4-first-week.md` | core, app | 0033 `drink_goal_ml` | L | age/sex in tips behind the bump |
| T6 Wochenrückblick + PDF | `ux-t6-recap.md` | app | — | M | within |
| T8 Quick actions + widget | `ux-t8-widget.md` | app (native) | — | M + M (iOS) | within |
| T9 Cycle | `ux-t9-cycle.md` | core, Connect, app | 0034 `cycle_periods`, consent, `share_cycle` | L | new Art. 9 category: bump + own consent + flag |
| P Policy bump | `ux-policy-bump.md` | core, app | — | S | the bump |

Migration numbers are planned; a lead renumbers to the next free one (and `down_revision`). Core stays additive: every server change works with the app of the combined release.

## Order and parallelism
1. **Wave 1:** T1 (core, then app). Alone: its copy sweep touches ~40 app files.
2. **Wave 2 (after T1 app merged):** T5 ∥ T7 (no shared files; both only listen to entries). T5-core needs the core checkout.
3. **Wave 3:** T2 (after T7: same save path) ∥ T3 (after T5: test start reminder) ∥ T4 (after T5: dietitian push switch, tips section leaves the notifications screen). Core parts of T3 and T4 run one after the other (single core checkout).
4. **Wave 4:** T6 (after T3, T4) ∥ T8 (after T2, T7).
5. **Wave 5:** T9 (after T2, T4, T6), then P (controller).

Hot files (the second to merge rebases; keep new UI in new files and hooks one line): `buddy_hero.dart` (T1, T3, T4, T5, T6), `dashboard_screen.dart` (T3, T4, T5, T6, T7), `log_sheet.dart` (T2, T9), `insight_card.dart` (T1, T3, T4), `entries_provider.dart` (T2, T7, T8), `drink_tracker_provider.dart` (T1, T2, T8), `settings_profile_screen.dart` (T3, T4, T9), `tolerance_test_screen.dart` (T1, T3, T5), `me_screen.dart` (T1, T4, T6), core `tips_context.py`/`recommendation_core.py` (T1, T3, T4), `portal.py`/`share_view.py`/`shares.py` (T5, T9), `delete_account.py` (T3, T5, T9).

**Privacy track (merges first) — foreseen conflicts:** app `weekly_tips_switch.dart` (T4 moves it; keep the privacy text), `health_consent_screen.dart`/`health_consent_content.dart` and `AppConstants.privacyPolicyVersion` (only P touches them; T1's copy sweep leaves them alone), `tolerance_test_screen_test.dart` (T1, T3); core `privacy.py` (`ACCEPTED_CONSENT_VERSIONS`; P), `tips_context.py`, `recommendation_core.py`, `shares.py`, `share_view.py`, `portal.py` (small, rebase), `privacyPolicy.ts` (P).

## Mockups (built in parallel from these directions; the bold one is approved and in the spec)
| # | Screen | Directions | Built |
|---|---|---|---|
| M1 | Home, first week + test day (T4, T3) | a) compact „Deine erste Woche" card with 7 dots, one next action, rest in „Mehr für heute (n)"; b) separate checklist card; c) guide only in the journey sheet. Test: a) own card with avoid-chips, „Was kann ich stattdessen essen?", 5+3 dots; b) a line in the Tagesrückblick; c) Buddy bubble | **a + a** |
| M2 | Meal tracker (T2) | a) „Zuletzt gegessen" rows with one-tap „Nochmal" on top, four entry tiles, time chips; b) a „Nochmal eintragen" sheet behind a button; c) photo cards | **a** |
| M3 | Bauchgefühl (T2) | a) one screen, big „Alles gut", sliders below, Stimmung/Notiz collapsed, „Speichern" pinned; b) tabs kept with save on tab 1; c) Log-sheet chips only | **a** |
| M4 | Ich (T4) | a) three groups „Mein Fortschritt", „Teilen", „App"; b) four groups incl. settings rows; c) tiles | **a** |
| M5 | Notification centre (T5) | a) one list, type + time + switch, quiet-hours row, footer line; b) sections with detail pages; c) presets Wenig/Normal/Viel | **a** |
| M6 | Wochenrückblick (T6) | a) one scroll, four short cards; b) story-style pages; c) Buddy letter text | **a** |
| M7 | Muster without Plus (T3) | a) one finding in full with next steps, further rows locked, calm Plus card, honest day 7; b) one finding + Plus card, no rows; c) names visible, numbers hidden | **a** |
| M8 | Cycle (T9) | a) opt-in card, „Periode" sheet (begonnen/geendet/läuft, optional strength), thin band above the wellbeing chart in Verlauf with one neutral line; b) toggle inside Bauchgefühl; c) own cycle calendar | **a** |
| M9 | Widget (T8) | a) small (Buddy + Trinken, Bauchgefühl, Klo) and medium (+ today's glasses, „Wie zuletzt"); b) medium only, four buttons; c) a single „+" | **a** (needs the iOS App Group: question 1) |
| M10 | PDF „Zusammenfassung zum Mitnehmen" (T6) | a) one row per day + tests; b) weekly blocks; c) charts | a (not asked; Susi reviews content) |

## Questions only Severin can answer
1. **iOS widget:** do the Apple steps in T8's „Needs from Severin" (App Group on the app's App ID, widget App ID, two App Store profiles, one new GitHub secret) for this release — or ship quick actions + the Android widget now and the iOS widget later?
2. **Release and the lawyer:** does the UX release wait for the lawyer's review of the bump text (spec §12)? Without it, T3's avoid list, T4's tips context and T9 must stay out of the release (T9 additionally stays dark behind `cycle_enabled` until sign-off either way).

Everything else is decided in the spec (Claude's calls R1–R18 with costs).

## Recommended NOT to build (or not to switch on) this round — Severin decides
1. **Cycle switched on in this release.** Build T9, ship it dark (`cycle_enabled` off) until the lawyer and Susi have signed off: special-category data with its own consent; a mistake here is the costliest of the round.
2. **iOS widget extension**, unless question 1 is answered „yes": it changes the Xcode project and signing, and nothing native can be run or seen on the build machine (CI compiles only).
3. **Asking height** (R17): no use exists; asking it contradicts the honest-helper-text rule. It stays editable in Profil.
4. **„Firmer finding" cue** (T3 Task 9) if Susi finds it alarming: an app noting „bei Zwiebel bin ich mir jetzt sicherer" can read as a verdict. Built calm, but easy to drop.
5. **Wochenrückblick push on by default:** planned OFF (R14); turning it on adds a weekly push to people who already get two or three a day.

## Sign-offs
**Susi:** test-result rule, FODMAP and badge texts, test-day chips and nudge, Trinkziel rule, age/sex use in tips, PDF content, cycle lines; later new symptoms/Bristol. **Lawyer:** the bump text, cycle consent/deletion/share opt-in, age band + sex to Anthropic, consent withdrawal copy, export completeness, offline storage sentence.

## Device checks
Each plan's last section lists them; nothing in this round can be seen on a device from the build machine. The riskiest to check first: T1 registration with a fresh Google/Apple account; T5 reminder delivery after a day without opening the app; T7 airplane-mode logging; T8 widgets on both platforms.
