# Apollo: design choices

A personal chat app for a self-hosted Hermes agent. This file records the decisions made so far and what is still open.

## Requirements

1. A ChatGPT-like chat interface for talking to Hermes.
2. Works through a relay: no Tailscale, no port forwarding, no tunnel to set up.
3. iOS and Android.
4. Not an agentic harness. A plain assistant app: ask questions, get answers.
5. A gateway, not a remote control: Hermes can message the user unprompted (cron output, reminders, `send_message`).
6. As simple as possible.

## Components

```
App  <-- TLS 1.3, end to end -->  Hermes plugin
 |                                    |
 +----------->  Relay  <--------------+
                  |
                  +--> FCM / APNs (wake pushes)
```

### 1. Mobile app (Flutter, iOS and Android)

- Chat-only UI. No agent roster, cron console or file tree.
- Thinking and tool calls show as one collapsed activity line that expands on demand.
- Keeps a local cache of history and an outbox for unsent messages.
- Pairs with the gateway by scanning a QR code.

### 2. Relay (Rust, single binary, no database)

- Passes TLS traffic between the app and the gateway without terminating it.
- Sends a wake push through FCM when the gateway asks for one.
- Stateless: stores no messages, no push tokens, no accounts.
- Open: it serves any gateway and any app for now.

### 3. Hermes platform plugin (Python, in-process)

- Runs inside Hermes as a gateway platform plugin, so there is no separate gateway binary.
- Registers as a real gateway platform so cron `deliver:` and `send_message` can target it.
- Terminates TLS, serves history out of Hermes's session store, and holds the device push token.
- Maps app conversations to Hermes sessions.

## Decisions

### Hermes is the source of truth

- Conversations, messages, tool calls and titles live in Hermes's own session store. The plugin reads them from there and keeps no copy. The app only caches; the relay stores nothing.
- The app fetches only what it is missing; see Syncing below. The same mechanism restores history after a reinstall or on a new device.
- The plugin keeps a small store of its own only for what Hermes does not hold:
  - pairing: its certificate, the device token and the push token;
  - Inbox cards, with their read and replied state;
  - what the phone has acknowledged, to decide when a push is needed.
- Accepted: if the Hermes machine is off when the app opens, messages it produced earlier cannot be fetched until it is back.
- Read from the Hermes plugin guide (fetched 2026-12-11) and the source at commit `5c4ff01`, not run:
  - Plugins have a documented storage interface: `open_persistence_reader`, then `store.sessions.list_gateway_sessions(platform=...)` and `store.messages.read_transcript(session_id)`.
  - A stored row has an ID, a role, content, a timestamp, tool calls and reasoning. A read can start after a given ID or page back from the newest row.

### Syncing

Each stored message has an ID from Hermes that only goes up. Sync uses these IDs, not timestamps: two messages can share a timestamp, and clocks can change.

1. On connect, the plugin sends one line per conversation: its ID, its title and the ID of its latest message. No messages.
2. The app compares each line with its cache. Where the latest ID matches, nothing is fetched.
3. For a conversation that moved on, the app asks for everything after the last ID it holds. It does this in the background right after connecting, so opening the conversation is instant.
4. For a conversation not on the phone, the app fetches the newest page when it is opened, and older pages on scrolling up.
5. While connected, new messages arrive live and go straight into the cache.

Changes to older messages. Asking for "everything after" misses a change to a message the app already holds, so two more things cover it:

- While connected, the plugin sends the changed message again under its ID, and the app replaces its copy.
- When a conversation is opened, the app sends a fingerprint of the page it has cached, made from the message IDs and their content. The plugin computes the same fingerprint from Hermes's store. On a match it answers "nothing changed"; otherwise it sends that page fresh. Older pages are checked the same way when scrolled to.

What can change an older message:

- Hermes compacts a long conversation, replacing old messages with a summary.
- A message is undone or retried, which removes the end of a conversation. Hermes keeps the removed messages in its store, marked as removed.
- A conversation is deleted. This arrives as an event, or shows as missing from the list on connect.
- Not checked: whether Hermes ever rewrites a stored message's text in place. The fingerprint covers it either way.

