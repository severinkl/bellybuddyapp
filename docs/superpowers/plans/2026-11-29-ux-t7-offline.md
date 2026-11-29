# UX round T7 — Offline drafts and save queue Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** No entry is lost to a bad connection or an expired session: saves fall back to an on-device outbox that sends itself later, a meal can be kept as a draft, and a server-side sign-out says so.

**Architecture:** App only. Every entry write goes through one `EntryWriter` that tries the server and, on a network failure, appends to a per-user `Outbox` persisted as JSON files in the app's documents directory (photos as files beside it). An `OutboxRunner` replays in order on reconnect (connectivity_plus), app start, sign-in and every 5 minutes; inserts are idempotent upserts by the client UUID the app already generates. The diary and Home merge pending items into their state.

**Tech Stack:** Flutter, Riverpod, connectivity_plus (new: reconnect events), path_provider (direct dependency; T4 also adds it — whichever lands second keeps one line), supabase_flutter.

**Spec:** `docs/superpowers/specs/2026-11-29-ux-round-design.md` §10c, §5 (offline and signed-out texts), R12.

## Repos and commands
- App only: branch `feat/ux-offline` from `origin/develop` after T1; worktree `~/projects/bellybuddy/.worktrees/ux-t7`. May run in parallel with T5. T2 builds on this branch's `EntryWriter`. Commands as in T1.

## Global Constraints
- German „du"; design-system rules; `ErrorCopy.offline` / `ErrorCopy.signedOut` (T1) are the only offline/sign-out texts.
- Entry ids are client UUIDs (already true for meals; make it true for all four kinds); inserts use `upsert(onConflict: 'id', ignoreDuplicates: true)`.
- The outbox is per user id; never sent under another user; no outbox content in logs or Sentry (only counts and kinds).
- `tracked_at` stored exactly as entered (wall clock in the UTC slot), also after replay.
- Meal drafts are never auto-analysed; only one meal draft at a time.
- Network failure = `SocketException`, `ClientException`, `TimeoutException`, `AuthRetryableFetchException`; a 4xx/5xx with a body is NOT queued (shown with `ErrorCopy.actionFailed`).
- A11y harness: Home with a pending entry and a draft; tap targets ≥ 48.
- Conventional commits, trailer per lead brief; PR to `develop`; stop at `gh pr create` after the routine.

## Review Focus
1. **Saved offline, then edited offline, then deleted offline, then back online.** The server never sees the entry (or sees insert+delete, ending with nothing); the diary shows nothing. Test in Task 2.
2. **Replay succeeds for the row but the photo upload fails.** The item stays queued with the photo; no row without its image URL is left behind (upload first, then upsert). Test in Task 2.
3. **User A has 2 pending items, signs out, user B signs in on the same phone.** B sees none of A's items; they send when A signs in again. Test in Task 3.
4. **The request times out after the server stored the row.** Replay upserts the same id: one row. Test in Task 2.
5. **Session expired while the app was in the background.** Sign-in screen shows „Du wurdest abgemeldet. Melde dich wieder an – deine Einträge sind sicher."; a deliberate „Abmelden" shows nothing. Test in Task 4.

---

### Task 1: Outbox store
**Files:** Create `lib/services/outbox/outbox.dart`, `lib/services/outbox/outbox_item.dart`; modify `pubspec.yaml` (`connectivity_plus`, `path_provider`). Test `test/services/outbox/outbox_test.dart` (temp dir).

**Interfaces — Produces:**
```dart
enum OutboxOp { upsert, update, delete }
class OutboxItem { final String id; /* entry id */ final EntryType type; final OutboxOp op; final Map<String, dynamic> row; final String? photoPath; final DateTime queuedAt; final int attempts; }
class Outbox {
  Outbox(Directory root, String userId);
  Future<List<OutboxItem>> items();                 // in queue order
  Future<void> add(OutboxItem item, {Uint8List? photo});  // coalesces: upsert+update → one upsert; upsert+delete → both removed; update+delete → delete
  Future<void> remove(String id);
  Future<void> bumpAttempts(String id);
  Future<int> dropOlderThan(Duration age);          // other users' dirs only, 30 days
}
```
- [ ] TDD (persistence across instances, order, coalescing rules, per-user dirs, photo file removed with its item); commit `feat(offline): outbox store`.

