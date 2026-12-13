# Apollo Incremental Build Plan

## How to Use This Plan

This file is a **general guideline** for building Apollo incrementally in small, focused, single-component commits.

- **One numbered item = one task.** Work through tasks in dependency order (see ordering notes at the bottom where tasks are independent) on a loop.
- **Per-task loop:** For every individual task:
  1. Create a **new, dedicated `git worktree`** for the task.
  2. Review `AGENTS.md` at the start of the task so all rules, checks, and conventions are fresh in mind.
  3. Implement the task using the codebase, `docs/DESIGN.md`, `docs/mockups/`, and `AGENTS.md` for context.
  4. Run full verification per `AGENTS.md` (static checks, unit tests, and end-to-end proof with realistic edge cases) and clean up ephemeral verification resources (`apollo-dev` stacks, simulators/emulators, processes).
  5. Run the read-only `AGENTS.md` compliance review subagent (skipped only for pure documentation changes, per `AGENTS.md`) and fix any genuine findings in the task's changes (re-verifying after fixes).
  6. Mark the task complete (`- [x]`) in `PLAN.md`.
  7. Commit (unsigned, Conventional Commits), integrate onto the branch, and **push** to the remote once confident the changes are correct.
  8. Delete the task's `git worktree` (and temporary branch), then start the next task in a fresh worktree and repeat.
- **Track progress here only.** Keep `PLAN.md` up to date with which tasks are done (`- [x]`) and which remain (`- [ ]`). Do **not** edit `docs/DESIGN.md` or other files in `docs/` to track task progress.
- **No context notes or decision logs in `PLAN.md`.** Do **not** use `PLAN.md` to record implementation notes, rationale, or decision commentary. The **codebase** and **`docs/DESIGN.md`** (with `docs/mockups/`) are the only sources of context; `PLAN.md` holds only the task list and completion checkboxes.
- **Update the plan or design when reality changes.** This plan is a living guide, not a rigid script:
  - If a task no longer makes sense as written (already covered, needs reordering, needs splitting, or requires a missing prerequisite), update `PLAN.md` to reflect the real sequence.
  - If implementation reveals that part of `docs/DESIGN.md` no longer makes sense or is inaccurate, update `docs/DESIGN.md` so the design stays true.
  - Minor adjustments off-script are fine to handle directly; **for larger scope, architectural, or direction changes, confirm with the user first.**

**Wire-schema convention (Phases 3–6):** When a `plugin` task introduces or modifies wire calls/events, it updates the Pydantic models and exports the JSON Schema; the following `app` task regenerates `*.g.dart` via `quicktype` and implements the client side.

---

## Phase 1 — Encrypted Pipe

- [x] **1. `relay` — WebSocket mailbox routing**
  Control WS for plugin registration by `mailbox_id`, JSON-RPC signal to plugin when an app connects, per-app data WS bridging opaque binary frames, and an explicit close/error code when no plugin is registered.
- [x] **2. `plugin` — Secrets store, keypair & outbound relay client**
  Generate/persist permanent X25519 keypair + paired-device store (outside SQLite so alpha schema resets never unpair phones), derive `mailbox_id`, maintain reconnecting control WS to `relay`, spawn per-app data WSs, and add `hermes apollo status`.
- [x] **3. `plugin` — Noise E2E session & frame chunking**
  `Noise_NKpsk0_25519_ChaChaPoly_SHA256` via `noiseprotocol` plus framing/chunking for payloads over Noise's 65,535-byte limit; verified against the published `cacophony.txt` test vectors and refusal cases.
- [x] **4. `app` — Noise E2E session & frame chunking**
  Dart `cryptography` handshake + matching chunking/reassembly; verified against the same `cacophony.txt` vectors and cross-language handshake tests against `plugin`.
- [x] **5. `plugin` — Wire schema bootstrap (`hello`, `pair`) & JSON-RPC server**
  Pydantic models for `hello`/`pair`/errors, JSON Schema exporter (`defaults_required`), and `jsonrpcserver`/`jsonrpcclient` wired over the Noise channel.
- [x] **6. `app` — Dart wire codegen (`quicktype`) & JSON-RPC client**
  Generate `*.g.dart` from the exported schema (with a schema-sync check) and wire `json_rpc_2` + `web_socket_channel` over Noise for `hello` version negotiation.

---

## Phase 2 — Theme & Pairing (`docs/mockups/`: Sheets 01, 05 base, 11 pairing/version errors)

