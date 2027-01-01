# Desktop assistant plan

Status: planned. Nothing is built yet.

**The goal.** The assistant, Pip, Live and Pilot work on the Mac as they do on Android, over any app. Windows can follow without a redesign. Android doesn't get slower, use more battery or lose anything.

## How to use this plan

This is a guide, not a script. It was written before any of the code, so parts of it will turn out to be wrong.

**When the plan stops making sense, change it.** Rewrite, split, merge, reorder, add or remove tasks until it describes the work that should happen, then carry on. Every agent should speak up when its task no longer fits. The orchestrator makes the change.

- **Change only what you learned,** in a `docs: …` commit of its own, and add a line to [Changes](#changes) with the reason. Keep the numbers of finished tasks. A new task gets a letter, such as 31a.
- **Keep the goal and the standard of proof.** Change a proof when it can't be run or doesn't prove the behaviour, never because the work fails it.
- **Ask Jeph first** before dropping a feature, accepting anything worse on Android, writing something twice, giving up the Mac's sandbox, adding a dependency that isn't a community standard, or spending more than [the Skydive budget](#real-skydive).

`AGENTS.md` is the authority for every rule here. Read it before each task.

### Who does what

- **The orchestrator manages and writes no code.** It hands out tasks, watches progress, lands results, and keeps this file, the VM slots and the Skydive budget.
- **One subagent does each task,** in its own worktree from `dev`, with its own stack, emulator, VM and ports. Name all of them after the task, such as `da031`.
- **A task starts as soon as everything it needs is on `dev`.** Don't wait for the rest of its [step](#build-order). Run as many side by side as the computer allows.
- **Tasks that change the same files share a lane** and run one after another with the same agent.

### For every task

1. Read the task, the code it touches, `AGENTS.md` and the skills for its languages.
2. Do only that task. If it needs new logic in a second layer, have it split first.
3. Prove it as its [tags](#proof) say, with realistic edge cases. Show the evidence.
4. Have it [reviewed](#review) and fix what is real.
5. Rebase on `dev`, run the checks again, tick the task here in the same commit, and push to `dev`. One task is one commit.
6. Remove every emulator, VM, container, process, worktree and branch of the task.

Don't move on from a task that isn't proven. Fix the work or change the plan. If neither helps, stop that lane and tell Jeph what blocks it.

### Review

Every change gets at least one adversarial review before it lands, by a fresh read-only subagent that didn't write it. A lane with several small, related tasks can have them reviewed together. Plan changes and documentation need none.

The reviewer assumes that the change is wrong and tries to prove it:

- Does it break `AGENTS.md`?
- Can Android get slower, use more battery or behave differently?
- Is anything now [implemented twice](#one-implementation)?
- Does anything [close the door to Windows](#no-one-way-doors)?
- Which input, timing or order of events makes it fail? Was that tried?
- Does the evidence show what the author claims?

It reports only serious findings, each with the file and a way to make it happen. Finding nothing is fine. The author fixes what is real and proves it again. There is no second round for the same change, as `AGENTS.md` says. Task 122 reviews the whole.

## Rules that don't change

### One implementation

Pip and Pilot's logic exist once, in Kotlin that Android uses directly and that is compiled into a library for Mac and Windows. The sheet, the chats and Live exist once, in Dart.

- **Moving isn't copying.** The commit that adds shared code removes the old code.
- **Only the platform's own part differs:** windows, permissions, capturing the screen, mouse and keyboard or touch, and carrying out a drawing step.
- **One exception:** the buttons beside Pip, the approval card, and Pilot's banner and confirmation card. Their rules, wording and order are shared. The controls themselves are Android views on Android and one set of Flutter widgets on Mac and Windows, because they need the system's text, keyboard and screen reader.

### No one-way doors

Windows isn't built or tried by hand in this plan, but nothing may stand in its way.

- Every Mac feature sits behind a port whose words also fit Windows. Shared code has no Mac types, names or key codes.
- The author of a port names what Windows would use. If there is nothing, stop and change the design.
- Shared Kotlin compiles for Windows with every change. New packages support both systems.
- Releases already build and open the Windows app, so that has to keep working, with the assistant hidden.

| Part | Mac | Windows, later |
| --- | --- | --- |
| Floating window | Panel that doesn't take the focus | Topmost layered window that doesn't take the focus |
| Global shortcut | `RegisterEventHotKey` | `RegisterHotKey` |
| Menu bar icon | Status item | Notification area |
| Open at login | Login item | Startup entry |
| Screen picture and video | Screen recording permission | Windows Graphics Capture |
| Mouse and keyboard | Posted events | `SendInput` |
| Noticing the user | Event monitors | Low-level input hooks |
| Reading the screen | Text recognition | UI Automation or text recognition |
| Shared Kotlin | `.dylib` | `.dll` |

Nobody has tried the Windows column. Task 21 corrects it from Flutter's source and Microsoft's documentation, and Task 118 turns it into a list of what is left.

### Android stays as it is

- Every task that touches Android or shared code runs on an Android emulator too.
- Pip's pictures, frame counts, processor time and memory are compared with the [baseline](#android-baseline). Worse means not done.
- An emulator can't measure battery use. Jeph's phone does that in Task 124, before a release.

### Nothing is released by this plan

Work lands on `dev`. The assistant stays hidden on desktop until Task 123. Only Jeph decides about `main` and a release.

## Testing with OpenAI

| What | Everyday work | Real service |
| --- | --- | --- |
| Live | Fake voice in the `dev/` stack | Allowed. Keep it to a few short calls, because it may use the same allowance as Skydive |
| Pilot | Fake Skydive, Tasks 9 to 11 | **Required, and scarce** |

### Real Skydive

**Pilot isn't done until it has worked with the real Skydive.** The fake only repeats what we already know. But on 2027-01-01 the weekly allowance was almost used up, so every real session has to count.

| Task | Sessions at most | To find out |
| --- | --- | --- |
| 20 | 2 | Whether Skydive accepts a Mac |
| 111 | 3 | Whether the whole Pilot works on the Mac |
| 119 | 3 | The finished Pilot, twice on the Mac and once on Android |
| Spare | 2 | Repeating one after a fix |

**In all, 10 sessions and 15 minutes, and at most 2 minutes each.** More needs Jeph's word.

- **Fake first.** The same script has to pass against the fake twice in a row before it runs for real.
- **Never use a real session to look for a bug.** Record its messages, add what was different to the fake, fix it there, and only then try again.
- **One prepared session tests many things.** Write down beforehand what it should answer.
- **One session at a time,** started only by the lane that the orchestrator gave it to. No retries by a script.
- **Check the allowance before and after** and write both under [Changes](#changes). `voice real` refuses at 80% by default. Raise `--max-used-percent` only for the session at hand, and never above 95.
- **If too little is left, wait for the weekly reset.** Carry on with every task that doesn't need it. Only Tasks 20, 111, 119 and what follows them wait.
- **Show only made-up content,** in the VM or an emulator. Skydive sees the whole screen, so never use Jeph's own desktop or phone.

### The ChatGPT login

Real calls borrow the login of the Hermes on the Mac mini through `apollo-dev voice real`. Its script reads the login there, sends the request to OpenAI and returns only the answer. Jeph allowed this on 2027-01-01.

- **Agents never read the login.** Don't open, print, copy, log or refresh it, and don't change the helper so that it could show it. Use nothing but the helper.
- **If anyone sees any part of it anyway,** even by accident in a log, stop all real calls and tell Jeph at once, so that he can replace it. Say where it appeared, without repeating it.
- If the login has expired, ask Jeph to sign in again.
- Don't touch anything else on the Mac mini. Its Hermes is in daily use and isn't a test system.

## Proof

Every task runs the checks of `AGENTS.md` for the directories it touches. The tags at the end of a title name the rest.

| Tag | Proof |
| --- | --- |
| `[T]` Tooling | Run it and show that it passes and fails when it should |
| `[U]` Unit tests | Nothing to see yet. Tests cover the behaviour and its edge cases |
| `[K]` Shared Kotlin | Tests pass on the JVM and the Mac, and the Windows library compiles |
| `[A]` Android | On a task's own emulator with Android 17. When Pip or shared code changed, compare his pictures with the baseline |
| `[M]` Mac | In a Tart VM, with screenshots, and a recording when something moves |
| `[W]` Windows | Builds and opens on GitHub's Windows runner |
| `[Q]` Real OpenAI | Uses the allowance. Follow [Testing with OpenAI](#testing-with-openai) |
| `[D]` Decision or documentation | Read against the code and the evidence |
| `[H]` Jeph's devices | Only with Jeph |

- **Mac proofs run in a VM, never on Jeph's desktop.** Build on the host and copy the app. Only measurements without a window may run on the host.
- **macOS runs two Mac VMs at a time, for all projects together.** Take one only when the app is built, and delete it right after the proof. Once several lanes need one, a single lane can keep a VM and prove what has landed.
- **A VM can't show everything:** echo, real microphones and headphones, several displays, how smooth it feels, and battery use. Say so, and leave it to Task 124.

## What you get

| On Android | On the Mac |
| --- | --- |
| Hold the power button | A shortcut that works in every app, ⌥Space at first, or a click on Pip |
| The sheet with your chats, over any app | The same |
| Keyboard shortcuts in Apollo | The same ones in the sheet too |
| Pip at the edge, with hats, moves and sleep | The same |
| Live, with buttons and approvals beside Pip | The same, except for the headset button |
| Hermes looks at the screen | The same |
| Pilot, with ink, banner, confirmation and wand | The same, with a mouse and keyboard instead of a finger |
| Runs in the background | Stays in the menu bar. **Open at login** is a setting |

While the sheet is open, Apollo's own window is hidden, as on Android.

On a computer, Live doesn't pause when another app plays sound, because macOS doesn't tell apps about that the way Android does.

## Decisions

Tasks 14 to 19 test the first five. Until then they are assumptions.

- **Pip's code** is Kotlin Multiplatform in `app/shared/`. About 80% of it has no real tie to Android today.
- **Pip's drawing** is simple steps that shared code calls one after another. Android draws each one at once. Desktop collects them for Flutter.
- **Pip's shaders** stay Android's files. Flutter's are generated from them.
- **Windows over other apps** are native windows with Flutter inside. Pip gets a small Flutter engine of his own. The sheet borrows the app's view. Flutter's own multi-window support isn't in the stable version yet. The ports leave room to change to it.
- **The Mac's sandbox stays.** Apple says that sandboxed apps may post mouse and keyboard input but can't use Accessibility, so Pilot reads text from a picture.
- **Skydive's call** runs in Dart on desktop, with the WebRTC package that Live uses. Android keeps its own, because the screen and the microphone are tied to Android there.
- **The Mac app needs macOS 27,** which only runs on Apple silicon, so there is no Intel version to build.

## Not in this plan

- Building the Windows half, or running it on a PC.
- Mobile control on a computer, where Hermes itself uses your apps. Pilot does that through Skydive.
- The headset button, chat bubbles and Linux.
- New hats, moves or looks. Android's Pip is the reference.

## Android baseline

Task 3 fills this in, with the commit, the emulator and the spread between runs.

---

## Phase 1 — Tools and baselines

Nothing here changes the app. The recordings and numbers are what later tasks are compared with.

- [ ] **1. `dev` — Pictures of Pip on Android** `[T]`
  One command draws a fixed set of pictures on the emulator: every look, every idle move and hat change at fixed times, the wand, and all 69 hats at rest and tilted. Two runs of the same commit give the same pictures. It reports the largest difference between two sets.
- [ ] **2. `dev` — Cost of Pip on Android** `[T]`
  One command measures a release build at rest, asleep, in a silent call, while talking, in Battery Saver and with animations off: frames drawn per minute, processor time per frame and memory allocated per frame. It repeats each run and reports the spread.
- [ ] **3. `dev` — Record today's Pip** `[A]`
  Run both on `dev` before any Pip code moves. Write the numbers and the commit under [Android baseline](#android-baseline).
- [ ] **4. `dev` — Mac VM command** `[T]`
  `apollo-dev mac up|install|run|shot|record|down <task-id>`, like `apollo-dev device`. `up` waits while two macOS VMs run, from any project. `something/dev/mac.sh` already solves most of this, so start from what it does.
- [ ] **5. `dev` — Permissions that survive a rebuild** `[T]`
  macOS ties permissions to an app's signature, so test builds need the same test identity every time. Find out which permissions can be given in the VM without clicking, and script the clicks for the rest: microphone, screen recording and control of the computer. Never uses the release certificate.
- [ ] **6. `dev` — Keys, pointer and windows in the VM** `[T]`
  `apollo-dev mac press|click|drag|windows`, so that a proof can use shortcuts, drag Pip and list what floats over other apps.
- [ ] **7. `dev` — Pair the VM with a stack** `[T]`
  The app in the VM pairs with the task's stack on the host, chats, and reaches the fake voice's media ports.
- [ ] **8. `dev/fake-voice` — Recordings of real Skydive sessions** `[T]`
  Choose sessions from `~/Developer/skydive-experiment-results` that cover every command seen so far, and keep their messages as test data. This repository is public, so remove everything private and check each file by hand. Costs no allowance.
- [ ] **9. `dev/fake-voice` — Fake Skydive, start and video** `[T]`
  The start route that the plugin calls, a WebRTC session that takes the video and microphone, and a check that pictures arrive with the promised size and with times. Refuses a session as not signed in or used up.
- [ ] **10. `dev/fake-voice` — Fake Skydive, commands** `[T]`
  Sends scripted commands and tool calls in the recorded format and keeps the results it gets back. Can send commands late, out of order and on an old picture, cancel a confirmation, hang up and drop the connection.
- [ ] **11. `dev` — Script the fake Skydive** `[T]`
  `apollo-dev skydive queue|sessions|inspect|reset`, as `apollo-dev voice` does for Live. Document it in the README.
- [ ] **12. `dev` — Pilot scenes on Android** `[A]`
  Play today's Pilot against the fake: tap, type, scroll, drag, ink, confirm and cancel, the three tools, Stop, a touch by the user and a lost connection. These scenes guard Android when the code moves.
- [ ] **13. `dev` — Spend the real allowance carefully** `[T]`
  `voice real` counts Pilot sessions and seconds against [the budget](#real-skydive), runs one at a time, and prints the allowance before and after each. A debug build ends a Pilot session by itself after a set time, because the command can't. Prove all of it against the fake.

## Phase 2 — Prove the risky parts

Small experiments. Their code is thrown away, and what they find goes into [Decisions](#decisions). If one fails, change the plan before building on it.

- [ ] **14. `spike` — Kotlin in a Flutter desktop app** `[M]`
  Compile one real piece of Pip for Mac and Windows from this Mac. Call it from Flutter in a sandboxed release build. Measure the size and the time of a call, and settle how the library gets into both apps.
- [ ] **15. `spike` — Pip's shaders in Flutter** `[M]`
  Convert Pip and the jester, space helmet and propeller hats. Compare with Android's pictures and measure on the host how long a hat takes to draw. Check the limits on uniforms and arrays.
- [ ] **16. `spike` — A transparent floating window** `[M]`
  Pip's window over other apps with a Flutter engine of its own. No black frame, no focus taken, and clicks beside Pip reach the app below. Measure the memory of the second engine. Read Flutter's Windows source and say how the same would work there.
- [ ] **17. `spike` — One Flutter view, two windows** `[M]`
  Move the running app's view into a floating window and back, with typing, an input method, the clipboard and dialogs. Say how Windows would do it. If it fails, compare a second engine for the sheet with Flutter's own multi-window support.
- [ ] **18. `spike` — Live's sound on a computer** `[M]`
  Call the fake voice from a plain Mac build. Find a mute that sends silence on Mac and Windows, and a loudness that needs no native code. Try whether the VM has a microphone at all.
- [ ] **19. `spike` — Use the computer from the sandbox** `[M]`
  Move the pointer, click, type, share the screen and notice the user's own clicks and keys, all from the sandboxed app. List the permissions each needs and what macOS asks.
- [ ] **20. `spike` — Does Skydive accept a Mac?** `[Q]`
  So far every session said `windows`. Start a short one that says `macos` with a Command key, showing a made-up desktop. If it is refused, use `windows` and translate the keys. At most 2 sessions. Only Task 111 waits for this.
- [ ] **21. `plan` — Go or change course** `[D]`
  The orchestrator reads every result, updates the decisions and rewrites the tasks they affect. Ask Jeph only if Pip can no longer have one implementation, the sandbox has to go or a feature would be lost.

## Phase 3 — The shared Kotlin module (`app/shared/`)

- [ ] **22. `build` — Module for Android, Mac and Windows** `[K]` `[A]`
  A Kotlin Multiplatform module that the Android app uses like any other. Its tests run on the JVM and the Mac. The Android release build still installs and starts.
- [ ] **23. `build` — Nothing platform-specific inside** `[T]`
  `androidQuality` also formats, lints and tests the module, compiles its Windows library, and fails when shared code imports Android, Apple or Windows. Document the command in `AGENTS.md`.
- [ ] **24. `build` — The library in the Mac app** `[M]`
  Building the Mac app builds and bundles the library, in debug and release. Written so that the Windows build uses the same step.
- [ ] **25. `shared/native` — How Dart calls it** `[K]` `[M]`
  Creating and closing objects, text, numbers, errors and threads, in one place. A mistake in Kotlin reaches Dart as an error and doesn't end the app.
- [ ] **26. `build` — Windows compile check** `[W]`
  A workflow builds the Windows app with the library on GitHub's Windows runner and opens it, as the release already does. It runs when a branch named `windows-check/…` is pushed, because GitHub only offers a start button for workflows on `main`. It publishes nothing.

## Phase 4 — Pip moves into the shared module

Each task moves code with its tests and changes no behaviour. Android's pictures must stay the same.

- [ ] **27. `pip` — Curves, easing and wobble** `[K]` `[A]`
  `Curve`, `Easing`, `Wobble`, `OrbLag` and `MoveClock`.
- [ ] **28. `pip` — Resting and sleeping** `[K]` `[A]`
  The idle moves, habits, bedtime and sleep.
- [ ] **29. `pip` — Hands, mouth and wand** `[K]` `[A]`
  Hands, mouth shapes, waving, popping up and the movement of the wand.
- [ ] **30. `pip` — How hats sit and sway** `[K]` `[A]`
  Fit, shape, pose, soft parts and sway.
- [ ] **31. `pip` — The list of hats and how they change** `[K]` `[A]`
  `PipHat` without Android's resource numbers, and the three ways to change a hat.
- [ ] **32. `pip` — Pip's whole movement** `[K]` `[A]`
  `PipMotion` with moods and looks, which joins the parts above.
- [ ] **33. `pip` — Which hat is due** `[K]` `[A]`
  Random changes, holidays and the birthday. The caller passes in the date and time.
- [ ] **34. `bubble` — How the bubble flies** `[K]` `[A]`
  Drag, flick, glide, docking at an edge and the side that buttons open on.
- [ ] **35. `pip/drawing` — Drawing steps** `[K]`
  The few things a platform has to be able to draw: a shader, a path, a circle, a gradient, text, a kept picture, and moving and scaling. No step knows about Pip.
- [ ] **36. `pip/drawing` — Drawing steps on Android** `[A]`
  Android draws each step as it is called, straight onto its canvas. No list and no memory allocated per frame.
- [ ] **37. `pip/drawing` — Draw Pip's body and hands** `[K]` `[A]`
  The layers and everything passed to the shaders, in shared code.
- [ ] **38. `pip/drawing` — Draw the hats** `[K]` `[A]`
  The hat, its shadow, the gray look and when its kept picture has to be drawn again.
- [ ] **39. `pip/drawing` — Draw wand, stars and mute badge** `[K]` `[A]`
  Their paths, colours and timing in shared code.
- [ ] **40. `pip/drawing` — When to draw again** `[K]` `[A]`
  The rules for frame rates and for standing still. Android only reports Battery Saver, the screen and the animation setting.
- [ ] **41. `pip` — Android is as good as before** `[A]`
  Run Tasks 1 and 2 again on the release build. Same pictures and frame counts, and processor time and memory within the spread of the baseline. Otherwise fix it or undo the move.

## Phase 5 — Shaders

- [ ] **42. `pip/shaders` — Generate Flutter's shaders** `[T]`
  A tool turns Android's shader files into Flutter's. The Android files stay the only source. It fails with the file and line on anything it can't convert.
- [ ] **43. `build` — Shaders in the build** `[T]` `[M]`
  The app always gets shaders that match their source, and a stale one fails the checks. All 69 hats compile and load.
- [ ] **44. `pip` — A hat is added in one place** `[T]`
  Dart's list of hats comes from the shared one. A hat without a name, search words or picture fails the checks. Update “Add a hat” in the assistant guide.

## Phase 6 — Pip on the desktop

- [ ] **45. `pip/drawing` — Hand a frame to Flutter** `[K]`
  On desktop, the shared code writes its drawing steps into memory that Dart reads, and reuses it for every frame.
- [ ] **46. `pip/drawing` — Draw the steps in Flutter** `[M]`
  One Flutter painter for Mac and Windows. It knows the steps, not Pip.
- [ ] **47. `pip/drawing` — Keep the picture of a hat** `[M]`
  Hats are only drawn again when they turn or sway. Measure a frame with the slowest hat.
- [ ] **48. `dev` — Same Pip on both** `[M]`
  Draw the pictures of Task 1 on the Mac and compare them with Android's. Write down the tolerance and why it is needed. From now on this check runs for every change to Pip.
- [ ] **49. `desktop/domain` — What floats over other apps** `[U]`
  Ports for a floating window, the displays, power saving, reduced motion and the locked screen, in words that fit Mac and Windows.
- [ ] **50. `desktop/data` — Floating window on the Mac** `[M]`
  Transparent, above other apps, and never takes the focus unless it is asked to.
- [ ] **51. `desktop/data` — Clicks beside Pip** `[M]`
  Everything outside Pip reaches the app below, also while he moves, with a tall hat and while buttons are open.
- [ ] **52. `desktop/data` — Displays, Spaces and full screen** `[M]`
  Pip shows over full-screen apps and in every Space. He finds a place when a display is added, removed or changes its size. Test what one VM display allows and cover the rest with unit tests.
- [ ] **53. `pip` — Pip's own Flutter engine** `[M]`
  Starts with the assistant, gets looks, news and loudness from the app, and ends with it. The app survives a crash or restart of Pip's side.
- [ ] **54. `pip` — Pip at the edge** `[M]`
  Pops up, looks to the middle, remembers his place and pops away.
- [ ] **55. `pip` — Drag, flick, catch and the X** `[M]`
  With a mouse and a trackpad, by the shared rules from Task 34.
- [ ] **56. `pip` — Rest and save power** `[M]`
  Sleep, Low Power Mode, reduced motion, a locked screen and a sleeping display. Count frames as on Android.

## Phase 7 — The assistant on the desktop

- [ ] **57. `assistant/domain` — Take Android out of the assistant's ports** `[U]` `[A]`
  Names, wording and failures fit every platform. What a platform can't do is a stated ability, not a check for Android.
- [ ] **58. `app` — Start the assistant per platform** `[U]` `[A]`
  `main.dart` builds the same controller from Android's or the desktop's parts. The desktop part is off until Task 123, except in debug builds that ask for it.
- [ ] **59. `shared/keyboard` — One list of shortcuts** `[U]` `[M]`
  Move the shortcuts out of `chat_shell.dart`, so that the app and the sheet use the same list.
- [ ] **60. `desktop` — Keep running** `[M]`
  With the assistant on, closing the window leaves Apollo running, with a menu bar icon to open the assistant, open Apollo or quit. With it off, Apollo quits as today. Updates still install on quitting.
- [ ] **61. `desktop` — Global shortcut** `[M]`
  Opens the assistant from any app. ⌥Space on the Mac at first. Says so when another app has the shortcut. Stored as keys, not as Mac key codes.
- [ ] **62. `desktop` — Open at login** `[M]`
  A setting, off at first. Starts without a window.
- [ ] **63. `assistant/data` — The sheet's window** `[M]`
  The assistant's sheet in a floating window on the display with the pointer, resting near the bottom as on a wide Android screen.
- [ ] **64. `assistant` — Open and close with Pip** `[M]`
  The shortcut, a click on Pip, Esc and a click outside. Pip flies to his seat and back without a flicker or a second Pip.
- [ ] **65. `assistant` — Typing at once** `[M]`
  The text field has the focus when the sheet opens, input methods work, and the app you came from gets the focus back.
- [ ] **66. `assistant` — Shortcuts in the sheet** `[M]` `[A]`
  New chat, the nine recent chats, Inbox, next and previous, all chats, search, Settings and Esc, as in [the guide](DESKTOP.md#keyboard-shortcuts). They also work on Android with a keyboard.
- [ ] **67. `assistant` — Chats with a mouse** `[M]`
  The row, all chats and the Inbox with hover, scrolling and dragging a chat or Pip onto the X.
- [ ] **68. `assistant` — Files and screenshots** `[M]`
  Choose, drop and paste files. **Screenshot** takes a picture without Apollo in it.
- [ ] **69. `assistant` — When Apollo itself is in front** `[M]`
  The shortcut starts a new chat in Apollo. The button with two arrows opens the same chat there.
- [ ] **70. `assistant` — Pip shows what goes on** `[M]`
  He thinks, waves and opens what waits, and **Keep the bubble** works, by the rules Android has.
- [ ] **71. `assistant` — Assistant settings** `[M]` `[A]`
  Everything that applies on a computer: Pip's hats, sleep and birthday, chats and the bubble. Android's page stays as it is.
- [ ] **72. `assistant` — Choose the shortcut** `[M]`
  Record another shortcut, refuse one that can't work, and go back to the first.

## Phase 8 — Live on the desktop

Test with the fake voice as much as you like. It costs nothing.

- [ ] **73. `live/data` — Microphone** `[M]`
  Asking, refusal and the way to the system's setting, and never together with a voice message.
- [ ] **74. `live/data` — Mute that is silent everywhere** `[M]` `[A]`
  `setMicrophoneMuted` does nothing on Windows in `flutter_webrtc` 1.8.0, so use what Task 18 found. The fake voice's recording must be silent while muted. Android keeps what it has if the new way is worse there.
- [ ] **75. `live/data` — Loudness** `[M]`
  Of the user and the voice, for Pip's light and mouth, on Mac and Windows from the same code.
- [ ] **76. `live/data` — Language and time zone** `[U]`
  The computer's own, in the format that Android sends.
- [ ] **77. `live` — What appears beside Pip** `[K]` `[A]`
  The rules, wording and order of the three buttons and the approval card move into shared Kotlin. Android's views show them as before.
- [ ] **78. `live` — Buttons beside Pip** `[M]`
  Chat, mute and hang up.
- [ ] **79. `live` — Approval beside Pip** `[M]`
  The whole command and its buttons, also a long one. Only a click approves.
- [ ] **80. `live` — Start a call** `[M]`
  From the sheet and with **Open in Live**, with the introduction and every notice, in words that fit a computer.
- [ ] **81. `live` — Pip during a call** `[M]`
  Listening, talking, thinking, muted and on hold.
- [ ] **82. `live` — Chat during a call** `[M]`
  Typing, reading along and turning the chat off.
- [ ] **83. `live` — Ending and interruptions** `[M]`
  Hang up, the X, a quiet call, sleep, a locked screen, a lost connection, and headphones that come and go.
- [ ] **84. `live` — Live settings** `[M]`
  Sign-in status, voice, quiet time and **Open in Live**. No headset button.
- [ ] **85. `dev` — Live scenes on the Mac** `[T]` `[M]`
  `apollo-dev live run` plays the scenes that apply in the VM too, from the same list.
- [ ] **86. `screen/data` — A picture of the screen for Hermes** `[M]`
  With **Hermes can see my screen** on, by the same rules as on Android: only while it works on your question, and never Apollo itself.
- [ ] **87. `plugin` — Tell Hermes it is a computer** `[U]` `[M]`
  The screen tool's name and text fit phones, tablets and computers. Ask about the screen in a chat and in a Live call.

## Phase 9 — Pilot's logic moves into the shared module

Each task moves code with its tests. Android keeps its behaviour.

- [ ] **88. `pilot` — Skydive's messages** `[K]` `[A]`
  Commands, events and results, with a JSON reader that exists on every platform. Test with the cleaned recordings.
- [ ] **89. `pilot` — Order and time** `[K]` `[A]`
  The queue, the picture clock, sizes, and commands that came too late.
- [ ] **90. `pilot` — Ink** `[K]` `[A]`
  Strokes, colours and the board.
- [ ] **91. `pilot` — Carry out commands** `[K]` `[A]`
  The runner, confirmations with their countdown, and what happens when the user takes over. A finger or a mouse does the work behind a port.
- [ ] **92. `pilot` — Tools and limits** `[K]` `[A]`
  `open_app`, `open_link` and `read_screen`, and what Skydive may not touch.
- [ ] **93. `pilot` — Draw ink with the drawing steps** `[K]` `[A]`
  Including written text. Android uses it too.
- [ ] **94. `pilot` — Android's Pilot is as good as before** `[A]`
  All scenes of Task 12, in debug and release, and the time from a command to the touch.
- [ ] **95. `pilot` — Pilot in the desktop library** `[K]`
  Commands in, orders for the hands and drawing steps out, without blocking the app.
- [ ] **96. `plugin` — Say which computer it is** `[U]`
  `start_pilot` takes `android`, `macos` or `windows`. Regenerate the protocol files. App and plugin are updated together, as always.
- [ ] **97. `plugin` — Instructions per platform** `[U]`
  A computer gets its own text about the mouse, keys, windows and tools. It says `windows` to Skydive until Task 20 has an answer. Android's request to OpenAI stays the same, byte for byte.

## Phase 10 — Pilot on the Mac

Against the fake Skydive, until Task 111.

- [ ] **98. `pilot/domain` — What a computer's hands can do** `[U]`
  Move, click, drag, scroll, type and press, open an app or link, read the screen, and notice the user. Fits Mac and Windows.
- [ ] **99. `pilot/data` — Mouse** `[M]`
  Move, left and right click, double click, drag and scroll, at the right place on a Retina display.
- [ ] **100. `pilot/data` — Keyboard** `[M]`
  Text in any language, emoji, special keys and shortcuts, with different keyboard layouts and an input method on. No key stays down when a session ends.
- [ ] **101. `pilot/data` — Open apps and links** `[M]`
  By the name the user sees, from the sandbox. The same kinds of links as on Android.
- [ ] **102. `pilot/data` — Read the screen** `[M]`
  Recognizes the text in a picture of the screen, because the sandbox can't use Accessibility.
- [ ] **103. `pilot/data` — Notice the user** `[M]`
  A click, a scroll, a key or a real movement of the mouse stops what Skydive is about to do. Its own input never counts as the user's.
- [ ] **104. `pilot/data` — Share the screen** `[M]`
  The permission, which display, and the size of the picture. Says so when macOS refuses or the user stops it.
- [ ] **105. `pilot/data` — The call to Skydive** `[M]`
  Sends the screen and the microphone, and matches the time of each picture to Skydive's commands.
- [ ] **106. `pilot` — Ink over the screen** `[M]`
  Above every app, and clicks go through it.
- [ ] **107. `pilot` — Banner and confirmation** `[M]`
  **Pilot is on** with **Stop**, which can be moved, and the card that asks before something is sent. Their wording and rules come from shared code.
- [ ] **108. `pilot` — Pip waves his wand** `[M]`
  The same wand as on Android, whenever Skydive acts.
- [ ] **109. `pilot` — What Skydive can't touch** `[M]`
  Apollo itself, the locked screen, and password fields while macOS protects the keyboard.
- [ ] **110. `pilot` — A whole Pilot session** `[M]`
  Start it from the sheet with its introduction and notices. Every scene of Task 12 that fits a computer runs against the fake, and every way to end it leaves nothing on the screen.
- [ ] **111. `pilot` — First sessions with the real Skydive** `[Q]`
  In the VM with made-up content. One prepared session does as much as possible: click, type, scroll, draw, use every tool, ask Hermes, confirm and hang up. At most 3 sessions. Turn what differs from the fake into a fake scene first, then fix it there.

## Phase 11 — Finish

- [ ] **112. `app` — Every flow on the Mac** `[M]`
  Everything in [What you get](#what-you-get) from start to end in a release build where possible, in light and dark, with screenshots and a recording.
- [ ] **113. `app` — Every flow on Android** `[A]`
  Tasks 1 and 2 again, the Live and Pilot scenes, the sheet, the settings, hats, both edges and a restart, in a release build where possible.
- [ ] **114. `app` — Accessibility** `[M]` `[A]`
  VoiceOver and TalkBack reach every button beside Pip, in the sheet, the banner and the cards. Large text and reduced motion work.
- [ ] **115. `app` — What it costs on a Mac** `[M]`
  Processor time and memory with Pip at rest, asleep, in a call and with the assistant off. Pip at rest must not keep the computer awake.
- [ ] **116. `build` — Release build** `[T]` `[M]`
  The signed app contains the library and all shaders, asks for no permission it doesn't use, keeps the sandbox, lists new licences and updates from the last release. Nothing is published.
- [ ] **117. `build` — Windows still builds and opens** `[W]`
  Task 26 on the finished code. The assistant is hidden there and chat works as before.
- [ ] **118. `docs` — What Windows still needs** `[D]`
  One list in `DESKTOP.md`: each port without a Windows side, what to use, and what has never been tried. A reviewer checks it against the code.
- [ ] **119. `pilot` — The finished Pilot with the real Skydive** `[Q]`
  2 sessions on the Mac and 1 on the Android emulator, because Android's code has moved too. The plan isn't done without this.
- [ ] **120. `live` — Live with the real voice** `[Q]`
  The main flows from the VM in a few short calls. Run it after the Skydive sessions, because both may use the same allowance.
- [ ] **121. `docs` — Guides** `[D]`
  The README, the desktop and assistant guides, the design document, `AGENTS.md`, and the release notes: app and plugin are updated together.
- [ ] **122. `app` — Final adversarial audit** `[D]`
  Fresh read-only reviewers each try to prove one thing wrong: nothing got worse on Android, nothing is implemented twice, nothing closes the door to Windows, nothing leaks a login or the screen. Real findings become tasks here.
- [ ] **123. `app` — Turn it on for the Mac** `[M]`
  The assistant appears in the Mac's settings, off until the user turns it on.
- [ ] **124. `app` — On Jeph's own Mac and phone** `[H]`
  Only with Jeph: echo over speakers, headphones, a real microphone, several displays, how smooth it feels, and battery use on both. Before a release.

---

## Build order

The steps show what can run side by side. A task doesn't wait for its step, only for the tasks it needs.

**The longest chain decides how long the plan takes,** so its tasks go first: 4, 7, 18, 21, 22, 23, 27, 30, 31, 32, 35, 36, 37, 38, 40, 53, 54, 64, 65, 80, 81, 83, 85, 117, 118, 121, 122, 123, 124.

| Step | Tasks |
| --- | --- |
| 1 | 1, 2, 4, 8, 9, 57, 96 |
| 2 | 3, 5, 6, 7, 10, 13, 14, 15, 16, 17, 58, 97 |
| 3 | 11, 18, 19, 59, 71, 73, 76 |
| 4 | 12, 20, 21, 74, 75, 104 |
| 5 | 22, 42, 49, 98 |
| 6 | 23, 24, 43, 50, 60, 99, 100, 101, 102 |
| 7 | 25, 26, 27, 34, 51, 52, 61, 62, 63, 88, 103 |
| 8 | 28, 29, 30, 72, 77, 89, 90 |
| 9 | 31, 91 |
| 10 | 32, 33, 44, 92 |
| 11 | 35, 95 |
| 12 | 36, 45, 105, 107, 109 |
| 13 | 37, 46, 93 |
| 14 | 38, 39, 94, 106 |
| 15 | 40, 47 |
| 16 | 41, 53 |
| 17 | 48, 54 |
| 18 | 55, 56, 64 |
| 19 | 65, 67, 69, 70, 78, 108 |
| 20 | 66, 68, 79, 80 |
| 21 | 81, 84, 86, 110, 113 |
| 22 | 82, 83, 87, 111 |
| 23 | 85 |
| 24 | 112, 117 |
| 25 | 114, 115, 116, 118, 119 |
| 26 | 120, 121 |
| 27 | 122 |
| 28 | 123 |
| 29 | 124 |

### What each task needs

- 1: nothing
- 2: nothing
- 3: 1, 2
- 4: nothing
- 5: 4
- 6: 4
- 7: 4
- 8: nothing
- 9: nothing
- 10: 8, 9
- 11: 10
- 12: 11
- 13: 9
- 14: 4
- 15: 1, 4
- 16: 4
- 17: 4
- 18: 7
- 19: 5, 6
- 20: 11, 13
- 21: 14, 15, 16, 17, 18, 19
- 22: 21
- 23: 22
- 24: 22
- 25: 24
- 26: 24
- 27: 3, 23
- 28: 27
- 29: 27
- 30: 27
- 31: 30
- 32: 28, 29, 31
- 33: 31
- 34: 3, 23
- 35: 32
- 36: 35
- 37: 36
- 38: 37
- 39: 37
- 40: 38, 39
- 41: 33, 34, 40
- 42: 21
- 43: 22, 42
- 44: 31, 43
- 45: 25, 35
- 46: 43, 45
- 47: 38, 46
- 48: 41, 47
- 49: 21
- 50: 49
- 51: 50
- 52: 50
- 53: 40, 46, 50
- 54: 51, 53
- 55: 52, 54
- 56: 54
- 57: nothing
- 58: 57
- 59: 6
- 60: 49, 58
- 61: 60
- 62: 60
- 63: 50, 58
- 64: 54, 61, 63
- 65: 64
- 66: 59, 65
- 67: 64
- 68: 65
- 69: 64
- 70: 56, 64
- 71: 4, 58
- 72: 61, 71
- 73: 5, 7, 58
- 74: 73
- 75: 73
- 76: 58
- 77: 34
- 78: 55, 77
- 79: 78
- 80: 65, 74, 75, 76
- 81: 70, 78, 80
- 82: 81
- 83: 79, 81
- 84: 71, 80
- 85: 82, 83
- 86: 68
- 87: 80, 86
- 88: 12, 23
- 89: 88
- 90: 88
- 91: 89, 90
- 92: 91
- 93: 36, 90
- 94: 92, 93
- 95: 25, 92
- 96: nothing
- 97: 96
- 98: 21
- 99: 98
- 100: 98
- 101: 98
- 102: 98
- 103: 99, 100
- 104: 19, 58
- 105: 11, 74, 95, 96, 104
- 106: 46, 51, 93, 95
- 107: 51, 95
- 108: 56, 95
- 109: 95, 103
- 110: 80, 97, 101, 102, 105, 106, 107, 108, 109
- 111: 20, 110
- 112: 44, 48, 62, 66, 67, 69, 72, 84, 85, 87, 110
- 113: 48, 66, 71, 74, 77, 94, 97
- 114: 112
- 115: 112
- 116: 112
- 117: 26, 85, 110
- 118: 117
- 119: 111, 112, 113
- 120: 119
- 121: 112, 113, 118
- 122: 114, 115, 116, 120, 121
- 123: 122
- 124: 123

## Changes

- **2027-01-01.** Written with Jeph. He wants one implementation of Pip, no loss on Android, and Windows kept possible. He asked for a real Skydive test with as little of the allowance as possible.