Read from the Hermes source at commit `5c4ff01`, not run: row IDs are the store's ordering key, and a message's first ID survives compaction (`TranscriptCursor`).

### Messages from the app

- The app keeps unsent messages in a local outbox and retries when the gateway is reachable.
- While the gateway is unreachable the app shows Hermes as offline.

### Notifications

What notifies:

| Trigger | Text |
|---|---|
| Hermes finished answering in a conversation | "New reply" |
| Hermes needs an answer or an approval | "Waiting for your answer" |
| Something arrives in the Inbox | "New in your Inbox" |
| A task failed | "Something went wrong" |

Steps and streaming text never notify.

Where it shows:

- **App open on that conversation:** the message or panel just appears. No notification.
- **App open somewhere else:** a banner at the top, and an unread mark in the list. The banner names the conversation and shows the start of the reply, or that Hermes is waiting. It can show content because the app already holds the message. Tapping it opens the conversation. Mockup sheet 09.
- **App closed or in the background:** a system notification.

How it is routed:

1. On launch the app gets a device token from FCM and sends it to the plugin over the encrypted channel. It re-sends when the token rotates.
2. The plugin sends the event over the connection, if there is one.
3. The app acknowledges it only while the app is on screen.
4. With no acknowledgement within a few seconds, or with no connection at all, the plugin asks the relay to push to that token.
5. The relay calls FCM, which delivers to Android directly and to iOS through APNs.
6. The user taps the notification, the app reconnects and fetches what it is missing.

Choices inside that flow:

- **Content-less notification.** The text is one of the fixed texts above; the real message is fetched from Hermes when the app opens.
- **Visible notification, not a silent push.** iOS throttles silent pushes and drops them for force-quit apps.
- **Ack timeout, not relay presence.** A backgrounded iOS app's socket can look connected when it is not.
- **FCM for both platforms.** One integration in the relay and one package (`firebase_messaging`) in the app.
- **The gateway holds the push token**, so the relay stays stateless.

Constraint: the relay needs a Firebase service account, and Firebase needs an APNs key from the Apple Developer account that signs the app.

What a push carries:

- The conversation's ID and which fixed text to show, so a tap opens the right conversation. The relay and Google or Apple see a random ID and the kind of notification, never a title or a message.
- The same ID lets a newer notification for a conversation replace the older one.

When a question or approval times out before the user answers:

- The plugin sends a second push under the same ID, which replaces the notification with "The question timed out" or "The approval timed out".
- This is done only if it proves simple. Otherwise the first notification stays, and the conversation shows that it timed out.
- FCM replaces a notification that has the same `tag` on Android and the same `apns-collapse-id` on iOS. From memory of the FCM and APNs documentation, not tried.

Read from the Hermes source at commit `5c4ff01`, not run: the plugin is told when a task finishes through `on_processing_complete`, and when Hermes needs the user through `send_clarify` and `send_exec_approval`.

### Security

**Trust model.** We write and run the relay ourselves and trust it. Traffic is still encrypted end to end, so the relay never sees message content.

**Protocol.** TLS 1.3 end to end between the app and the plugin. No custom cryptography, and no third-party TLS library.

| Job | Library |
|---|---|
| TLS in the app | Dart's built-in TLS (`dart:io`) |
| TLS in the plugin | Python's built-in `ssl` module |
| Creating the plugin's certificate | `cryptography`, which Hermes already installs |
| Drawing the pairing QR code | `qrcode`, which Hermes already installs |
| Relay | None; it never decrypts |

- TLS provides confidentiality, integrity, replay protection and forward secrecy.
- Prior art: Syncthing uses much the same design (certificate fingerprints as device IDs, QR pairing, relays that cannot read traffic).

**Post-quantum.**

