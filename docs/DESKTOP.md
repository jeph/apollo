# Apollo for macOS and Windows

[Install a prebuilt desktop release](../README.md#desktop) or build from source below.

## Build from source

Install Flutter and the native toolchain for your computer. On a Mac, that's Xcode 27 or later. Run `flutter doctor -v` and `flutter pub get` in `app/`. If you changed the app RPC protocol, [regenerate the protocol files](../README.md#protocol-generation) before running or building the app.

| Host | Run locally | Build for production |
| --- | --- | --- |
| [macOS with Xcode](https://docs.flutter.dev/platform-integration/macos/setup) | `flutter run -d macos --flavor dev` | `flutter build macos --flavor prod --release` |
| [Windows with Visual Studio and Desktop development with C++](https://docs.flutter.dev/platform-integration/windows/setup) | `flutter run -d windows --flavor dev` | `flutter build windows --flavor prod --release` |

**Apollo Dev** and **Apollo** keep separate pairings, settings and chat history. Only non-release dev builds allow an unencrypted `ws://` connection to a local relay. Use `wss://` for production. On macOS, pairing credentials live in the login Keychain and history lives in the app’s sandbox under Application Support.

On Windows, enable Developer Mode for plugin symlinks. The first build needs internet access to download native dependencies. Keep `apollo.exe` together with the DLLs and `data` folder in the build output. Windows protects credentials with DPAPI and stores chat history in your user profile under `%APPDATA%\io.jeph\Apollo` or `%APPDATA%\io.jeph\Apollo Dev`.

## Pair and chat

1. On the Hermes machine, run `hermes apollo pair` and copy the complete `apollo://pair…` code. Keep it private.
2. In Apollo, type or paste the code and press Enter. Each computer needs a fresh code. Desktop pairing never needs a camera. Phones and tablets can still scan a QR code.
3. Send with Enter. Use Shift+Enter for a new line.

### Keyboard shortcuts

These also work on phones and tablets with a keyboard attached. The iPhone and iPad use the Mac shortcuts. Android uses the Windows ones.

In the Android assistant, they work on the assistant's own chats. Ctrl+, opens Apollo's Settings, and Esc in the chat closes the assistant.

| Mac, iPhone and iPad | Windows and Android | Action |
| --- | --- | --- |
| ⌘L | Ctrl+F or Ctrl+L | Search conversations |
| ⌘T | Ctrl+N or Ctrl+T | Start a new conversation |
| ⌘1 to ⌘9 | Ctrl+1 to Ctrl+9 | Open one of your nine most recent conversations |
| ⌘0 | Ctrl+0 | Open Inbox |
| ⌘⇧] and ⌘⇧[ | Ctrl+Tab and Ctrl+Shift+Tab | Move down or up through search, Inbox and your conversations, wrapping at either end |
| ⌘K | Ctrl+K | Show or hide the sidebar, or the conversation list on a phone |
| ⌘, | Ctrl+, | Open or close Settings |
| Esc | Esc | Clear the search, then return to the chat |
| Return | Enter | Send the message |
| ⇧Return | Shift+Enter | Start a new line |
| ⌘-click | Ctrl+click | Select a conversation in the list, or stop selecting it |
| ⇧-click | Shift+click | Select every conversation up to this one |

You can also select a conversation by clicking and holding it, or by right-clicking it. These keys work while conversations are selected and you aren't typing:

| Mac, iPhone and iPad | Windows and Android | Action |
| --- | --- | --- |
| ⌘A | Ctrl+A | Select all conversations in the list |
| ⌫ or ⌦ | Backspace or Delete | Delete the selected conversations |
| Esc | Esc | Clear the selection |

Click the menu button at the top left of the chat to open Conversations. In wide windows, click the split rectangle beside Apollo to collapse the sidebar. Messages and the composer stay centred in the remaining space. In windows narrower than 800 logical pixels, the list slides over the chat. Click the circular X to close it.

While Hermes is working, typing a message replaces **Stop** with **Send**. Press Enter to send it using the busy mode configured in Hermes. Clear the draft to bring back **Stop**. The message shows as **Sending** above the composer until Hermes accepts it. Queued messages appear there too. With an empty draft, select **Edit** to remove a queued message and restore its text and attachments. Steering messages move into the chat when Hermes adds them to its context. You can expand the activity before and after each steer separately, including when you reopen the conversation.

Click **+** and choose **Photos** or **Files**, or drag files onto the message field. On a Mac, you can also paste copied files and pictures with ⌘V. Chat previews supported images up to 8 MiB automatically, including images sent as files. Open larger images to preview them. You can attach up to 25 files totaling 128 MiB per message. At either limit, remove a file to attach another. Add an optional caption and press Enter to send.

Click the download arrow on an attachment or choose **Save file** in its preview to save the original to your Downloads folder. If the name is already in use, Apollo adds a number, such as `report (1).pdf`.

Open an MP4 or MOV to load the video, then press Play. Playback uses the codecs available on your computer. You can download the original even if the video cannot play.

With the message field empty, click the microphone to start recording. Click the stop button in the same spot to send the voice message.

Reading a chat clears its unread dot on all devices paired to the same Hermes. Apollo marks a reply as read when it finishes if the chat is in the focused window and scrolled to the bottom. Switching apps, viewing another conversation or scrolling up leaves new replies unread and lets your phone or tablet notify you. If you read offline, the other devices catch up when you reconnect.

Desktop uses in-app notices. There are no desktop push alerts while the window is closed or after you quit.

### Close and quit

On a Mac, the red button and ⌘W close only the window. Apollo stays in the Dock and connected, and new messages keep arriving and stay unread. Click the Dock icon, open Apollo again or choose **Apollo** in the **Window** menu to get the window back where it was, with the same chat, scroll position and unsent text. If you close it in full screen, it comes back at its earlier size. Closing the window while you record a voice message discards the recording, as switching to another app does.

⌘Q quits Apollo. Unsent text is lost then. An update that is ready installs when you quit, not when you close the window.

On Windows, closing the window quits Apollo.

[Explore the design mockups](mockups/desktop.html) locally in a browser. These offline samples do not connect to Hermes.

## Try the local stack

Use the [local stack](../README.md#local-docker-stack) with a unique task ID per run. On a host with Docker and a POSIX shell, generate a code that advertises the **host** address. The running plugin keeps its internal `ws://relay:8080` connection. Only the pairing command needs the override.

```sh
task="desktop-$(date +%s)-$$"
eval "$(uv run --project dev apollo-dev stack up "$task" --format env)"
uv run --project dev apollo-dev stack health "$task"
uv run --project dev apollo-dev stack exec-hermes "$task" env APOLLO_RELAY_URL="$RELAY_WS_URL" hermes apollo pair
uv run --project dev apollo-dev llm queue "$task" --content 'See you in Lisboa.'
```

Pair the debug app on that host, send `Olá`, and check the reply and `uv run --project dev apollo-dev llm requests "$task"`. Generate a fresh code for each device. Check cold launch, sleep, network loss, revocation and concurrent answers. Always finish with `uv run --project dev apollo-dev stack down "$task"`.

