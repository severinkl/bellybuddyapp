# UX round T5 — Notifications Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fewer, respectful notifications: new defaults (12:30, 18:30, evening 20:00 merged), no reminder after the entry exists, quiet hours, a master switch that pauses without losing choices, per-type switches incl. tests and dietitian tips, push to every device, and a new device or reinstall that never switches anything off server-side.

**Architecture:** Core: one additive migration (switch and quiet-hours columns, new defaults, `push_queue`), `send_push` reads `push_tokens` (plus the legacy `fcm_token`), checks master + type + quiet hours, and a worker job drains the queue. App: a pure planner turns profile + today's entries + the running test into one-shot local notifications for the next 7 days; a sync re-plans on every relevant change; the settings screen becomes the notification centre; the first-run dialog becomes a Buddy cue.

**Tech Stack:** flutter_local_notifications, timezone, firebase_messaging, Riverpod; FastAPI, APScheduler, SQLAlchemy, pytest.

**Spec:** `docs/superpowers/specs/2026-11-29-ux-round-design.md` §6, §10a, §2.3 (R5–R8).

## Repos and commands
| Repo | Branch | Base |
|---|---|---|
| core | `feat/ux-notifications` | `origin/develop` after T1-core; migration planned 0031 (next free) |
| app | `feat/ux-notifications` | `origin/develop` after T1 |
- Commands as in T1. May run in parallel with T7 (different files; both only listen to entries).