- Key exchange uses the hybrid `X25519MLKEM768` group, so recorded traffic stays safe against a future quantum computer.
- Authentication stays classical. The certificate signature is not post-quantum; impersonating the gateway would need a quantum computer at connection time. Accepted.
- The plugin enforces the hybrid group where it can. On Python 3.15 or later it refuses any handshake that does not use it. On Python 3.11 to 3.14, the only versions Hermes supports today, it uses the hybrid group whenever the app offers it but cannot refuse a connection without it, nor see which group a connection used.
- The reason: the call that restricts groups, `SSLContext.set_groups`, was added in Python 3.15. Dart has no API to choose groups either.
- Not chosen: a third-party TLS library in the plugin to enforce it on older Python. It adds a dependency inside Hermes, and whether one exposes the setting was not checked.
- Tested on 2026-12-11 with Python's `ssl` module as the server and the `openssl` command-line client:
  - Python 3.11 and 3.13 (OpenSSL 3.5.10) and 3.14 (OpenSSL 4.1.1), with no configuration: a client offering the hybrid group negotiates it. A client offering only `X25519` still connects.
  - On those versions `set_groups` does not exist, and `set_ecdh_curve("X25519MLKEM768")` raises "unknown elliptic curve name".
  - Python 3.15.2 (OpenSSL 4.1.1) with `set_groups("X25519MLKEM768")`: the hybrid client connects, and the `X25519`-only client is refused with a handshake failure.

**Pairing.**

1. The plugin generates a self-signed TLS certificate once.
2. The plugin shows a QR code containing the relay address, the certificate fingerprint and a one-time pairing token.
3. The app scans it, connects through the relay, accepts only the certificate with that fingerprint, and presents the token.
4. The plugin burns the pairing token and issues a long-lived device token.
5. The app stores the device token in Keychain or Keystore and presents it on every later connection.

A photo of the QR code taken later is useless, because the pairing token is spent. A lost phone is handled by re-pairing, which invalidates the old device token.

**Routing.**

- The mailbox ID is the gateway certificate's fingerprint.
- The app connects to `<mailbox-id>.<relay-domain>`. The relay reads that hostname from the TLS handshake and splices the connection to the gateway registered under that ID.
- This needs a wildcard DNS record for the relay domain. The relay needs no certificate for app traffic.

**Accepted risks.**

- Anyone can claim a mailbox ID on the open relay. They cannot complete the TLS handshake, so the worst case is disrupted routing.
- Anyone can use the relay to forward traffic or request pushes.
- The relay sees metadata: timing, sizes, IP addresses, mailbox IDs, and the push token when a push is requested.

### Wire protocol

How the app and the plugin talk inside the TLS connection.

- **Layers:** TLS 1.3, then one WebSocket, then JSON-RPC 2.0. One JSON object per WebSocket text message.
- **Why:** every layer is a standard with Dart and Python libraries. Only the list of calls and events below is ours.
- **Direction:** the app makes calls and gets replies. The plugin sends events as notifications, which need no reply.
- **Connection:** open only while the app is in use, kept alive by WebSocket pings.
- **Libraries, not our own code.** WebSocket and JSON-RPC are handled by existing libraries on both sides. Apollo does not implement either protocol itself; it only registers its calls and events with the library.

Libraries:

| Side | WebSocket | JSON-RPC |
|---|---|---|
| App (Dart) | `web_socket_channel` 3.0.3, from the Dart team | `json_rpc_2` 4.1.0, from the Dart team |
| Plugin (Python) | `websockets`, which Hermes already installs (pinned at 15.0.1) | `jsonrpcserver` to handle calls, `jsonrpcclient` to build the event notifications |

Why `jsonrpcserver`, from PyPI and the projects' READMEs on 2026-12-11:

- Its handlers can be async, which the plugin needs to call into Hermes. It works on text in and text out, so it fits a WebSocket we already hold, and its documentation has a `websockets` example.
- It is actively maintained: 227,000 downloads last month, last release November 2026. `jsonrpcclient` is from the same author.
- Version 5.2.0 depends on `jsonschema` and on `oslash`, pinned to a 2020 release. Version 6.0 has no dependencies and is at release candidate. Use 6.0 once it is final.
- Not chosen: `json-rpc` 1.15.3, the most downloaded by far, because async handlers are only in its unreleased 2.0. `pjrpc` 2.2.0 fits but has a small user base (10,000 downloads last month).

None of these libraries has been tried.

Calls from the app:

| Call | Purpose |
|---|---|
| `pair` | First connection only: trade the QR code's pairing token for a device token |
| `hello` | Every connection: device token and protocol version |
| `sync` | The list of conversations with title and latest activity, new Inbox cards, and any question or approval still waiting |
| `history` | One conversation's messages and steps. Either everything after a given message, or one page with the app's fingerprint of it, answered with "nothing changed" or the fresh page |
| `send` | A message for a conversation |
| `respond` | The answer to a question or an approval, including Skip |
| `stop` | Stop the running task in a conversation |
| `ack` | "I have this conversation up to message N". Sent only while the app is on screen, so its absence triggers a push |
| `set_push_token` | Sent on launch and when the token changes |
| `rename`, `delete` | Manage a conversation |

Events from the plugin:

| Event | Meaning |
|---|---|
| `message` | The current version of one message from the user or Hermes. Replaces any copy the app holds under the same ID |
| `delta` | The next part of an answer being written. Live only, never stored |
| `step` | A thought or tool call starting or finishing |
| `prompt` | A question or an approval, with its choices or buttons |
| `prompt_closed` | It was answered, skipped or timed out |
| `turn` | Hermes started, finished, was stopped or failed |
| `conversation` | Created, retitled or deleted |
| `inbox` | Something Hermes sent unprompted, with its title |

Rules:

- **IDs made by the app.** The app makes up the ID of a new conversation and of each message it sends. Both can then be created offline, and a retried `send` cannot produce a duplicate.
- **New conversation.** There is no call for it: the first `send` with a new conversation ID creates it. A reply from the Inbox is a `send` that names the card it answers.
- **Streaming.** The plugin batches `delta` chunks instead of sending one per token. The finished answer arrives once more as a single `message`. An app that connects mid-answer first gets the text so far.
- **Versions.** `hello` carries a protocol version and the plugin refuses one it does not support. The app ignores events and fields it does not know.
- **Errors.** Failures are JSON-RPC error replies. A missing or wrong device token closes the connection.
- The exact fields of each call and event are settled when building.

Considered and not chosen:

- **Hermes's own client protocol** (`hermes-gateway-v1`, spoken by Hermes Desktop and its terminal UI), tunnelled to the app. It only talks to clients that are attached, so nothing in it triggers a push, and its surface is large and changes with Hermes.
- **AG-UI.** The closest standard: an event stream between an agent and its app. The app must start every exchange, and it has nothing for unprompted messages, catching up, a conversation list or push. Spec pages read 2026-12-11.
- **Matrix.** Does everything, and Hermes has an adapter for it, but it needs a homeserver.
- **A2A and ACP.** Built for agent-to-agent and editor-to-agent use. From memory, not re-read.
- **gRPC.** A large compiled dependency inside the Hermes process, it expects to listen on a port while the plugin dials out, and its control over the TLS key exchange is unknown. Its real benefit is a typed schema, not size.
- **Protocol Buffers over the same WebSocket.** The fallback if a typed schema or smaller messages are wanted later. It changes the encoding only.
- **Hermes's own relay.** Hermes can reach chat platforms through a "connector" service (`GATEWAY_RELAY_URL`). That service reads the messages, which breaks the rule that our relay never sees content.

### One agent

- Apollo talks to Hermes's default agent only.
- The app has no way to switch between Hermes agents.

### Activity line

