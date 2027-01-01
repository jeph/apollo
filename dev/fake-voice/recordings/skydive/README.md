# Recordings of Skydive sessions

What Pilot's Skydive sends and gets, taken from 234 real sessions on an emulator in December 2026. Together these files contain every kind of message, command, field and order of events that occurred in any of them. `tests/calls/skydive_seen.json` lists those with their counts, and a test compares the two.

Each file is a list of entries, like the recordings of Live:

| Field | Meaning |
| --- | --- |
| `at` | Seconds since the client got OpenAI's answer to its offer |
| `kind` | `event` came from Skydive, `sent` came from the client, `problem` is the client's own reason for a failed command |
| `data` | The whole message |

## Files

The first three are whole sessions. The others are excerpts, so most of them start in the middle, with a later `batch_seq`.

| File | Shows |
| --- | --- |
| `session-clicks` | A session without tools, with batches that split a move from its click, and ink in one piece |
| `session-drag-and-tool` | Hold and drag in several batches, and a tool call that arrives while they still run |
| `session-tools` | Only tool calls. The first one comes before the user has said anything |
| `clicks-without-picture-time` | `input_video_capture_ntp_ms` is `0`. New commands arrive before earlier ones are answered |
| `double-click` | Two clicks in one batch after a move |
| `drag-in-steps-then-ink` | A drag with a pause and single moves, then ink without a colour |
| `drag-without-move` | `computer.drag` alone in its batch |
| `enter-key` | Text at once, then Enter |
| `hold-key-and-release` | Ctrl held over two batches, with `held_modifiers` |
| `ink-in-blue` | The rarest colour |
| `ink-in-many-pieces` | Ink with a size, and text that arrives in batches of pieces only |
| `key-fails` | A Tab that fails |
| `safety-check` | `computer.safety.started` and `finished`, and two clicks without a move |
| `scroll` | With and without a move |
| `sleep-in-a-drag` | `computer.sleep` and a move in one batch |
| `tab-and-type-in-pieces` | Two Tabs in one batch, Ctrl+A, and text that begins in the same batch |
| `text-fails-then-single-keys` | Typing a text fails, so Skydive presses each key by itself |
| `tool-element-is-gone` | A tool fails without naming a reason |
| `tool-has-no-such-action` | A tool fails with `not_found` |
| `tool-presses-key` | `quick_settings` |
| `tool-sets-value` | `mobile_perform_action` with a value |
| `tool-stopped-by-user` | A tool fails with `stopped` |
| `tools-type-and-go-back` | `mobile_type` without an element, and `back` |
| `type-at-once-then-escape` | Text and a key in one batch |
| `type-in-pieces-then-escape` | The same with text in pieces |
| `win-key-and-pull` | The Windows key, and a drag with its end in the same batch |

- The pieces of a text don't always add up to it. Only the `ready` command has all of it.
- Skydive confirms a failed command result with `input.accepted`, but not a succeeded one.

## What never occurred

This is about the saved sessions. One that was refused or broke off before its end left no file, so it says nothing about how Skydive fails.

- `computer.confirm`, `computer.confirm.cancel`, `computer.hangup`, `computer.stop`, and any command that clears the ink
- Ink other than `text1`, relative positions, and any button but the left one
- `error`, `session.closed`, a refused safety check, or an end that came from Skydive. The client hung up every time
- `skipped` results, and sessions with a platform other than `windows`

The client didn't record `telemetry.frame` messages, sound, or the offer and answer. Its `mobile_…` tools were an experiment. Pilot has other ones.

## What the fake assumes

Notes of earlier sessions add to the recordings:

- Skydive rejects an event with `invalid_event`, and wants no `computer.input.nack`.
- A confirmation is `{"type": "computer.confirm", "at": [550.0, 950.0], "ms": 5000.0, "action": "send message"}`. Skydive answers a `succeeded` result for it with `invalid_result`, and takes `skipped` if it has a `code`.
- It answers a second result for the same command with `invalid_result`, and a `skipped` one with `input.accepted`.

These details are a guess, so check them in the first sessions:

- It answers a missing `event_id`, an unknown type and a text above 8192 bytes with the same words, and with `client_event_id` `null` if there was none.
- It answers a result for an unknown command, and a second one for a tool call, with `invalid_result` too. The words for the tool call are made up.
- It takes an empty `output` of a tool.
- After `session.closed`, it closes the connection within a moment.
- The fake refuses a wrong platform, screen size or data channel with status 400, so that a test fails early. The real one answers 201 and sends `error` with `invalid_session` once the data channel is open.

## What was changed

- All ids are made up, but the same one stays the same within a file. Skydive's real ones look like `event_-` and 24 letters and digits, or `rtc_u`, a number and 32 hex digits. The client's are UUIDs.
- Capture times and the `timestamp` of results are shifted in each file. The distances between them are real, but how old a picture was when its command arrived is unknown.
- Names and titles are placeholders of the same length. What was on the screen is left out, except for elements that a tool call names.

To compare a folder of new recordings, run `uv run python -m tests.calls.skydive_survey <folder>` in `dev/fake-voice`.
