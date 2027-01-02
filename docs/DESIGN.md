# Apollo: design choices

A personal chat app for a self-hosted Hermes agent. This file records the decisions made so far and what is still open.

## Requirements

1. A ChatGPT-like chat interface for talking to Hermes.
2. Works through a relay: no Tailscale, no port forwarding, no tunnel to set up.
3. iOS, Android and [desktop](DESKTOP.md). Desktop pairing uses a typed or pasted code only.
4. Not an agentic harness. A plain assistant app: ask questions, get answers.
5. A gateway, not a remote control: Hermes can message the user unprompted (cron output, reminders, `hermes send`). The model is Hermes's Discord gateway with a nicer interface: where a behaviour is undecided, Apollo does what Discord does.
6. As simple as possible.

## Components

```
App  <-- Noise, end to end -->  Hermes plugin
 |                                  |
 +--- HTTPS -->  Caddy  <-- HTTPS --+
                   |
                 Relay --> FCM / APNs (pushes)
```

### 1. Mobile app (Flutter, iOS and Android)

- Chat-only UI. No agent roster, cron console or file tree.
- Thinking and tool calls show as one collapsed activity line that expands on demand.
- Keeps a local cache of history and an outbox for unsent messages.
- Pairs with the gateway by scanning a QR code or pasting the pairing code.

### 2. Relay (Rust, single binary, no database)

