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

## What Windows still needs

For developers. Windows builds include the shared Kotlin library and Pip's shaders, but **there is no assistant, Live or Pilot on Windows**. `assistantParts()` in `app/lib/assistant_parts.dart` returns `null` there.

Reuse the screens, Pip, the rules in `app/shared` and the ports in Dart. Add the Windows adapters and their native side in `app/windows/runner`. The Mac's are in `app/lib/…/data` and `app/macos/Runner`.

**The Windows approaches below are untried.** They come from Flutter's and the packages' source and from Microsoft's documentation. [What already works](#what-already-works) lists the build checks.

### First: transparent windows

Pip, the sheet, the buttons beside Pip, Pilot's ink, its banner and its questions are all transparent windows. If Windows can't show them, the rest is no use. So try this before anything else.

- Flutter draws into a child window through ANGLE and has no setting for a transparent view ([flutter#71735](https://github.com/flutter/flutter/issues/71735)). It doesn't use DirectComposition either ([flutter#76789](https://github.com/flutter/flutter/issues/76789)).
- **To try, in this order:**
  1. `DwmExtendFrameIntoClientArea` with margins of -1
  2. `DwmEnableBlurBehindWindow`
  3. `SetWindowCompositionAttribute` with `ACCENT_ENABLE_TRANSPARENTGRADIENT`, which the package [`flutter_acrylic`](https://github.com/alexmercerind/flutter_acrylic/blob/master/windows/flutter_acrylic_plugin.cpp) uses. Microsoft doesn't document it, so an update of Windows can break it
  4. A changed Flutter engine that draws with DirectComposition into a window with `WS_EX_NOREDIRECTIONBITMAP`
- **Clicks and pictures at once.** The window that Flutter draws needs `WS_EX_LAYERED` to let clicks through, and has to be left out of pictures too. Both together [work only with `SetLayeredWindowAttributes`](https://github.com/microsoft/Windows.UI.Composition-Win32-Samples/issues/56), not with `UpdateLayeredWindow`. A layered window also [stays invisible](https://learn.microsoft.com/en-us/windows/win32/winmsg/window-features#layered-windows) until one of the two was called.
- **Done when** one and the same window
  - shows a soft shadow over a moving video without a black or opaque edge, on graphics chips of several makers,
  - lets clicks through to the video, and
  - is missing from a picture with `WDA_EXCLUDEFROMCAPTURE`. Write down the order of calls that works.

### Floating windows

`FloatingWindows` in `app/lib/desktop/domain` is the port. On the Mac it is `FloatingWindows.swift`, `FloatingPanel.swift`, `ClickCatcher.swift`, `ClickableShape.swift` and `DisplayPlace.swift`.

| Needed | What Windows would use | Watch out |
| --- | --- | --- |
| A window over other apps that doesn't take the focus | `WS_POPUP` with `WS_EX_TOPMOST`, `WS_EX_TOOLWINDOW` and `WS_EX_NOACTIVATE`, and `MA_NOACTIVATE` as the answer to `WM_MOUSEACTIVATE` | The order of Apollo's own windows is fixed. Set it with `SetWindowPos`. The taskbar is topmost too |
| Clicks beside Pip reach the app below | A second window in the clickable shape, as on the Mac. The drawn one gets `WS_EX_LAYERED` and `WS_EX_TRANSPARENT` | Whether a layered window shows what ANGLE draws in its child window |
| The keyboard for the sheet, while the other app stays in front | Nothing does exactly this. The window with the keyboard is the active one | Remember the window that was in front, give it back on closing, and use it for the name of the app that Hermes looks at. Windows [limits `SetForegroundWindow`](https://learn.microsoft.com/en-us/windows/win32/winmsg/window-features#foreground-and-background-windows) |
| A click elsewhere closes the sheet | A low-level mouse hook, on [a thread of its own](#pilot-on-windows) | Ignore the clicks that Skydive makes |
| Left out of pictures | `SetWindowDisplayAffinity` with `WDA_EXCLUDEFROMCAPTURE`, from Windows 10 version 2004 | It counts for every picture, also those of other apps. The Mac can leave a window out of one picture only |
| Over full-screen apps and on every virtual desktop | Unknown. Only `IVirtualDesktopManager::MoveWindowToDesktop` is documented, which moves a window to one desktop | The Mac has a setting for both |
| A file dialog that belongs to the sheet | The sheet as the owner window | `file_selector_windows` always takes Apollo's first window |
| Files dropped on Pip or the sheet | `IDropTarget` for each window, also for files that don't exist yet (`CFSTR_FILEDESCRIPTOR`) | `desktop_drop` 0.8.4, which Apollo uses, only knows the first window. 0.9.2 knows each window and such files, so try an update first. `ReceivedFiles.swift` is the Mac's side |
| A tap to feel when Pip reaches the X | Nothing | The port allows that |

### Several windows of one engine

`AppWindowViews` in Dart, and `AppViews.swift`, `MainWindowEngine.swift`, `FlutterWindowSupport.swift`, `WindowPlugins.swift`, `WindowStates.swift` and `WindowStateReporter.swift` on the Mac.

- **More views.** `FlutterDesktopEngineCreateViewController` makes them. The DLL exports it, but its header is internal to Flutter. Answer `open` only after the first picture.
- **Focus.** The runner has to send `focus` on `apollo/windows` before Flutter reports the new focus. The runner gives the focus to Flutter's child window on `WM_ACTIVATE`, so it has to send before that.
- **A window that stays blank.** When Windows asks for a repaint, `FlutterWindowsView::OnWindowRepaint` leads to `ForceRedraw` and a bare `ScheduleFrame`. `WindowView` doesn't draw such a frame when several windows are open, because nothing in it has changed. If a window stays blank, send its metrics again.
- **Covered windows.** `isVisible` has to be false for a window that others hide. Windows doesn't tell. Compare the windows above it, and ask `DWMWA_CLOAKED` for other virtual desktops. Pilot's question depends on it: if the card isn't reported as visible within two seconds, the answer is no.
- **Videos.** `video_player_win` takes its graphics device from the first window. Try it in the sheet.
- **Pip's flight into the sheet.** `PipHandover` shows both windows together for 50 milliseconds. That is measured on a Mac.

### App and system

| Port | On the Mac | What Windows would use | Watch out |
| --- | --- | --- | --- |
| Apollo's own window | `AppDelegate.swift`, `MainFlutterWindow.swift` | Hide on closing while the assistant is on. `open` on `apollo/window` shows it again | `main.cpp` quits on closing. A second start opens a second Apollo and has to show the first instead |
| `Displays` | `Displays.swift` | `EnumDisplayMonitors`, `GetMonitorInfo`, `GetCursorPos`, `WM_DISPLAYCHANGE`, `WM_SETTINGCHANGE` | Fill in `scale`, which a Mac leaves at 1. A window that moves to a display with another scale gets `WM_DPICHANGED` and a new size in pixels. Names of displays must survive a restart, so take the device path from `QueryDisplayConfig` |
| `ComputerStateSource` | `ComputerStates.swift` | `GetSystemPowerStatus`, `SPI_GETCLIENTAREAANIMATION`, `WTSRegisterSessionNotification`, `GUID_CONSOLE_DISPLAY_STATE`, `SPI_GETSCREENSAVERRUNNING` | Ask once at the start too, because most of these only tell of changes. The screen saver never tells, so ask again and again |
| `GlobalShortcut` | `GlobalShortcut.swift`, `MacShortcuts.swift` | `RegisterHotKey` | Needs its own first shortcut. Alt+Space opens the window menu. Windows [keeps F12 and everything with the Windows key](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-registerhotkey) for itself, but `isFreeInApps` allows them. Keys are stored as USB codes and have to become virtual keys |
| `StatusIcon` | `StatusIcon.swift` | `Shell_NotifyIcon` | Show when Live or Pilot is on and let the user end it from the menu. Add the icon again on `TaskbarCreated`, when Explorer restarts |
| `LoginItem` | `LoginItem.swift` | The `Run` key, with an argument for starting without a window | Apollo is an unpacked ZIP, and each update can be in another folder. Users can turn the entry off in Task Manager |
| `LocalNotificationCenter` | `MacNotifications` in `app/lib/notifications/data` | Try the Windows side of `flutter_local_notifications` | For a ZIP install, [set `groupName` from the start](https://pub.dev/packages/flutter_local_notifications/versions/23.2.0#windows-limitations) to withdraw a notification by ID. Check that a click opens the right chat in the running app |
| Time zone | `MainFlutterWindow.swift` | `Windows.Globalization.Calendar`, which gives the IANA name | |
| Paste | `ReceivedFiles.swift`, `PasteShortcut.swift` | `CF_HDROP` for files, PNG or `CF_DIBV5` for pictures | Today Windows pastes only text, also in Apollo's own window |
| `DrawingShaders` | `ShaderCompiler.swift` | Possibly nothing | The Mac compiles Pip's shaders beforehand in a second engine. Whether that helps with ANGLE is unknown. The slowest took 2.5 seconds on a computer without a graphics chip |
| Words | `macSystem()` and the links to System Settings | The same for Windows, such as `ms-settings:privacy-microphone` | Leave out `screenAccess` and `deviceControl`, which Windows doesn't ask for |

Updates and the picture of a voice message (`MacUpdates.swift`, and `VoiceWaveform.swift` in `app/ios/Runner/Voice`) already have their own way on Windows.

### Screen and sound

| Port | On the Mac | What Windows would use | Watch out |
| --- | --- | --- | --- |
| `DesktopScreen`, a picture for Hermes | `Screenshots.swift`, `ScreenContent.swift`, `SentPicture.swift` | Windows Graphics Capture, sent as a JPEG under the size limit | Apps that protect themselves come out black and have to be reported as blocked. All of Apollo's windows have to be left out, each with `WDA_EXCLUDEFROMCAPTURE`. Windows draws a yellow border around the display. [`IsBorderRequired`](https://learn.microsoft.com/en-us/uwp/api/windows.graphics.capture.graphicscapturesession.isborderrequired) turns it off from build 20348 on, after asking the user. On Windows 10 it always shows |
| `DesktopMicrophone` | The package `record` | The same package | It always says that the microphone is allowed. Ask Windows' privacy setting, or nobody notices that only silence arrives |
| Mute | `MicrophoneMute.swift` | An audio processor in `flutter_webrtc` that replaces the sound with silence | `Helper.setMicrophoneMuted` does nothing on Windows, and turning the track off stops the recording |
| Loudness of both sides | `CallLoudness.swift`, `LoudnessMeter.swift` | The same processor for the microphone, another for the voice | There is only one place for a processor of the microphone, so mute and loudness share it. Set it once, because removing it crashes |
| `DesktopLiveMicrophone`: a change of default microphone or speaker, or a microphone that stops sending samples | `MicrophoneWatch.swift`, `MicrophoneSilence.swift`, `SoundDevices.swift`, `SoundEngines.swift` | `IMMNotificationClient` and the microphone processor above | On the Mac a change can leave the call silent, so Live and Pilot end it and offer **Try again**. Check for missing samples, not silence: a muted call still sends samples |
| `onDeparture`: sleep or switching users ends the call | `MicrophoneWatch.swift` | `WM_POWERBROADCAST` and `WTSRegisterSessionNotification` | Locking alone doesn't end Live |

### Pilot on Windows

| Port | On the Mac | What Windows would use | Watch out |
| --- | --- | --- | --- |
| `ScreenShare` | `ScreenShare.swift`, `ScreenVideo.swift`, `ScreenPictures.swift` | Windows Graphics Capture. `PowerCreateRequest` keeps the display awake | See below |
| `ComputerHands` | `ComputerHands.swift`, `Mouse.swift`, `Keyboard.swift`, `KeyStroke.swift`, `KeyboardLayout.swift`, `SystemShortcut.swift`, `PostedEvent.swift`, `HandsProblem.swift`, `CrashRelease.swift` | `SendInput`, with `KEYEVENTF_UNICODE` for text | The wheel turns in steps of 120, while the port scrolls by pixels. Let go of every key and button, also after a crash |
| `UserActivity` | `UserWatch.swift`, `PointerTravel.swift`, `OwnInput.swift`, `UserKeyCount.swift` | Low-level mouse and keyboard hooks. `dwExtraInfo` marks what Skydive does | Times have to come from the clock that also dates the pictures. Hooks don't use it. They run on the thread that installed them, and while it is busy, the mouse of the whole computer waits. So give them [a thread of their own](https://learn.microsoft.com/en-us/windows/win32/winmsg/lowlevelmouseproc). Windows drops slow hooks without a word |
| `PilotLimits` | `PilotLimits.swift`, `FreedomReporter.swift` | `GetForegroundWindow`, `SetWinEventHook`, `WindowFromPoint`, `WTSRegisterSessionNotification`. `EVENT_SYSTEM_DESKTOPSWITCH` tells of the question for administrator rights | It has to recognize Apollo's own windows and menus, and any other Apollo, by their process |
| `ComputerApps` | `ComputerApps.swift`, `InstalledApp.swift` | `shell:AppsFolder` for the list, `IApplicationActivationManager` and `ShellExecuteEx` to open, `AssocQueryString` to see whether an app opens a link | `geo` and `smsto` links need another form, as on the Mac. Leave Apollo out |
| `ScreenReader` | `ScreenReader.swift`, `TextReader.swift` | UI Automation, or `Windows.Media.Ocr` | The second needs the language pack of each language |

- **No way to send our own video.** On the Mac, Apollo gives WebRTC its pictures. On Windows, `flutter_webrtc` 1.8.0 keeps what that needs to itself. Either its own `getDisplayMedia` is good enough, perhaps with a video processor, or the package needs a change. Find this out right after the transparent windows. What is known of `getDisplayMedia`:
  - It [captures displays with DirectX](https://github.com/webrtc-sdk/libwebrtc/blob/main/src/rtc_desktop_capturer_impl.cc), not with Windows Graphics Capture, which it uses only for single windows. So it has no yellow border, which Windows Graphics Capture would show on Windows 10 for the whole session.
  - It numbers the displays and calls them "Screen 1" and so on. How to find the one that `Displays` means is open.
  - It can't leave out a window by itself. Apollo's own windows are missing only with `WDA_EXCLUDEFROMCAPTURE`.
- **When a picture was taken.** Skydive's clicks are refused if they are based on an old picture. So pictures need the time of their capture, and one that doesn't change has to be sent again. Check both, and what `getStats` says about them.
- **Administrator windows.** Windows lets Apollo neither type into them nor notice the user there. [`SendInput` doesn't report that](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-sendinput), so Apollo has to compare the integrity level of the window in front with its own and tell Skydive.
- **A decision about the installer.** [`uiAccess`](https://learn.microsoft.com/en-us/windows/win32/winauto/uiauto-securityoverview) in the manifest would lift that limit for users who are administrators, but not for others. It needs a signed app in a protected folder such as Program Files. Apollo is an unsigned ZIP today.
- **Password fields.** Skydive may type into them, as on Android and the Mac. Nothing typed may get into a log.
- **The locked screen and the question for administrator rights** are on a desktop of their own, which Apollo can't reach, not even with `uiAccess`.
- **What Skydive is told.** The plugin knows a Windows PC (`pilot_devices.py`), with its keys and how to use it. Shortcuts such as Win+Tab and the keys F1 to F12 aren't offered to it yet.

`DesktopPilotScreen`, `InkWindow`, `DropTarget`, `DesktopCallSide`, `DesktopMessages`, `PipWindow` and `DesktopSheet` are shared. `WebRtcPilotLine` is shared too and was never connected on Windows.

### What already works

- The shared Kotlin is built as `apollo_shared.dll` and loads. There is only an x64 version, which PCs with an ARM chip have to emulate.
- Every shader of Pip draws.
- Releases and [`windows-check/…` branches](../README.md#static-checks-and-unit-tests) build the app and open it. The branches also test the shared Kotlin and draw with every shader.