## Global Constraints
- German „du"; design-system rules; vocabulary test; `ErrorCopy`.
- A device without OS permission never writes a notification switch off on the server.
- Local times are wall-clock in the device zone (`tz.local`); entries' `tracked_at` compared as wall clock (no `toLocal()`).
- iOS keeps at most 64 pending notifications: the plan never exceeds 40.
- Server push = master AND type AND token; local = master AND type AND OS permission; both respect quiet hours.
- Core additive: the current app (old model) keeps working: the legacy `fcm_token` is still read, `push_enabled` keeps its meaning („Neue Tipps").
- Every changed screen in the a11y harness; tap targets ≥ 48.
- Conventional commits, trailer per lead brief, PRs to `develop`, stop at `gh pr create` after the routine.

## Review Focus
1. **A meal logged at 12:10 for 11:50; reminder at 12:30.** Today's 12:30 is cancelled; tomorrow's stays. Logged at 09:00 → 12:30 still fires (outside 3 h). Test in Task 2.
2. **A user deletes the only Bauchgefühl of today at 19:00.** The 20:00 notification comes back with the Bauchgefühl text. Test in Task 3.
3. **Quiet hours 22:00–07:00 and a dietitian tip sent at 23:15 Europe/Vienna for a user in Europe/Zurich.** Queued, sent at 07:00 local, dropped if still queued after 24 h. Test in Task C2.
4. **Reinstall: profile wants notifications, OS permission not determined.** No dialog, the Buddy's light ask once; „Nicht auf diesem Handy" changes no server column. Test in Task 4.
5. **Master off, then on.** Per-type switches unchanged; nothing scheduled while off; everything back after. Test in Task 3 and Task C1.

---

## Core

### Task C1: Migration — switches, defaults, queue
**Files:** Create `backend/migrations/versions/0031_notification_centre.py`; modify `backend/app/routes/delete_account.py`. Test `backend/tests/migrations/test_0031_notification_centre.py`.

**Interfaces — Produces:** on `profiles`: `notifications_enabled boolean not null default true`, `dietitian_tip_push boolean not null default true`, `test_reminders boolean not null default true`, `weekly_recap_reminder boolean not null default false`, `quiet_hours_enabled boolean not null default true`, `quiet_start text not null default '22:00'`, `quiet_end text not null default '07:00'` (both with the `^([01][0-9]|2[0-3]):[0-5][0-9]$` check), `notification_opt_in_at timestamptz null`; per-column INSERT/UPDATE grants. Defaults: `meal_reminder_times` → `'{12:30,18:30}'`, `daily_review_time` → `'20:00'`. Data: rows with `meal_reminder_times = '{11:55,18:00}'` → `'{12:30,18:30}'`; `daily_review_time = '19:30'` → `'20:00'`; `dietitian_tip_push = push_enabled` for existing rows. `push_queue(id uuid pk, user_id fk cascade, title text, body text, data jsonb, send_after timestamptz, created_at timestamptz default now())`, RLS on, no client policies.
- [ ] TDD (defaults on a new row; untouched defaults moved, changed values kept; grants; queue not readable by `authenticated`); commit `feat(db): notification centre settings and push queue`.

### Task C2: Push to all devices, by type, outside quiet hours
**Files:** Modify `backend/app/push.py`, `backend/app/jobs/weekly_tips.py:349-367`, `backend/app/routes/portal.py:558-566`, `backend/app/domain/recommendation_core.py` (admin), `backend/app/worker.py:72-90`; create `backend/app/jobs/push_queue.py`, `backend/app/domain/quiet_hours.py`. Tests `backend/tests/test_push.py`, `backend/tests/jobs/test_push_queue.py`, `backend/tests/domain/test_quiet_hours.py`.

**Interfaces — Produces:**
```python
class PushKind(StrEnum): TIPS = "tips"; DIETITIAN_TIP = "dietitian_tip"
async def send_push(user_id: uuid.UUID, kind: PushKind, title: str, body: str, data: dict[str, str] | None = None) -> PushResult
# reads notifications_enabled, push_enabled (TIPS) / dietitian_tip_push (DIETITIAN_TIP), timezone, quiet_*; tokens = push_tokens.device_token ∪ profiles.fcm_token (distinct)
# inside quiet hours → insert push_queue(send_after = next quiet_end in the user's zone) and return PushResult(queued=True)
def in_quiet_hours(now_local: time, start: time, end: time) -> bool   # handles start > end (over midnight)
def next_quiet_end(now: datetime, tz: ZoneInfo, end: time) -> datetime
async def run_push_queue() -> None   # every 5 min: send due rows (re-checking switches), delete sent, delete rows older than 24 h
```
An FCM `UNREGISTERED` answer deletes that `push_tokens` row (or clears `fcm_token`). Worker job `push-queue` `*/5 * * * *` with a Sentry cron check-in like the others.
- [ ] TDD incl. Review Focus 3 and 5; one device failing does not stop the others; commit `feat(push): every device, per type, quiet hours`.
- [ ] **Task C3:** gates and PR.

## App

### Task 1: Profile model and push tokens
**Files:** Modify `lib/models/user_profile.dart` (new fields), `lib/services/push_notification_service.dart:51-116` (upsert into `push_tokens` with platform; delete own token on sign-out), `lib/providers/notification_provider.dart:49-114` (remove `withNotifications`-to-false paths). Tests `test/models/user_profile_test.dart`, `test/services/push_notification_service_test.dart`.

**Interfaces — Produces:** `UserProfile.notificationsEnabled`, `dietitianTipPush`, `testReminders`, `weeklyRecapReminder`, `quietHoursEnabled`, `quietStart`, `quietEnd`, `notificationOptInAt`; `anyNotificationOn` = `notificationsEnabled && (remindersEnabled || dailySummaryEnabled || pushEnabled || dietitianTipPush || testReminders || weeklyRecapReminder)`. `postponeReminders` only marks the device-local prefs; `enableReminders` sets `notificationOptInAt` if null.
- [ ] TDD; commit `feat(notifications): per-type switches, tokens per device`.

### Task 2: The planner
**Files:** Create `lib/services/notifications/reminder_planner.dart`. Test `test/services/notifications/reminder_planner_test.dart`.

**Interfaces — Produces:**
```dart
enum PlannedKind { meal, evening, testStart, testReintro, testResult, weeklyRecap }
class PlannedNotification { final int id; final PlannedKind kind; final DateTime at; final String body; final String route; }
List<PlannedNotification> planNotifications({
  required UserProfile profile, required DateTime now, required List<MealEntry> todayMeals,
  required bool gutFeelingToday, required bool reviewDoneToday, ToleranceTestView? test,
  required bool recapOpenedThisWeek, String? buddyName, required Random random,
});
// ids: meal 1100 + day*10 + slot (slot < 4), evening 2100 + day, test 3001 reintro / 3002 result / 3003 start, recap 3200
// days 0..6; nothing in the past; nothing inside quiet hours (test 09:00 moves to quiet_end when inside); master off → []
```
Meal skip: today only, any meal with `trackedAt` in `[slot - 3h, slot]` (wall clock). Evening body (spec §6): today without Bauchgefühl → the Bauchgefühl text and route `/gut-feeling-tracker`; with Bauchgefühl and review open → „Dein Tagesrückblick ist da." `/dashboard`; both done → none; days ahead → „Wie war dein Tag? Ich bin gespannt." `/dashboard`. Test start text per spec §6 (group form via `StatsCopy.nameAfterMit`). Recap: Monday 09:00 when the switch is on and not opened.
- [ ] TDD incl. Review Focus 1–2 and „≤ 40 items with 4 meal times"; commit `feat(notifications): plan a week of one-shot reminders`.

### Task 3: Schedule and re-plan
**Files:** Modify `lib/services/local_notification_service.dart` (replace the repeating schedulers with `scheduleAll(List<PlannedNotification>)` that cancels the previous plan's ids and the legacy ids 1000–1099, 2000–2099, 3000), `lib/repositories/notification_repository.dart` (`NotificationScheduler.scheduleAll`), `lib/providers/notification_provider.dart` (`notificationSyncProvider` watches profile, entries of today, review state, active test, `todayProvider`, `appForegroundProvider`; debounced 500 ms via `CoalescedRunner`), `lib/providers/daily_review_reminder_provider.dart` (removed; merged), `lib/providers/tolerance_test_provider.dart:22-50` (uses the planner). Tests `test/providers/notification_sync_test.dart` with a fake scheduler.
- [ ] TDD (logging a meal re-plans and drops today's slot; deleting the Bauchgefühl restores the evening; master off cancels all; permission missing → nothing scheduled, no server write); commit `feat(notifications): re-plan on every change`.

### Task 4: Opt-in on a new device as a Buddy cue
**Files:** Modify `lib/screens/dashboard/dashboard_screen.dart:73-75,178-183` (no dialog), `lib/screens/dashboard/widgets/buddy_hero.dart` (`_Cue.deviceOptIn` in the reminders-ask slot), `lib/screens/dashboard/widgets/notification_opt_in_dialog.dart` (becomes the first-run sheet content of the cue), `lib/screens/buddy/buddy_onboarding_screen.dart:437-446`. Tests `test/screens/dashboard/widgets/buddy_hero_test.dart`.
First run (no `notificationOptInAt`): the existing opt-in content as the cue's sheet. Known user on a device without permission: „Auf diesem Handy sind Benachrichtigungen noch aus. Soll ich dich hier auch erinnern?" [Einschalten] [Nicht auf diesem Handy] (prefs `device_opt_in_declined`, per device, no server write).
- [ ] TDD incl. Review Focus 4; commit `feat(notifications): new devices ask gently`.

### Task 5: The notification centre
**Files:** Rewrite `lib/screens/settings/widgets/settings_notifications_screen.dart`; reuse `reminder_time_picker.dart`; create `lib/screens/settings/widgets/quiet_hours_sheet.dart`; modify `lib/screens/patterns/tolerance_test_screen.dart` (permission line). Tests `test/screens/settings/settings_notifications_screen_test.dart`.
Layout and strings per spec §10a; a picked time inside quiet hours → „Das liegt in deinen Ruhezeiten (22:00–07:00)." and not saved; master off greys rows but keeps their values; „Tipps von deiner Berater:in" shown only when the user has (had) a connection or a dietitian tip.
- [ ] TDD; commit `feat(settings): one list for all notifications`.

### Task 6: Gates and PR
- [ ] Gates, full suite, a11y (centre, quiet-hours sheet, device ask). Push, routine, `gh pr create --base develop` (names core PR, „deploy core first").

## Privacy
Within `2026-12-15`: switches, quiet hours and the opt-in marker are „Benachrichtigungs-Einstellungen"; per-device tokens are „Geräte- und Push-Daten". The queue briefly stores a push's generic title/body; the round's bump adds the sentence (spec §12) for clarity — no gate needed.

## Size and device checks
Size **L** (3 core + 6 app tasks). Device checks (the planner is unit-tested, delivery is not): reminders arrive at 12:30/18:30/20:00 on iOS and Android after a day without opening the app; a logged meal suppresses today's reminder; quiet hours hold a dietitian push until 07:00; two devices both receive a tip push; reinstall shows the gentle ask, not the dialog; Android 13+ permission flows.