- [x] **7. `app` — Theme, typography & appearance preference**
  Catppuccin Mocha/Latte tokens with Mauve accent, typography (`Plus Jakarta Sans`, `Geist Mono`), base controls, and Auto/Light/Dark persisted via `shared_preferences`.
- [x] **8. `plugin` — Pairing RPC & device management CLI**
  `hermes apollo pair` (expiring one-time secret, terminal QR via `qrcode` + copy-paste code), `pair` RPC (burns secret, issues `device_id`, device secret, and `preview_key`), `hermes apollo devices`, and `hermes apollo revoke <phone>`.
- [x] **9. `app` — Secure credential storage & pairing UI**
  `flutter_secure_storage` adapter; Welcome, QR Scanner + paste fallback, and Paired screens (01–03); plus expired code, revoked phone, and protocol version mismatch error screens (49–51).

---

## Phase 3 — Core Chat & Streaming (Sheet 02 screens 05–06, Sheet 08 screen 34)

- [x] **10. `plugin` — Hermes platform adapter & basic turns**
  Register `apollo` as a Hermes gateway platform (`authorization_is_upstream` / allow-list), map `conversation_id` ↔ Hermes thread, SQLAlchemy store (in `plugin_data_dir("apollo")`) for client message ID deduplication, `send` RPC, and `turn`/`message` events.
- [x] **11. `app` — Drift local database (cache & outbox)**
  Drift schema and repositories for conversations, messages, and durable outbox, plus regenerated wire types for `send`/`turn`/`message`.
- [x] **12. `app` — New conversation, chat screen & Markdown rendering**
  New Conversation (05) and Conversation view (06) driven by Drift live queries, client-generated IDs, Markdown (`flutter_markdown_plus`), and Catppuccin syntax highlighting (`re_highlight`).
- [x] **13. `plugin` — Live streaming deltas & turn cancellation**
  Subscribe to `on_stream_delta`, batch `delta` events (including mid-turn partial-text catch-up on reconnect), and handle `stop` RPC.
- [x] **14. `app` — Streaming Markdown UI & Stop button**
  Render incoming `delta` chunks smoothly, reconcile cleanly on final `message`, and switch Send to Stop while Hermes is working (34).

---

## Phase 4 — Multi-Thread Sync & Offline Resilience (Sheets 04, 11 screens 45–47)

- [x] **15. `plugin` — Conversation list (`sync`), title polling & rename/delete**
  Read sessions via `open_persistence_reader` for `sync` summaries, poll session titles until model-written/user-typed (`conversation` event), and implement `rename`/`delete` RPCs.
- [x] **16. `app` — Conversations list, rename/delete & Settings**
  Conversations list screen (12), rename/delete actions, and Settings screen (14: appearance, gateway info, unpair).
- [x] **17. `plugin` — History delta sync, pagination & page fingerprints**
  Implement `history` RPC across all sessions belonging to a thread (post-compaction and `/undo` safe), supporting `after_id` and paged reads with page fingerprint comparison.
- [x] **18. `app` — Background sync, scroll pagination & fingerprint reconciliation**
  Run background delta sync on connect, load older pages on scroll-up, and reconcile cached pages via fingerprints on open/scroll.
- [x] **19. `plugin` — Turn failure reporting**
  Hook `api_request_error` and `on_stream_end` errors so failed turns emit a failed `turn` event alongside Hermes's failure text.
- [x] **20. `app` — Offline outbox flush, connection banners & retry UI**
  Distinguish "Can't reach the relay" (45) vs. "Hermes is out of reach" (13), flush Drift outbox on reconnect, show "Not sent / Try again" on rejected `send` (46), and show "Try again" (`/retry`) on failed turns (47).

---

## Phase 5 — Activity, Prompts & Slash Commands (Sheets 03, 08, 10, 11 screen 48)

- [x] **21. `plugin` — Activity step events & history step reconstruction**
  Forward `on_interim_message`, `on_tool_start`, and `post_tool_call` as `step` events and rebuild steps from Hermes history (`reasoning` + tool calls/results).
- [x] **22. `app` — Activity line & step inspection popups**
  Store steps in Drift, animate the single live activity line, collapse to "Done · N steps", expand step list, and show tool-call/thought detail popups (08–11).