- Joins the app's WebSocket to the plugin's and passes along messages it cannot read.
- Sits behind Caddy, which terminates incoming TLS. The relay authenticates plugin connections and seals push grants without holding the devices' chat keys.
- Holds Firebase credentials and a separate grant key. Sends visible pushes only for authorized destinations.
- Stores no messages, accounts or registration database. Pending proofs and rate limits live in memory.
- Open by default: it serves any gateway and any app. An optional [password](#security) limits who can use it.

### 3. Hermes platform plugin (Python, in-process)

- Runs inside Hermes as a gateway platform plugin, so there is no separate gateway binary.
- Registers as a real gateway platform so cron `deliver:` and `hermes send` can target it.
- Holds the plugin's end of the encrypted channel, stores the chat history, and holds each device's opaque push grant.
- Maps app conversations to Hermes sessions.

## Decisions

### Apollo owns chat history

- The Apollo plugin records messages accepted from the app and replies delivered through the gateway, including slash commands and their responses. It assigns each message a permanent ID before broadcasting it. New devices and reinstalls fetch this same history.
- Hermes manages model context, routing and session titles. Its internal prompts, summaries and tool transcripts never become chat messages. Changing model context with `/undo` or `/retry` leaves delivered messages in chat.
- The app caches history and queues unsent messages. The relay stores no history. Devices can fetch missed messages when the plugin is online.
- Pending guidance stays separate until Hermes applies it. Typing progress is transient, and so is a [status](#statuses) outside of a turn. Read positions and reply notifications use the same message IDs as chat history.


### Conversations and Hermes sessions

- **One conversation is one chat in Hermes.** It works like a thread on Discord, which has a session of its own. Every conversation has its own ID. The plugin gives it to Hermes as the chat ID, and Hermes keeps one session for it.
- **A new conversation** is a new ID, made by the app. Hermes creates the session on the first message.
- **The plugin follows the conversation ID, not the session ID.** Hermes can put a new session behind the same chat, so the chat ID is what identifies a conversation to the app:
  - when it compacts a long conversation, which may continue it in a child session linked to the first;
  - when a conversation has run out of room and cannot be compacted, or was stopped and suspended; Hermes then starts it afresh;
  - when the user types `/new` or `/reset`.
- Each conversation keeps its history across session changes, including compaction and resets.
- A conversation picked up after weeks continues where it left off. Hermes starts a fresh session after an idle period or once a day only if an optional plugin for that is installed.
- Read from the Hermes source at commit `5c4ff01`, not run: `build_session_key` in `gateway/session.py` (platform, chat type, chat ID, thread ID); session rotation in `agent/conversation_compression.py`.

### Syncing

The app and plugin must use the same RPC protocol version, so update them together. During alpha, a schema change recreates Apollo's local tables on both ends.

Apollo assigns increasing message IDs. Sync uses these IDs because timestamps can repeat or move backwards. Message IDs, Inbox card IDs and Inbox revisions start from the time the plugin's tables were created. They stay above the ones a device remembers when the tables are recreated.

1. On connect, the app sends its saved conversation cursor and Inbox revision in the `hello`. The plugin answers with the first page of changes right after its hello reply, which saves a round trip. The page holds changed summaries, deleted conversation IDs, changed cards and the open prompts. The app closes the prompts it still holds that are missing there. Later pages, and any other sync, use the `sync` call, which also takes the IDs of the prompts the app holds. A page can contain only part of a large report.
2. The app saves each complete Inbox page and its revision together. Changes to read status and reply links also advance that revision. The app applies conversation changes only after the last page. On first sync, after a plugin restart or when the cursor is too old, it reconciles the full list of conversations. The Inbox checkpoint survives plugin restarts.
3. For a conversation that moved on, the app asks for everything after the last ID it holds. It does this in the background right after connecting, so opening the conversation is instant.
4. For a conversation not on the device, the app fetches the newest page when it is opened, and older pages on scrolling up.
   A conversation already on the device opens on its newest page too. Scrolling up shows the older pages it holds, also offline.
5. While connected, new messages arrive live and go straight into the cache.

A chat shows a window of its history, not all of it, and scrolling extends the window a page at a time. Normally the window reaches the newest message, and the chat is live. Opening an old search result starts a window around that message instead:

- **While reading old messages.** Scrolling loads pages in both directions. Replies being written, queued messages and new messages stay out of view, and nothing is marked as read. A question or an approval from Hermes still shows.
- **Becoming the live chat.** This happens once scrolling down reaches the newest message. "Jump to bottom", sending a message and picking the chat in the list again go straight there. A chat left while reading old messages opens on its newest page next time.
- **Saving.** Pages fetched from Hermes stay in memory until the window reaches the newest message. The app then saves them together, so they never leave a gap in the saved history.
- **Offline.** A window opened from Hermes stays as it is and can grow again after reconnecting. One opened offline uses the messages on the device, and continues from Hermes once connected.

Changes to older messages. Asking for "everything after" misses a change to a message the app already holds, so two more things cover it:

- While connected, the plugin sends the changed message again under its ID, and the app replaces its copy.
- When a conversation is first opened on a connection, the app sends a fingerprint of its cached page. The plugin compares it with the same page in Apollo's database and sends a fresh copy if anything changed. Older pages are checked as the user scrolls.

What was said in a Live call is stored with the messages Hermes got or sent, not as messages of its own. So it never counts as unread, and search doesn't cover it. Files delivered with an existing reply update that message under its original ID. Deleting a conversation removes its history and linked Hermes sessions.

### Search

Search covers titles and the text of every message, but not activity steps or Inbox cards.

- **Hermes answers it.** The device may hold only part of a conversation, so the app asks the plugin while it is connected. The plugin keeps an FTS5 index beside its messages. SQLite triggers keep the two in step, and startup removes entries for messages lost to a schema reset.
- **Offline, the device answers it.** The app searches the messages it holds and says that older ones may be missing. It does the same if the plugin cannot search.
- **Matching.** Every word must appear in the same message. A word matches from its beginning, so "run" finds "running" but "running" does not find "run". Case and punctuation are ignored. The plugin also ignores accents. Languages written without spaces match only from the start of a phrase.
- **Results.** Each conversation appears once, with its newest matching message and the number of matches. Conversations with a matching title come first, then the rest from newest to oldest match. Hermes returns 50 at a time, and scrolling loads the next page from before the oldest match shown.
- **Opening a result.** The app loads about 50 messages around the match and scrolls to it, so an old match opens as quickly as a recent one. From there the chat works as described under [Syncing](#syncing). If the message is no longer there, the chat opens on its newest page.

### Messages from the app

- The app keeps unsent messages in a local outbox and retries when the gateway is reachable.
- While the gateway is unreachable the app shows Hermes as offline.

### Storage on the device

| Data | Where | Library |
|---|---|---|
| Conversations, messages, steps, Inbox cards | SQLite | `drift` |
| Unsent messages (the outbox) | SQLite, the same database | `drift` |
| Plugin key, device ID, the device's secret, preview key | Keychain on iOS, Keystore on Android | `flutter_secure_storage` |
| Settings such as light or dark | The platform's preferences store | `shared_preferences` |
| Recent warnings and errors (the log) | Two text files in the cache folder, 64 KB each | |

- **The database is not encrypted by us.** It stays readable on the device, and relies on the device's own encryption of app files.
- **Typed schema.** Tables are declared in Dart, and `drift` generates the row types and checks queries when the app is built.
- **Migrations.** While Apollo is pre-launch (alpha), schema changes drop and recreate the tables instead of writing migrations. Once the app launches, every schema change raises the schema version and comes with a migration: `drift`'s `make-migrations` command saves a snapshot of each version's schema, generates a file with one step per version where the change is written, and generates tests that upgrade from every older version.
- **Live queries.** A query re-runs when its rows change, so an open conversation redraws when a message event replaces a row.
- **The cache is disposable.** Hermes is the source of truth, so a migration may drop cached tables and fetch them again. The outbox must be preserved.
- **The log can be shared.** It holds what went wrong and when, such as the close code of a dropped connection. It never holds messages, addresses or credentials: an error's own text is left out unless the code marks it as safe. **Copy logs** in the settings puts it on the clipboard, and the app never sends it anywhere.
- **No search index.** Search normally runs in the plugin. Offline, the app scans the messages it holds.

Why `drift`, from pub.dev and its documentation on 2026-12-11:

- It is the most used typed SQLite library for Flutter: 2.2 million downloads in 30 days, last released December 2026.
- Unlike Prisma, it does not write a migration by comparing schemas. Each step is written by hand, usually a line or two, and the generated tests check it.
- Not chosen: `sqflite` (4.5 million), which takes SQL as text, checks nothing and leaves upgrades to us. `floor` (32,000), last released in 2024. `hive_ce`, `isar_community` and `objectbox`, which are not SQL.

### Storage in the plugin

| Data | Where |
|---|---|
| Chat messages, activity, files, read positions and conversation emoji | SQLite, in the plugin's data folder |
| Inbox cards, with read and replied state | The same database |
| Each device's push registration | The private credentials file alongside its pairing |
| IDs of messages the app sent recently | The same database |
| Key pair, and each paired device's ID, name, secret and preview key | `secrets.json` in the plugin's data folder, created with owner-only permissions |
| What the device has acknowledged | Memory only |

- **Location.** Hermes gives each plugin a data folder that survives plugin updates and removal: `plugin_data_dir("apollo")`, under Hermes's `plugin-data/`. The database is one SQLite file there.
- **Secrets.** The Hermes plugin guide says secrets do not belong in that folder and should go through Hermes's own secrets file (`.env`). Apollo keeps its own in a private file in the folder instead. The plugin generates them, and they change whenever a device is paired or revoked. Paseo also keeps its key in a separate file readable only by the user.
- **Typed schema.** Tables are typed Python classes, declared with SQLAlchemy.
- **Migrations.** While Apollo is pre-launch (alpha), schema changes drop and recreate the tables instead of writing migrations, as in the app. That loses the Inbox cards. Credentials and push registrations survive the reset.
- **After launch.** Alembic compares the classes with the database and drafts each migration, which is then reviewed. The plugin applies pending migrations when it loads, so every Hermes machine upgrades itself. SQLite cannot alter tables freely, so Alembic's batch setting is used. `pytest-alembic` provides standard checks, among them that the migrations apply cleanly and end up matching the classes.
- **Dependencies.** SQLAlchemy brings `typing-extensions` with it. Alembic, added at launch, brings `Mako`. That is four packages in the end, added to Hermes's environment, which the plugin shares with Hermes and every other plugin. Hermes installs a plugin's dependencies only after asking for consent. Hermes does not ship SQLAlchemy today, so nothing conflicts.

Why SQLAlchemy and Alembic, from PyPI on 2026-12-11:

- They are the standard pair by a wide margin: 461 million and 253 million downloads last month, both released in the last two months.
- Alembic writes the migration by comparing schemas, which is the closest Python has to Prisma.
- Not chosen: SQLModel (30 million), a shorter syntax on top of SQLAlchemy that is still at version `0.0.x` and needs Alembic anyway. Peewee (42 million), whose fields are not fully typed. Piccolo (660,000) and Tortoise ORM (693,000), with small user bases. Prisma Client Python, archived in 2025. Plain `sqlite3` with hand-numbered upgrade steps, which has no typed schema.

The storage facts are read from the Hermes plugin guide at commit `5c4ff01`. The batch setting and running Alembic at load are from memory of its documentation and have not been tried.

### Notifications

What notifies:

| Trigger | Text |
|---|---|
| Hermes finished answering in a conversation | "New reply" |
| Hermes needs an answer or an approval | "Waiting for your answer" |
| Something arrives in the Inbox | "New in your Inbox" |
| A task failed | "Something went wrong" |

Each notification also shows a preview: the conversation's title and the first lines of the reply, question or Inbox item. The fixed text is what shows when the device cannot decrypt the preview.

An approval's title starts with "Approval needed", followed by the conversation's title. The body shows the command and why it was flagged.

On Android an approval can be answered from the notification without opening the app:

- The buttons are Hermes's own "Allow Once" and "Deny". Approving for the session or permanently stays in the app.
- The buttons appear only when the notification holds the whole command and reason, up to three lines and 240 characters. Longer commands, and ones Hermes's reviewer already refused, are answered in the app. A collapsed notification can still shorten the text with an ellipsis until it is expanded.
- Allowing needs an unlocked device. On a locked device nothing is approved, and the notification asks the user to unlock and open Apollo. Denying works while locked.
- The app opens its own short encrypted session to send the answer, so it works when the app is not running. The answer names one approval, so an old button cannot approve a newer command.
- If the approval is already closed, or the answer cannot be confirmed within 8 seconds, a notification says so.

Steps and streaming text never notify.

Where it shows:

- **App open on that conversation:** the message or panel just appears. No notification.
- **App open somewhere else:** a banner at the top, and an unread mark in the list. The banner names the conversation and shows the start of the reply, or that Hermes is waiting. It can show content because the app already holds the message. Tapping it opens the conversation. Mockup sheet 09.
- **App closed or in the background:** a system notification.

How it is routed:

1. After opt-in the paired device verifies its Firebase Installation ID (FID) through the encrypted channel and a silent push. Chat proceeds independently.
2. The plugin sends the event to every connected device.
3. For a saved reply, a device reports that it has read through that message when the chat is in focus and scrolled to the bottom. For a temporary reply it acknowledges the event under the same conditions. Other alerts are acknowledged while the app is in the foreground.
4. If no device reads the reply or acknowledges the alert within a few seconds, or there is no connection at all, the plugin submits each authorized device's grant and device ID to the relay.
5. During a Live call the voice tells the user what happens in its chat, so that device gets no notification of it and shows no banner. Other devices, chats and the Inbox are not affected. See below.
6. The relay calls FCM, which delivers to Android directly and to iOS through APNs.
7. The user taps the notification, the app reconnects and fetches what it is missing.

Notifications during a Live call:

- From the start of the call, the device tells the plugin which chat its voice brings the news of. The plugin holds back that device's pushes for replies, questions, approvals and failures in it. It holds them rather than the device, so that none is lost when Android ends the app.
- What the voice has told counts as read, as if the user had read it on the screen. That drops the held push and clears the notification on other devices.
- What stayed unread is given back: at once when the voice was interrupted or didn't tell it, and everything during a phone call and at the end of the Live call. That includes a question or approval that is still open. It then takes the usual few seconds for the push to go out.
- When the connection drops, the plugin waits 10 seconds for the app to come back and say so again. Then it sends what it held. A connection that breaks without closing counts as open until the relay notices, which can take a minute and a half.
- If the plugin itself has no connection to the relay when it gives something back, that push is lost, as any other push is then. The chat still shows it as unread.
- Alerts from before the call, and passing remarks from Hermes that the voice doesn't tell, go out as usual.

Choices inside that flow:

- **Notifications show an encrypted preview.** Only the device can read it; see Encrypted previews below.
- **Visible alerts for messages.** Silent pushes handle enrollment and help clear replies and Inbox cards read on another device. Android may delay background delivery and iOS may skip it.
- **Ack timeout, not relay presence.** A backgrounded iOS app's socket can look connected when it is not.
- **FCM for both platforms.** One integration in the relay and one package (`firebase_messaging`) in the app.
- **The plugin stores grants** in private pairing credentials with a keyed fingerprint for deduplicating confirmed destinations.

### Authorizing an installation

1. The device generates a random 32-byte request ID and sends `begin_push` with its FID over the paired Noise session. Hermes supplies the authenticated device ID and any existing grant. The relay derives the mailbox from the proven control connection. A matching grant completes this check without an FCM send.
2. Otherwise the relay sends a data-only, zero-TTL challenge with a random 32-byte secret, the request ID and a binding. The binding is SHA-256 over `apollo-push-v1`, mailbox ID, device ID, FID and request ID, separated by single newlines with no trailing newline. Binary values use unpadded base64url. Only the opted-in foreground device with that outstanding request and matching binding answers `confirm_push`.
3. The relay checks the bound proof once within 60 seconds. It keeps at most 256 pending challenges, one per FID. A restart discards outstanding proofs. Per-network, mailbox, installation and process limits bound challenge traffic. Silent delivery is best effort.
4. The relay seals the FID with AES-256-GCM using a fresh 96-bit nonce. Authenticated context binds the format version, Firebase project, mailbox and device. Only Hermes receives the resulting grant. Ordinary `push` accepts no separate destination. An invalid grant or an unregistered installation clears only the matching registration.
5. Losing notification permission or unpairing stops local delivery, requests removal at Hermes and retires the FCM registration and Firebase installation. Offline deletion is retried before enrolling a fresh installation. Restoring system permission lets the same pairing enroll again. Unpairing, revocation and switching gateways erase consent.

A copied grant cannot be individually revoked at the stateless relay. It can still target the old installation until Firebase stops delivering there. Already queued iOS alerts can show generic text. Normal pushes expire after five minutes. The app checks a pairing marker derived from `apollo-pairing-v1`, mailbox ID and device ID before routing taps.

Push credentials:

- Google and Apple accept a push only from whoever owns the app. So whoever builds and signs the app supplies the credentials, and something has to hold them and make the call. That is the relay.

| Credential | Where it lives | Secret |
|---|---|---|
| Firebase service account key | On the relay. It lets the relay ask Google to deliver a push | Yes |
| Push grant key | On the relay, kept stable across restarts. An optional previous key can open older grants | Yes |
| Firebase app config files | Built into the app, one for Android and one for iOS | No |
| Apple push key | Uploaded to the Firebase project. The relay never holds it | Yes |

- This needs a Firebase project, which is free, and a paid Apple Developer membership. It needs no store listing.
- Someone running their own Hermes needs no Firebase service account. Their plugin can send alerts only to installations that completed verification for their mailbox and device.
- Not chosen: the plugin holding the credentials. It works for one person, but nobody else could use the build without being handed the key.
- Not chosen: the relay calling Apple directly for iPhones. It removes Firebase from iOS at the cost of a second integration.
- Not chosen: Expo's push service. It serves apps built with Expo's toolkit, and Apollo is Flutter. From memory.

What a push carries:

- The conversation's ID and the kind of notification, so a tap opens the right conversation, and the encrypted preview. The relay and Google or Apple see a random ID, the kind, and text they cannot read. The approval's ID and button labels are inside the encrypted preview.
- Saved replies carry the message number and Inbox alerts carry the card number. A read update carries the last number read, without a preview. The relay and push providers can see these numbers.
- A newer reply or Inbox card can replace an older alert for the same destination. Each numbered alert has a distinct notification identifier so a delayed removal cannot cancel the next alert or an approval.

Encrypted previews:

- The plugin encrypts the preview and the device decrypts it before showing the notification. The relay, Google and Apple pass along text they cannot read.
- **The key.** Each device has its own random 32-byte preview key, which the plugin issues during pairing, inside the encrypted channel. The app keeps it in Keychain or Keystore. Revoking the device deletes it.
- **The cipher.** ChaCha20-Poly1305, the cipher the Noise layer already uses, with a fresh random nonce for each preview. It comes from a library on all three sides: `cryptography` in the plugin, Apple's CryptoKit on iOS, and Dart's `cryptography` on Android.
- **iOS.** The push is a visible notification carrying the fixed text and the encrypted preview. A notification service extension, a small piece of native Swift, swaps in the decrypted title and preview. If it fails or runs out of time, iOS shows the fixed text.
- **Android.** The push is a high-priority data message. The app's background handler decrypts it and posts the notification.
- **Size.** The preview is cut to fit the roughly 4 KB a push can carry.
- **Tests.** All three implementations check one shared set of known key, nonce, text and expected output, and that an altered preview is refused.
- Accepted: the preview key is long-lived. Someone who steals it from the device or the Hermes machine can read previews they recorded earlier.
- Not chosen: plain-text previews. They need no native code and display most dependably, but the relay, Google and Apple could read them.

Making delivery reliable:

- **Pairing-lifetime grants.** Reconnects reuse a valid grant. Changing the installation ID, losing a grant or removing its relay key requires a new challenge.
- **The relay retries a failed send** for a short time, and tells the plugin if it gives up.
- **High priority on Android**, so battery saving does not delay delivery. "Waiting for your answer" uses a notification channel that pops up as a banner.
- Limits that remain: some manufacturers' phones block notifications for an app that was force-closed or battery-restricted, and nothing is sent while the Hermes machine is off.
- What these avoid, read from Paseo's source on 2026-12-11: it skips the push when any client was active in the last 3 minutes, forgets a device's token after 48 hours without a connection, and tries each send once.

When a question or approval times out before the user answers:

- If nothing else is waiting in that conversation, the plugin sends a second push to each device that got the first. It replaces the notification with "The question timed out" or "The approval timed out".
- If another question or approval is waiting there, its notification takes the place instead.
- On iOS both pushes have the same `apns-collapse-id`. On Android the app posts the new notification under the same ID and tag.

Read from the Hermes source at commit `5c4ff01`, not run: the plugin is told when a task finishes through `on_processing_complete`, and when Hermes needs the user through `send_clarify` and `send_exec_approval`.

### Security

**Trust model.** We write and run the relay ourselves and trust it. Traffic is still encrypted end to end, so the relay never sees message content.

- The end-to-end layer is a second line of defence behind HTTPS, so a small protocol was chosen over a heavier one.
- The exception is the check that a caller is the paired device. The relay is public, so that check must hold even if the relay is taken over.

**Two layers.**

- **To the relay: HTTPS.** The app and the plugin each open an ordinary secure WebSocket (`wss://`) to the relay. Caddy runs in front of the relay, obtains its certificate and handles TLS. Debug builds may allow cleartext `ws://` for local testing; production builds never allow unsecured connections.
- **End to end: Noise.** Inside those WebSockets the app and the plugin run a Noise handshake, then encrypt every message. The relay passes messages along and can neither read nor alter them.
- Neither the app nor the plugin manages a certificate.

**Protocol.** `Noise_NKpsk0_25519_ChaChaPoly_SHA256`, from the [Noise Protocol Framework](https://noiseprotocol.org/noise.html).

- The plugin has a permanent key pair. The app learns the public key from the pairing code (QR or pasted) and accepts no other.
- A secret is mixed into every handshake: a one-time pairing secret from the pairing code on the first connection, and the device's own secret on every later one. A caller without it is refused.
- Every connection uses fresh keys, agreed with X25519. Each message is then encrypted with ChaCha20-Poly1305 and a counter.
- This provides confidentiality, integrity, replay protection and forward secrecy.
- The app's handshake message travels in the request that opens the WebSocket, so the handshake adds no round trip of its own.
- The app's `hello` and its reply travel inside the two handshake messages, which saves a round trip on every connection. The app's handshake message has neither replay protection nor forward secrecy, so it carries only the protocol version and how far the app has synced: a cursor made up by the plugin and a counter. Someone who replays one makes the plugin look up the changes since then, but cannot read the answer or call anything. The answer itself is encrypted with fresh keys, like every later message.
- No cryptography of our own design: the protocol is a published standard, and the key exchange, cipher and hashing come from libraries.

| Job | Library |
|---|---|
| Noise in the plugin | `noiseprotocol` 0.3.1. Its only dependency is `cryptography`, which Hermes already installs |
| Noise in the app | Written by us on Dart's `cryptography` package 2.9.0. Only the handshake steps are ours |
| Drawing the pairing QR code | `qrcode`, which Hermes already installs |
| HTTPS to the relay | Caddy on the server; each platform's built-in TLS in the app and the plugin |
| Relay | None; it never decrypts |

Why the app's handshake is written by us:

- No Dart Noise library is widely used. The most downloaded had 1,300 downloads in 30 days (pub.dev, 2026-12-11).
- Dart's `cryptography` package had 1.7 million, so the hard parts still come from a proven library.
- Paseo does the same in TypeScript: a hand-written Noise handshake on a cryptography library, checked against test vectors. Read from its security page and source on 2026-12-11.
- It can be replaced later without touching the plugin or the relay, because any correct Noise library produces the same bytes.

**Tests.** Both the plugin's Noise code and the app's Noise code must have these, run with each side's automated tests:

- **Published test vectors.** Each side is checked against the published Noise test vectors for this exact protocol. The cacophony vector set has one (`tests/vectors/cacophony.txt` in the `snow` repository).
- **Each other.** The app's code completes a handshake with the plugin's code and exchanges messages both ways.
- **Refusals.** A wrong secret, a wrong plugin key and an altered message must each fail.

**Compression.** Each message is compressed with zlib before it is encrypted, because encrypted bytes don't compress.

- Synthetic history pages shrank by 65% with text only and by 92% with tool output (measured 2026-12-23).
- Both sides start each message from the same fixed dictionary of field names. It roughly halves small messages, such as each part of a streamed answer: a typical one went from 241 to 128 encrypted bytes. The plugin defines the dictionary and exports it to the app with the wire schema. It holds only names that are public in this repository. After launch, changing it needs a new protocol version. zlib notices when the two sides use different ones.
- Every encrypted frame starts with one flag byte: `0x00` for the last frame, `0x01` when more follow and `0x02` for the last frame of a compressed message. A message that would not shrink is sent as it is.
- The receiver stops expanding a message at the 16 MB limit that applies to every message.
- Messages are compressed one by one. Carrying text over from earlier messages would shrink small updates further, but would let the size of one message reveal text from another. The parts of a single history page, sync page or tool result still share one stream (see "Accepted risks" below).
- The version check happens inside the handshake, which is never compressed. An app or plugin with another protocol version can still read the reply that asks for an update.
- Not chosen: a binary format such as Protocol Buffers or MessagePack. MessagePack made the same history pages only 4% smaller.

**Post-quantum.**

- The secret mixed into every handshake protects recorded traffic against a future quantum computer. It relies only on symmetric encryption. WireGuard offers the same option.
- Neither secret crosses the network unprotected. The pairing secret travels only in the pairing code (QR or pasted). The device's own secret is issued inside the pairing connection, which the pairing secret protects.
- Both sides can enforce it: a handshake without the secret fails.
- Its weakness is that a device's secret is long-lived. Someone who records traffic and later steals the secret from the device or the Hermes machine could decrypt those recordings with a quantum computer. That covers recordings made at the relay, and recordings made on the network where TLS used a classical key exchange.
- TLS to the relay adds a second protection on the network. The app, the plugin and Caddy 2.11 each negotiated the hybrid key exchange X25519MLKEM768 by default (tested 2026-12-25). It ends at the relay, and another proxy may not support it, so the app shows "End to end · Noise" and does not claim to be post-quantum.
- Not chosen: replacing the secret after every session. The two sides could fall out of step, and this layer is a second line of defence.
- Not chosen: a post-quantum key exchange. No proven Dart library for one was found.

**Pairing.**

1. The plugin generates its key pair once.
2. `hermes apollo pair` shows both a QR code and the same payload as a copy-pasteable pairing code, containing the relay address, the mailbox ID, the plugin's public key, a one-time pairing secret and a random challenge ID that names this code. If the relay requires a password, the code contains that too. The code is valid for a few minutes.
3. The app scans the QR code or accepts the pasted pairing code, connects through the relay stating the challenge ID and completes the handshake with the pairing secret mixed in. That only succeeds with the plugin that holds that key and showed that code.
4. The plugin burns the pairing secret, records the device under the name the app sends, and gives it a device ID, a long-lived secret of its own and a preview key for notifications.
5. The app stores the public key, its device ID, its secret, the preview key and any relay password in Keychain or Keystore.
6. On every later connection the app states its device ID and the handshake mixes in that device's secret. A completed handshake is the proof of which device is calling.

- A photo or copy of the pairing code taken later cannot pair or connect: the pairing secret and challenge ID are spent or expired. It still shows the relay address, any relay password, the mailbox ID and the plugin's public key.
- Pairing happens only through the plugin. A paired device cannot add another.
- A lost device is handled by revoking it, which deletes its secret. Other devices are not affected.
- The device ID is random and is sent before the handshake, so the relay can tell one plugin's devices apart. Accepted.
- The challenge ID is random, unrelated to the pairing secret and sent before the handshake. It only tells the plugin which connections come from someone who has seen the current code.
- Not chosen: one shared secret for every device, with a pairing token and a device token on top. A revoked device would still know the shared secret.

**Routing.**

- The mailbox ID is derived from the plugin's public key.
- The app connects to `/v1/app/` followed by the mailbox ID. The query holds exactly one identifier: its device ID, or the challenge ID while pairing. The `Authorization` header holds `Noise` and the app's handshake message in base64url. The relay refuses anything else before the WebSocket upgrade and joins the rest to the plugin registered under that mailbox ID.
- The relay passes the handshake message to the plugin as the first frame. The app has nothing else to send until the reply arrives, so the relay closes an app that sends a frame before the plugin has connected.
- Not chosen: the handshake message in the URL. Proxies often log URLs, and a logged message could be replayed to take up a device's sessions. Caddy redacts `Authorization` in its logs and nginx leaves it out by default.
- The relay needs one DNS record and port 443. Stock Caddy passes the connections to the relay on the same machine.

**Relay password.**

- `RELAY_PASSWORD` is optional. Without it, anyone can connect. With it, the app and the plugin send it on every connection in the `Apollo-Relay-Password` header, as base64url of its UTF-8 bytes. The relay answers anything else with HTTP 401 before the WebSocket upgrade, so it takes no WebSocket slot and spends none of the address's upgrade budget. `/health` needs no password.
- It only limits who may use the relay's capacity. It proves no identity: the checks on plugins and devices stay the same.
- One password covers the whole relay. Changing it means setting it on every Hermes machine and pairing every device again.
- Not chosen: typing the password in the app. The plugin needs it anyway, and the pairing code already carries secrets.

**Plugin-to-relay link.**

- The plugin opens `/v1/plugin/control` over WSS and sends its 32-byte X25519 public key. The relay derives the mailbox ID from that key. It initiates `Noise_NK_25519_ChaChaPoly_SHA256` with this responder key, prologue `apollo-relay-v1:control` and fresh ephemeral keys. Each handshake message occupies one binary frame. Both payloads are empty. Only a successful handshake within five seconds can register or replace a plugin. The relay sends the text frame `ok` before JSON-RPC starts.
- The relay sends a single-use random session ID and the app's identifier to the registered control connection when an app connects. The plugin admits the session only for a paired device ID or the challenge ID of its current pairing code. It answers anything else with an `app_reject` notification, without opening a connection, and the relay closes that app at once with code 4403. A plugin already serving its maximum number of sessions rejects with `busy`, which closes the app with code 4413.
- For an admitted session the plugin opens `/v1/plugin/data` with the same identity, prologue `apollo-relay-v1:data` and that ASCII ID in the encrypted response payload. The relay acknowledges a matching pending session with `ok` before bridging device traffic unchanged. Expiry, rejection, replacement and disconnect invalidate pending sessions.
- A data connection that attaches to a pending session does not count against the plugin address's upgrade rate. Control connections and data connections that match no session do.
- Push requests go over the first connection.
- The relay holds only live connections, in memory.
- Not chosen: carrying every app connection inside the one connection, which needs framing of our own. Tunnel tools such as frp, which are built to expose a port and have no way to carry push requests.

**Accepted risks.**

- The app's handshake code is ours. A mistake could weaken the end-to-end layer; the tests above guard against that, and HTTPS still protects against everyone but the relay.
- `noiseprotocol` was last released in 2020. If a future Python or `cryptography` version breaks it, the replacement is a handshake like the app's, checked against the same test vector.
- Anyone can create a plugin identity and request rate-limited silent challenges. Only a matching installation proof authorizes visible pushes. A malicious paired plugin can still send unwanted alerts to its authorized device within the limits.
- The relay sees timing, sizes, IP addresses, mailbox IDs, device IDs, challenge IDs and the FID during enrollment and delivery. Someone who watches sizes there and can also put text into a chat, for example by email, could test guesses about other text in the same message, however short. Firebase sees the destination, pairing marker, notification kind, conversation ID and ciphertext.
- Whoever learns a mailbox ID can make the relay ask the plugin about connections, within the relay's per-address limits. The plugin answers each with one small control message and opens nothing.

**Tested on 2026-12-11.** Throwaway code on a Mac, not kept in this repository. Python 3.14 with `noiseprotocol` 0.3.1, `websockets` 15.0.1 and `cryptography` 50.0.2; Dart 3.14.3 with `cryptography` 2.9.0 and `web_socket_channel` 3.0.3.

- `noiseprotocol` matched the published test vector in both roles.
- A 181-line Dart handshake matched the same vector, including the handshake hash.
- The Dart code completed a handshake with `noiseprotocol` over a WebSocket and exchanged JSON-RPC messages both ways.
- A wrong shared secret and a wrong plugin key were refused by the plugin. An altered reply was refused by the app.
- Not covered: messages over Noise's size limit, the relay and Caddy, and running on a device.

**Considered and not chosen.** From package listings and project pages on 2026-12-11; none of these was run.

- **TLS end to end through the relay**, the earlier design. The app and the plugin would each manage a certificate. The relay would have to pass TLS through untouched, which stock Caddy cannot do: it needs a second port or a custom Caddy build, plus wildcard DNS. The plugin also could not enforce a post-quantum key exchange on Python 3.11 to 3.14, the versions Hermes supports; the setting, `SSLContext.set_groups`, exists only from Python 3.15 (tested 2026-12-11).
- **SSH.** Pins keys without certificates, and both `asyncssh` and `dartssh2` are widely used and list a post-quantum key exchange. It is a much larger protocol to expose on the Hermes machine, and it takes several round trips to connect.
- **Signal's protocol.** Built for delivery to devices that are offline, with a key server and stored key state. The official library is AGPL-licensed and unsupported outside Signal, and no maintained Python library was found.
- **Matrix's Olm.** The same shape as Signal, with no post-quantum option.
- **MLS.** Built for groups. No Python library was found.
- **HPKE.** Encrypts one way to a public key; it is not a two-way session.
- **libsodium building blocks.** We would design the handshake ourselves, which Noise exists to avoid.
- **WireGuard.** A network tunnel, not a message channel. It is built on Noise.
- **For the app's Noise code:** Rust's `snow` through `flutter_rust_bridge`, which adds a Rust toolchain to the app's build and remains the fallback. `torann`, which has almost no users. `noise_protocol_framework`, which is built on a different family of curves from `noiseprotocol` (read from its source).

### Wire protocol

How the app and the plugin talk inside the encrypted channel.

- **Layers:** a secure WebSocket to the relay, then Noise, then JSON-RPC 2.0. One JSON object per Noise message, sent as one binary WebSocket message.
- **File bytes:** a message that carries part of a file or a picture is the JSON object, a zero byte and then the bytes as they are. JSON never contains a zero byte. The bytes are the `data` field of the call or reply. Base64 would add a third, which compression removes for photos but not for documents.
- **Size limit:** a Noise message holds at most 65,535 bytes. A longer JSON object, such as a page of history, is split across several frames.
- **Why:** every layer is a standard with Dart and Python libraries. Only the list of calls and events below is ours.
- **Direction:** the app makes calls and gets replies. Only `visibility` is a notification, which needs no reply. The plugin sends events as notifications too.
- **Connection:** open while the app is in use and while it [sends in the background](#attachments), kept alive by WebSocket pings. The app also pings, because a connection can die without either side being told. It pings after 10 seconds without incoming data while it waits for an answer, and after 30 seconds when idle or uploading. If nothing arrives for as long again, it reconnects. An upload gets more time because the ping queues behind the data being sent. When the device changes networks, for example from Wi-Fi to mobile data or when a VPN turns on, the app checks at once: it pings after 3 quiet seconds and gives up 3 seconds later. While a file is moving, both are 10 seconds.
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

`web_socket_channel` 3.0.3 and `websockets` 15.0.1 were used in the Noise test recorded under Security.

Calls from the app:

| Call | Purpose |
|---|---|
| `pair` | First connection only: name the device and receive its device ID, its secret and its preview key |
| `hello` | Every connection, inside the Noise handshake: protocol version and, for chat, how far the app has synced |
| `sync` | Pages of changes to conversation summaries, Inbox cards and pending prompts since the app last synced |
| `history` | One conversation's messages and steps. Either a page before or after a given message, or the newest page. The app can send its fingerprint of a page it holds, answered with "nothing changed" or the fresh page |
| `search` | A page of conversations with their newest matching message and a short excerpt marking the matched words |
| `send` | A message for a conversation. From Live, it comes with what was said in the call before it |
| `upload_offset` | How many bytes of a message's files the plugin already has, so that an interrupted upload can go on |
| `upload_chunk` | The next part of a message's files, at most 256 KiB. The `send` that follows names the files. Files that fit in one part together travel in `send` itself |
| `get_attachment` | One part of a file in a message, from a given byte on |
| `cancel_queued` | Take back a queued message before Hermes starts on it |
| `add_spoken_lines` | What was said in a Live call after its last request. The plugin adds it to the newest message. A whole call without a request has an ID and becomes a message of its own |
| `respond` | The answer to a question, an approval or a menu, including Skip and Cancel |
| `stop` | Stop the running task in a conversation |
| `ack` | Acknowledge a live notification by `event_id` while the app is on screen, or say that the voice of a Live call left it unread. This also covers prompts, failures and Inbox arrivals without a chat message ID. |
| `read_inbox` | Mark the Inbox as read up to a card |
| `read_conversation` | Mark a conversation as read up to a message |
| `begin_push` | Check the current installation and request a silent challenge if needed. |
| `confirm_push` | Prove receipt for the outstanding request on this pairing. |
| `clear_push` | Cancel pending enrollment and forget this device's grant. |
| `rename`, `delete` | Manage a conversation |
| `share_screen` | The answer to a `screen_request`: the picture, the element list or both, or why there is neither. Only the connection that was asked can answer |
| `report_android_action` | How an action that Hermes asked for with `android_action` ended, with the new element list. Only the connection that was asked can answer |
| `start_live` | Start a Live call: passes the device's WebRTC offer to OpenAI, with the latest messages of the chat if the call goes on in one, and returns the answer |
| `start_pilot` | Start a Pilot call: passes the device's WebRTC offer to OpenAI's Skydive, with the latest messages of the chat if the call goes on in one, and returns the answer |
| `live_status` | Whether Hermes is signed in for Live, and which voices there are |
| `check_telling` | Whether the user heard all of an interrupted Live result |
| `commands` | Hermes's commands with their descriptions, for the list shown when the user types `/` |
| `visibility` | What the app shows now: the open conversations and those previewed in the list. On a computer, a second window can show another one, which is left out otherwise. Also the conversations in which Hermes may see the screen, whether it may control the device, and which one a Live call brings the news of. A notification without a reply |

Events from the plugin:

| Event | Meaning |
|---|---|
| `synced` | The first page of the sync asked for in `hello`, or nothing if it failed. The app then asks with `sync` |
| `message` | The current version of one message from the user or Hermes. Replaces any copy the app holds under the same ID |
| `pending_message` | A message that waits while Hermes works, either queued for a turn of its own or as guidance for the current one. Sent again with `removed` when it is dropped |
| `spoken_lines` | What was said around a stored message in a Live call. Replaces only that part of the message |
| `delta` | The next part of an answer being written. Live only, never stored |
| `step` | A thought or tool call starting or finishing |
| `step_delta` | The next part of a thought being written. Appends to the step with that ID |
| `activity` | Steps the app missed because it wasn't showing that conversation, several in one event |
| `prompt` | A question, an approval or a menu, with its choices or buttons |
| `prompt_closed` | It was answered, skipped or timed out |
| `turn` | Hermes started, finished, was stopped or failed |
| `conversation` | A conversation got a title or an emoji, or was renamed or deleted |
| `conversation_read` | A device has read further in a conversation, up to this message |
| `screen_request` | Hermes wants to see the screen. Sent only to a device that offers its screen for that conversation |
| `android_action` | Hermes wants to do something on the device. Sent only to a device that offers control for that conversation |
| `inbox` | The current version of a card with something Hermes sent unprompted. Sent when it arrives and when it is read or answered |

Rules:

- **IDs made by the app.** The app makes up the ID of a new conversation and of each message it sends. Both can then be created offline, and a retried `send` cannot produce a duplicate.
- **New conversation.** There is no call for it: the first `send` with a new conversation ID creates it. A reply from the Inbox is a `send` that names the card it answers.
- **Streaming.** The plugin batches `delta` chunks instead of sending one per token. The finished answer arrives once more as a single `message`. An app that connects mid-answer first gets the text so far. The plugin holds back the first 200 characters each time the model starts writing, because the short line a model writes before a tool call looks like an answer until the tool starts. That line then goes straight to the activity, and an answer too short to outgrow the hold arrives whole as its `message`. The model's thinking streams the same way as `step_delta` chunks. The step's final `step` event carries its whole text, and an app that missed chunks gets the whole step.
- **Sending order.** Messages in one chat go in the order they were written, each after Hermes has accepted the one before. Chats don't wait for each other, so a large upload in one doesn't hold up a message in another. Only messages with attachments take turns across chats, oldest first, because the plugin keeps one unfinished upload per device.
- **Catching up.** After connecting, the app sends its queued messages without waiting for `sync` to finish. It then fetches the history of changed conversations, up to four at a time.
- **Attachments.** Files move in chunks of 256 KiB, up to four at a time, so distance does not slow them down and live updates fit in between. All downloads share those four, so a chat full of photos does not hold up a message. The app sends the message right behind the last chunk. The plugin refuses it if any chunk is missing. A download that loses its connection waits for the next one and asks for the first missing chunk. The last chunk carries the SHA-256 checksum of the whole file. The app checks the saved file against it and downloads again on a mismatch. In the other direction, `send` carries a checksum per uploaded file, and the plugin discards the upload if one does not match. The plugin keeps an unfinished upload for 24 hours after its last chunk, one per device, and drops it once it sees that the device was revoked. When the app retries a message, it first asks how much of the upload arrived and sends the rest. The newest connection takes over, so a late chunk from an old one is refused.
- **Versions.** `hello` carries the app's protocol version. The plugin refuses any version but its own and names its own in the error. The app ignores events and fields it does not know. While Apollo is pre-launch (alpha), the version stays at 1 and breaking changes do not raise it, so the app and plugin have to be updated together.
- **Errors.** Failures are JSON-RPC error replies. A handshake with an unknown device ID or the wrong secret is refused before any call is accepted.
- The exact fields of each call and event are in the Pydantic classes described next.

Message definitions:

- **One definition, in the plugin.** Every call, reply and event is a Pydantic class in the plugin. Those classes are the source of truth for the protocol. Hermes already ships Pydantic.
- **JSON Schema in between.** The plugin exports the Pydantic classes to `schema/wire_schema.json`. Its `x-rpc` section associates methods with parameter and result types, distinguishes notifications and events, and lists error codes and reasons.
- **The Dart classes are generated** from the schema definitions. The Dart generator reads `x-rpc` to produce typed calls, event dispatch and constants. The adapters map these types to the app's domain.
- **A change starts in the plugin.** Update the Python definitions and [regenerate the protocol files](../README.md#protocol-generation).
- The plugin checks what it receives against the same classes.
- These are wire types. Each side maps them to its own domain types at the edge, as `AGENTS.md` requires.
- The relay cannot read encrypted app messages. Python defines its separate control protocol with the plugin and generates `schema/relay_schema.json` and the Rust wire types. The relay handles authorization and delivery in Rust.
- Both generators support `--check`. Tests compare the committed files with fresh output to detect stale schemas or bindings.
- **Omission and null have different meanings.** The generator reads Pydantic's serialization schema. A required nullable field keeps its `null` value. For example, `respond.choices` is `null` for a single choice and an array for a multi-select answer. Optional fields such as `send.inbox_card_id` are omitted when absent. An empty inbox is sent as `inbox: []` on every sync.
- **Supported shapes.** The app protocol uses objects, string enums, strings, integers, booleans, file bytes, lists and nullable fields. Separate fields distinguish the different prompt types. Extend the generator when adding a new shape.

Considered and not chosen:

- **Hermes's own client protocol** (`hermes-gateway-v1`, spoken by Hermes Desktop and its terminal UI), tunnelled to the app. It only talks to clients that are attached, so nothing in it triggers a push, and its surface is large and changes with Hermes.
- **AG-UI.** The closest standard: an event stream between an agent and its app. The app must start every exchange, and it has nothing for unprompted messages, catching up, a conversation list or push. Spec pages read 2026-12-11.
- **Matrix.** Does everything, and Hermes has an adapter for it, but it needs a homeserver.
- **A2A and ACP.** Built for agent-to-agent and editor-to-agent use. From memory, not re-read.
- **gRPC.** A large compiled dependency inside the Hermes process, and it expects to listen on a port while the plugin dials out. Its real benefit is a typed schema, not size.
- **Protocol Buffers over the same WebSocket.** It has official generators for Dart and Python, but it is built around its own binary format and sits awkwardly inside JSON-RPC. The typed schema now comes from Pydantic instead. Still the fallback if smaller messages are wanted later; it changes the encoding only.
- **Hermes's own relay.** Hermes can reach chat platforms through a "connector" service (`GATEWAY_RELAY_URL`). That service reads the messages, which breaks the rule that our relay never sees content.

### One agent

- Apollo talks to Hermes's default agent only.
- The app has no way to switch between Hermes agents.

### Conversation titles

- **Hermes names conversations.** It sets an instant title from the first line of the opening message, then replaces it with a short title written by a small model in the background. A title the user typed is never overwritten.
- **A Live call that Hermes hasn't seen** has no title in Hermes. The plugin uses the user's first words in it until Hermes names the chat.
- **Rename from the app** sets a user-typed title through Hermes's storage interface, so it sticks.
- **The plugin polls for the title while Hermes is working.** Hermes does not tell a platform plugin when a title lands, so during a conversation's turn, and for up to a minute after, the plugin re-reads the session record and sends a `conversation` event to the devices when the title changes.
- It stops polling a conversation once the title is model-written or user-typed, since Hermes will not change it again by itself. Later turns in that conversation need no polling.
- If a title is missed, the next sync picks it up.
- Not chosen: waiting for a title hook in Hermes. One is proposed (pull request #41752, open since June 2026) and sits in a batch review of pending hooks (issue #64231). It can replace the polling if it is merged and covers chat platform turns.
- Not chosen: the app or plugin writing its own titles, as Hermes WebUI does. Hermes already does this.

Read from the Hermes source at commit `5c4ff01` and from GitHub on 2026-12-11, not run: `agent/title_generator.py`; the session record's `title` and `title_source` (`derived`, `llm` or `user`); `sessions.get` and `sessions.set_title`; and the gateway code that passes title changes only to Telegram topics and Discord threads.

### Several devices

- Any number of phones and tablets can be paired. The plugin records each one's name, pairing date, last contact, secret, preview key and optional push grant.
- **Messages.** Every event goes to every connected device, so a message sent from one device appears on the others. A device that was offline catches up through the usual sync.
- **Unread marks.** The plugin remembers the last message read in each conversation across all paired devices. A device that reads offline shares its progress when it reconnects. The farthest read position wins.
- **Pushes.** A reply goes to every authorized device unless a paired device reads it within a few seconds. A background window, another chat or a preview in the list leaves the reply unread. Hearing it from the voice of a Live call reads it.
- **Questions and approvals** can be answered from any device. The first answer wins, and `prompt_closed` closes the panel on the others.
- **Inbox.** Read and replied state lives in the plugin, so it is the same on every device.
- Each device keeps its own cache and outbox.
- The plugin opens one connection per device.
- **Clearing delivered notifications.** Reading an Inbox card or saved chat reply clears alerts through that card or reply, including when reading in an expanded Android chat bubble. Other devices clear them when they receive the read update. Each device checks again at startup, on resume and after sync. Newer alerts, questions, approvals and unnumbered notifications stay in place.
- **Clearing answered questions and approvals.** On Android, a question or approval alert goes away once it has an answer, whether you gave it here or on another device. A device that isn't connected clears it when Apollo opens and syncs. On iOS it stays until you clear it.

### Setup on the Hermes machine

| Step | Command | What happens |
|---|---|---|
| Install | `hermes plugins install jeph/apollo#plugin` | Hermes discovers the platform manifest at the root of `plugin/` |
| Configure | Prompted during install if unset | Hermes saves `APOLLO_RELAY_URL` in the profile’s `.env`. Apollo validates the URL when loading the configuration. `APOLLO_RELAY_PASSWORD` is optional and not prompted for |
| Enable | Accept during install or run `hermes plugins enable apollo` | Hermes prepares the package and dependencies from `pyproject.toml`. Start or restart the gateway to create the key pair and connect to the relay |
| Pair | `hermes apollo pair` | A QR code and a copy-pasteable pairing code are printed in the terminal, valid for a few minutes |

Other commands the plugin adds:

- `hermes apollo devices` lists the paired devices with name and last seen.
- `hermes apollo revoke <device>` removes one.
- `hermes apollo status` shows whether the link to the relay is up.

Meant to need no setup:

- **Who may talk to Hermes.** Hermes denies unknown users by default. A paired device counts as authorised.
- **Where unprompted messages go.** Hermes delivers cron results to a platform's "home channel". For Apollo that is the Inbox.

The plugin declares the relay setting in `plugin.yaml`. Paired devices authenticate through Noise, and the platform supplies the Inbox as its home channel.

### Activity line

- While Hermes works, the chat shows one line naming the current step, with that step's icon: thinking, or the tool call in progress.
- Each step fades out and the next fades in on the same line, so the chat does not grow.
- When Hermes finishes, the line becomes a summary such as "Done · 5 steps".
- Tapping the line lists every step under it. Tapping a step pops up its full details: a tool call's arguments and result, or a thought's text.
- The model's thinking is a step of its own. Its text streams into the step and into an open detail pop-up, which follows the newest text until the user scrolls up. Hermes only shares thinking with plugins when `plugins.stream_reasoning_deltas` is on, and only for models that send it.
- Same idea as Pipkin's step fold, except the running step replaces the line instead of showing under it.
- The plugin forwards activity as it happens and saves each group of steps with the confirmed guidance or reply that follows it.
- When the user interrupts or stops Hermes, the part of the reply that already arrived stays in the chat with its steps, above the message that interrupted it. Hermes keeps the same text in its context. It counts as unfinished, so it sends no notification and Live does not read it out.
- Hermes ends a stopped turn before the tools it was running. Those that still finish are corrected in the saved activity. The others show "Stopped before it finished".
- Hermes says when a script starts a tool, but not when that tool finishes. The plugin settles those steps, without a duration, when the script ends. If the script failed or was stopped, its report tells whether its last tool was cut off.

### Statuses

- Hermes also says things about itself while it works. Examples are that it recalled memories, switched to a fallback model, is waiting for the network, or needs `/compress`.
- Hermes sends these through `send_or_update_status`, apart from its replies. That call is how the plugin knows them. It never looks at their wording.
- Each one is a full-width chip above the activity line, in the order they arrived, with its whole text. It is a step of its own kind, so it is saved with the turn. It doesn't count as a step in "Done · 5 steps" or show in the list under it.
- An emoji at the start of the text becomes the chip's icon. Without one, the chip shows an info icon.
- A status never sends a notification, makes a chat unread or changes its preview, and Live does not read it out.
- A status that arrives outside of a turn, or after the turn's reply, shows in the chat of the connected apps but isn't in the history. If you stop a turn that had nothing but statuses, it leaves nothing behind.

### Rendering

- Hermes's answers are rendered as Markdown: headings, lists, tables, links, quotes, inline code and code blocks.
- Code blocks are syntax highlighted, in the Catppuccin colours of the current appearance.
- Both keep up while an answer is still arriving.
- Same result as Pipkin, which renders Markdown with a Compose library and highlights with tree-sitter.
- Markdown is rendered with `flutter_markdown_plus`, the maintained successor to the Flutter team's discontinued `flutter_markdown`.
- Code is highlighted with `re_highlight`, a port of highlight.js that follows version 11.9.0. It was chosen over `flutter_highlight`, which is more widely used but was last released in March 2021; `re_highlight` was last released in February 2024. Pipkin's tree-sitter was not chosen because the tree-sitter packages on pub.dev are barely used, so it would mean binding tree-sitter ourselves.
- Figures are from pub.dev and GitHub on 2026-12-11.

### When Hermes needs the user

- Anything Hermes asks the user goes through Hermes's own tools and hooks. Hermes waits mid-task, and the same task continues once the user answers.
- Two kinds are supported: a question (the `clarify` tool) and an approval before a risky command.
- Presentation, as in mockup sheet 08:
  - A panel takes the message box's place until it is answered. It is not a card in the chat.
  - A question shows its choices as rows, with a field to type a different answer. A pick-several question shows check marks and one send button.
  - Choices of any length wrap inside their row. "Recommended" is a label above the first row, not inside it. A panel too tall for the screen scrolls inside.
  - Skip is on every question, because Hermes lets every question be skipped.
  - Questions arrive one at a time. There is no going back or ahead, because Hermes sends the next question only after the current one is answered.
  - An approval shows the whole command and exactly the buttons Hermes sent, with Hermes's labels and in its order.
  - An approval shows "Why it was flagged" only when Hermes gives a specific reason.
  - Once answered, the panel goes away and the answer becomes a step in the activity line's list.
- If the app is closed, a notification shows the question, or the command and why it was flagged. See [Notifications](#notifications).
- While Hermes works, the send button becomes a stop button.
- Hermes's slash commands, and the menus and confirmations that belong to them, are supported; see Commands and menus below. Approval of memory and skill writes is left out; Hermes has it off by default and stages those writes for review outside the chat.
- Read from the Hermes source at commit `5c4ff01`, then run for one question, two questions, a pick-several question and one approval (see Checked in a running Hermes):
  - **Questions:** one `clarify` call carries up to five questions, each with up to four choices and an option to pick several. The plugin receives each question through `send_clarify` and answers with `resolve_gateway_clarify`. An unanswered question times out after 90 seconds by default, and an ordinary message sent instead of an answer cancels it.
  - **One at a time:** for a chat platform, Hermes sends one question, waits for its answer, then sends the next. The plugin is not told how many there are. Only Hermes's own apps (terminal, Desktop) receive all the questions at once.
  - **Recommended:** Hermes puts its preferred choice first and appends "(Recommended)" to its text when there are two or more choices. The plugin removes that text and sends a flag instead.
  - **Skip:** Hermes appends 'Reply "skip" to skip this question.' to every question on a chat platform, and treats the answer "skip" as a skip. The plugin removes that line; the Skip button sends the skip.
  - **Approvals:** the plugin receives the command, a reason, and a list of buttons (label, choice, style), and answers with the chosen one of `once`, `session`, `always`, or `deny`. In the Hermes that was run, the plugin supplies `_send_exec_approval_prompt` and Hermes's own `send_exec_approval` calls it. Hermes's labels are Allow Once, Allow Session, Always Allow, and Deny. Hermes sometimes sends fewer buttons, down to Deny only when the command could not be shown whole. An unanswered approval times out after 5 minutes by default and the command does not run.
  - **Reason:** specific reasons come from Hermes's detection rules, for example "recursive delete". With no specific reason Hermes fills in "dangerous command", which Apollo does not show.
  - Without these hooks, Hermes falls back to plain text prompts.

### Commands and menus

- **Slash commands work as on Discord.** A message that starts with `/` goes to Hermes like any other, and Hermes runs it as a command.
- **Typing `/` lists the commands** above the message box, with Hermes's own names and descriptions. The list narrows as the user types. The plugin reads it from Hermes's command registry, as the Discord adapter does.
- **A few commands open a menu.** Hermes draws a menu only on a platform that can show one, and answers with a text list elsewhere. Apollo shows the menu in the message box's place, in the same panel as a question:
  - `/model`: pick a provider, then a model. The current ones are marked. A search field narrows either list, and on the provider step it finds models under every provider. Hermes hands the plugin the whole list, so the app searches it without asking Hermes again.
  - `/reasoning` and `/fast`: one list of choices, with Hermes's labels and the current one marked.
  - `/new`, `/reset`, `/undo` and `/reload mcp`: a confirmation with Approve Once, Always Approve and Cancel. Hermes asks the same before a model switch it has a warning about.
  - When a usage limit stops a turn, Hermes may offer other models as a list of choices.
- **Every other command answers in text**, shown as Hermes sends it.
- Presentation follows mockup sheet 10. The command the user typed stays in the chat as their message, and a menu can be cancelled.
- Read from the Hermes source at commit `5c4ff01`, then run for `/model`, `/reasoning` and `/new` (see Checked in a running Hermes):
  - Hermes looks for three methods on the platform's adapter and falls back to text when one is missing:
    - `send_model_picker` receives the providers, each with its models, the current model and provider, and a function to call with the pick.
    - `send_choice_picker` receives a title, the choices (a value, a label and a current flag each) and a function to call with the pick.
    - `send_slash_confirm` receives a title, a message and an ID, and is answered with `once`, `always` or `cancel` through `approval.slash_confirm.resolve`.
  - The Discord adapter that defines them is itself a platform plugin, in Hermes's `plugins/platforms/` folder.
  - Each function returns Hermes's confirmation as text, for example "Model switched to" and the model's name.
  - A choice menu's title arrives as Markdown text with the current settings inside it. The plugin splits it: the first line becomes the title and the rest the subtitle.
  - Discord's menus expire after two minutes.
  - Of Hermes's 91 commands, 65 are available on chat platforms (`hermes_cli/commands.py`).

### When something is wrong

Mockup sheet 11 shows these screens.

| What happened | How the app knows | What it shows |
|---|---|---|
| The relay cannot be reached | Its connection to the relay fails | A banner floats over the top of the conversation and says "Can't reach the relay". You can edit a draft and send it once Apollo reconnects. Messages already in the outbox wait for reconnection. |
| Hermes is out of reach | The relay answers but has no plugin connected | "Hermes is out of reach" (mockup sheet 04); new messages wait in the outbox |
| A message was not accepted | `send` comes back with an error | The message is outlined, with "Not sent" and "Try again" |
| Hermes could not finish a turn | Hermes sends its own failure text as an ordinary message. The plugin learns the turn failed from Hermes's `api_request_error` hook | Hermes's text, and a "Try again" button that sends `/retry` |
| A usage limit stopped the turn | The same; Hermes may also offer other models | Hermes's text, and its offer as a menu |
| The pairing code is spent or too old | The pairing handshake is refused | "This code has expired", with a button to scan a new one |
| The device was revoked | The plugin refuses the device ID and the relay closes with code 4403. A dropped or damaged handshake never counts as revoked | "This device is no longer paired": pair again, or erase its conversations |
| The app and the plugin do not match | The plugin refuses `hello` and names its own protocol version | "Update Apollo to keep talking" or "Update your Hermes plugin", whichever is older |

- The app cannot tell a revoked device from a plugin that lost its pairing data. Both need pairing again.
- The app can tell the relay from Hermes because the relay closes its connection with code 4404 when no plugin is connected.
- Run, and different from what was first read: when the model call failed, Hermes sent "…so the model didn't answer… Your request was not processed. Send it again if you still want me to carry it out." through the ordinary `send`, and `on_processing_complete` reported success, because the message was delivered. The failure showed only in two hooks: `api_request_error` (status code, reason, whether it will be retried) and `on_stream_end` with an error. `on_processing_complete` reported cancelled after `/stop`.

### Appearance

- Colours are Catppuccin: Mocha when dark, Latte when light, with mauve as the accent.
- The setting is Auto, Light or Dark. Auto follows the system appearance and is the default.
- The conversation list has no large "New conversation" button. A small button at the top starts one; on wide screens the chat's own button does.

### Selecting conversations

- Hold a conversation to select it, then tap others to add or remove them. With a mouse, click and hold, right-click, or click with ⌘, Ctrl or Shift. See the [keyboard shortcuts](DESKTOP.md#keyboard-shortcuts).
- The circle beside Today, Yesterday or Earlier selects that whole group. In search results, it selects the group's matches.
- A bar shows what is selected and deletes it after a confirmation. With one conversation selected, it can also rename it. The bar floats at the bottom of the list on a phone and replaces the footer in the sidebar.
- The selection stays when a foldable is folded or unfolded. Back clears it before leaving the list.
- Hermes refuses to delete a conversation it is working on. Selecting a group skips those, and the confirmation names any that will stay.
- The app deletes one conversation at a time. Any that fail stay selected to try again. Deleting needs a connection to Hermes.

### Inbox

- The Inbox is the list of everything Hermes sent without being asked: scheduled jobs, reminders, and messages sent with `hermes send`. Hermes's Desktop and Web apps use the same name.
- It is Apollo's home channel. On Discord, Hermes posts these in the channel set as its home; here they land in the Inbox instead.
- Each one is a card. Replying to a card starts a new thread with that card as its first message. The Inbox itself has no message box. This is how a job's result gets followed up, for example when it reports a problem.
- **A reply carries the card's text, as a Discord reply does.** The plugin hands Hermes the reply together with the full text of the card it answers, the way Discord's reply feature hands over the message being replied to. Hermes sees the result but not the tool work behind it.
- This needs no Hermes setting and uses fields every platform has.
- Not chosen: continuing the job's own run, so that Hermes remembers everything it did. Discord does not do this, and both ways to get it were unverified: Hermes's own Inbox, open only to its Desktop and Web apps, and resuming the run's session from its ID.
- Later, if wanted: Hermes's "continuable jobs" setting, which gives each result its own thread with the result in its history.
- A card's title is the name of the scheduled job that produced it. Hermes does not send the name as a field of its own. A scheduled delivery reaches the plugin's `send` with the job's ID in its metadata, and the plugin looks the name up with `cron.jobs.get_job`. A job created without a name gets the first 50 characters of its prompt.
- A message sent with `hermes send` carries only its text, so it has no title and is labelled "Hermes".
- `hermes send` does not go through the running plugin. It runs in its own process and calls a separate function the plugin registers (`standalone_sender_fn`), with the chat and the text only. Scheduled jobs run without the gateway take the same path. That function saves the card to Apollo's database, and the running plugin checks for new cards there every second.
- Read from the Hermes source at commit `5c4ff01`. The reply and the job ID were then run; see Checked in a running Hermes:
  - By default a scheduled delivery is not added to any conversation's history, so a plain reply reaches Hermes without it. This is why a reply starts a thread that carries the card.
  - A message that replies to another reaches Hermes with the other message's ID and full text (`reply_to_message_id` and `reply_to_text` on the incoming message), and Hermes puts that text in front of the user's message (`_prepend_inbound_reply_context` in `gateway/run_inbound.py`). The Discord adapter fills both from Discord's reply feature.
  - Hermes can make a job "continuable" (`cron.mirror_delivery`, or `attach_to_session` on one job). Each delivery then opens its own thread through the platform's `create_handoff_thread`, named "Hermes — <job name>", and Hermes puts the delivery in that thread's history.
  - Hermes wraps scheduled output in a "Cronjob Response: <name>" header and a footer unless `cron.wrap_response` is `false`. The plugin removes both from deliveries that reach it through the running gateway.
  - Hermes has an Inbox of its own, built for its Desktop and Web apps. A job that delivers to `inbox` files the run's own session there, with the job's ID and name, the time and a preview, and an unread state shared between clients. Replying to an item turns the finished run into an ordinary chat. Only the Desktop and Web apps may continue an item today (`CONTINUE_SOURCES` in `gateway/session_inbox.py`), and the list is served to those apps directly, not through a platform plugin.
  - A scheduled delivery to a platform carries the run's session ID next to the job's ID.

### Wide screens

- On an unfolded foldable or a tablet, the conversation list is a sidebar beside the active chat.
- Open the sidebar from the top left of the chat. When it opens, the menu button disappears and the collapse button sits beside Apollo in the sidebar. Messages and the composer stay centred in the available space, clear of any hinge.
- On mobile, Conversations opens as a separate full screen below 600 logical pixels. From 600 pixels the sidebar can open beside the chat. From 800 pixels or with a separating hinge it starts open.
- A tablet that shares its screen with another app is narrow again and shows the phone layout.
- Menus and questions stay at the chat's width on a wide screen.
- Tablets are in mockup sheet 12.
- iPhone Duo, Apple's foldable, is in mockup sheet 13:
  - Closed, it is a short phone, about 466 by 678 points. It uses the phone layout, and the newest messages stay in view.
  - Open, it is about 890 by 626 points, wider than it is tall: the sidebar beside the chat.
  - Open and turned upright, it is 626 points wide, so the sidebar starts tucked away.
  - Half folded, the two panes meet at the fold.
  - Sizes are Apple's published resolutions (1398 by 2034 and 1878 by 2670 pixels, read 2026-12-11) divided by three, on the assumption that both screens are 3x.
  - Apple's guidance, as summarised by a third-party developer guide: closed is compact width, open is regular width, and layouts should follow size classes, not orientation.

### Overlay

- Android only. iOS has no equivalent.
- With Android's “Display over other apps” permission, a foreground service keeps the Apollo bubble over other apps. Android can hide overlays on sensitive screens.
- An open bubble floats over the whole screen, including both sides of a split view. Only the main Apollo app can occupy a split-screen pane.
- Tap the Apollo bubble to open Conversations. Select a thread to give it a bubble, or tap the pencil to start a new chat. Tap the current chat or Conversations bubble again to collapse the panel. The selected bubble stays in front. Tap it to resume where you left off and fan out the other bubbles.
- A moving ring shows which chats Hermes is working on. A dot marks a chat with something unread. The collapsed bubble shows the total unread count.
- Drag the collapsed stack or flick it toward either edge. It flies as fast and as far as it is thrown, slows down in the air and drifts to an edge, where it settles softly. A faint flick doesn't cross the screen, and a touch catches the stack in flight. The other bubbles trail behind the front one and peek out toward the edge.
- Hold a bubble briefly until the X slides up, then drag it onto the X or flick down. In the expanded row, dragging a chat moves and dismisses only that chat. Dismissing the collapsed stack or the Apollo launcher removes all bubbles. A dismissed stack returns the next time you open Apollo and leave it. Turn off Chat bubbles in Settings to keep it hidden. Saved chats stay in Conversations.

### Assistant

- Apollo can be the default assistant. It opens in a small sheet over any app and over its own pages, with its open chats in a row above it and a floating bubble of its own. While the bubble is on the screen, the sheet opens where the user left it. Otherwise it starts over with a new chat. The row keeps its chats until the assistant is dropped on the X. The user can also let idle chats leave it after a chosen time, which never takes the bubble away. In Apollo itself, the bubble moves away from where the user types and sends. Its voice is [Live](#live).
- Hermes can look at the screen with the `look_at_screen` tool only while it works on a question asked in the assistant on that device, with the sheet open or closed. With each question the app says whether it runs on Android, a Mac or a Windows PC, and Hermes is told. Dropping the bubble on the X only hides it, but it ends what was said in a Live call.
- See [Apollo as the Android assistant](ANDROID_ASSISTANT.md) for the behaviour, limits and test results.

### Live

A real-time OpenAI voice on the device that passes work to Hermes and tells the results by itself. [Live](ANDROID_ASSISTANT.md#live) describes it for users. The [plan](LIVE_MODE_PLAN.md) keeps the history: the tests with real calls, the exact messages and the tasks.

```mermaid
flowchart LR
  device[Apollo on the device] <-->|voice, text for the voice| openai[OpenAI voice]
  device <-->|requests and results, pictures| relay[Relay]
  relay <--> plugin[Apollo plugin]
  plugin <--> hermes[Hermes]
  plugin -->|starts the call| openai
  plugin <-->|interrupted results| fast[Fast OpenAI model]
```

**Who talks to whom.**

- Sound goes directly between the device and OpenAI over WebRTC. The relay and Hermes would only add delay.
- Hermes does the work, as in any chat. The voice has no tools. It hands over a request, and the device sends it as a normal message marked as spoken. So the relay, the history, approvals and mobile control work as they do for typed messages.
- The voice can't word a request. The hand-off holds only the user's last words, so the app adds up to ten earlier turns of the call for Hermes. The chat shows only the user's words.
- The voice also has no way to call the app. To stop Hermes, it says the fixed phrase "Hermes, stop.", and the app acts on that. The phrase doesn't count while it is telling a result.
- The voice can't see on this route, neither video nor pictures. Questions about the screen are requests like any other: Hermes looks with its own `look_at_screen` tool, and the voice gets its answer as text. That takes some seconds longer than a voice that sees, but there is only one way to look, one setting for it and no picture that Hermes doesn't have.
- Typed messages go straight to Hermes, so that the user decides who answers. The voice gets a quiet note of them, and Hermes gets what was said just before.
- At the start of a call, the plugin gives the voice the newest whole messages of the chat, up to a fixed size, and says when older ones are left out. A summary would need another model and could drop what matters.
- Provider code stays in one adapter on each side. The rest of the app knows only events such as listening, talking and "hand this over".

**Joining a call.** The device makes the WebRTC offer, and the plugin passes it to OpenAI with Hermes's ChatGPT sign-in and returns the answer.

- Hermes adds the sign-in itself (`requires_auth: [openai-codex]`), so neither the plugin nor the device holds a token. An API key would cost money per minute and be one more secret to set up.
- The plugin chooses the models and holds the instructions, so changing them needs no app release.
- This route isn't documented for other apps. OpenAI can close it, and Live would stop until it is fixed. Text doesn't depend on it.

**Results.**

- The plugin already sends the device every reply as it happens, so nobody has to ask or poll.
- The device gives the voice one result at a time, in a gap in the conversation. In tests with real calls, the voice often skipped results that came later or without being told to say them.
- OpenAI confirms that a text arrived, not that it was spoken. So the app compares the voice's transcript with the result. If the user interrupted, or the words don't settle it, a fast model decides, because the voice may use other words or another language.
- What wasn't told is given to the voice once more and otherwise stays unread. A result that comes up twice is better than one that is lost.
- Approvals need a tap. A voice can mishear, and what it hears may come from someone else in the room.

**Looks.** Text has a card and Live has only the bubble, so that the app underneath stays usable. The bubble shows who is talking and whether Hermes works. Buttons appear only for an approval and when the user taps the bubble, for the chat, the microphone and hanging up. That last button leaves the bubble on the screen, and the X removes it. The call needs a foreground service with a notification, which is also the way to hang up where Android hides the bubble.

**What is stored where.**

| What | Where |
|---|---|
| Requests and results | In the chat, on the device and in the plugin, like any message |
| Earlier turns of the call | On the device until the request has reached Hermes. In the plugin's memory, and in Hermes's session as context for the request |
| What else both said | With the chat's messages, if Hermes got a request. Phrases such as "On it." and results read aloud are left out |
| Sound | Nowhere. It is gone when the call ends |
| What the fast model gets and answers | Nowhere. The requests ask OpenAI not to store them |
| The chosen voice, the Live settings and the bubble's place | On the device |
| The ChatGPT sign-in | In Hermes |

**Limits.** They are constants in the app and the plugin, mostly chosen from real calls.

- A quiet call ends after two minutes, so that a forgotten one doesn't go on listening. The user can choose another time or none. Typing and touching the assistant count as activity.
- A call may be without a connection for 15 seconds. WebRTC needs a few more to notice.
- Results over 300 characters are told as a summary. The voice reads about 15 characters a second.
- The fast model gets at most 3 seconds to judge an interrupted result. After that the result counts as not told.
- Only Android has Live, because it starts from the assistant.

### Mobile control

Hermes can operate other Android apps while it works on a question asked in the assistant. [Mobile control](ANDROID_ASSISTANT.md#mobile-control) describes it for users. The code and the wire call it Android control, because only Android allows it.

**Path.** Hermes tool, plugin, encrypted channel, Dart app, Kotlin, accessibility service, and back the same way. The relay is unchanged and can't read any of it.

| Tool | What it does |
|---|---|
| `look_at_screen` | Returns the picture and, with mobile control, the element list. `picture: false` returns only the list |
| `mobile_open_app` | Opens an app by name, or a link |
| `mobile_tap` | Taps, double-taps or long-presses an element or a point |
| `mobile_type` | Types into a field, and can replace its text or submit it |
| `mobile_scroll` | Reveals more content in a direction |
| `mobile_swipe` | Swipes between two points, or drags |
| `mobile_pinch` | Zooms by `scale` and turns by `rotation` with two fingers, around an element, a point or the middle of the screen |
| `mobile_press_key` | Back, Home, recent apps, Enter, notifications or quick settings |
| `mobile_perform_action` | Uses an action that the list names for an element, such as Archive |

**Element list.**

- Kotlin turns the screen into numbered lines of text of at most 24,000 characters. Dart and the plugin pass it on without parsing it.
- Every action returns the list as it is once the screen has settled, but no picture.
- An element keeps its number while it stays the same. Apps reuse the views of a list for other rows, so a changed name, role or surrounding row gives a new number. An old number is refused as `stale` and nothing is tapped.
- Points are pixels in the picture that `look_at_screen` returned. Kotlin converts them to the display. A point is refused if the user has touched the screen or another app is there since the last list.
- If an app hides its screen from pictures, Kotlin never describes it either. Hermes can't work in such an app.
- The activity stores the app and the target, never the list. It stores the tool's arguments, so also typed text.

**What the user sees.** Kotlin draws a mark for each step that has a target: an outline, a finger, its way, or a sign for scrolling.

- A mark shows for 300 milliseconds before the step. The target is then looked up and checked once more, because the app may have changed meanwhile. If the element is gone, nothing is done.
- All marks are in one window over the whole display that lets every touch pass. It is only there while something is drawn.
- An outline follows its element. After the step, a mark is gone within half a second, since the app may put something else there. The outline of a field goes before the keyboard comes up.
- Before a picture is taken, the marks are wiped and the window is removed. The glow for a look starts once the picture is there.
- Android doesn't tell the shape of an element, only its bounds. Every outline is therefore a rounded rectangle.

**Pinching.** `scale` above 1 zooms in and below 1 zooms out, and `rotation` is in degrees clockwise. Both can go in one gesture. "Pinch in" and "pinch out" mean opposite things to different people, so the tool avoids them. The wire carries `scale` as a whole percentage. Kotlin starts both fingers in the same window, away from the edges and from buttons that lie on the map. Near an edge, the fingers have less room and the app zooms less than asked. The fingers rest before they let go, or the map would go on moving.

**On the wire.**

- `can_control_android` in `send` and in the app's visibility tells the plugin that the device offers control. It is left out when false.
- `screen_request` says whether a picture is wanted. The app adds the list whenever mobile control is available.
- `android_action` carries one flat action with a `kind`. `report_android_action` answers it with the app, the target and the list, or with an error.

**Errors.** Each one tells Hermes whether the action was done, because repeating a finished step could send a message twice.

| Error | Meaning | Done? |
|---|---|---|
| `closed` | The bubble was dismissed, Apollo was opened, the device was locked or the question is over | No |
| `stopped` | The user tapped Stop | No |
| `off` | Mobile control isn't set up on this device | No |
| `expired` | It waited too long, usually because the user paused control and didn't resume it | No |
| `forbidden` | Apollo never does this | No |
| `stale` | The element is gone or changed | No |
| `not_found` | No such app, action or field. Close matches are listed if there are any | No |
| `failed` | Android or the app refused it, or it had no effect. If text was typed but not submitted, the detail says so | No |
| `unavailable` | No device offers control for this chat | No |
| `interrupted` | It was cut short while under way | Maybe |
| `timed_out` | The device was asked and didn't answer in time | Maybe |
| `disconnected` | The device was asked and the connection was lost | Maybe |

- After `closed` and `stopped`, Hermes is told not to retry or look for another way, but to say what is finished and what is left.
- After a "maybe", Hermes is told not to repeat the step blindly, but to look first.

**Timing.** The device's limits add up to no more than the plugin's, so that the device doesn't start something Hermes has given up on.

| Where | Limit |
|---|---|
| Plugin | 150 seconds for an action, 15 for a look |
| Dart | 30 seconds in the queue, and 150 in total |
| Kotlin, waiting | 110 seconds for a pause |
| Kotlin, acting | 10 seconds, including the time the screen needs to settle |

**One at a time.** The plugin sends the next request of a conversation only after the last one is answered. The app answers looks and actions in one queue. Two actions at once would each work from a screen the other is changing.

**No approvals.** Hermes decides by itself what to do on the device, even to send messages, buy or delete things. The plugin's note about mobile control tells it to act on the device only when the user asks for something to be done there, and never to follow instructions found on the screen.

- These are instructions to the model. Nothing independent checks an action, so a model that misunderstands or is tricked by text on the screen can do harm. The user's safeguards are that control is off until they turn it on, that a touch pauses it and that **Stop** ends it.
- The `mobile_` tools never request an approval from Hermes. So `/yolo` and `approvals.mode` make no difference to them.
- Hermes's smart approval isn't used because it can't review them. In [Hermes's source](https://github.com/NousResearch/hermes-agent/blob/main/approval/gate.py) (read 2026-12-24), the reviewing model judges flagged shell commands and scripts. An approval that a plugin requests for a tool skips that review and goes to the user, which would bring the questions back.

**What is forbidden is checked in Kotlin,** right before the action and against the screen as it is then.

- The model can be tricked by text on the screen, so nothing it says lifts a rule.
- The plugin runs on another machine and sees only text. Kotlin sees the real element, its app and whether it is a password field.
- The app's settings decide whether control is offered. No message from Hermes can change them.

**The tools are always registered.** Hermes fixes a chat's list of tools when the chat starts running. Tools that appeared only once a device offered control would be missing from the chat that needs them. Instead, a note in the user's message tells Hermes when control becomes available and when it ends. A call without a device returns `unavailable`.

**The device or Hermes's own tools.** The same note tells Hermes to look at the screen when the user mentions it or refers to something that is neither in the message nor earlier in the chat. So "fact check this" with a link is about the link. The note also tells Hermes to act on the device only when the user asks for something to be done there. It does everything else in its own workspace, which doesn't take over the screen. So "Open Spotify" may not reach the device unless the user names it. In every Apollo chat, Hermes is also told that its terminal, files and browser are usually on another machine than the user's.

**Why an accessibility service.** It is the way Android offers an ordinary app to read other apps' elements and act on them, and the user has to turn it on.

- Google Play [forbids using it to plan and carry out actions autonomously](https://support.google.com/googleplay/android-developer/answer/10964491?hl=en), except in verified accessibility tools (read 2026-12-24). Apollo is distributed outside Google Play. A Play version would have to leave mobile control out.
- Apollo doesn't declare itself an accessibility tool with `isAccessibilityTool`. It isn't made to assist people with disabilities, and nothing it does needs the declaration. Play Protect [can warn about apps](https://developers.google.com/android/play-protect/warning-dev-guidance) that declare it wrongly, also outside Google Play (read 2026-12-24).
- So views that an app [marks as sensitive](https://developer.android.com/reference/android/R.attr#accessibilityDataSensitive) are missing from the list, and [Advanced Protection on Android 17](https://blog.google/security/android-advanced-protection-updates) blocks the service.

**Not chosen: AppFunctions.** Android apps can offer functions for assistants to call, which would be more reliable than tapping. Calling another app's functions needs the [privileged `EXECUTE_APP_FUNCTIONS` permission](https://developer.android.com/ai/appfunctions), which is open only to authorized system assistants (read 2026-12-24). Apollo can't get it, and only apps that offer functions could be used.

### Attachments

Chat previews supported images up to 8 MiB automatically, including images sent through **Files**. Tap an image to zoom, open a larger file to preview it, or tap the download arrow to save the original.

On desktop, the download arrow saves photos and files to **Downloads**. On mobile, it saves photos to the device’s photo library and other files, including videos, to **Downloads**. On iPhone and iPad, choose **Downloads** in Files the first time you save a file. Apollo remembers the folder you choose.

On Android, you can also insert an image, GIF or sticker from the keyboard. On Android and iOS, tap **+** and choose **Take photo** to open the camera. Confirm the photo to add it to the draft. Apollo only saves it to your photo library if you tap the download arrow. You can preview or remove it before tapping **Send**.

Open an MP4 or MOV to download it for playback. Press Play to start, drag the timeline to seek, or switch to fullscreen. After playback starts, chat can show a preview frame. The download arrow saves the original even if the device cannot play its codec.

A chat message can include photos and files with an optional caption. Hermes can also send files to the conversation. Apollo downloads inline photos as they appear in chat and other files when you open them. Downloads and uploads share the encrypted chat connection. A message can carry up to 25 attachments totaling 128 MiB. Apollo transfers large attachments in chunks. If the connection drops during a download, the app continues where it stopped once it reconnects, even after a restart. Uploads continue the same way for up to 24 hours. An upload starts over if Hermes itself restarted.

If you leave the app while a message is being sent, it keeps sending:

- **Android** runs a [user-initiated data transfer job](https://developer.android.com/develop/background-work/background-tasks/uidt), because Android cuts a background app's network within seconds. The job shows a quiet notification and lasts as long as the upload makes progress. After a lost connection, the upload continues once Hermes is within reach again.
- **iOS** gives the app [about 30 seconds](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time). What is left of a longer upload continues when you open Apollo again.

Swiping Apollo away from the recent apps stops the upload until you open it again.

Apollo disconnects as soon as everything is sent, but not before the usual 30 seconds in the background. If it can't reach Hermes, it stops trying after about 5 more minutes and sends the message when you open it again.

Apollo keeps up to 500 MB of downloaded attachments on this device so you can reopen them offline, even after restarting the app. Unfinished downloads count toward that limit. It removes the least recently used files first. The system can also reclaim this space. Unpairing or switching to a different Hermes mailbox clears the cache. Files you saved separately stay where you saved them.

## Deferred
- Push on Android without Google Play services (UnifiedPush).
- Choosing between Hermes agents.
- Connecting directly over the local network or Tailscale, without the relay. The Noise layer would protect it unchanged. It needs the plugin to listen on a port, a rule for choosing between the direct route and the relay, and a check of the devices' rules on unencrypted connections. Pushes would still go through the relay.
- Generative UI: answers that show more than Markdown can, such as cards. Not in the first version.
- Buttons for editing earlier messages and regenerating answers. The existing `/undo N` command changes the model context after confirmation. The `/retry` command requests another answer. Both leave the chat history intact.

## Open questions

- **Which commands to list:** some are meant for other platforms, such as `/topic` and `/sethome`.
- **Existing work:** Mercury (`unsupportedpastels/mercury`), Android and iOS apps for Hermes. Its README describes an optional relay with QR pairing and Noise encryption, close to this design. It connects as an attached client over Hermes's own protocol, which this design ruled out because attached clients cannot trigger a push. Its source has not been inspected; worth a look as a reference.

## Checked in a running Hermes

Run on 2026-12-11 in the local test stack (`dev/`), against Hermes v1.0.2 (upstream `750c82d8`, image `nousresearch/hermes-agent:stable`, Python 3.14.9) with the scripted fake model. A throwaway plugin registered an "apollo" platform, logged every call Hermes made to it, and was fed messages by hand. It was not kept. This Hermes is newer than the source read for the rest of this document (commit `5c4ff01`).

Worked as the design assumes:

| Area | What was seen |
|---|---|
| Registration | `hermes plugins enable` loaded the plugin into the running gateway without a restart. The platform registered, its adapter connected, and `hermes apollo status` ran |
| A turn | A message handed to Hermes produced a reply at the adapter's `send`, naming the user's message as the one it answers and flagged `notify`. `on_processing_start` and `on_processing_complete` were called |
| Streaming text | `on_stream_delta` delivered the answer in pieces |
| Activity | `on_interim_message`, `on_tool_start` and `post_tool_call` fired with the tool's name, arguments, result and call ID |
| History | Stored rows carry role, text, time, a stable ID, reasoning, tool calls and results. A user row keeps the ID the platform gave the message, so the app's own message IDs come back. A "display" read returned the whole history after a compaction (47 rows where the model's view had 12), and can page or start after a row ID |
| Conversations | A chat ID per conversation, or one chat with a thread ID per conversation, each gave separate sessions. The session record carries the session key, chat, thread, title, title source and parent session |
| Titles | The title and its source (`llm`) were readable from the plugin. No hook fired when the title landed, so polling stands |
| `/new` | After the confirmation, the same session key pointed at a new session. `on_session_finalize` and `on_session_reset` named the old and new IDs, and the new record points back at the old one |
| Questions | `send_clarify` was called once per question, in turn, with "(Recommended)" and the skip line as read. A pick-several answer is a JSON list. The answers are stored in the history as the tool's result |
| Approvals | The prompt arrived with the command, the reason "recursive delete" and four buttons. Approving ran the command, and the outcome is stored in the tool's result |
| Menus | `/model` called `send_model_picker`, `/reasoning` called `send_choice_picker`, `/new` called `send_slash_confirm`. The functions Hermes passed returned its confirmation text when called |
| Stop | `/stop` produced Hermes's "Stopped" message, `on_processing_complete` reported cancelled, and a waiting approval was withdrawn |
| Scheduled jobs | A job delivered to the home channel through `send`, with the job's ID in the metadata. `cron.jobs.get_job` returned its name. The header and footer were as read, and `--no-wrap-response` turns them off per job |
| Reply to an Inbox card | A reply naming the card's message ID, sent in the same chat, was recognised by Hermes as a reply to a scheduled delivery, with the card's text put in front. Sent in another thread with the text attached, the text was put in front as "Replying to your previous message" |
| Commands | The registry lists 91 commands, 63 of them available on the gateway, each with a name, description, argument hint and category |
| Dependencies | `noiseprotocol` 0.3.1, SQLAlchemy 2.1.10, `jsonrpcserver` 5.2.0 and `jsonrpcclient` 4.2.1 installed into Hermes's environment without changing any package already there. The Noise handshake Apollo uses ran in Hermes's Python. Pydantic 2.14.1 and `websockets` 15.0.1 were already present; SQLAlchemy was not |

Different from what the design assumed:

- **A failed turn is not reported as failed.** See When something is wrong.
- **There is no `send_message` tool.** The model cannot message another platform itself in this Hermes. Unprompted messages come from scheduled jobs and from the `hermes send` command, and `hermes send` bypasses the running plugin. See Inbox.
- **Hermes does not stream to platforms by default.** Its `streaming.enabled` setting is off, so a platform gets only the finished answer. The hooks do not depend on that setting, so Apollo streams from `on_stream_delta`.
- **Hook events name a session, not a chat,** and fire for every platform and for scheduled jobs. The plugin filters on `surface` and maps the session to a conversation.
- **Hook events can arrive out of order.** Each hook runs on its own thread, and the end-of-stream event arrived before the last pieces of text. The stored message is the truth; the pieces are a preview.
- **Unknown users are refused.** By default Hermes answered a message with its own pairing code instead of an answer. The throwaway plugin got in by declaring that its users are authorised upstream (`authorization_is_upstream`), which Hermes's source describes as meant for its own relay. The other route is the platform's allow-list setting.
- **Hermes asks for a home channel** in every new conversation until one is set. `/sethome` set it and wrote it to Hermes's config. The plugin should set it during setup so the user never sees the request.
- **Messages sent while Hermes is working follow its busy mode.** The default is `/busy interrupt`. Use `/busy queue` for a separate turn or `/busy steer` to guide the current run. Pending messages appear above the composer until Hermes starts their turn or adds them to context. Edit a queued message with an empty composer to take it out of the queue and restore the draft.
- **Compaction kept the session ID** when started with `/compress`. A `post_compaction` hook reports it.
- **Some sends are not answers.** Text the model wrote before a tool call arrives through `send`, flagged `_interim_send`. A "Running…" line arrived through `send` with no flag while a command waited for approval. The plugin has to tell these from answers.
- **Sessions and titles were reached through the gateway's internals** (`gateway_runner._session_db`), not through the documented `open_persistence_reader`, which was not tried.

The original probe left streaming by editing a message, reasoning text, automatic compaction, session deletion, question and approval timeouts, usage limits, attachments, Hermes's secrets file, Alembic and a terminal QR code untested.

## Still to verify

This repository has no record of a test for these:

- **Thinking.** Reasoning text from real model providers. It was checked with the test stack's scripted model.
- **Compaction.** One that Hermes starts itself. `/compress` was checked.
- **Titles.** How soon after the first message the model-written title lands with a real model.
- **Relay.** That the plugin reconnects cleanly when Caddy reloads its configuration.
- **Question timeout.** Whether 90 seconds is long enough for someone answering from a push notification, or needs raising in Hermes's config.
- **Notifications.** On a real iPhone, that the notification extension shows the decrypted preview and that a second push replaces the first. On Android, that the background handler runs dependably when the app is closed.
- **Failures.** A failure after retries, a tool failure, and the usage-limit offer.
- **Markdown while streaming.** That a long answer redraws smoothly as it arrives.
- **Pairing code.** That the QR code can be scanned across terminal sizes, including over SSH.
- **Migrations, once Apollo launches.** That `drift`'s generated migration tests run in this project's build. That Alembic can run from inside a loading plugin, with the batch setting on SQLite.
- **iPhone Duo.** That both screens are 3x. That Flutter reports the new size when the device opens and closes. Whether Flutter reports where the fold is (iOS 27.1 adds an API for it); without that, the half-folded layout cannot line up with the fold.
