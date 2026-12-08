# Buddy chat — contract between app and core

Belongs to `2026-12-06-buddy-chat-design.md`. Both plans (core, app) build against this file; a change here is a change to both.

All paths are under `/functions/v1/buddy-chat`, with the user's bearer token. JSON keys are snake_case. Error bodies are core's usual `{"error": "<German text>", "code": "<code>"}`.

## Times

- `tracked_at` in every card payload is the entry's wall-clock time in the UTC slot, exactly as the entry tables store it and the app's entry models parse it (`2026-12-06T12:30:00+00:00` means 12:30 local).
- `remind_at` and every `created_at` are real instants (ISO 8601 with offset).

## Gates, in this order

| Status | code | When |
|---|---|---|
| 401 | (core's usual) | not signed in |
| 503 | `chat_disabled` | `app_config.buddy_chat_enabled` is not `'true'` |
| 403 | `no_consent` | no health consent for the current policy version |

`GET /state` answers 200 with `"enabled": false` instead of the 503, so the app can hide the entry points with one call.

Seeing and deleting one's own data needs a signed-in user only (the 401), not the switch and not the consent: `GET /memories`, `DELETE /memories/{id}`, `DELETE /memories`, `GET /reminders`, `DELETE /reminders/{id}`, `DELETE /messages/{id}`, `DELETE /messages`. Every other path has all three gates.

## `GET /state`

Query: `before` (message id, optional), `limit` (default 50, max 100), `reminder` (reminder id, optional: the user arrived from that reminder).

```json
{
  "enabled": true,
  "messages": [Message],
  "has_more": false,
  "chips": ["Tag erzählen", "Mir geht's nicht gut", "Kann ich das essen?", "Was fällt dir bei mir auf?"],
  "quota": Quota,
  "busy": false
}
```

`busy` is true while a turn of this user is still running on the server (the same condition that makes `POST /` answer 409 `busy`). An app that lost the stream of a turn polls `GET /state` while `busy` is true and then finds the finished turn in `messages`, or nothing if the turn failed.

`messages` are oldest first. Without `before`, core first creates today's opener when one is due (at most one per local day, plus one per `reminder`) and includes it. `chips` is non-empty whenever the newest message of the conversation is an opener, on every call (also with `before`), and empty otherwise.

## `POST /` (send a message)

Body: `{"text": string, "image": string | null}`. `text` is 0 to 4000 characters after trimming; `image` is a data URL (`data:image/jpeg;base64,…`), validated like `analyze-meal`'s. At least one of them is present.

Refusals before the stream, as JSON:

| Status | code | When |
|---|---|---|
| 400 | `invalid_request` | body is not as above, or `text` holds a character that cannot be stored (NUL, a lone surrogate) |
| 402 | `plus_required` | paywall on, no Plus, taster used up |
| 429 | `daily_limit` | the day's messages are used up |
| 409 | `busy` | a turn of this user is still running |

Otherwise `200` with `Content-Type: text/event-stream`. Each event is `event: <name>` and one `data:` line of JSON.

| Event | Data | Meaning |
|---|---|---|
| `start` | `{"user_message": Message}` | the turn began (the user message is stored only when the turn ends well) |
| `delta` | `{"text": "…"}` | next piece of the Buddy's reply |
| `mood` | `{"mood": Mood, "action": Action \| null}` | how the Buddy looks for this reply |
| `card` | `{"card": Card}` | a proposal to show under the reply |
| `memory` | `{"memory": Memory}` | the Buddy remembered a fact („Gemerkt: …“) |
| `memory_removed` | `{"id": uuid}` | the Buddy forgot a fact |
| `done` | `{"message": Message, "quota": Quota}` | the stored Buddy message, with all its cards |
| `error` | `{"code": "ai_unavailable" \| "ai_busy", "error": "…"}` | the turn failed; nothing was stored, no quota used. Also when the model's stream ends without its stop, and when a turn is cut by the reply's length limit or after 240 seconds before any reply text was sent (`ai_unavailable`) |

A turn that has already sent reply text and is then cut by the reply's length limit or after 240 seconds ends with `done`: the text sent so far, with the cards of the tool calls that had completed, is stored and counted. The stream ends after `done` or `error`. `done.message` is authoritative: its text and cards replace everything streamed for the reply (a refused reply ends with a fixed line and no cards, even if `card` events were sent before). Cards become actionable only with `done`. `memory` and `memory_removed` events stand on their own and are not taken back by `done`; after an `error` the facts of that turn are gone again. If the app disconnects, core finishes and stores the turn; the app finds it with `GET /state`.

While a turn runs, core sends an SSE comment line (`: ping`) at least every 15 seconds, so proxies keep the connection open and the app can tell a stalled connection from a thinking Buddy. The app treats 45 seconds without any bytes as a lost connection (same handling as a stream that ends without `done` or `error`).

## Objects

```text
Message  { id: uuid, role: "user" | "buddy" | "opener", text: string, mood: Mood | null,
           action: Action | null, had_image: bool, cards: [Card], created_at: instant }
Card     { id: uuid, message_id: uuid, group_id: uuid, kind: CardKind,
           state: "proposed" | "saved" | "dismissed" | "changed",
           payload: object, entry_id: uuid | null }
Memory   { id: uuid, fact: string, created_at: instant }
Reminder { id: uuid, remind_at: instant, text: string, state: "open" | "done" }
Quota    { plus: bool, taster_left: int | null, day_left: int }
Mood     one of the app's BuddyMood names: happy, nervous, sad, inLove, zen, energetic, empathetic
Action   one of: celebrate, wave, relief, hug, nodYes, think
```

`taster_left` is null when the paywall is off for the user or they have Plus.

### Card kinds and payloads

Cards of one proposal share a `group_id` (the app shows a group of several entry cards as one list with „Alle N eintragen“). One turn creates at most 15 cards. A meal's ingredients may come without flags when a turn names more than 20 foods the catalog does not know yet.

| kind | payload |
|---|---|
| `meal` | `{title, ingredients: [{name, fodmaps: [string]}], tracked_at, has_photo: bool}` |
| `drink` | `{drink_id: uuid, drink_name, amount_ml: int, tracked_at}` |
| `toilet` | `{stool_type: 1..5 (the app's consistency steps: 1 Sehr hart, 2 Hart, 3 Normal, 4 Weich, 5 Flüssig), notes: string \| null, tracked_at}` |
| `gut_feeling` | `{bloating, gas, cramps, fullness: 1..5 (required), stress, happiness, energy, focus, body_feel: 1..5 \| null, notes: string \| null, tracked_at}` (the app's sliders run 1 to 5; the database check up to 7 is a leftover. Every value says how strongly the person feels it, 1 = not at all, 5 = very much. The five mood fields mean what the app's tracker shows, not what their column names suggest: `stress` gestresst, `happiness` traurig, `energy` müde, `focus` unkonzentriert, `body_feel` unwohl; so `happiness: 5` is very sad) |
| `note` | `{text, tracked_at}` |
| `change` | `{entry_kind: "meal" \| "drink" \| "toilet" \| "gut_feeling" \| "note", entry_id: uuid, before: object, after: object}` |
| `delete` | `{entry_kind, entry_id: uuid, before: object}` |
| `reminder` | `{remind_at: instant, text}` |
| `relief` | `{exercise_id}` (one of `bauchatmung`, `box_atmung`, `muskelentspannung`, `bauchmassage`, `waerme`, `gedanken`) |

`before` and `after` have the payload shape of their `entry_kind`. `fodmaps` holds the German labels of the flagged groups (empty when none). `has_photo` is true when the meal comes from the photo of the same message; the app then attaches the photo it still holds.

## `POST /cards/{id}`

Body: `{"state": "saved" | "dismissed" | "changed", "entry_id": uuid | null}`. `saved`: the app stored the entry as proposed. `changed`: the user edited it in the tracker and saved. Both carry the entry's id (none for `reminder`). Answers `{"card": Card}`, and for a saved `reminder` also `"reminder": Reminder`. 404 `not_found` for a card that is not the user's; 409 `already_resolved` for a card that is no longer `proposed`. One exception: a `saved` or `changed` card may be set to `dismissed` (the user took the entry back with „Rückgängig“); core then clears its `entry_id`. A second: `saved` for a `reminder` card that is already `saved` answers 200 with the same card and the same reminder (the app retries when the first answer was lost); no second reminder is created. A `reminder` card whose `remind_at` has passed cannot be saved: 400 `invalid_request` (the app reports it as `dismissed`). With 20 open reminders a further one cannot be saved: 409 `reminder_limit`; the card stays `proposed`. No quota, no model call.

## Messages

- `DELETE /messages/{id}`: deletes one message with its cards. `{"ok": true}`.
- `DELETE /messages`: deletes the whole conversation (messages, cards, summary). Memory and reminders stay.
- Both deletes answer 409 `busy` while a turn of this user is running.
- `POST /messages/{id}/report`: body `{"comment": string | null, "app_version": string, "platform": "ios" | "android"}` (comment at most 2000 characters, no NUL). Only for a `buddy` or `opener` message. `{"ok": true}`. At most 20 reports per user and day; beyond that 429 `throttled`. Core keeps a copy of the reported reply, the user message before it and the comment for 24 months, also when the conversation is deleted.

## Memory

- `GET /memories` → `{"memories": [Memory]}` newest first.
- `DELETE /memories/{id}`, `DELETE /memories` → `{"ok": true}`.

## Reminders

- `GET /reminders` → `{"reminders": [Reminder]}`: the open ones with `remind_at` in the future, soonest first.
- `DELETE /reminders/{id}` → `{"ok": true}`; the reminder is deleted (a second call answers 404 `not_found`). Core also deletes a reminder 30 days after its `remind_at`.

## Notes (not part of the route)

`public.note_entries` is an entry table like the four others, written by the app through PostgREST: `id uuid` (client-generated), `user_id`, `text` (1 to 2000 characters, not blank), `tracked_at`, `created_at`. The app may select, insert, update and delete its own rows; an update may set `id`, `user_id`, `text` and `tracked_at` (the columns the app's upsert sends; row-level security keeps `user_id` the owner's).

## App config

`app_config.buddy_chat_enabled` (`'true'` / `'false'`), read by the app with the rest of `app_config`.