- [x] **23. `plugin` — Questions (`clarify`) & exec approval hooks**
  Wire `send_clarify` (extract Recommended flag, strip skip hint) and `_send_exec_approval_prompt` (omit generic `"dangerous command"`), emit `prompt`/`prompt_closed`, and handle `respond` RPC (pick one, pick several, free text, Skip, approval buttons).
- [x] **24. `app` — Question & approval panels**
  Replace composer with Question panel (single/multi-select, wrapping rows, Recommended label, free text, Skip) and Approval panel (full command, optional reason, Hermes's exact buttons), recording answered prompts as activity steps (28–33).
- [x] **25. `plugin` — Slash command registry & menu hooks**
  Implement `commands` RPC from Hermes's command registry plus `send_model_picker`, `send_choice_picker`, `send_slash_confirm`, and usage-limit model offers.
- [x] **26. `app` — Slash autocomplete & menu panels**
  `/` autocomplete list (39), `/model` provider→model picker with cross-provider search (40–41b), `/reasoning`/`/fast` choice list (42), `/new`/`/reset`/`/undo`/`/reload mcp` confirm panel (43), plain-text command answers (44), and usage-limit offer menu (48).

---

## Phase 6 — Proactive Gateway: Inbox & Push Notifications (Sheets 01 screen 04, 02 screens 07–07b, 05 screen 15, 08 screen 35, 09)

- [x] **27. `plugin` — Inbox home channel, cron titles & `hermes send` bridge**
  Register Inbox as home channel, persist Inbox cards (read/replied) in SQLAlchemy, look up cron job names via `cron.jobs.get_job`, bridge out-of-process `standalone_sender_fn` into the running plugin, emit `inbox` events + include in `sync`, and pass `reply_to_message_id`/`reply_to_text` on card replies.
- [x] **28. `app` — Inbox view & reply-to-thread**
  Inbox card list (07) and replying to a card to start a new conversation seeded with that card (07b).
- [x] **29. `app` — In-app banners, unread marks & foreground `ack`**
  Unread badges in conversation list (38), top in-app banners for replies/waiting prompts in other threads (36–37), and foreground-only `ack` calls to the plugin.
- [x] **30. `relay` — FCM push delivery**
  Accept push requests from plugins over the control WS, deliver through FCM with short retries, and return dead-token notifications to the plugin.
- [x] **31. `plugin` — Push registrations, `ack` timers & encrypted previews**
  Store private push registrations, track in-memory `ack` timers, encrypt previews with `preview_key` (`ChaCha20-Poly1305` + shared cross-platform test vector), and request relay pushes for reply/waiting/Inbox/failure (plus timeout replacement via `tag`/`apns-collapse-id`).
- [x] **32. `app` — Notification onboarding & FCM registration lifecycle**
  Notification permission screen (04), `firebase_messaging` registration and rotation, and notification tap deep-linking. Phase 12 defines the authorization protocol.
- [x] **33. `ios` — Notification Service Extension (Swift)**
  Read `preview_key` from shared Keychain group, decrypt push previews (verified against the shared test vector), and fall back to fixed text on error/timeout (15, 35).
- [x] **34. `android` — Background FCM handler & local notification previews**
  Decrypt data-message previews in background handler (same shared test vector), post via `flutter_local_notifications` with a high-priority channel for waiting prompts, and fixed-text fallback (15, 35).

---

## Phase 7 — Adaptive Layouts, Android Overlay & Packaging (Sheets 06, 07, 12, 13)

- [x] **35. `app` — Wide-screen responsive layout (foldables, tablets & iPhone Duo)**
  Width breakpoints (<600 phone, 600–800 collapsible sidebar, ≥800 persistent two-pane + centered chat), constrained menu/question width, split-screen fallback, short cover screen, and half-folded hinge alignment where exposed (19–21, 52–61).
- [x] **36. `android` — Native floating overlay & bubble host (Kotlin)**
  Persistent Apollo bubble, thread bubble strip, drag-to-close target, and embedded Flutter surface hosting.
- [x] **37. `app` — Floating overlay surfaces & Settings toggle**
  Compact bottom prompt, quick-answer expandable panel, all-threads switcher, full-thread overlay view, and bubbles toggle in Settings (22–27).
- [x] **38. `plugin` — Install packaging & setup prompts**
  Finalize `hermes plugins install` package layout and install-time relay URL prompt (`docs/DESIGN.md`).

---

## Phase 8 — Everyday chat and navigation

- [x] **39. `app` — Input and pill alignment**
  Center pairing hints and wrapped codes, chat drafts and landing screen labels.
- [x] **40. `app` — Chat performance**
  Reduce work during history scrolling and typing.
- [x] **41. `app` — Stacked navigation**
  Animate the sidebar and support Android Back across the menu, new chats and existing conversations.
- [x] **42. `app` — Relay availability**
  Show a banner in chat and block sends until the relay reconnects.
- [x] **43. `android` — Floating chat gestures and transitions**
  Trail open threads during drags, support swipe dismissal and animate opening Conversations from the main bubble.
- [x] **44. `app` — Settings before pairing**
  Offer Auto, Light and Dark from the landing screen.
## Phase 9 — Attachments

- [x] **45. `plugin` — Encrypted file and photo delivery**
  Accept uploads into Hermes, handle returned files and make them available in history.
- [x] **46. `app` — Attachment transport and storage**
  Send photos and documents, retain pending uploads and retrieve Hermes files.
- [x] **47. `app` — Photo and file controls**
  Pick and remove photos and files, preview received attachments and save a copy.

## Phase 10 — Typography, activity and actions

- [x] **48. `app` — Chat typography**
  Reduce ordinary body text while keeping emphasis and headings legible at their existing sizes.
- [x] **49. `plugin` — Hindsight recall classification**
  Check whether Hermes reports recall as a tool or thinking step and group only structured activity.
- [x] **50. `app` — New conversation icon**
  Use a recognizable new chat action across conversation surfaces.
- [x] **51. `app` — Record voice messages**
  On mobile, hold to record and release to send. On desktop, click to record and click again to stop and send. Text and attachments restore the Send action.
- [x] **52. `app` — Inline voice messages**
  Play and pause recordings in a compact pill with a seekable waveform and a time display.
- [x] **53. `app` — 14-point chat text**
  Use 14-point text for regular messages and the composer while preserving bold text and headings.

## Phase 11 — Relay security and availability

- [x] **54. `relay` + `plugin` — Authenticate mailbox ownership**
  Require fresh proof of the existing plugin identity before registration or replacement. Bind data sockets to single-use pending sessions, preserve pairing and redact routing identifiers.
- [x] **55. `relay` — Isolate push delivery from slow sockets**
  Separate delivery capacity from response writes, bound queues and verify automatic recovery with stalled peers.
- [x] **56. `relay` + `plugin` — Bound connections and enforce liveness**
  Cap sockets, attempts and sessions, reserve room for plugin control, and enforce handshake, heartbeat and write deadlines with aggregate diagnostics.

## Phase 12 — Pairing-lifetime push authorization

- [x] **57. `app` — Firebase registration and lifecycle**
  Gate registration on consent and platform readiness. Retire the Firebase installation when unpairing and retry offline cleanup before reusing notifications.
- [x] **58. `relay` — Stateless push authorization**
  Rate-limit silent challenges, issue authenticated grants bound to the project, mailbox, device and installation, and accept only grants for visible sends.
- [x] **59. `app` + `plugin` — Pairing-integrated authorization**
  Verify the foreground phone's request over the existing encrypted session. Persist only confirmed authorizations and keep chat usable independently.
- [x] **60. `relay` + `plugin` + `app` — Enforcement and end-to-end verification**
  Exercise rejection, recovery, encrypted delivery and grant reuse with the local stack. Check live FCM and APNs delivery separately on provisioned phones before release.

## Phase 13 — Desktop

- [x] **61. `app` — macOS desktop client**
  Run Apollo on macOS with code-only pairing, secure credentials, keyboard-driven chat and persistent history. Verify a Hermes round trip and relaunch.
- [x] **62. `app` — Windows desktop client**
  Add the Windows runner and reuse code-only pairing, keyboard-driven chat and persistent history from Task 61. Cover the shared desktop flows with Windows widget tests.
---
## Ordering Notes

- Once **Task 20** lands, the pairs **21–22** (activity), **23–24** (prompts), **25–26** (commands/menus), and **27–28** (Inbox) are independent and can be reordered freely.
- Run **30 → 31 → 29 → 32** so the plugin exports acknowledgement and push registration contracts before the app generates their clients.
- **Task 33** (`ios`) and **Task 34** (`android`) are independent once **Task 32** is done.
- **Task 35** (wide screens) and **Tasks 36–37** (Android overlay) depend only on the chat/list screens and can be scheduled anytime after Phase 4/5.
