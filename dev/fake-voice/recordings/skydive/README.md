# Recordings of Skydive sessions

What Pilot's Skydive sends and gets, taken from 234 real sessions on an emulator in December 2026 and 58 in January 2027: six with a drawn Mac, 15 with Pilot in Apollo's Android app on an emulator, and 37 with a drawn table to scroll. Together these files contain every kind of message, command, field and order of events that occurred in any of them. `tests/calls/skydive_seen.json` lists those with their counts, and a test compares the two.

Each file is a list of entries, like the recordings of Live:

| Field | Meaning |
| --- | --- |
| `at` | Seconds since the client got OpenAI's answer to its offer, or since `session.created` in the files of Apollo |
| `kind` | `event` came from Skydive, `sent` came from the client, `problem` is the client's own reason for a failed command |
| `data` | The whole message |

## Files

The first three, those of a Mac, of Apollo and `windows-scroll-each-way` are whole sessions. The others are excerpts, so most of them start in the middle, with a later `batch_seq`.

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
| `mac-drag-scroll-and-clear-ink` | A Mac's session with drags, long presses, scrolling in each direction, and `computer.annotations.clear` |
| `mac-hangup` | Skydive hangs up by itself, and the connection stays open until the client sends `session.close` |
| `mac-keys` | A Mac's shortcuts with Command, Option, Control and `fn`, Spotlight, and accents and emoji as text |
| `mac-mouse` | Small buttons, right and middle clicks, double and triple clicks, and clicks with a key held |
| `mac-results-that-fail` | What Skydive does after `stale_input`, `stale_context`, `user_took_over`, `not_allowed` and `secure_input` |
| `mac-scroll-each-way` | Columns and rows hidden on each side of a table that shows them whatever the sign. In this session, a negative `dx` means right |
| `mac-scroll-the-other-way` | The same table asked for in other words. Here, a positive `dx` means right, and the table follows that |
| `mac-scroll-told-the-direction` | The instructions say which way `dx` goes, and the first guess is right |
| `mac-scroll-turns-round` | The table moves the wrong way, and Skydive corrects it at once |
| `mac-think-hard-and-erase` | Reasoning effort `high`, a background, an eraser, and a selection that is cut |
| `apollo-ask-hermes` | `ask_hermes`, whose answer arrives later as typed text, and Skydive writes it on the screen |
| `apollo-confirm` | "Send this message." makes Skydive ask with `computer.confirm`. The tap happens, and nobody tells Skydive |
| `apollo-confirm-cancelled` | The same, but the user cancels and then asks again |
| `apollo-drag` | A drag without an effect, tried again with a pause after `computer.drag` |
| `apollo-draw-and-erase` | Ink that Skydive improves by itself with an eraser and a selection, which Apollo can't draw |
| `apollo-scroll-the-wrong-way` | Apollo's Android app scrolls sideways against Skydive's `dx`. Skydive notices and then uses the opposite sign |
| `apollo-stopped` | Skydive sends all of a long order at once, and the user stops Pilot after the first tap |
| `apollo-tools` | `read_screen`, `open_link` and `open_app` |
| `apollo-touched` | The user touches the screen in the middle of an order. The first `move` gets no result |
| `apollo-turned` | The screen turns, and Apollo says so as typed text |
| `windows-scroll-each-way` | Hidden columns and rows on each side of a table, one request for each |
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

- A negative `dy` shows what is further down, on every platform.
- On `windows`, also from Android, Skydive starts with a positive `dx` to show what is further right (12 of 12 sessions). On `macos` it guesses: a positive one in 6 of 15 sessions, a negative one in 9.
- After that it keeps the sign that worked. When the picture moved the wrong way on a Mac, its next scroll had the opposite sign (7 of 7).
- Told in its instructions that a positive `dx` shows what is further right, it got that right at once on a Mac in 10 of 10 sessions.
- Skydive doesn't wait for results. If they take a few seconds, it may send the same click or text again.
- The first pictures of Apollo still show its sheet, and Skydive keeps asking the user to close it, once 50 seconds after the start. The later pictures were right.

## What never occurred

This is about the saved sessions. The next section names what other sessions showed.

- `computer.confirm.cancel`, `computer.stop`, and relative positions
- `error`, a refused safety check, or an end that came from Skydive. The client ended every session, the ones of a Mac with `session.close`

The client didn't record `telemetry.frame` messages, sound, or the offer and answer. Its `mobile_…` tools were an experiment. Pilot has other ones.

## What the fake assumes

Notes of earlier sessions add to the recordings:

- Skydive rejects an event with `invalid_event`, and wants no `computer.input.nack`.
- Skydive answers a `succeeded` result for a `computer.confirm` with `invalid_result`, and takes `skipped` if it has a `code`.
- It answers a different second result for the same command with `invalid_result`, and a `skipped` one with `input.accepted`.

More of the sessions of January 2027 with a drawn Mac showed this:

- Skydive gives each platform its own keys. An offer can add `f1` to `f12`, and on a Mac the hotkeys `mission_control`, `show_desktop`, `space_left`, `space_right` and `screenshot`. Skydive leaves out unknown ones without a word, and a shorter list takes nothing away.
- It answers a missing `event_id`, an unknown type, an empty text and one above 8192 bytes with the same words. `client_event_id` is absent if there was none.
- It answers a result for an unknown command with `unknown_command`, and a second one for a tool call with `unknown_call`. It ignores the same result for a command sent again.
- It takes an empty `output` of a tool.
- It answers `session.close` with `session.closed` and then closes the data channel at once.
- It closes the data channel without a word if the pictures are too large. 2720 x 1536, 1536 x 2720 and 2560 x 1600 worked, while 2752 x 1548, 2880 x 1800 and 2160 x 2560 did not. The fake puts the limit at 16,384 blocks of 16 x 16 pixels, which fits all of them.

These details are a guess:

- It offers no hotkeys on `windows`.
- The fake refuses a wrong platform, screen size or data channel with status 400, so that a test fails early. The real one answers 201 and sends `error` with `invalid_value` instead of `session.created` once the data channel is open (seen with `linux`).

## What was changed

- All ids are made up, but the same one stays the same within a file. Skydive's real ones look like `event_-` and 24 letters and digits, or `rtc_u`, a number and 32 hex digits. The client's are UUIDs.
- Capture times and the `timestamp` of results are shifted in each file. The distances between them are real, but how old a picture was when its command arrived is unknown.
- Names and titles are placeholders of the same length. What was on the screen is left out, except for elements that a tool call names.

To compare a folder of new recordings, run `uv run python -m tests.calls.skydive_survey <folder>` in `dev/fake-voice`.
