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
- Terminates TLS, numbers messages, replays history from any cursor, and holds the device push token.
- Maps app conversations to Hermes sessions.

## Decisions

### Hermes is the source of truth

- All history lives in Hermes. The app only caches; the relay stores nothing.
- Every message from the gateway carries a sequence number.
- On connect the app sends the last sequence number it has seen, and the plugin replays everything after it.
- The same mechanism restores history after a reinstall or on a new device.
- Accepted: if the Hermes machine is off when the app opens, messages it produced earlier cannot be fetched until it is back.

### Messages from the app

- The app keeps unsent messages in a local outbox and retries when the gateway is reachable.
- While the gateway is unreachable the app shows Hermes as offline.

### Push notifications

1. On launch the app gets a device token from FCM and sends it to the plugin over the encrypted channel. It re-sends when the token rotates.
2. The plugin sends each message through the relay as usual.
3. If the app does not acknowledge within a few seconds, the plugin asks the relay to push to that token.
4. The relay calls FCM, which delivers to Android directly and to iOS through APNs.
5. The user taps the notification, the app reconnects and catches up from its cursor.

Choices inside that flow:

- **Content-less notification.** The text is fixed ("New message"); the real message is fetched from Hermes when the app opens.
- **Visible notification, not a silent push.** iOS throttles silent pushes and drops them for force-quit apps.
- **Ack timeout, not relay presence.** A backgrounded iOS app's socket can look connected when it is not.
- **FCM for both platforms.** One integration in the relay and one package (`firebase_messaging`) in the app.
- **The gateway holds the push token**, so the relay stays stateless.

Constraint: the relay needs a Firebase service account, and Firebase needs an APNs key from the Apple Developer account that signs the app.

### Security

**Trust model.** We write and run the relay ourselves and trust it. Traffic is still encrypted end to end, so the relay never sees message content.

**Protocol.** TLS 1.3 end to end between the app and the plugin. No custom cryptography.

- TLS provides confidentiality, integrity, replay protection and forward secrecy.
- Prior art: Syncthing uses much the same design (certificate fingerprints as device IDs, QR pairing, relays that cannot read traffic).

**Post-quantum.**

- Key exchange uses the hybrid `X25519MLKEM768` group, so recorded traffic stays safe against a future quantum computer.
- Authentication stays classical. The certificate signature is not post-quantum; impersonating the gateway would need a quantum computer at connection time. Accepted.
- Dart has no API to choose key-exchange groups, so the plugin enforces this by refusing any handshake that is not the hybrid group.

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

### One agent

- Apollo talks to Hermes's default agent only.
- The app has no way to switch between Hermes agents.

### Activity line

- While Hermes works, the chat shows one line naming the current step, with that step's icon: thinking, or the tool call in progress.
- Each step fades out and the next fades in on the same line, so the chat does not grow.
- When Hermes finishes, the line becomes a summary such as "Done · 5 steps".
- Tapping the line lists every step under it. Tapping a step pops up its full details: a tool call's arguments and result, or a thought's text.
- Same idea as Pipkin's step fold, except the running step replaces the line instead of showing under it.
- The plugin therefore forwards thinking and tool-call events, and keeps them in history so they replay with the conversation.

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

## Open questions

- **Conversation model:** a ChatGPT-style conversation list or a single continuous thread. Current default: a minimal list mapped to Hermes sessions, with unprompted messages collected in the Inbox.
- **Replay source:** whether the plugin can replay from Hermes's own session store or needs a small log of its own. Replaying from the session store would keep a single copy of history.
- **Gateway-to-relay link:** how the gateway registers its mailbox and how the relay hands app connections to it.
- **Existing work:** Mercury (`unsupportedpastels/mercury`) was described to us as a cross-platform Hermes app with an end-to-end encrypted relay. Not yet inspected; worth a look as a reference or fork base.
- **Hermes's own relay:** the Hermes gateway docs mention relay enrollment (`GATEWAY_RELAY_ID`, `GATEWAY_RELAY_SECRET`). Not yet looked into; it may overlap with the relay designed here.

## To verify before building

- **Plugin registration.** That a plugin-registered platform is reachable from cron `deliver:` and `send_message`. The Hermes docs describe a plugin path for platforms; this has not been checked against the code.
- **Activity events.** That a platform plugin can observe thinking and tool calls as they happen, with their arguments and results.
- **Dart TLS.** That the Flutter version in use offers `X25519MLKEM768`. Dart SDK issue #63670 says `dart:io` did not as of Dart 3.12; one commenter reports it is on by default from Flutter 3.47.8.
- **Python TLS.** That the Hermes host runs a Python linked against OpenSSL 3.5 or later and can restrict key-exchange groups (`SSLContext.set_groups`).
- **Relay parsing.** The post-quantum TLS handshake's first message is about 1.8 KB and spans two packets, so the relay must buffer before reading the hostname.
- **Overlay.** Whether Android's Bubbles API allows a permanent bubble, an app-drawn "+" bubble and a bottom prompt. If not, this needs the "display over other apps" permission and a custom overlay, which is native Android code outside Flutter.
- **Assistant gesture.** Whether Apollo can register as the phone's assistant app, so the gesture that opens Gemini opens the prompt instead.
- **Inbox threads.** How a reply continues a job's run. Either Apollo uses Hermes's own Inbox, which today is open only to the Desktop and Web apps, or the plugin resumes the run's session from the session ID it receives. Neither has been tried.
- **Inbox wrapper.** How the plugin drops the "Cronjob Response" header and footer: by requiring `cron.wrap_response: false`, or by removing them itself.
- **Inbox titles.** That the name lookup works from inside a running plugin. The job ID was traced in the source to the platform's `send` call; nothing was run.
- **Markdown while streaming.** That the Markdown and highlighting packages redraw a long answer smoothly as it arrives, and that the highlighter's colours can be set to Catppuccin. Also how a table wider than the phone is shown.
- **Questions and approvals.** That a plugin's `send_clarify` and `send_exec_approval` are called as read, and how Skip and Stop reach Hermes. Also whether the 90-second question timeout is long enough for someone answering from a push notification, or needs raising in Hermes's config.
