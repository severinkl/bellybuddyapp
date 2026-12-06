# Buddy Chat (app) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The app half of the Buddy chat: a chat screen with the animated Buddy, proposal cards that save through the normal entry path, notes as a fifth entry kind, memory page, dictation, photo, reminders, and the two entry points.

**Architecture:** A `BuddyChatService` talks to core's `buddy-chat` route (JSON plus a server-sent event stream); a Riverpod `AsyncNotifier` holds the conversation. Cards are plain data from core; saving a card builds the entry model and writes it through `entriesProvider` with the same post-save effects the trackers have, pulled out of the `EntryLogger` screen mixin into a provider-level helper. Notes are added to the existing entry machinery (model, table map, outbox, Verlauf).

**Tech Stack:** Flutter, Riverpod (`AsyncNotifier`), GoRouter, Freezed/json_serializable, `supabase_flutter` (functions client), `flutter_local_notifications`, new: `speech_to_text`.

**Spec:** `docs/superpowers/specs/2026-12-06-buddy-chat-design.md` and the wire contract `docs/superpowers/specs/2026-12-06-buddy-chat-contract.md`. Read both, and the mockup `.superpowers/brainstorm/41725-1796593893/content/buddy-chat-flow.html`, before any task.

**Repo:** `~/projects/bellybuddy`, branch `feat/buddy-chat` from `origin/develop`. Read `CLAUDE.md` first.

## Global Constraints

- Every task ends green on: `flutter test <the task's tests>`, `flutter analyze` (zero issues, infos included), `dart format --set-exit-if-changed lib test`. Run `dart run build_runner build --delete-conflicting-outputs` after any Freezed/json model change. The last task runs the whole suite.
- Conventional commits (`feat:`, `fix:`, `refactor:`, `test:`), one commit per task at least.
- All user-facing strings are German. The mascot is „Belly Buddy“ (never translated).
- No hardcoded colours, font sizes, paddings or radii in widget files: use `AppTheme` and `AppConstants`; add a constant there first when one is missing.
- No emoji or smileys in the chat UI.
- State: Riverpod `AsyncNotifier`; services in `lib/services/` wrap backend calls; logging through `AppLogger`, never `print`. Never log chat text, note text or memory facts.
- `tracked_at` is the wall clock in the UTC slot: never `toLocal()` it; use the app's existing wall-clock helpers the entry models use.
- Policy version literal: `2027-01-15` (same placeholder as core).
- Every interactive element has a semantics label (the repo has accessibility tests under `test/accessibility`; follow them).
- The existing trackers, the Eintragen sheet and the Verlauf keep working exactly as before for the four existing kinds; their tests stay green.
- No call to the real backend or AI from tests; fake the service.

## Review Focus

1. **A card tapped twice, or tapped while offline.** Expected: one entry; offline the entry waits in the outbox and the card shows „Gespeichert, wird übertragen“; the card result is reported once the app is online. Pinned in Task 8.
2. **The stream breaks mid-reply (network loss, app to background).** Expected: the partial reply is replaced by the stored state from `GET /state` on return; no duplicate message; the typed text is not lost when the turn failed. Pinned in Task 6.
3. **A proposed time that is in the future by the time the user taps „Eintragen“, or a card for an entry that was deleted meanwhile (change/delete cards).** Expected: the same refusal the trackers show, the card stays tappable; a change card for a missing entry shows „Diesen Eintrag gibt es nicht mehr“ and is dismissed. Pinned in Tasks 8 and 9.
4. **Dictation or photo permission denied.** Expected: a short German hint with a way to the settings, the chat keeps working with text. Pinned in Tasks 10 and 11.
5. **Sign-out and sign-in as another user.** Expected: no message, memory, reminder or scheduled notification of the first user is visible or fires for the second. Pinned in Tasks 6 and 13.

---

### Task 1: Switch, policy version, config

**Files:**
- Modify: `lib/models/app_config.dart`, `lib/repositories/app_config_repository.dart`, `lib/config/constants.dart`, `lib/screens/health_consent/health_consent_screen.dart`
- Create: `lib/providers/buddy_chat_enabled_provider.dart`
- Test: `test/repositories/app_config_repository_test.dart` (or where the config parsing is tested), `test/providers/buddy_chat_enabled_provider_test.dart`, the health-consent screen test