- While Hermes works, the chat shows one line naming the current step, with that step's icon: thinking, or the tool call in progress.
- Each step fades out and the next fades in on the same line, so the chat does not grow.
- When Hermes finishes, the line becomes a summary such as "Done · 5 steps".
- Tapping the line lists every step under it. Tapping a step pops up its full details: a tool call's arguments and result, or a thought's text.
- Same idea as Pipkin's step fold, except the running step replaces the line instead of showing under it.
- The plugin therefore forwards thinking and tool-call events as they happen. In history they are rebuilt from the tool calls and reasoning Hermes stores with each conversation.

### Rendering

- Hermes's answers are rendered as Markdown: headings, lists, tables, links, quotes, inline code and code blocks.
- Code blocks are syntax highlighted, in the Catppuccin colours of the current appearance.
- Both keep up while an answer is still arriving.
- Same result as Pipkin, which renders Markdown with a Compose library and highlights with tree-sitter.
- Markdown is rendered with `flutter_markdown_plus`, the maintained successor to the Flutter team's discontinued `flutter_markdown`.
- Code is highlighted with `re_highlight`, a port of highlight.js that follows version 11.9.0. It was chosen over `flutter_highlight`, which is more widely used but was last released in March 2021; `re_highlight` was last released in February 2024. Pipkin's tree-sitter was not chosen because the tree-sitter packages on pub.dev are barely used, so it would mean binding tree-sitter ourselves.
- Neither package has been tried. Figures are from pub.dev and GitHub on 2026-12-11.

### When Hermes needs the user

- Anything Hermes asks the user goes through Hermes's own tools and hooks. Hermes waits mid-task, and the same task continues once the user answers.
- Two kinds are supported: a question (the `clarify` tool) and an approval before a risky command.
- Presentation, as a proposal in mockup sheet 08:
  - A panel takes the message box's place until it is answered. It is not a card in the chat.
  - A question shows its choices as rows, with a field to type a different answer. A pick-several question shows check marks and one send button.
  - Choices of any length wrap inside their row. "Recommended" is a label above the first row, not inside it. A panel too tall for the screen scrolls inside.
  - Skip is on every question, because Hermes lets every question be skipped.
  - Questions arrive one at a time. There is no going back or ahead, because Hermes sends the next question only after the current one is answered.
  - An approval shows the whole command and exactly the buttons Hermes sent, with Hermes's labels and in its order.
  - An approval shows "Why it was flagged" only when Hermes gives a specific reason.
  - Once answered, the panel goes away and the answer becomes a step in the activity line's list.
- If the app is closed, the wake push says Hermes is waiting, without the question or the command.
- While Hermes works, the send button becomes a stop button.
- Not supported: confirmations and pickers that belong to Hermes's slash commands (`/reload`, `/model`, `/reasoning`), since Apollo has no slash commands. Approval of memory and skill writes is also left out; Hermes has it off by default and stages those writes for review outside the chat.
- Read from the Hermes source at commit `5c4ff01`, not run:
  - **Questions:** one `clarify` call carries up to five questions, each with up to four choices and an option to pick several. The plugin receives each question through `send_clarify` and answers with `resolve_gateway_clarify`. An unanswered question times out after 90 seconds by default, and an ordinary message sent instead of an answer cancels it.
  - **One at a time:** for a chat platform, Hermes sends one question, waits for its answer, then sends the next. The plugin is not told how many there are. Only Hermes's own apps (terminal, Desktop) receive all the questions at once.
  - **Recommended:** Hermes puts its preferred choice first and appends "(Recommended)" to its text when there are two or more choices. The plugin removes that text and sends a flag instead.
  - **Skip:** Hermes appends 'Reply "skip" to skip this question.' to every question on a chat platform, and treats the answer "skip" as a skip. The plugin removes that line; the Skip button sends the skip.
  - **Approvals:** the plugin receives the command, a reason, and a list of buttons (label, choice, style) through `send_exec_approval`, and answers with the chosen one of `once`, `session`, `always`, or `deny`. Hermes's labels are Allow Once, Allow Session, Always Allow, and Deny. Hermes sometimes sends fewer buttons, down to Deny only when the command could not be shown whole. An unanswered approval times out after 5 minutes by default and the command does not run.
  - **Reason:** specific reasons come from Hermes's detection rules, for example "recursive delete". With no specific reason Hermes fills in "dangerous command", which Apollo does not show.
  - Without these hooks, Hermes falls back to plain text prompts.