### Task 2: EntryWriter and runner
**Files:** Create `lib/services/outbox/entry_writer.dart`, `lib/services/outbox/outbox_runner.dart`, `lib/providers/outbox_provider.dart`; modify `lib/services/entry_crud_service.dart:13-24` (upsert ignore-duplicates), `lib/providers/entries_provider.dart` (add/update/delete via the writer; pending ids exposed), `lib/providers/meal_tracker_provider.dart:259-319` (photo goes to the writer), `lib/screens/trackers/entry_logger.dart` (success sub-line when queued: „Gespeichert auf deinem Handy. Ich schick's, sobald du wieder online bist."). Tests `test/services/outbox/entry_writer_test.dart`, `test/services/outbox/outbox_runner_test.dart`.

**Interfaces — Produces:**
```dart
enum WriteResult { sent, queued }
class EntryWriter { Future<WriteResult> upsert(EntryType t, Map<String, dynamic> row, {Uint8List? photo, String? photoExt}); Future<WriteResult> update(...); Future<WriteResult> delete(EntryType t, String id); }
class OutboxRunner { Future<void> flush(); } // single-flight; per item: upload photo → set image_url → upsert/update/delete; network failure stops the run; other errors bump attempts (after 5: keep, log, show in diary as „noch nicht gesendet")
final pendingEntryIdsProvider = Provider<Set<String>>(...);
```
After a successful flush: `_refreshSuggestions()` for replayed meals, invalidate diary days, re-plan notifications (T5's sync listens to entries).
- [ ] TDD incl. Review Focus 1, 2, 4; commit `feat(offline): queue entries when offline`.

### Task 3: Pending in Home and diary; per-user flush
**Files:** Modify `lib/screens/diary/widgets/diary_entry_card.dart` (cloud-off icon, semantics „noch nicht gesendet"), `lib/providers/diary_provider.dart`, `lib/providers/care_log_provider.dart` (pending entries count for meters and streak), `lib/app.dart:144-147` (flush on sign-in of the same user, on start, on connectivity regained, every 5 min while foreground). Tests diary + provider tests.
- [ ] TDD incl. Review Focus 3; commit `feat(offline): pending entries show everywhere`.

### Task 4: Meal draft and server sign-out
**Files:** Create `lib/services/outbox/meal_draft.dart`, `lib/screens/dashboard/widgets/draft_row.dart`; modify `lib/widgets/common/discard_guard.dart` (T1; optional third button), `lib/screens/trackers/meal/meal_tracker_screen.dart`, `lib/screens/dashboard/dashboard_screen.dart`, `lib/providers/auth_provider.dart` (`signedOutByServerProvider`: `AuthChangeEvent.signedOut` without a preceding user sign-out), `lib/screens/auth/auth_screen.dart`. Tests.

**Interfaces — Produces:** `MealDraftStore { Future<void> save(MealTrackerState s); Future<MealTrackerState?> load(); Future<void> clear(); }` (per user, one draft, photo file); discard dialog gets „Entwurf behalten" between the two existing buttons when the meal has a photo or ingredients; Home row „Entwurf: Mahlzeit von ${HH:mm} – fertig machen" → tracker restored from the draft; saving or discarding clears it. Offline save of a meal without ingredients offers only „Entwurf behalten".
- [ ] TDD incl. Review Focus 5; commit `feat(offline): meal drafts and a clear sign-out message`.

### Task 5: Gates and PR
- [ ] Gates, full suite, a11y additions; push, routine, `gh pr create --base develop`.

## Privacy
Entries waiting offline are the same data, stored temporarily on the user's device before they reach us. Within the purposes of `2026-12-15`; the round's bump adds the transparency sentence (spec §12, section 9). No new recipient.

## Size and device checks
Size **L** (4 tasks, M each). Device checks (cannot be simulated here): airplane mode → log all four kinds incl. a photo meal → online: everything arrives once with photos; kill the app while offline and reopen; long background → session expiry message; two accounts on one phone.