**Interfaces:**
- Produces: `AppConfig.buddyChatEnabled` (from `buddy_chat_enabled == 'true'`, default false); `final buddyChatEnabledProvider = Provider<bool>` (true when the config says so and a user is signed in); `AppConstants.privacyPolicyVersion = '2027-01-15'`; a `policyNews` entry for that version: „Neu: Du kannst mit dem Belly Buddy schreiben. Dafür gehen deine Nachrichten, deine Einträge, deine Notizen und was der Buddy sich über dich merkt an unseren KI-Dienst (Anthropic, USA). Wenn du diktierst, wandelt die Spracherkennung von Apple oder Google deine Sprache in Text um.“ (mark `// DRAFT: Susi`).

- [ ] **Step 1: Failing tests:** config parsing of the key (true, false, missing); the provider's three cases; the consent screen shows the new entry for a user whose stored version is `2027-01-01`.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): switch and policy version for the Buddy chat`.

### Task 2: Note entry, data layer

**Files:**
- Create: `lib/models/note_entry.dart`
- Modify: `lib/models/diary_entry.dart`, `lib/config/entry_tables.dart`, `lib/services/entry_crud_service.dart`, `lib/services/entry_query_service.dart`, `lib/providers/entries_provider.dart`, `lib/services/outbox/` (`entry_writer.dart`, `outbox.dart`, `outbox_runner.dart`, `pending_merge.dart` as far as they switch on the type), `lib/utils/diary_helpers.dart`, every other `switch` on `DiaryEntryType` the analyzer reports
- Test: `test/models/note_entry_test.dart`, the existing provider/outbox/query tests extended