### Appearance

- Colours are Catppuccin: Mocha when dark, Latte when light, with mauve as the accent.
- The setting is Auto, Light or Dark. Auto follows the system appearance and is the default.
- The conversation list has no large "New conversation" button. A small button at the top starts one; on wide screens the chat's own button does.

### Inbox

- The Inbox is the list of everything Hermes sent without being asked: scheduled jobs, reminders, and messages sent with `send_message`. Hermes's Desktop and Web apps use the same name.
- Each one is a card. Replying to a card starts a new thread with that card as its first message. The Inbox itself has no message box. This is how a job's result gets followed up, for example when it reports a problem.
- A thread started from a scheduled job's card should continue the job's own run, so Hermes still has everything it did during the run and not only the final message.
- A card's title is the name of the scheduled job that produced it. Hermes does not send the name as a field of its own. A scheduled delivery reaches the plugin's `send` with the job's ID in its metadata, and the plugin looks the name up with `cron.jobs.get_job`. A job created without a name gets the first 50 characters of its prompt.
- A message sent with `send_message` carries only its text, so it has no title and is labelled "Hermes".
- A scheduled delivery that Hermes sends through its fallback path, used when the gateway's live connection did not deliver it, carries no job ID. The name is then only in the "Cronjob Response" header of the text.
- Read from the Hermes source at commit `5c4ff01`, not run:
  - By default a scheduled delivery is not added to any conversation's history, so a plain reply reaches Hermes without it. This is why a reply starts a thread that carries the card.
  - Hermes can make a job "continuable" (`cron.mirror_delivery`, or `attach_to_session` on one job). Each delivery then opens its own thread through the platform's `create_handoff_thread`, named "Hermes — <job name>", and Hermes puts the delivery in that thread's history.
  - Hermes wraps scheduled output in a "Cronjob Response: <name>" header and a footer unless `cron.wrap_response` is `false`.
  - Hermes has an Inbox of its own, built for its Desktop and Web apps. A job that delivers to `inbox` files the run's own session there, with the job's ID and name, the time and a preview, and an unread state shared between clients. Replying to an item turns the finished run into an ordinary chat. Only the Desktop and Web apps may continue an item today (`CONTINUE_SOURCES` in `gateway/session_inbox.py`), and the list is served to those apps directly, not through a platform plugin.
  - A scheduled delivery to a platform carries the run's session ID next to the job's ID.

### Wide screens

- On an unfolded foldable or a tablet, the conversation list is a sidebar beside the active chat.
- The sidebar can be collapsed, leaving the chat alone in a centred column.
- On a phone or a folded device, the list is its own screen.

### Overlay

- Android only. iOS has no equivalent.
- An Apollo bubble stays on screen, over other apps, until bubbles are switched off in settings.
- Tapping it brings a prompt up from the bottom edge, with a row of bubbles above it: the Apollo bubble, one per open thread, and "+".
- The prompt goes to a new conversation unless a thread's bubble is chosen. The answer appears in a panel above the prompt, as tall as it needs to be; dragging the panel up shows the whole thread.
- The Apollo bubble in the row lists every thread. Tapping a thread there gives it a bubble of its own.
- A thread's bubble is closed by dragging it down.

## Deferred

- Message previews in notifications. Needs a native notification extension on iOS to decrypt the payload.
- Attachments.
- Push on Android without Google Play services (UnifiedPush).
- Choosing between Hermes agents.
- Relay admission control and rate limiting.
- Generative UI: answers that show more than Markdown can, such as cards. Not in the first version.
- Editing an earlier message, and regenerating an answer. Hermes supports both from any chat platform: `/undo N` steps back N of the user's messages and removes what follows, and `/retry` sends the last message again. Undo passes through a confirmation step that has not been traced. Read from the source at commit `5c4ff01`, not run.

