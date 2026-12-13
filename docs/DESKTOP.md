# Apollo for macOS and Windows

**Design proposal.** Open [the desktop mockups](mockups/desktop.html) locally in a browser. Choose a platform, scene, theme and width, or use the sidebar to explore. Expand **Done · 3 steps** or click the postcard to see the detail views. The samples run offline. They never accept credentials, send messages or run commands.

[macOS conversation](mockups/renders/desktop-mac.png) · [Windows conversation](mockups/renders/desktop-win.png) · [Pairing](mockups/renders/desktop-pair.png) · [Inbox](mockups/renders/desktop-inbox.png) · [Compact approval](mockups/renders/desktop-approval.png) · [Offline](mockups/renders/desktop-offline.png)

![Apollo on macOS with conversations beside a chat](mockups/renders/desktop-mac.png)

![Apollo on Windows with a code entry field for pairing](mockups/renders/desktop-pair.png)

## The first working version

Add the two native [Flutter desktop targets](https://docs.flutter.dev/platform-integration/desktop) to [the existing client](../app/). Each computer pairs independently with Hermes. It keeps its own credentials, cache and outbox. The existing [multi-device protocol](DESIGN.md#several-phones) should cover chat, history, Inbox and prompt responses without changes to the relay or plugin.

The first milestone is a round trip on **both** operating systems. Pair by code, send a message, receive a streamed reply, quit and reopen to the same history without pairing again. Then check that another paired device sees the conversation and can still use it after the computer is revoked.

### 1. Bring up the two runners

From `app/` in a clean worktree, run `flutter create --platforms=macos,windows --org io.jeph .` once. Review generated files, retain the mobile projects and existing entry point, then run `flutter pub get`. Use `flutter doctor -v` on each build host.

| Host | Debug target | Release validation |
| --- | --- | --- |
| Mac with [Xcode](https://docs.flutter.dev/platform-integration/macos/setup) | `flutter run -d macos` | `flutter build macos --release` |
| Windows with [Visual Studio and Desktop development with C++](https://docs.flutter.dev/platform-integration/windows/setup) | `flutter run -d windows` | `flutter build windows --release` |

Resolve build configuration before distributing a binary. [pubspec.yaml](../app/pubspec.yaml) defaults to the `dev` flavor. Preserve Android and iOS flavors, configure matching Mac schemes if using flavors there, and use explicit desktop build configuration on Windows. Verify what reaches [AppEnvironment.fromFlavor](../app/lib/config/domain/app_environment.dart). A null flavor maps to prod in release, but an explicit `dev` does not. Keep dev and prod identities, preferences, credential namespaces and database paths separate. Production must reject `ws://`.

In [main.dart](../app/lib/main.dart), select capabilities before initializing plugins. Keep Android bubbles and the iOS preview keychain channel on their existing platforms. Skip Firebase initialization on both desktops initially and use `ApolloApp`’s existing nullable push path. Check native plugin registration and build dependencies on each host even for disabled features. Enable outgoing network connections in both [Mac sandbox configurations](https://docs.flutter.dev/platform-integration/macos/building#entitlements-and-the-app-sandbox).

### 2. Pair by code only

Start at **Pair with Hermes**. Run `hermes apollo pair` on the Hermes machine and type or paste the entire `apollo://pair…` value into one focused field. Submit with Enter or **Pair this computer**. Never request camera access, construct the scanner, show a QR option, or read the clipboard automatically on desktop. Keep the mobile camera and paste flows intact.

- Share the submission path in [ApolloApp](../app/lib/app.dart) and [PairingService](../app/lib/pairing/domain/pairing_service.dart). Make the entry state independent of the scanner so first run, replacement, expiry, retry and revocation all return to code entry. Use the existing Mac and Windows device labels.
- Treat the code as a secret. Mask it, keep it out of logs and history, and clear it on exit. Accept surrounding whitespace. Show malformed input inline. For expired or spent codes, request a new code from the same command. Preserve the current pairing if a replacement fails.
- Keep [secure storage](https://pub.dev/packages/flutter_secure_storage/versions/11.2.0) for secrets. Verify Mac Keychain entitlements and Windows access under the signed-in account. Keep the [Drift database](../app/lib/storage/data/apollo_database.dart) in private, per-user application support storage. Test unpair and erase, restart, and switching gateways without exposing another gateway’s cache.

### 3. Adapt the shared chat window

Use [ChatShell](../app/lib/chat/presentation/chat_shell.dart) and [ChatWorkspace](../app/lib/chat/presentation/chat_workspace.dart). Keep the existing 720 logical pixel reading width. At 800 and above, show a collapsible conversation list beside chat. The mockups cap it at 328 for a denser desktop list. Below 800 let it open over the conversation, leaving the full width for reading. Preserve the active conversation, draft, selection and scroll position through resize. Use the OS window controls, drag regions, system menu and Windows snap behavior.

- Put search and Inbox above recent conversations. Keep the connection status and Settings visible below them. Keep activity collapsed until asked. An opened image can stay inline and expand into a preview. Fetch remote bytes only on request.
- Use ⌘ on Mac and Ctrl on Windows with **K** to search, **N** for a new conversation and **,** for Settings. Enter sends, Shift+Enter inserts a line break. Respect IME composition. Escape dismisses the top layer. Give the composer, menus and dialogs a predictable Tab order, visible focus, text selection and copy actions. Browser shortcuts can take precedence in the mockups.
- A question or approval replaces the composer. Show the reason, timeout and only the actions Hermes offers. Never default Enter to an approval. Close stale prompts when another device responds. Keep queued messages visible during outages. Test reconnect after sleep, including an interrupted send without duplicates.

### 4. Resolve platform gaps

| Capability | Work before enabling it |
| --- | --- |
| Files | [file_picker 13.6.1](https://pub.dev/packages/file_picker/versions/13.6.1#compatibility-chart) supports pick and save on both. Limit `clearTemporaryFiles()` in [NativeAttachmentFiles](../app/lib/chat/data/native_attachment_files.dart) to mobile. Grant Mac sandbox access to user-selected files. Verify saved bytes, cancellation, Unicode paths, eight files and 8 MiB combined, plus both over-limit cases. Route drop and paste through the same validation. |
| Voice | [record](https://pub.dev/packages/record/versions/7.2.0) lists both targets. [audio_waveforms 3.0.1](https://pub.dev/packages/audio_waveforms/versions/3.0.1) lists macOS but omits Windows. Make recording and playback independently optional in [AttachmentScope](../app/lib/chat/presentation/attachments/attachment_scope.dart). Offer file save for unsupported voice playback. Implement a Windows `VoicePlayback` adapter and verify AAC/M4A playback, seek, speed, mute, permissions and temporary file cleanup before enabling controls. |
| Notifications | Start with in-app notices and sync on resume. Check [NoticeHost](../app/lib/notifications/presentation/notice_host.dart) so an unfocused or minimized window cannot acknowledge a notice and suppress a phone alert. [Firebase Messaging](https://pub.dev/packages/firebase_messaging/versions/17.1.0) lists macOS but omits Windows. Local notifications while the process runs and delivery after quit need separate decisions. Keep after-quit delivery out of the first milestone. |

### 5. Prove the flow and package it

Use the [local stack](../README.md#start-inspect-and-stop-a-stack) with a unique task ID per run. On a host with Docker and a POSIX shell, generate a code that advertises the **host** address. The running plugin keeps its internal `ws://relay:8080` connection. Only the pairing command needs the override.

```sh
task="desktop-$(date +%s)-$$"
eval "$(uv run --project dev apollo-dev stack up "$task" --format env)"
uv run --project dev apollo-dev stack health "$task"
uv run --project dev apollo-dev stack exec-hermes "$task" env APOLLO_RELAY_URL="$RELAY_WS_URL" hermes apollo pair
uv run --project dev apollo-dev llm queue "$task" --content 'See you in Lisboa.'
```

Pair the debug app on that host, send `Olá`, and check the reply and `uv run --project dev apollo-dev llm requests "$task"`. Generate a fresh code for each device. Check cold launch, sleep, network loss, revocation and concurrent answers. Always finish with `uv run --project dev apollo-dev stack down "$task"`.

Build on native CI hosts. Test Mac scaling, Windows at 125% and 200%, keyboard-only use, VoiceOver and Narrator, and resizing across 600 and 800 logical pixels. Before release, verify a signed and [notarized Mac app](https://docs.flutter.dev/platform-integration/macos/building) and a [signed Windows package](https://docs.flutter.dev/platform-integration/windows/building) on clean machines, including upgrade and uninstall. Keep desktop artifacts out of the release workflow until both targets pass.