**Interfaces:**
- Produces: `NoteEntry` (Freezed: `id`, `userId`, `text`, `trackedAt`, `createdAt`; JSON keys `id`, `user_id`, `text`, `tracked_at`, `created_at`); `DiaryEntryType.note`; `NoteDiaryData(NoteEntry note)`; table map `'note': 'note_entries'`; `EntriesState.notes`; on `EntriesNotifier`: `Future<WriteResult> addNote(NoteEntry)`, `updateNote(NoteEntry)`, `deleteNote(String id)`, and `deleteByType('note', id)` / `hideForDelete` working for notes; `EntryQueryResult.notes`.
- A note is not a `CareNeed`, feeds no care meter and no streak: `EntryKind` (the Buddy's log kinds) is not extended.

- [ ] **Step 1: Failing tests:** JSON round trip (wall-clock `tracked_at` preserved); add/update/delete through the notifier with a fake writer (sent and queued); a queued note merges into the shown day; the day query returns notes sorted with the other kinds; an outbox item of type note survives serialisation.
- [ ] **Step 2: Run, fail.** **Step 3: Implement** (run build_runner). **Step 4: Pass**, whole `test/providers`, `test/services` green.
- [ ] **Step 5: Commit** `feat(notes): note entries in the data layer`.

### Task 3: Notes in the Verlauf, the note tracker, the Eintragen sheet

**Files:**
- Create: `lib/screens/trackers/note/note_tracker_screen.dart`, `lib/screens/diary/widgets/detail_sheets/note_detail_sheet.dart`
- Modify: `lib/screens/diary/widgets/diary_entry_card.dart`, `lib/screens/diary/widgets/diary_detail_sheets.dart`, `lib/widgets/log_sheet/log_sheet.dart`, `lib/router/route_names.dart`, `lib/router/app_router.dart`, `lib/config/app_theme.dart` / `constants.dart` (a colour and icon for notes), `lib/services/shares/…` share preview lines if they enumerate kinds (notes are not shared: no line)
- Test: `test/screens/trackers/note_tracker_screen_test.dart`, `test/screens/diary/…` extended, `test/widgets/log_sheet_test.dart` extended

**Interfaces:**
- Consumes: Task 2.
- Produces: `RouteNames.noteTracker = 'note-tracker'`, `RoutePaths.noteTracker = '/note-tracker'`; `NoteTrackerScreen({DateTime? at, NoteEntry? edit, String? prefillText})`; the Verlauf shows a note card (title „Notiz“, the text as subtitle, up to two lines) and opens a detail sheet with „Bearbeiten“ and „Löschen“ (delete with the Verlauf's undo); the Eintragen sheet shows „Notiz“ as a fifth, full-width row under the 2×2 grid.

Tracker: a multi-line text field (max 2000 characters, counter from 1800), the time picker the other trackers use, „Speichern“ disabled while the text is blank. Saving calls `addNote` / `updateNote` and closes with the snackbar „Notiz gespeichert“ and „Rückgängig“ (no success page, no Buddy event).

- [ ] **Step 1: Failing widget tests:** blank text keeps save disabled; saving calls the notifier with the trimmed text and the chosen time; a future time is refused like in the other trackers; edit pre-fills and updates; the Verlauf renders a note between other entries by time; detail sheet edit and delete; the sheet's „Notiz“ row opens the tracker with the sheet's day.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass**, accessibility tests green.
- [ ] **Step 5: Commit** `feat(notes): note tracker, Verlauf card and Eintragen row`.

### Task 4: Post-save effects without a tracker screen

**Files:**
- Create: `lib/providers/entry_log_effects.dart`
- Modify: `lib/screens/trackers/entry_logger.dart` (delegate to the new helper; behaviour unchanged)
- Test: `test/providers/entry_log_effects_test.dart`, the existing `EntryLogger` / tracker tests stay green

**Interfaces:**
- Consumes: `captureLogMoment`, `buddyEventsProvider`, `streakCelebrationProvider`, `buddyClockProvider`, `futureTimeError`.
- Produces:

```dart
class LoggedEntry {
  const LoggedEntry({required this.event, required this.celebration, required this.result});
  final BuddyLogEvent event;
  final StreakCelebration? celebration;
  final WriteResult result;
}

class EntryLogEffects {
  EntryLogEffects(this.ref);
  /// Null when [trackedAt] is fine, else the German refusal the trackers show.
  String? refusal(DateTime trackedAt);
  /// Runs [save]; on success tells the Buddy and offers the streak celebration. Throws what [save] throws.
  Future<LoggedEntry> log({required EntryKind kind, required DateTime trackedAt,
      LogSentiment sentiment = LogSentiment.good, GutFeelingRatingLevel? gutFeeling,
      required Future<WriteResult> Function() save});
  /// Takes a logged entry back: withdraws its Buddy event, revokes its celebration, runs [delete].
  Future<void> undo(LoggedEntry entry, {required Future<void> Function() delete});
}
final entryLogEffectsProvider = Provider<EntryLogEffects>((ref) => EntryLogEffects(ref));
```

`EntryLogger.logEntry` and `offerUndo` keep their signatures and snackbars and call these.

- [ ] **Step 1: Failing tests:** `log` emits one `BuddyLogEvent` with the kind and times; the day's first entry offers a celebration, a second does not; a throwing save emits nothing; `undo` withdraws the event, revokes the celebration and calls delete; `refusal` for a time 10 minutes ahead.
- [ ] **Step 2: Run, fail.** **Step 3: Implement and delegate.** **Step 4: Pass**, all tracker tests green.
- [ ] **Step 5: Commit** `refactor(entries): post-save effects usable without a tracker screen`.

### Task 5: Chat models, event parser, service

**Files:**
- Create: `lib/models/chat/chat_message.dart`, `chat_card.dart`, `chat_quota.dart`, `buddy_memory.dart`, `chat_reminder.dart`, `chat_event.dart`; `lib/services/chat/sse_parser.dart`; `lib/services/buddy_chat_service.dart`
- Test: `test/models/chat/…`, `test/services/chat/sse_parser_test.dart`, `test/services/buddy_chat_service_test.dart`

**Interfaces:**
- Produces: Freezed models for the contract's `Message`, `Card`, `Memory`, `Reminder`, `Quota` (`ChatMessage`, `ChatCard`, `BuddyMemory`, `ChatReminder`, `ChatQuota`); enums `ChatRole { user, buddy, opener }`, `ChatCardKind { meal, drink, toilet, gutFeeling, note, change, delete, reminder, relief }`, `ChatCardState { proposed, saved, dismissed, changed }` (unknown values parse to a safe fallback and the card is skipped, never a crash); `ChatCard.payload` stays `Map<String, dynamic>` with typed readers per kind (`MealProposal`, `DrinkProposal`, `ToiletProposal`, `GutFeelingProposal`, `NoteProposal`, `ChangeProposal`, `DeleteProposal`, `ReminderProposal`, `ReliefLink`), each with `static X? tryParse(Map)`.
- `sealed class ChatEvent`: `ChatStarted(ChatMessage userMessage)`, `ChatDelta(String text)`, `ChatMood(BuddyMood mood, BuddyAction? action)`, `ChatCardShown(ChatCard card)`, `ChatMemoryAdded(BuddyMemory)`, `ChatMemoryRemoved(String id)`, `ChatDone(ChatMessage message, ChatQuota quota)`, `ChatFailed(String code, String message)`.
- `Stream<({String event, String data})> parseSse(Stream<List<int>> bytes)` (handles chunks split anywhere, multi-byte UTF-8 across chunks, `\r\n`, comment lines, an unfinished last event is dropped).
- `class ChatException implements Exception { final int status; final String code; final String message; }`
- `class BuddyChatService`: `Future<ChatStateDto> state({String? before, int limit = 50, String? reminderId})`; `Stream<ChatEvent> send({required String text, Uint8List? image, String? imageMime})` (refusals throw `ChatException` before the first event); `Future<({ChatCard card, ChatReminder? reminder})> resolveCard(String id, ChatCardState state, {String? entryId})`; `deleteMessage(id)`, `deleteConversation()`, `reportMessage(id, {String? comment})`, `memories()`, `deleteMemory(id)`, `deleteAllMemories()`, `reminders()`, `cancelReminder(id)`. `ChatStateDto { enabled, messages, hasMore, chips, quota }`. Provider `buddyChatServiceProvider`.

The service uses the Supabase functions client (the repo's `EdgeFunctionService` pattern for auth; for the stream, the client returns the byte stream for `text/event-stream`: see `functions_client`'s `invoke`). Error bodies map through `function_exception_utils.dart`.

- [ ] **Step 1: Failing tests:** model parsing from the contract's JSON examples (write one fixture per object under `test/fixtures/chat/`); unknown card kind skipped; `parseSse` with events split at every byte offset of a sample stream, with an umlaut split across chunks; `send` maps each event name to its `ChatEvent`, an unknown event name is ignored, a 402 throws `ChatException(code: 'plus_required')`.
- [ ] **Step 2: Run, fail.** **Step 3: Implement** (build_runner). **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): models, event stream parser and service`.

### Task 6: Chat provider

**Files:**
- Create: `lib/providers/buddy_chat_provider.dart`
- Test: `test/providers/buddy_chat_provider_test.dart`

**Interfaces:**
- Consumes: Task 5, `currentUserIdProvider`, connectivity provider the outbox uses.
- Produces:

```dart
class BuddyChatState {
  final List<ChatMessage> messages;   // oldest first
  final bool hasMore;
  final List<String> chips;
  final ChatQuota quota;
  final bool sending;                 // a turn is running
  final String streamingText;         // the reply so far
  final List<ChatCard> streamingCards;
  final BuddyMood mood; final BuddyAction? action;
  final String? failure;              // German line to show above the input
  final String? unsentText;           // restored into the input after a failed turn
  final List<BuddyMemory> justRemembered;
}
class BuddyChatNotifier extends AsyncNotifier<BuddyChatState> {
  Future<void> open({String? reminderId});      // GET /state
  Future<void> loadOlder();
  Future<void> send(String text, {Uint8List? image, String? imageMime});
  Future<void> refresh();                        // GET /state, replaces messages
  void replaceCard(ChatCard card);
  Future<void> deleteMessage(String id);
  Future<void> deleteConversation();
  Future<void> undoMemory(String id);
}
final buddyChatProvider = AsyncNotifierProvider<BuddyChatNotifier, BuddyChatState>(…);
```

`build` watches `currentUserIdProvider`, so a user change resets everything. `send` appends the user message optimistically on `ChatStarted`, accumulates deltas, and on `ChatDone` replaces the streaming parts with the stored message. On `ChatFailed`, on a `ChatException`, or when the stream ends without `done`: remove the optimistic message, set `failure` and `unsentText`; when the stream broke without an `error` event, call `refresh()` first (the turn may have completed on the server) and only restore the text when the user message is not in the refreshed list. `sending` blocks a second `send`. The quota from `done` replaces the state's. `plus_required` and `daily_limit` set the quota to zero left and no `failure`.

- [ ] **Step 1: Failing tests** with a fake service: open loads messages and chips; a full turn ends with two more messages and empty streaming fields; cards arriving mid-stream show in `streamingCards` and end up on the message; failed turn restores the text; broken stream whose turn completed server-side → no duplicate, no restored text; second `send` while sending is ignored; user change clears the state; `undoMemory` deletes and removes from `justRemembered`; `loadOlder` prepends.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): chat state`.

### Task 7: Chat screen

**Files:**
- Create: `lib/screens/buddy_chat/buddy_chat_screen.dart`, `lib/screens/buddy_chat/widgets/chat_bubble.dart`, `chat_chips.dart`, `chat_input_bar.dart`, `chat_header.dart`
- Modify: `lib/router/route_names.dart`, `lib/router/app_router.dart`, `lib/config/app_theme.dart` / `constants.dart` as needed
- Test: `test/screens/buddy_chat/buddy_chat_screen_test.dart`

**Interfaces:**
- Consumes: Task 6, `AnimatedBuddy`, `BuddyController`, `buddyChatEnabledProvider`.
- Produces: `RouteNames.buddyChat = 'buddy-chat'`, `RoutePaths.buddyChat = '/buddy-chat'` (query `reminder`, `text`, `mic`); `BuddyChatScreen({String? reminderId, String? initialText, bool startDictation = false})`; `ChatInputBar({required onSend, onMic, onPhoto, enabled, initialText})` with slots the later tasks fill (mic and photo buttons are added in Tasks 10 and 11; this task ships text only). The router redirects `/buddy-chat` to the dashboard when the switch is off.

Layout as in the mockup: header with back button, small animated Buddy and „Belly Buddy“, a menu (filled in Task 12); list newest at the bottom, auto-scrolls on new content unless the user scrolled up; user bubbles right in the primary colour, Buddy bubbles left on the card colour; the opener at the top of an empty chat shows the large Buddy above it; chips under the newest opener, tapping one sends its text; while `sending` the header Buddy plays `think` and the reply bubble grows with the stream; `mood`/`action` from the state drive the `BuddyController`; `failure` shows as a quiet line above the input with „Nochmal“; offline (the connectivity provider) disables the input with „Du bist gerade offline. Sobald du wieder Netz hast, bin ich da.“; a memory line „Gemerkt: {fact}“ with „Rückgängig“ under the reply for each `justRemembered`. Pull at the top loads older messages.

- [ ] **Step 1: Failing widget tests** (fake notifier state): opener with chips; chip tap sends; streaming text renders; failure line and retry; offline disables input; memory line with undo; mood change reaches the controller; disabled switch redirects.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass**, accessibility tests green; golden tests only if the repo already uses them for screens.
- [ ] **Step 5: Commit** `feat(chat): chat screen`.

### Task 8: Entry cards and saving

**Files:**
- Create: `lib/screens/buddy_chat/widgets/cards/entry_card.dart`, `entry_group_card.dart`, `card_frame.dart`; `lib/providers/chat_card_actions.dart`
- Modify: the four trackers plus the note tracker so they can open pre-filled from a proposal and report the saved entry back (`lib/screens/trackers/*`, their providers), `lib/router/app_router.dart` (route `extra`)
- Test: `test/providers/chat_card_actions_test.dart`, `test/screens/buddy_chat/cards/entry_card_test.dart`

**Interfaces:**
- Consumes: Tasks 2, 4, 5, 6; `entriesProvider`; the drink catalogue provider for `drinkName`.
- Produces:

```dart
class ChatCardActions {
  /// Builds the entry from the card and saves it like a tracker would. Returns the German refusal, or null.
  Future<String?> save(ChatCard card, {Uint8List? photo, String? photoExt});
  Future<List<String?>> saveAll(List<ChatCard> cards);
  Future<void> dismiss(ChatCard card);
  /// After the tracker saved an edited proposal.
  Future<void> markChanged(ChatCard card, String entryId);
  Future<void> undo(ChatCard card);     // within the session, for a card saved here
}
final chatCardActionsProvider = Provider<ChatCardActions>(…);
```

`save`: `entryLogEffects.refusal(trackedAt)` first; build `MealEntry` / `DrinkEntry` / `ToiletEntry` / `GutFeelingEntry` / `NoteEntry` with a new client UUID; write through `entriesProvider.add*` inside `entryLogEffects.log` (notes: plain `addNote`, no effects); meals also call `refreshIngredientSuggestionsAfterMeal` after a `sent` write; then `resolveCard(saved, entryId)` and `replaceCard`. If reporting the result fails (offline), keep it in a small persisted queue (`SharedPreferences`, keyed by user) and flush on the next `open()`; the card shows saved meanwhile. A card is locked while its save runs (second tap ignored). The header Buddy plays `eat` for a meal, `drink` for a drink, `celebrate` when a group is saved.

Tracker pre-fill: each tracker accepts an optional proposal (`extra`) that fills its form; when it saves, it pops with the new entry's id; the card action then calls `markChanged`.

Card look (mockup): kind label, time („heute 12:30“, „gestern 19:00“, else the date), content (meal: title and ingredients, flagged ones marked with the app's FODMAP style; gut feeling: the symptoms above 1 in words; drink: name and amount; toilet: the stool type's name; note: the text), buttons „Ändern“ and „Eintragen“; saved shows „Eingetragen“ with „Rückgängig“ for this session, queued shows „Gespeichert, wird übertragen“; dismissed collapses to one muted line. A group (2+ entry cards with one `group_id`) is one card with a ticked list, „Alle N eintragen“ (saves the ticked ones in time order) and „Einzeln prüfen“ (expands to single cards).

- [ ] **Step 1: Failing tests:** each kind builds the right entry model from the contract fixture (field by field, `trackedAt` equal to the payload's wall clock); save calls the notifier once, reports `saved` with the entry id, replaces the card; double tap saves once; a time now in the future returns the tracker's refusal and leaves the card proposed; offline write (`queued`) shows the queued text and the result is reported on the next open; failed result report is queued and flushed; `saveAll` saves in time order and skips unticked; „Ändern“ opens the tracker pre-filled and a save there marks the card changed; undo deletes the entry and withdraws the Buddy event; dismiss reports `dismissed`.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass**, tracker tests green.
- [ ] **Step 5: Commit** `feat(chat): entry cards that save through the entry path`.

### Task 9: Change, delete, relief cards

**Files:**
- Create: `lib/screens/buddy_chat/widgets/cards/change_card.dart`, `relief_card.dart`
- Modify: `lib/providers/chat_card_actions.dart`
- Test: `test/providers/chat_card_actions_change_test.dart`, `test/screens/buddy_chat/cards/change_card_test.dart`

**Interfaces:**
- Consumes: Task 8; `entriesProvider.update*`, `delete*`; `reliefEnabledProvider`, `RoutePaths.reliefExerciseFor`, `reliefExerciseById`.
- Produces: `ChatCardActions.applyChange(ChatCard)`, `applyDelete(ChatCard)`.

Change card: only the fields that differ, as „vorher → nachher“ rows, button „Übernehmen“. Delete card: the entry's summary and „Löschen“ (destructive style). Both load the current entry first: gone → the card shows „Diesen Eintrag gibt es nicht mehr.“ and is reported `dismissed`. Apply writes through `update*` / `delete*` (outbox as usual) and reports `saved`. Relief card: the exercise's title and duration from the app's relief content, „Starten“ opens `/relief/:id`; hidden when relief is off or the id is unknown.

- [ ] **Step 1: Failing tests:** change applies exactly the `after` fields; delete removes; missing entry → dismissed with the line; unchanged fields are not shown; relief card opens the route, is absent when the switch is off.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): change, delete and relief cards`.

### Task 10: Photo

**Files:**
- Modify: `lib/screens/buddy_chat/widgets/chat_input_bar.dart`, `lib/providers/buddy_chat_provider.dart`, `lib/screens/buddy_chat/widgets/chat_bubble.dart`, `lib/providers/chat_card_actions.dart`
- Test: `test/screens/buddy_chat/chat_photo_test.dart`

**Interfaces:**
- Consumes: `photoPickerProvider` (`PhotoPicker.pick(ImageSource, {maxWidth})`).
- Produces: a photo button in the input bar opening the sheet „Foto aufnehmen“ / „Aus Galerie wählen“; the picked image shows as a removable thumbnail above the input and is sent with the next message (text optional); the provider keeps the bytes of the last sent photo in memory (`lastPhoto`) so a `meal` card with `has_photo` of that turn passes them to `ChatCardActions.save` (uploaded with the meal, as the meal tracker does); a user message with `had_image` shows the thumbnail while the bytes are in memory, else a small „Foto“ tag.

- [ ] **Step 1: Failing tests:** picking shows the thumbnail, remove clears it; send passes bytes and mime; a meal card with `has_photo` saves with the photo, one without does not; permission denied (the picker's error) shows „Ich darf gerade nicht auf deine Kamera zugreifen. Du kannst das in den Einstellungen ändern.“ and the chat still sends text; after `refresh` without bytes the tag shows.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): photo in the chat`.

### Task 11: Dictation

**Files:**
- Modify: `pubspec.yaml` (`speech_to_text`), `ios/Runner/Info.plist` (`NSSpeechRecognitionUsageDescription`: „Damit du dem Belly Buddy diktieren kannst.“, `NSMicrophoneUsageDescription`: „Damit du dem Belly Buddy diktieren kannst.“), `android/app/src/main/AndroidManifest.xml` (`RECORD_AUDIO`, the speech recognition `queries` entry the package needs), `lib/screens/buddy_chat/widgets/chat_input_bar.dart`
- Create: `lib/services/dictation_service.dart`, `lib/providers/dictation_provider.dart`
- Test: `test/providers/dictation_provider_test.dart`, `test/screens/buddy_chat/chat_dictation_test.dart`

**Interfaces:**
- Produces: `abstract class DictationService { Future<bool> available(); Stream<String> listen({String localeId}); Future<void> stop(); }` with the `speech_to_text` implementation behind it; `dictationProvider` (`NotifierProvider<DictationNotifier, DictationState>` with `idle`, `listening`, `unavailable`, `denied`); the mic button toggles listening; while listening the transcript replaces the text typed since listening began (text typed before stays in front), the button pulses, and the Buddy looks at the user; stop on the second tap, on send, on leaving the screen and after the recogniser's own timeout. Locale: the device's German locale if it has one, else `de_DE`. Nothing is sent automatically.

- [ ] **Step 1: Failing tests** (fake `DictationService`): tap starts, partial results fill the field after existing text, second tap stops; denied shows „Ich darf dein Mikrofon gerade nicht benutzen. Du kannst das in den Einstellungen ändern.“ with a button to the app settings; unavailable hides the mic button; leaving the screen stops listening.
- [ ] **Step 2: Run, fail.** **Step 3: Implement** (read the package's README for the current API; pin the version `flutter pub add` resolves). **Step 4: Pass**; `flutter build apk --debug` and `flutter build ios --no-codesign --debug` (or `--simulator`) still build.
- [ ] **Step 5: Commit** `feat(chat): dictation`.

### Task 12: Memory page, deleting, reporting

**Files:**
- Create: `lib/screens/buddy_chat/buddy_memory_screen.dart`, `lib/providers/buddy_memory_provider.dart`, `lib/screens/buddy_chat/widgets/report_sheet.dart`
- Modify: `lib/screens/buddy_chat/widgets/chat_header.dart` (menu), `chat_bubble.dart` (long press), `lib/screens/me/me_screen.dart` (entry „Was Buddy über mich weiß“, only when the chat is enabled), router
- Test: `test/screens/buddy_chat/buddy_memory_screen_test.dart`, `test/screens/buddy_chat/chat_menu_test.dart`

**Interfaces:**
- Produces: `RoutePaths.buddyMemory = '/buddy-chat/memory'`; `buddyMemoryProvider` (`AsyncNotifier<List<BuddyMemory>>` with `delete(id)`, `deleteAll()`); header menu: „Was Buddy über mich weiß“, „Erinnerungen“ (Task 13 fills the target), „Gespräch löschen“ (confirm dialog: „Das ganze Gespräch löschen? Was der Buddy sich gemerkt hat, bleibt.“); long press on a message: „Löschen“ (own and Buddy messages), „Antwort melden“ (Buddy and opener only) opening a sheet with an optional comment field (max 2000) and „Senden“, then the line „Danke, das schauen wir uns an.“

Memory page: intro line „Das merke ich mir, damit ich dich besser verstehe. Du kannst alles löschen.“, the facts newest first each with a delete button, „Alles löschen“ with confirmation, an empty state „Noch nichts. Erzähl mir ruhig von dir.“

- [ ] **Step 1: Failing tests:** list, delete one, delete all with confirmation, empty state; menu entries; delete message removes it from the list; conversation delete empties the chat and shows a fresh opener on the next open; report sends the comment and shows the thank-you; report absent on user messages.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): memory page, deleting and reporting`.

### Task 13: Reminders

**Files:**
- Create: `lib/screens/buddy_chat/widgets/cards/reminder_card.dart`, `lib/providers/chat_reminders_provider.dart`, `lib/screens/buddy_chat/chat_reminders_screen.dart`
- Modify: `lib/services/local_notification_service.dart`, `lib/services/notifications/reminder_planner.dart` (only the id-range guard), `lib/repositories/notification_repository.dart`, `lib/providers/chat_card_actions.dart`, `lib/app.dart` (re-schedule after sign-in), router
- Test: `test/services/local_notification_chat_reminders_test.dart`, `test/providers/chat_reminders_provider_test.dart`, `test/screens/buddy_chat/cards/reminder_card_test.dart`

**Interfaces:**
- Produces: on `LocalNotificationService`: `Future<void> scheduleChatReminders(List<ChatReminder> reminders)` (ids 4000 to 4019, assigned by order; cancels 4000..4019 first; channel „Erinnerungen vom Buddy“; title „Belly Buddy“, body the reminder text; payload route `/buddy-chat?reminder=<id>`; skips reminders in the past) and the guarantee that `scheduleAll` never cancels ids 4000..4019; `chatRemindersProvider` (`AsyncNotifier<List<ChatReminder>>`: `load()`, `cancel(id)`, each followed by `scheduleChatReminders`); `ChatCardActions.saveReminder(ChatCard)`: asks for notification permission the way the app's notification opt-in does, reports `saved`, adds the returned reminder and re-schedules; permission denied → the card stays proposed with „Dafür brauche ich die Erlaubnis für Mitteilungen.“ and a button to the settings; `RoutePaths.buddyReminders = '/buddy-chat/reminders'` listing open reminders with a cancel button each.
- After sign-in and on app start with a signed-in user and the chat enabled: load and re-schedule. Sign-out's `cancelAll()` already clears them.

Reminder card: „Erinnerung“, the time („heute 15:00“, „morgen 08:00“, else date and time) and text, buttons „Nicht nötig“ / „Erinnern“.

- [ ] **Step 1: Failing tests:** scheduling uses the id range, the channel and the payload; `scheduleAll` with a new plan leaves 4000..4019 pending; past reminders are skipped; saving a card schedules; denied permission keeps the card; cancel removes the notification; a tap's route opens the chat with `reminderId` and the provider's `open(reminderId:)` is called; a second user after sign-out has no pending chat notification.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): reminders from the Buddy`.

### Task 14: Entry points

**Files:**
- Create: `lib/screens/dashboard/widgets/buddy_talk_pill.dart`
- Modify: `lib/screens/dashboard/dashboard_screen.dart` (or `buddy_hero.dart`, wherever the area under the Buddy is laid out), `lib/widgets/log_sheet/log_sheet.dart`
- Test: `test/screens/dashboard/buddy_talk_pill_test.dart`, `test/widgets/log_sheet_test.dart` extended

**Interfaces:**
- Consumes: `buddyChatEnabledProvider`, `RoutePaths.buddyChat`.
- Produces: `BuddyTalkPill`: a field-like pill „Erzähl mir was …“ with a microphone button directly under the Buddy on Home; tapping the pill opens the chat, tapping the mic opens it with `mic=1` (dictation starts). In the Eintragen sheet, a first row „Buddy erzählen“ with the sub-line „Einfach sagen, was war“ and the small Buddy; tapping closes the sheet and opens the chat. Both are absent when the switch is off; both stay for users without Plus.

- [ ] **Step 1: Failing tests:** pill present/absent by the switch; pill tap and mic tap push the right routes; the sheet's row order is „Buddy erzählen“, the 2×2 grid, „Notiz“; the row is absent with the switch off and the sheet then looks as before plus „Notiz“.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass**, dashboard and sheet tests green.
- [ ] **Step 5: Commit** `feat(chat): entry points on Home and in the Eintragen sheet`.

### Task 15: Taster and Plus

**Files:**
- Modify: `lib/screens/buddy_chat/buddy_chat_screen.dart`, `chat_input_bar.dart`, `lib/services/plus/plus_copy.dart`
- Create: `lib/screens/buddy_chat/widgets/chat_plus_card.dart`
- Test: `test/screens/buddy_chat/chat_quota_test.dart`

**Interfaces:**
- Consumes: `ChatQuota`, `context.openPlus()`, `PlusLockedCard`.
- Produces: with `tasterLeft` between 1 and 5 a quiet line under the input „Noch {n} Nachrichten zum Ausprobieren“ („Noch 1 Nachricht …“ for one); at 0 the input is replaced by a card: „Mit Belly Buddy Plus kannst du jeden Tag mit mir schreiben.“ and the button „Plus ansehen“ (opens the paywall; on return the state refreshes); with `dayLeft == 0` the input is replaced by „Für heute haben wir genug geplaudert. Morgen bin ich wieder für dich da.“; a benefit line in `plus_copy.dart`: „Mit dem Belly Buddy schreiben“.

- [ ] **Step 1: Failing tests:** each quota state renders its line or card; singular wording; the button opens Plus; a 402 during send switches to the card without a failure line; older messages and cards stay usable when the quota is used up.
- [ ] **Step 2: Run, fail.** **Step 3: Implement.** **Step 4: Pass.**
- [ ] **Step 5: Commit** `feat(chat): taster quota and Plus`.

### Task 16: Whole-app check

**Files:**
- Modify: `docs/store/` notes if present (new permissions and data flow for the store privacy labels), `CLAUDE.md` only if a new convention was introduced

- [ ] **Step 1:** `dart run build_runner build --delete-conflicting-outputs`, `dart format --set-exit-if-changed lib test`, `flutter analyze`, `flutter test` (all green).
- [ ] **Step 2:** Build both platforms in debug (`flutter build apk --debug`; `flutter build ios --simulator --debug`).
- [ ] **Step 3:** Run the app against a local core stack with the switch on and a faked model if the core plan's Task 18 left one, else against the fake service in a widget-level integration test under `test/integration_helpers`: open the chat from Home, send a message, save a proposed card, see the entry in the Verlauf, delete the conversation. Screenshot the chat for the PR.
- [ ] **Step 4:** Write down in `docs/store/` (or the PR description when the folder holds no such notes) what changes for the stores: microphone and speech recognition permissions, chat content and health data sent to an AI service, in-app reporting of AI replies.
- [ ] **Step 5: Commit** `docs: store notes for the Buddy chat`.