## Open questions

- **Conversation model:** a ChatGPT-style conversation list or a single continuous thread. Current default: a minimal list mapped to Hermes sessions, with unprompted messages collected in the Inbox.
- **Gateway-to-relay link:** how the gateway registers its mailbox and how the relay hands app connections to it.
- **Existing work:** Mercury (`unsupportedpastels/mercury`) was described to us as a cross-platform Hermes app with an end-to-end encrypted relay. Not yet inspected; worth a look as a reference or fork base.

## To verify before building

- **Plugin registration.** That a plugin-registered platform is reachable from cron `deliver:` and `send_message`. The Hermes docs describe a plugin path for platforms; this has not been checked against the code.
- **Activity events.** The Hermes plugin guide lists hooks a plugin can register, among them `on_tool_start`, `post_tool_call`, `on_stream_delta` and `on_interim_message`. Not tried: that they fire for a turn on the plugin's own platform, and that they carry arguments and results.
- **Session store.** That the storage interface works as read from inside a running plugin. That a conversation keeps a usable ID when Hermes compacts it; the guide says the session ID can change then and the first session's ID is the stable one. That steps and answered questions can be rebuilt from stored rows. Whether an approval's outcome and a `send_message` delivery are stored anywhere.
- **Protocol plumbing.** That the plugin can act as the TLS and WebSocket server on a connection it dialled out itself. Python's asyncio can upgrade an existing connection to server-side TLS (`loop.start_tls`); running `websockets` on top of that has not been tried. Nor have the JSON-RPC libraries, including whether Dart's `json_rpc_2` and `jsonrpcserver` accept each other's messages.
- **Dart TLS.** That the Flutter version in use offers `X25519MLKEM768`. Dart SDK issue #63670 says `dart:io` did not as of Dart 3.12; one commenter reports it is on by default from Flutter 3.47.8. This matters more now: on the Python versions Hermes supports, the plugin cannot refuse an app that does not offer it.
- **Python TLS.** That the Python on the Hermes host is linked against OpenSSL 3.5 or later. The tests recorded under Security used Python builds on the development machine, not the Hermes host.
- **Relay parsing.** The post-quantum TLS handshake's first message is about 1.8 KB and spans two packets, so the relay must buffer before reading the hostname.
- **Overlay.** Whether Android's Bubbles API allows a permanent bubble, an app-drawn "+" bubble and a bottom prompt. If not, this needs the "display over other apps" permission and a custom overlay, which is native Android code outside Flutter.
- **Assistant gesture.** Whether Apollo can register as the phone's assistant app, so the gesture that opens Gemini opens the prompt instead.
- **Inbox threads.** How a reply continues a job's run. Either Apollo uses Hermes's own Inbox, which today is open only to the Desktop and Web apps, or the plugin resumes the run's session from the session ID it receives. Neither has been tried.
- **Inbox wrapper.** How the plugin drops the "Cronjob Response" header and footer: by requiring `cron.wrap_response: false`, or by removing them itself.
- **Inbox titles.** That the name lookup works from inside a running plugin. The job ID was traced in the source to the platform's `send` call; nothing was run.
- **Markdown while streaming.** That the Markdown and highlighting packages redraw a long answer smoothly as it arrives, and that the highlighter's colours can be set to Catppuccin. Also how a table wider than the phone is shown.
- **Questions and approvals.** That a plugin's `send_clarify` and `send_exec_approval` are called as read, and how Skip and Stop reach Hermes. Also whether the 90-second question timeout is long enough for someone answering from a push notification, or needs raising in Hermes's config.
- **Notifications.** That `on_processing_complete` is called for a task on the plugin's own platform, including when it fails. How a backgrounded app is kept from acknowledging on iOS and Android. That a second push with the same ID replaces a notification on both platforms, and that the plugin learns of a timeout in time to send it.
