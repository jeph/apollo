# Desktop assistant plan

Status: in progress on `dev`. The Mac assistant stays hidden in releases until Task 127.

**The goal.** The assistant, Pip, Live and Pilot work on the Mac as they do on Android, over any app. On the Mac, both Pilot and Hermes use the real pointer and keyboard in the foreground window the user chooses. Windows can follow without a redesign. Android doesn't get slower, use more battery or lose anything.

## How to use this plan

This is a guide, not a script. It was written before any of the code, so parts of it will turn out to be wrong.

**When the plan stops making sense, change it.** Rewrite, split, merge, reorder, add or remove tasks until it describes the work that should happen, then carry on. Every agent should speak up when its task no longer fits. The orchestrator makes the change.

- **Change only what you learned,** in a `docs: …` commit of its own, and add a line to [Changes](#changes) with the reason. Keep the numbers of finished tasks. A new task gets a letter, such as 31a.
- **Keep the goal and the standard of proof.** Change a proof when it can't be run or doesn't prove the behaviour, never because the work fails it.
- **Ask Jeph first** before dropping a feature, accepting anything worse on Android, writing something twice, giving up the Mac's sandbox, adding a dependency that isn't a community standard, or spending more than [the Skydive budget](#real-skydive).

`AGENTS.md` is the authority for every rule here. Read it before each task.

### Who does what

- **The orchestrator manages and writes no code.** It hands out tasks, watches progress, lands results, and keeps this plan, the [working file](#the-working-file), the VM slots and the Skydive budget.
- **One subagent does each task,** in its own worktree from `dev`, with its own stack, emulator, VM and ports. Name all of them after the task, such as `da031`.
- **A task starts as soon as everything it needs is on `dev`.** Don't wait for the rest of its [step](#build-order). Run as many side by side as the computer allows.
- **Tasks that change the same files share a lane** and run one after another with the same agent.

### The working file

All agents, the orchestrator included, share one file for progress and for what the others should know: `../apollo-worktrees/desktop-assistant.md`, seen from the main checkout. It lies outside the repository, so every worktree uses the same one and nobody can commit it by accident. The orchestrator creates it before the first task and gives every agent its full path.

| Section | What goes in |
| --- | --- |
| **Now** | One line per running task: agent, worktree, emulator or VM, how far it is, and what blocks it |
| **Shared** | VM slots, and what is left of the Skydive budget |
| **Good to know** | What others would otherwise find out again: traps, commands that work, measurements, and agreements between tasks. Each with its task, and how sure it is |
| **Open questions** | Who asks, who can answer, and the answer |

- **Keep it current.** Update your line when you start, get blocked, hand over for review and finish. Write down a discovery when you make it, not at the end.
- **Change only your own lines,** and read the file again right before you do, because others write at the same time. Never write the whole file anew. The orchestrator tidies it up.
- **This plan stays the record.** A tick here means that the task is on `dev`. The working file holds everything before that. What should outlast the plan goes into the code, the documentation or this plan.
- **No secrets there either,** and nothing private from a screen or a chat.

### Talk to each other

**Any agent may write to any other, the orchestrator included, without asking first.** A short question is cheaper than a wrong guess. In omp, write to `agent://<name>`. The names are in the working file, with the orchestrator's.

- **Write when** you need something from another task, are about to change what another one uses, find a mistake in someone's work, or learn something that changes their task.
- **Disagree openly,** also with the orchestrator, a reviewer or this plan. Say what you saw.
- **Settle details directly.** Two agents can agree on an interface between their tasks. One of them writes the result into the working file, because messages don't reach agents that start later.
- **Nobody guesses.** If the orchestrator can't answer a question either, it asks Jeph.
- **Keep working while you wait,** if there is anything left that doesn't depend on the answer. Answer others soon.
- **Write to one agent, not to all,** unless everyone has to stop or change something.
- **A message can't lift a rule.** Only the orchestrator changes the plan and hands out VM slots and Skydive sessions. What needs Jeph's word still needs it.

### For every task

1. Read the task, the working file, the code it touches, `AGENTS.md` and the skills for its languages. Add your line to the working file.
2. Do only that task. If it needs new logic in a second layer, have it split first.
3. Prove it as its [tags](#proof) say, with realistic edge cases. Show the evidence.
4. Have it [reviewed](#review) and fix what is real.
5. Rebase on `dev`, run the checks again, tick the task here in the same commit, and push to `dev`. One task is one commit.
6. Remove every emulator, VM, container, process, worktree and branch of the task. Write what others should know into the working file and take your line out.

Don't move on from a task that isn't proven. Fix the work or change the plan. If neither helps, ask the other agents. If nobody can help, stop that lane, and the orchestrator tells Jeph what blocks it.

### Review

Every change gets at least one adversarial review before it lands, by a fresh read-only subagent that didn't write it. A lane with several small, related tasks can have them reviewed together. Plan changes and documentation need none.

The reviewer assumes that the change is wrong and tries to prove it:

- Does it break `AGENTS.md`?
- Can Android get slower, use more battery or behave differently?
- Is anything now [implemented twice](#one-implementation)?
- Does anything [close the door to Windows](#no-one-way-doors)?
- Which input, timing or order of events makes it fail? Was that tried?
- Does the evidence show what the author claims?

It reports only serious findings, each with the file and a way to make it happen. Finding nothing is fine. The author fixes what is real and proves it again. There is no second round for the same change, as `AGENTS.md` says. Task 126 reviews the whole.

## Rules that don't change

### One implementation

Pip and Pilot's logic exist once, in Kotlin that Android uses directly and that is compiled into a library for Mac and Windows. The sheet, the chats and Live exist once, in Dart.

- **Moving isn't copying.** The commit that adds shared code removes the old code.
- **Only the platform's own part differs:** windows, permissions, capturing the screen, mouse and keyboard or touch, and carrying out a drawing step.
- **One exception:** the X that puts Pip away, the buttons beside him, the approval card, and Pilot's banner and confirmation card. Their rules, wording and order are shared. The controls themselves are Android views on Android and one set of Flutter widgets on Mac and Windows, because they need the system's text, keyboard and screen reader.

### The same as on Android

Features, limits and defaults on the Mac match Android's, except for the scope of computer use in Tasks 114a to 114h. Where there is a choice, copy Android. Write the reason for differences into [Changes](#changes).

### No one-way doors

Windows isn't built or tried by hand in this plan, but nothing may stand in its way.

- Every Mac feature sits behind a port whose words also fit Windows. Shared code has no Mac types, names or key codes.
- The author of a port names what Windows would use. If there is nothing, stop and change the design.
- Shared Kotlin compiles for Windows with every change. New packages support both systems.
- Releases already build and open the Windows app, so that has to keep working, with the assistant hidden.

| Part | Mac | Windows, later |
| --- | --- | --- |
| Floating window | Panel that doesn't take the focus | Topmost transparent window that doesn't take the focus. Draw it with DirectComposition, because windows updated with `UpdateLayeredWindow` can't be left out of pictures |
| Clicks beside it | A second window that holds the clickable shape | The same, as a layered window |
| Left out of screen pictures | `sharingType`, or the filter of a picture | `WDA_EXCLUDEFROMCAPTURE` |
| Displays | `NSScreen` | `EnumDisplayMonitors`, `WM_DISPLAYCHANGE` |
| Saving power | Low Power Mode | `GetSystemPowerStatus` |
| Reduced motion | Accessibility display options | `SPI_GETCLIENTAREAANIMATION` |
| Locked screen | Session notifications | `WTSRegisterSessionNotification` |
| Screen that is off | `NSWorkspace` notifications | `GUID_CONSOLE_DISPLAY_STATE` |
| Global shortcut | `RegisterEventHotKey` | `RegisterHotKey` |
| Menu bar icon | Status item | Notification area |
| Open at login | Login item | Startup entry |
| Screen picture and video | Pick one window with ScreenCaptureKit | Windows Graphics Capture |
| Mouse and keyboard | Posted events | `SendInput` |
| Noticing the user | Event monitors | Low-level input hooks |
| Reading the screen | Text recognition | UI Automation or text recognition |
| Time zone | `TimeZone` | `Windows.Globalization.Calendar`, which gives the IANA name |
| Shared Kotlin | `.dylib` | `.dll` |

Nobody has tried the Windows column. Task 21 corrects it from Flutter's source and Microsoft's documentation, and Task 122 turns it into a list of what is left.

### Android stays as it is

- Every task that touches Android or shared code runs on an Android emulator too.
- Pip's pictures, frame counts, processor time and memory are compared with the [baseline](#android-baseline). Worse means not done.
- An emulator can't measure battery use. Jeph's phone does that in Task 128, before a release.

### Nothing is released by this plan

Work lands on `dev`. The assistant stays hidden on desktop until Task 127. Only Jeph decides about `main` and a release.

## Testing with OpenAI

| What | Everyday work | Real service |
| --- | --- | --- |
| Live | Fake voice in the `dev/` stack | Allowed, in short calls. It may use the same allowance as Skydive |
| Pilot | Fake Skydive, Tasks 9 to 11 | **Required** |

### Real Skydive

**Pilot isn't done until it has worked with the real Skydive.** The fake only repeats what we already know. Jeph lifted the earlier limit of 10 sessions on 2027-01-01, after an account reset: use as many real sessions as a task needs.

- **Ask the real service early.** Tasks 20 and 20a compare it with the fake before any Pilot code moves. Tasks 115 and 123 run the finished Pilot with it.
- **Still fix bugs against the fake.** It answers the same each time and costs nothing. When the real service does something new, record the messages, add a fake scene, fix it there, then try it for real again.
- **One session at a time,** each ending by itself after at most 5 minutes. No retries by a script.
- **Track weekly use.** For this plan, if a required test needs more than the default 80%, run `voice real` with `--max-used-percent 100`. Note sessions, minutes and percent in the [working file](#the-working-file).
- **Show only made-up content,** in the VM or an emulator. Never use Jeph's own desktop or phone, even for one window.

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
- **A VM can't show everything:** echo, real microphones and headphones, several displays, how smooth it feels, and battery use. Say so, and leave it to Task 128.

## What you get

| On Android | On the Mac |
| --- | --- |
| Hold the power button | A shortcut that works in every app, ⇧⌥Space at first, or a click on Pip |
| The sheet with your chats, over any app. **New:** also over Apollo itself | The same |
| Keyboard shortcuts in Apollo | The same ones in the sheet too |
| Pip at the edge, with hats, moves and sleep. **New:** he stays when Apollo opens | The same |
| Live, with buttons and approvals beside Pip | The same, except for the headset button |
| Hermes looks at the screen | Hermes sees only the approved target |
| Mobile control from an assistant chat or Live | Hermes can use the chosen window while it's in front. The user can take over or stop it |
| Pilot, with ink, banner, confirmation and wand | The same, with the same foreground controls and app permissions as Hermes |
| Runs in the background | On the Mac, closing the window never quits Apollo, with the assistant on or off. With it on, there is a menu bar icon too. **Open at login** is a setting |

Apollo's own window stays where it is while the sheet is open. It is in the background and keeps up with everything, also when both show the same chat.

On a computer, Live doesn't pause when another app plays sound, because macOS doesn't tell apps about that the way Android does.

## Decisions

Tasks 14 to 20 tried the risky parts in small experiments. All of them worked, so nothing had to be dropped (Task 21).

- **Pip's code** is Kotlin Multiplatform in `app/shared/`. Task 14 built it on this Mac for Android (as `jvm()`), for the Mac and for Windows, and ran Pip's whole movement as a Mac program. Android includes it like any other module. The desktop app builds it alone with its own Gradle wrapper, so it needs Java but not Android's SDK.
- **The library gets into the desktop app** through a Dart build hook, `app/hook/build.dart`, which is the same for Mac and Windows. A call from Dart takes about 15 nanoseconds and writing a whole frame about a microsecond. Kotlin has no Windows version for ARM, so a PC with an ARM chip runs Apollo in emulation.
- **The words beside Pip** in a call, which are the three buttons and the approval card, are written once, in Dart. It already wrote the approval and runs during every call. Android gets them with the look of the bubble, and the desktop's widgets use them directly. Shared Kotlin can't tell all hidden characters apart, which matters for a command that someone approves.
- **Pip's drawing** is simple steps that shared code calls one after another. Android draws each one at once. Desktop collects them for Flutter.
- **Pip's shaders** stay Android's files. Flutter's are generated from them by a script. Task 15 converted Pip and all 69 hats, and no picture differs from Android's by more than 2 of 255. Three rules make that work: pack a shader's values into one array, because Metal allows only 31 separate ones, draw without `isAntiAlias`, and keep a hat's picture as `rgbaFloat32`.
- **A hat's first use** costs the computer 0.3 to 0.6 seconds of compiling, once per Mac, and everything in the same engine stands still meanwhile. So hats load one at a time, before they are needed, and never while something moves. On GitHub's Windows runner, which has no graphics chip, all 141 shaders draw without an error, and the slowest, the hearts, takes 2.5 seconds at first (Task 26).
- **Apollo's window, the sheet and Pip are three windows of one running app,** so all of them follow the same chats. Task 17 saw this in a release build. Apollo's window stays the normal first one. The others are added when the assistant first opens, with a switch inside Flutter that isn't public (`enableMultiView`). If an update removes it, only the assistant is unavailable, and a check before a release notices. On Windows, Flutter offers the same without a switch, and the Dart code is the same. An engine for each window would mean sharing chats, database and connection between them, so that isn't the way out.
- **Flutter draws every window again for every frame.** Pip moving behind an open sheet took 30% of a core in the experiment, so windows without a change have to be skipped.
- **Pip's window** is two windows of a fixed size. One shows him and ignores the mouse. A plain native one holds his clickable shape and passes clicks on. Task 16 saw this work without any permission and without taking the focus. Resizing is avoided, because it stops the app until Flutter has drawn again. On Windows, a transparent window is the biggest unknown.
- **The first shortcut** is ⇧⌥Space on the Mac, because ⌥Space is taken on Jeph's. Windows gets one of its own later, because Alt+Space opens a window's menu there.
- **The Mac's sandbox stays.** Apple says that sandboxed apps may post mouse and keyboard input but can't use Accessibility, so Pilot reads text from a picture.
- **Live's sound** is the package Apollo already has, `flutter_webrtc`. Task 18 made calls to the fake voice from a sandboxed Mac build. The mute Android uses turns the orange dot off on the Mac, but the package undoes it whenever it starts to record, such as when a call starts muted. So a small native processor blanks the sound there. Windows needs one too, where that mute does nothing. The package reports loudness too slowly for Pip's mouth (every 130 ms, Android measures every 30), so each system measures it with a little native code at the same two points.
- **Skydive's call** runs in Dart on desktop, with the WebRTC package that Live uses. Android keeps its own, because the screen and the microphone are tied to Android there.
- **Opening an app with Pilot.** As on Android before Task 92, a click can overtake `open_app` if Skydive sends it without waiting for the answer. Waiting for the sheet to close preserves the order of the requests, not when they finish.
- **Skydive's keys on a Mac.** Nothing is translated. In 28 real sessions (Task 20) Skydive accepted `macos` and used ⌘C, ⌘Tab, ⌥⌫, `fn` and Spotlight by itself. Some keys only come if they are offered: F1 to F12, Mission Control, Show Desktop, moving between Spaces, and the screenshot.
- **Skydive's limits.** A picture may have at most 16,384 blocks of 16 by 16 pixels, about 2720x1536. Above that, Skydive closes the channel without a word. After "Stop" it still sends commands it had already decided on, so Apollo has to drop those itself. A session ends with `session.close`, and after Skydive's own hang-up Apollo has to close it.
- **Permissions on a Mac.** The user picks a window to share. This doesn't require access to the whole display. Control also needs approval for the app and permission from macOS. Noticing the user's clicks needs none. Noticing keys without a further permission works through the system's idle counters. Without the permission to control, macOS drops clicks and keys silently, so Apollo has to check first. A mark on Apollo's own events tells them apart from the user's.
- **The Mac app needs macOS 27,** which only runs on Apple silicon, so there is no Intel version to build.

## Not in this plan

- Building the Windows half, or running it on a PC.
- Installing a third-party computer-use service, working while the computer is locked, or granting system permissions on the user's behalf.
- The headset button, chat bubbles and Linux.
- New hats, moves or looks. Android's Pip is the reference. The only changes to Android are the two marked **New** under [What you get](#what-you-get).

## Android baseline

Android's Pip before any of his code moved is commit 65fe0f17. His 1,431 pictures, his dev release APK and every measurement are kept outside the repository, beside the worktrees, in `pip-pictures-65fe0f17` and `pip-cost-65fe0f17`. Two emulators drew the same pictures to the pixel.

`apollo-dev pip cost` measured him with the Santa hat on an Android 17 emulator (arm64) on a busy Mac. Each number is the median, and behind it the lowest and highest of 6 to 10 measurements:

| Situation | Objects per frame | Bytes per frame | Wanted frames per minute |
| --- | --- | --- | --- |
| At rest | 24 (always) | 680 (always) | 516 (514 to 527) |
| At rest, during blinks and moves | 22.8 (22.0 to 23.7) | | 1,819 (1,800 to 1,881) |
| Asleep | 26 (25.5 to 26) | 712 (712 to 880) | 903 (900 to 910) |
| Silent call | 21 (21 to 36) | 624 (624 to 694) | 1,241 (1,230 to 1,263) |
| Talking | 22 (22 to 22.7) | 640 (640 to 656) | 1,820 (1,800 to 1,864) |
| Battery Saver, or without animations | no frames | no frames | 0 (always) |

- The outliers come from a busy Mac, which counts a frame in the wrong half second. So compare medians.
- Talking was measured with commit a861f90d. Between the two, only the way in which tests pass him a movement changed.
- After Task 73, he drew the same at rest over Apollo as over the home screen: 25 objects, 696 bytes and about 520 wanted frames a minute. The one object more than in the table was already there before Tasks 72 and 73.
- Finding out what Pip has to keep clear of took about 0.04 ms a frame while an answer streamed and the chat scrolled in a release build. Without Pip on the screen, Apollo used no more processor time than before, as far as the busy Mac let us tell.
- While he stands still, the app allocates almost nothing: 0 KB a minute, once 19.
- After Tasks 27 and 37, objects, bytes and wanted frames were the same as before, at rest and asleep. After Task 27 they were also the same in a silent call.
- After Task 40, all 1,431 pictures were the same to the pixel. Its release build and this one took turns in a call, and both made 21 objects and 624 bytes per frame in a silent one, and 22 objects and 640 bytes while he talks, with about as many wanted frames. That rests on few measurements, because the Mac was too busy: in a silent call 1 of this build and 2 of the new one, and while he talks 4 and 2. Of those six, the three at a load of 290 to 460 came out different (21 to 31 objects) and don't count.
- At rest and in Battery Saver, the builds of Tasks 37 and 40 were equal. Asleep was last compared after Task 37. Without animations was compared only in the sheet and on the lock screen. No processor time pointed to a slower Pip, but the load was too high to call them equal.
- Processor time depends on what else the Mac does, so it isn't listed here. Measure this build and the new one in turn.

---

## Phase 1 — Tools and baselines

Nothing here changes the app. The recordings and numbers are what later tasks are compared with.

- [x] **1. `dev` — Pictures of Pip on Android** `[T]`
  One command draws a fixed set of pictures on the emulator: every look, every idle move and hat change at fixed times, the wand, and all 69 hats at rest and tilted. Two runs of the same commit give the same pictures. It reports the largest difference between two sets.
- [x] **2. `dev` — Cost of Pip on Android** `[T]`
  One command measures a release build at rest, asleep, in a silent call, while talking, in Battery Saver and with animations off: frames drawn per minute, processor time per frame and memory allocated per frame. It repeats each run and reports the spread.
- [x] **3. `dev` — Record today's Pip** `[A]`
  Before any Pip code moves, keep the pictures and the memory numbers, and write them with the commit under [Android baseline](#android-baseline). Processor time and frames follow when the Mac is quiet. They don't hold anything up, because Task 41 builds this commit again.
- [x] **4. `dev` — Mac VM command** `[T]`
  `apollo-dev mac up|install|run|shot|record|down <task-id>`, like `apollo-dev device`. `up` waits while two macOS VMs run, from any project. `something/dev/mac.sh` already solves most of this, so start from what it does.
- [x] **5. `dev` — Permissions that survive a rebuild** `[T]`
  macOS ties permissions to an app's signature, so test builds need the same test identity every time. Find out which permissions can be given in the VM without clicking, and script the clicks for the rest: microphone, screen recording and control of the computer. Never uses the release certificate.
- [x] **6. `dev` — Keys, pointer and windows in the VM** `[T]`
  `apollo-dev mac press|click|drag|windows`, so that a proof can use shortcuts, drag Pip and list what floats over other apps.
- [x] **7. `dev` — Pair the VM with a stack** `[T]`
  The app in the VM pairs with the task's stack on the host, chats, and reaches the fake voice's media ports.
- [x] **7a. `dev` — Sound in the VM** `[T]`
  `apollo-dev mac sound` gives a VM a made-up microphone and speaker, and plays a file into the microphone. A VM never gets the Mac's real ones.
- [x] **8. `dev/fake-voice` — Recordings of real Skydive sessions** `[T]`
  Choose sessions from `~/Developer/skydive-experiment-results` that cover every command seen so far, and keep their messages as test data. This repository is public, so remove everything private and check each file by hand. Costs no allowance.
- [x] **9. `dev/fake-voice` — Fake Skydive, start and video** `[T]`
  The start route that the plugin calls, a WebRTC session that takes the video and microphone, and a check that pictures arrive with the promised size and with times. Refuses a session as not signed in or used up.
- [x] **10. `dev/fake-voice` — Fake Skydive, commands** `[T]`
  Sends scripted commands and tool calls in the recorded format and keeps the results it gets back. Can send commands late, out of order and on an old picture, cancel a confirmation, hang up and drop the connection.
- [x] **11. `dev` — Script the fake Skydive** `[T]`
  `apollo-dev skydive queue|sessions|inspect|reset`, as `apollo-dev voice` does for Live. Document it in the README.
- [x] **12. `dev` — Pilot scenes on Android** `[A]`
  Play today's Pilot against the fake: tap, type, scroll, drag, ink, confirm and cancel, the three tools, Stop, a touch by the user and a lost connection. These scenes guard Android when the code moves.
- [x] **13. `dev` — Spend the real allowance carefully** `[T]`
  `voice real` counts Pilot sessions and seconds against [the budget](#real-skydive), runs one at a time, and prints the allowance before and after each. A debug build ends a Pilot session by itself after a set time, because the command can't. Prove all of it against the fake.

## Phase 2 — Prove the risky parts

Small experiments. Their code is thrown away, and what they find goes into [Decisions](#decisions). If one fails, change the plan before building on it.

- [x] **14. `spike` — Kotlin in a Flutter desktop app** `[M]`
  Compile one real piece of Pip for Mac and Windows from this Mac. Call it from Flutter in a sandboxed release build. Measure the size and the time of a call, and settle how the library gets into both apps.
- [x] **15. `spike` — Pip's shaders in Flutter** `[M]`
  Convert Pip and the jester, space helmet and propeller hats. Compare with Android's pictures and measure on the host how long a hat takes to draw. Check the limits on uniforms and arrays.
- [x] **16. `spike` — A transparent floating window** `[M]`
  Pip's window over other apps. No black frame, no focus taken, and clicks beside Pip reach the app below. Read Flutter's Windows source and say how the same would work there.
- [x] **17. `spike` — Several windows from one app** `[M]`
  Apollo's window, a sheet and Pip as three views of one app, in a release build. Type in the sheet while the chat in Apollo's window goes on, with an input method, the clipboard, dialogs and every plugin that needs a window. Compare the memory with an engine for each. Say how Windows would do it, and what happens when a Flutter update changes the private switch.
- [x] **18. `spike` — Live's sound on a computer** `[M]`
  Call the fake voice from a plain Mac build. Find a mute that sends silence on Mac and Windows, and a loudness that needs no native code. Try whether the VM has a microphone at all.
- [x] **19. `spike` — Use the computer from the sandbox** `[M]`
  Move the pointer, click, type, share the screen and notice the user's own clicks and keys, all from the sandboxed app. List the permissions each needs and what macOS asks.
- [x] **20. `spike` — Does Skydive accept a Mac?** `[Q]`
  So far every session said `windows`. Start a short one that says `macos` with a Command key, showing a made-up desktop. If it is refused, use `windows` and translate the keys. Only Task 115 waits for this.
- [x] **20a. `pilot` — Android's Pilot with the real Skydive** `[Q]` `[A]`
  Play the scenes of Task 12 with today's app against the real service, with made-up content on an emulator. Use an APK from before Task 92 (`b439bccf`), so the move of Pilot's logic doesn't have to wait. Keep the recordings and the app's behaviour as the baseline for Task 123, and add what differs to the fake. `voice real` limits the time of each session and checks [weekly use](#real-skydive), without a cap on the number of sessions.
- [x] **21. `plan` — Go or change course** `[D]`
  The orchestrator reads every result, updates the decisions and rewrites the tasks they affect. Ask Jeph only if Pip can no longer have one implementation, the sandbox has to go or a feature would be lost.

## Phase 3 — The shared Kotlin module (`app/shared/`)

- [x] **22. `build` — Module for Android, Mac and Windows** `[K]` `[A]`
  A Kotlin Multiplatform module that the Android app uses like any other, and that builds alone for the desktop. One place states the Kotlin version. Its tests run on the JVM and the Mac. The Android release build still installs and starts, and builds nothing for Mac or Windows. Start from Task 14's code.
- [x] **23. `build` — Nothing platform-specific inside** `[T]`
  `androidQuality` also formats, lints and tests the module on the JVM, and fails when shared code imports Android, Apple or Windows. A command of its own, `./gradlew allTests checkExports`, runs the tests on the Mac, compiles the Windows library and checks that both libraries really export their functions. Android's builds don't need it. Both are in `AGENTS.md`.
- [x] **24. `build` — The library in the Mac app** `[M]`
  Building the Mac app builds and bundles the library through the build hook, in debug and release. The Windows build uses the same hook. The release jobs for both get Java and keep Gradle's and Kotlin's downloads. Android builds don't get slower, and `flutter test` only builds the library on a Mac or PC when shared Kotlin has changed.
- [x] **25. `shared/native` — How Dart calls it** `[K]` `[M]`
  Creating and closing objects, text, numbers, errors and threads, in one place, by the rules that Task 14 found. A mistake in Kotlin reaches Dart as an error and doesn't end the app.
- [x] **26. `build` — Windows compile check** `[W]`
  A branch named `windows-check/…` starts the release's own Windows job on GitHub: it builds the app with the library, calls the library and opens the app. Then it also runs the tests of Task 25 there and draws with every shader of Pip, because Flutter's Windows engine has known trouble with long shaders. It publishes nothing.

## Phase 4 — Pip moves into the shared module

Each task moves code with its tests and changes no behaviour. Android's pictures must stay the same.

- [x] **27. `pip` — Pip's whole movement** `[K]` `[A]`
  Everything that moves him without drawing: curves, wobble, idle moves, sleep, hands, mouth, wand, how hats sit and sway, hat changes, moods and looks. `PipHat` loses Android's resource numbers. Task 14 already moved this as a trial, and its 114 tests passed, so it is one move and not six.
- [x] **33. `pip` — Which hat is due** `[K]` `[A]`
  Random changes, holidays and the birthday. The caller passes in the date and time.
- [x] **34. `bubble` — How the bubble flies** `[K]` `[A]`
  Drag, flick, glide, docking at an edge and the side that buttons open on.
- [x] **35. `pip/drawing` — Drawing steps** `[K]` `[A]`
  The few things a platform has to be able to draw: a path, a circle, a gradient, an icon, and moving and scaling. No step knows about Pip. Android draws each step as it is called, straight onto its canvas and without a list. The first to use them are Pip's wand, his stars and the mute badge, whose paths, colours and timing are now in shared code.
- [x] **37. `pip/drawing` — Draw Pip and his hats** `[K]` `[A]`
  Two more steps, a shader and a kept picture. With them, shared code draws Pip's layers, hands and hats: everything passed to the shaders, the hat's shadow, the gray look and when its kept picture has to be drawn again. Prove that no step allocates memory per frame on Android, those of Task 35 included.
- [x] **40. `pip/drawing` — When to draw again** `[K]` `[A]`
  The rules for frame rates and for standing still. Android only reports Battery Saver, the screen and the animation setting.
- [x] **41. `pip` — Android is as good as before** `[A]`
  Run Task 1 again, and Task 2 with the old and the new release build in turns on the same emulator, so that other work on the Mac hits both alike. Same pictures and frame counts, and processor time and memory within the spread. Otherwise fix it or undo the move.

## Phase 5 — Shaders

- [x] **42. `pip/shaders` — Generate Flutter's shaders** `[T]`
  A tool turns Android's shader files into Flutter's. The Android files stay the only source. It fails with the file and line on anything it can't convert. It packs the values and writes down their layout, so that shared Kotlin can fill them in. Start from Task 15's script.
- [x] **43. `build` — Shaders in the build** `[T]` `[M]`
  The app always gets shaders that match their source, and a stale one fails the checks. List them for Mac and Windows only, so that Android's app doesn't grow. All 69 hats load on real Metal, because Flutter's compiler misses some errors.
- [x] **44. `pip` — A hat is added in one place** `[T]`
  Dart's list of hats comes from the shared one. A hat without a name, search words or picture fails the checks. Update “Add a hat” in the assistant guide.

## Phase 6 — Pip on the desktop

- [x] **45. `pip/drawing` — Hand a frame to Flutter** `[K]`
  On desktop, the shared code writes its drawing steps into memory that Dart reads, and reuses it for every frame.
- [x] **46. `pip/drawing` — Draw the steps in Flutter** `[M]`
  One Flutter painter for Mac and Windows. It knows the steps, not Pip.
- [x] **47. `pip/drawing` — Keep the picture of a hat** `[M]`
  Hats are only drawn again when they turn or sway. Measure a frame with the slowest hat. A second engine without a window compiles new hats, because macOS keeps the result for the whole app. Task 42 saw the main engine wait 34 ms instead of 2.6 s. Start it once, and measure its memory.
- [x] **48. `dev` — Same Pip on both** `[M]`
  Draw the pictures of Task 1 on the Mac and compare them with Android's. Task 15 got by with a tolerance of 2 of 255, without opening a window on the host. It also draws with every generated shader, all 141, on real Metal and fails if one doesn't load, because nothing else notices that. From now on this check runs for every change to Pip.
- [x] **49. `desktop/domain` — What floats over other apps** `[U]`
  Ports for a floating window, the displays, power saving, reduced motion and the locked screen, in words that fit Mac and Windows. A window has a clickable shape, a position, whether it may take the focus, and whether it is left out of screen pictures.
- [x] **49a. `desktop/data` — Several windows from one app** `[M]`
  Dart opens and closes further windows of the running app, in words that fit Windows. Typing always lands in the window that has the keyboard, VoiceOver reads the right one, and Apollo's own window behaves as before while the assistant is off. A check fails when Flutter's private switch is gone. Start from Task 17's code.
- [x] **49b. `app` — Which of Apollo's windows is open** `[U]` `[A]` `[M]`
  Dart knows for each window whether it is open and has the focus, instead of taking it from the whole app's state. Replies are read only where they are seen, recordings stop, and nothing freezes or loses typed text while another window is open. This replaces what Task 60 did for one window. Shared places: `chat_visibility`, `notice_host`, `voice_button`, `voice_memo`, `video_preview`, `inbox_screen` and `app.dart`. Nothing changes on a phone.
- [x] **49c. `chat` — Several chats on the screen** `[U]` `[A]`
  The plugin streams to one visible chat for each device, so a second window would only show “Thinking” until the answer is complete. App and plugin learn to name all chats that are on the screen.
- [x] **49d. `desktop` — Draw only what changed** `[M]`
  A moving Pip doesn't redraw Apollo's window or the sheet, also while you type there. Start from Task 17's code.
- [x] **50. `desktop/data` — Floating window on the Mac** `[M]`
  Transparent, above other apps, and never takes the focus unless it is asked to. Start from Task 16's code, which also found the right level: above the Dock, the menu bar and full-screen apps.
- [x] **51. `desktop/data` — Clicks beside Pip** `[M]`
  Everything outside Pip reaches the app below, also while he moves, with a tall hat and while buttons are open. Use the second window, not mouse tracking, which was wrong in up to 39 of 100 clicks. Prove the buttons while Pip moves, and hiding both windows from pictures.
- [x] **52. `desktop/data` — Displays, Spaces and full screen** `[M]`
  Pip shows over full-screen apps and in every Space. He finds a place when a display is added, removed or changes its size. Test what one VM display allows and cover the rest with unit tests.
- [x] **53. `pip` — Pip in his window** `[M]`
  Gets looks, news and loudness from the app, in the way that Task 17 settled. He starts and ends with the assistant.
- [x] **53a. `pip` — Pip's hats on the desktop** `[M]`
  He changes his hat by himself, by the shared rules from Task 33: the rotation, the holidays and the birthday.
- [x] **54. `pip` — Pip at the edge** `[M]`
  Pops up, looks to the middle, remembers his place and pops away.
- [x] **55. `pip` — Drag, flick, catch and the X** `[M]`
  With a mouse and a trackpad, by the shared rules from Task 34.
  Give a flight the real time between frames. Android counts at least 8 ms for each, which would make Pip too fast on a display above 120 Hz. Pass in the speed at release from Flutter's `VelocityTracker`, which works like Android's.
- [x] **56. `pip` — Rest and save power** `[M]`
  Sleep, Low Power Mode, reduced motion, a locked screen and a sleeping display. Count frames as on Android.

## Phase 7 — The assistant on the desktop

- [x] **57. `assistant/domain` — Take Android out of the assistant's ports** `[U]` `[A]`
  Names, wording and failures fit every platform. What a platform can't do is a stated ability, not a check for Android.
- [x] **58. `app` — Start the assistant per platform** `[U]` `[A]`
  `main.dart` builds the same controller from Android's or the desktop's parts. The desktop part is off until Task 127, except in debug builds that ask for it.
- [x] **59. `chat` — One list of shortcuts** `[U]` `[M]`
  Move the shortcuts out of `chat_shell.dart` into `chat_shortcuts.dart`, so that the app and the sheet use the same list.
- [x] **60. `app/macos` — Closing the window doesn't quit on the Mac** `[M]`
  The red button and ⌘W close only the window, and ⌘W needs its own menu item. Apollo stays in the Dock, connected, with its chat, scroll position and unsent text. A click on the Dock icon, opening Apollo again or **Apollo** in the Window menu brings the window back where it was. A closed window marks nothing as read. ⌘Q quits and installs a waiting update, and logging out isn't held up. Also try it in full screen, minimised, and during a voice message. This doesn't depend on the assistant and can be released before it. Windows quits as today.
- [x] **60a. `chat` — Write with accessibility on** `[M]`
  Two faults of today's Mac app that the sheet would inherit. VoiceOver can't reach what Flutter merges into a text field, such as the composer's buttons and most of the pairing page. And the composer stops taking letters after ⌘A and Delete until you click it. Fix both for the Mac and check that TalkBack on Android still reads the same.
- [x] **60b. `appearance` — Names for icon buttons on the Mac** `[U]`
  VoiceOver says only "button" for a button that has an icon and a tooltip, because Flutter doesn't pass tooltips on to the Mac. The theme gives every such button its tooltip as its name. A test finds buttons without a name on the main screens. Android's tree stays the same.
- [x] **61. `desktop` — Keep running** `[M]`
  With the assistant on, a menu bar icon opens the assistant, opens Apollo or quits. The assistant works with Apollo's window closed and doesn't bring it back. On Windows, closing the window quits Apollo as long as the assistant is off.
- [x] **62. `desktop` — Global shortcut** `[M]`
  Opens the assistant from any app, with ⇧⌥Space at first. Says so if macOS refuses the shortcut. Stored as keys, not as Mac key codes.
- [x] **63. `desktop` — Open at login** `[M]`
  A setting, off at first. Starts without a window.
- [x] **64. `assistant/data` — The sheet's window** `[M]`
  The assistant's sheet in a floating window on the display with the pointer, resting near the bottom as on a wide Android screen. Android keeps its single view.
- [x] **65. `assistant` — Open and close the sheet** `[M]`
  The shortcut, Esc and a click outside, with an empty seat for Pip until Task 65a.
- [x] **65a. `assistant` — Open and close with Pip** `[M]`
  A click on Pip opens the sheet. He flies to his seat and back without a flicker or a second Pip.
- [x] **65b. `assistant` — The shortcut ends a call** `[M]`
  Pressed while the call's own chat is open, it hangs up, as Android's power button does. Otherwise it goes on closing the sheet.
- [x] **66. `assistant` — Typing at once** `[M]`
  The text field has the focus when the sheet opens, input methods work, and the app you came from gets the focus back.
- [x] **67. `assistant` — Apollo's window beside the sheet** `[M]` `[A]`
  Apollo's window stays open behind the sheet, without the focus, and shows every new message, also of the chat in the sheet. Opening the sheet never brings it to the front. A chat counts as read only in the window you are using, and unsent text isn't lost or doubled.
- [x] **68. `assistant` — Shortcuts in the sheet** `[M]` `[A]`
  New chat, the nine recent chats, Inbox, next and previous, all chats, search, Settings and Esc, as in [the guide](DESKTOP.md#keyboard-shortcuts). They also work on Android with a keyboard.
- [x] **69. `assistant` — Chats with a mouse** `[M]`
  The row, all chats and the Inbox with hover, scrolling and dragging a chat or Pip onto the X.
- [x] **70. `assistant` — Files and screenshots** `[M]`
  Choose, drop and paste files. They land in the window they were dropped on, and dialogs open at the sheet. **Screenshot** takes a picture without Apollo in it. Videos also play while Apollo's own window is closed. In Task 17, all of this went to Apollo's window.
- [x] **71. `assistant` — When Apollo itself is in front** `[M]`
  The shortcut and Pip open the sheet over Apollo too, instead of a new chat in Apollo. The button with two arrows opens the same chat in Apollo and closes the sheet. **Open in Live** starts a call without leaving Apollo.
- [x] **72. `assistant` — The sheet over Apollo on Android** `[A]`
  The power button opens the sheet over the page that is open in Apollo, as on the desktop. Android's Flutter can show its view in only one window, so here the sheet is drawn inside Apollo's own view. Try it with the keyboard, Back, rotation, split screen, a foldable, a locked device, and a call that starts there. Over other apps, nothing changes.
- [x] **73. `assistant` — Pip stays over Apollo on Android** `[A]`
  If he was on the screen, he stays when Apollo opens, and a tap opens the sheet there. He never covers what you type or **Send**. The setting to keep him and the X work as before. Hermes and Pilot still may not use Apollo. Measure what he costs while Apollo is open.
- [x] **74. `assistant` — Pip shows what goes on** `[K]` `[M]` `[A]`
  He thinks, waves and opens what waits, and **Keep the bubble** works, by the rules Android has. Android's `BubbleMemory` moves to shared Kotlin, and the Mac uses it instead of the first version in Dart from Task 53.
- [x] **75. `assistant` — Assistant settings** `[M]` `[A]`
  Everything that applies on a computer: Pip's hats, sleep and birthday, chats and the bubble. Android's page stays as it is.
- [x] **76. `assistant` — Choose the shortcut** `[M]`
  Record another shortcut, refuse one that can't work, and go back to the first.

## Phase 8 — Live on the desktop

Test with the fake voice as much as you like. It costs nothing.

- [x] **77. `live/data` — Microphone** `[M]`
  Asking, refusal and the way to the system's setting, and never together with a voice message. WebRTC records by itself, so this needs no recorder. The text macOS shows when asking also has to name Live.
- [x] **78. `live/data` — Mute that is silent everywhere** `[M]` `[A]`
  The Mac uses the same call as Android, and the fake voice's recording must be silent while muted. Windows needs its own way later, so the port must leave room for it.
- [x] **79. `live/data` — Loudness** `[M]`
  Of the user and the voice, for Pip's light and mouth, every 30 ms and with the same values as on Android. A little Swift at the same two points, behind the port that Android fills.
- [x] **80. `live/data` — Language and time zone** `[U]`
  The computer's own, in the format that Android sends.
- [x] **81. `live` — What appears beside Pip** `[K]` `[U]` `[A]`
  The words and order of the three buttons and the approval card move into Dart, which also decides how hidden characters in a command are shown. Whether buttons or a question are beside him, and the second in which no touch counts, move into shared Kotlin. Android's views show them as before.
- [x] **81a. `chat` — Hidden characters in the chat's approval** `[U]`
  The chat shows a command as the card beside Pip does, on every platform, so that nobody approves something other than what they read.
- [x] **82. `live` — Buttons beside Pip** `[M]`
  Chat, mute and hang up.
- [x] **83. `live` — Approval beside Pip** `[M]`
  The whole command and its buttons, also a long one. Only a click approves.
- [x] **84. `live` — Start a call** `[M]`
  Until Task 114, the desktop's sheet offers Live but not Pilot. From the sheet and with **Open in Live**, with the introduction and every notice, in words that fit a computer.
- [x] **85. `live` — Pip during a call** `[M]`
  Listening, talking, thinking and muted. Nothing puts a call on hold on a computer.
- [x] **86. `live` — Chat during a call** `[M]`
  Typing, reading along and turning the chat off.
- [x] **87. `live` — Ending and interruptions** `[M]`
  Hang up, the X, a quiet call, a lost connection, and headphones that come and go. Locking the screen leaves the call on. Sleep and switching users end it. Changing the microphone or speaker, or a microphone that stops sending sound, ends it with a notice and **Try again**.
- [x] **88. `live` — Live settings** `[M]`
  Sign-in status, voice, quiet time and **Open in Live**. No headset button.
- [x] **89. `dev` — Live scenes on the Mac** `[T]` `[M]`
  `apollo-dev live run` plays the scenes that apply in the VM too, from the same list. It adds three for the Mac, in which the fake voice's recording must be silent: a call that starts muted, a mute right after the start, and another microphone while muted.
- [x] **90. `screen/data` — A picture of the screen for Hermes** `[M]`
  With **Hermes can see my screen** on, by the same rules as on Android: only while it works on your question, and never Apollo itself.
- [x] **91. `plugin` — Tell Hermes it is a computer** `[U]` `[M]`
  The screen tool's name and text fit phones, tablets and computers, and the app says which one it runs on. This is done and proven on Android. Once Tasks 84 and 90 are in, ask about the Mac's screen in a chat and in a Live call.
- [x] **91a. `live` — A call in the menu bar** `[M]`
  The menu bar icon shows a running call or Pilot and can end it, as Android's notification does. Also when Pip isn't there.
- [x] **91b. `assistant` — Short messages outside the sheet** `[M]`
  What Android shows as a toast, such as the end of a quiet call, in a small window that takes no clicks and no keyboard.
- [x] **91c. `assistant` — When Hermes may look** `[M]`
  For as long as on Android, also after Pip went onto the X while Hermes works on what the user typed.
- [x] **91d. `app` — Notifications on the Mac** `[M]`
  While Apollo runs and isn't in front, replies, questions and approvals arrive as macOS notifications, by Android's rules and off at first. Hidden until Task 127. Nothing arrives while Apollo is quit, because that would need Apple's push and a signing profile.

## Phase 9 — Pilot's logic moves into the shared module

Each task moves code with its tests. Android keeps its behaviour.

- [x] **92. `pilot` — Skydive's messages** `[K]` `[A]`
  Commands, events and results, with a JSON reader that exists on every platform. Test with the cleaned recordings.
- [x] **93. `pilot` — Order and time** `[K]` `[A]`
  The queue, the picture clock, sizes, and commands that came too late.
- [x] **94. `pilot` — Ink** `[K]` `[A]`
  Strokes, colours and the board.
- [x] **95. `pilot` — Carry out commands** `[K]` `[A]`
  The runner, confirmations with their countdown, and what happens when the user takes over. A finger or a mouse does the work behind a port. Fix one fault of today on purpose, in a commit of its own: when the user touches the screen in the middle of an order, Skydive must still hear about the steps already done. Fix a second one the same way: sideways scrolling goes the wrong way round today. A positive `dx` shows what is further right and a negative `dy` what is further down, on every platform.
- [x] **95a. `pilot` — Android's first picture waits for the sheet** `[A]`
  Send Skydive nothing until Apollo's own sheet has left the screen, as on the Mac. Don't wait for ever. Real sessions asked to close a sheet that was already gone.
- [x] **95b. `pilot` — A question cut off means no on Android** `[A]`
  If a confirmation doesn't fit on the screen, its countdown ends in a no, as on the Mac. Questions that fit stay as they are.
- [x] **96. `pilot` — Tools and limits** `[K]` `[A]`
  `open_app`, `open_link` and `read_screen`, and what Skydive may not touch.
- [x] **97. `pilot` — Draw ink with the drawing steps** `[K]` `[A]`
  Including written text. Android uses it too.
- [x] **98. `pilot` — Android's Pilot is as good as before** `[A]`
  All scenes of Task 12, in debug and release, and the time from a command to the touch.
  All 20 passed in both builds. In 12 pairs of release runs, 40 taps each, alternating which build went first (`eb9caafb` before the move, `8647d1cd` after), the median change from sending a command to getting the result was **+15 ms**. The difference followed how long the emulator waited for a processor. In the two quietest pairs both builds took 70 ms, including the 60 ms tap. Measuring just from receiving the command to asking Android to tap in two more pairs gave 2.62 → 2.78 ms and 1.60 → 1.45 ms. Android reported the new build unresponsive three times in earlier runs under severe processor pressure, neither build in any of these pairs. Check on a real phone in Task 128.
- [x] **99. `pilot` — Pilot in the desktop library** `[K]`
  Commands in, orders for the hands and drawing steps out, without blocking the app. It also hands out the times of Kotlin's `SendTimes`, which replace `_times` in `mac_screen_share.dart`.
- [x] **100. `plugin` — Say which computer it is** `[U]`
  `start_pilot` takes `android`, `macos` or `windows`. Regenerate the protocol files. App and plugin are updated together, as always.
- [x] **101. `plugin` — Instructions per platform** `[U]`
  A computer gets its own text about the mouse, keys, windows and tools. It says `windows` to Skydive until Task 20 has an answer. Android's request to OpenAI stays the same, byte for byte.
- [x] **101a. `plugin` — Tell Skydive it is a Mac** `[U]`
  `start_pilot` from a Mac says `macos`, with the Mac's keys and its own text. A PC stays `windows`, and Android's request stays the same, byte for byte.

## Phase 10 — Pilot on the Mac

Against the fake Skydive, until Task 115.

- [x] **102. `pilot/domain` — What a computer's hands can do** `[U]`
  Move, click with three buttons, drag, hold with pauses, scroll, type, press and shortcuts with `fn`, open an app or link, read the screen, and notice the user. Fits Mac and Windows.
- [x] **103. `pilot/data` — Mouse** `[M]`
  Move, left and right click, double click, drag and scroll, at the right place on a Retina display. On a Mac, real Skydive only guesses which way `dx` goes, so its instructions there say what Apollo does (Task 95).
- [x] **104. `pilot/data` — Keyboard** `[M]`
  Text in any language, emoji, special keys and shortcuts, with different keyboard layouts and an input method on. Key codes are looked up in the layout in use, because a German one swaps Y and Z. No key stays down when a session ends. macOS's own shortcuts are only pressed while they have their usual keys.
- [x] **105. `pilot/data` — Open apps and links** `[M]`
  By the name the user sees, from the sandbox, also in the system's language and without exact capitals. The same kinds of links as on Android.
- [x] **106. `pilot/data` — Read the screen** `[M]`
  Recognizes the text in a picture of the screen, because the sandbox can't use Accessibility. Task 19 took about half a second, nearly without mistakes. It doesn't run in a VM, so the exact text needs a check on a real Mac with a saved picture. The first recognition after each update of macOS takes minutes, because macOS then compiles what it needs. So sharing the screen starts one in the background.
- [x] **107. `pilot/data` — Notice the user** `[M]`
  A click, a scroll, a key or a real movement of the mouse stops what Skydive is about to do. Its own input carries a mark and never counts as the user's. In password fields the keys are invisible, so the idle counters decide. Commands that Skydive had already sent are dropped too.
- [x] **108. `pilot/data` — Share the screen** `[M]`
  Which display, and at most 16,384 blocks of 16 by 16 pixels. Explains both of macOS's questions before they appear. Says so when macOS refuses or the user stops sharing from the menu bar. Apollo's own windows are left out, except what Skydive has to see.
- [x] **109. `pilot/data` — The call to Skydive** `[M]`
  Sends the screen and the microphone, and matches the time of each picture to Skydive's commands.
- [x] **110. `pilot` — Ink over the screen** `[M]`
  Above every app, and clicks go through it.
- [x] **111. `pilot` — Banner and confirmation** `[M]`
  **Pilot is on** with **Stop**, which can be moved, and the card that asks before something is sent. Their wording and rules come from shared code.
- [x] **112. `pilot` — Pip waves his wand** `[M]`
  The same wand as on Android, whenever Skydive acts.
- [x] **113. `pilot` — What Skydive can't touch** `[M]`
  Apollo itself and the locked screen. Password fields were refused too, until Task 113a.
- [x] **113a. `pilot` — Skydive may type passwords on the Mac** `[M]`
  As on Android. The user's own keys still stop it, and nothing typed gets into a log. If macOS itself prevents it, leave it at that.

### Using apps on the Mac

[Codex Computer Use](https://learn.chatgpt.com/docs/computer-use) is the reference for app approvals. [Cua Driver](https://cua.ai/docs/cua-driver/concepts/how-cua-driver-works) shows how to tie an action to what the agent saw. Apollo implements its own tools, using only public APIs within its sandbox. Unlike Codex on the Mac, it works in the foreground.

- [x] **114a. `spike` — Can one app take input in the background?** `[M]`
  Not reliably. On macOS 27.2 sending events to a process left the pointer and global button state alone. Typing and Shift+Right worked in TextEdit and Safari, but clicks, dragging, scrolling and Select All didn't. Giving the event a window number could raise that window over the user's work. No working background drag to withdraw permission from.
- [x] **114b. `spike` — Pictures of one app** `[M]`
  The Mac's window picker lets one stream supply stills and video without access to the whole display. All 42 complete frames excluded other windows, including a second window of the same app and a separate test panel for ink. Use current frame geometry, not the original window bounds. Closing the window suspended the stream without ending it. Discard queued and repeated pictures on suspension, Stop Sharing or a switch. Never follow a replacement by title.
- [x] **114c. `plan` — What the sandbox permits** `[D]`
  Jeph chose foreground control of a selected window. Keep the sandbox, show who is in control, and explain how to recover if macOS stops accepting releases. No background operation, private APIs or separate helper.
- [ ] **114d. `app` — Which apps may be used** `[U]` `[M]`
  The user approves an app for this task or saves the choice and can revoke it in Settings. Neither model can give itself permission. Block Apollo, terminals, administrator authentication and security prompts. A control request never approves itself by timing out.
- [ ] **114e. `app` — One pair of eyes and hands** `[U]` `[M]`
  Pilot and Hermes share target selection, capture, input and cancellation. Check the foreground app, window and coordinates against a fresh view before acting. Invalidate pending actions and pictures on a change of target, takeover, Stop, lock or lost access. Tell the user what is under control. Don't confuse posting an event with confirming its effect.
- [ ] **114h. `app` — Losing control with a key or button down** `[U]` `[M]`
  Cancel the work and let go immediately. If macOS may have ignored a release, tell the user which inputs may be down and how to clear them. Test ordinary takeover and revocation without a click during a drag with Shift down. Show that the user can recover, not just that Apollo tried to let go.
- [ ] **114f. `plugin` — Hermes uses Mac apps** `[U]` `[M]` `[A]`
  Offer Apollo's own desktop tools through the existing bridge for a request from the assistant or Live on this Mac. Bind each action to the right device, conversation, request and approved target. Exercise it through the relay with the fake model. Refuse stale, competing and unsolicited actions. Preserve Android's tools and prove that requests from elsewhere gain no access.
- [ ] **114g. `pilot` — Pilot uses the same approved targets** `[U]` `[M]`
  Use the same checks for video, reading, drawing, keys, opening apps and links, and every pointer action. Exercise denial and revocation, overlapping windows, switching to a different app and taking over the target. Require a fresh selection for a different window. Verify that no app outside the grant receives input or appears in a picture.

- [ ] **114. `pilot` — A whole Pilot session** `[M]`
  Start it from the sheet with its introduction and notices. Every scene of Task 12 that fits a computer runs against the fake, and every way to end it leaves nothing on the screen.
- [ ] **115. `pilot` — First sessions with the real Skydive** `[Q]`
  In the VM with made-up content. One prepared session does as much as possible: click, type, scroll, draw, use every tool, ask Hermes, confirm and hang up. Turn what differs from the fake into a fake scene first, then fix it there.
  On Android and the Mac, refuse commands still on their way that use a picture taken before the user took over. Tell Skydive `user_input`. Always let go of held keys and buttons. Orders without a picture time stay as before.

## Phase 11 — Finish

- [ ] **116. `app` — Every flow on the Mac** `[M]`
  Everything in [What you get](#what-you-get) from start to end in a release build where possible, in light and dark, with screenshots and a recording.
- [x] **117. `app` — Every flow on Android** `[A]`
  Tasks 1 and 2 again, the Live and Pilot scenes, the sheet, the settings, hats, both edges and a restart, in a release build where possible.
- [x] **118. `app` — Accessibility** `[M]` `[A]`
  VoiceOver and TalkBack reach every button beside Pip, in the sheet, the banner and the cards. Large text and reduced motion work.
- [ ] **119. `app` — What it costs on a Mac** `[M]`
  Processor time and memory with Pip at rest, asleep, in a call and with the assistant off. Pip at rest must not keep the computer awake.
- [ ] **120. `build` — Release build** `[T]` `[M]`
  The signed app contains the library and all shaders, asks for no permission it doesn't use, keeps the sandbox, lists new licences and updates from the last release. Nothing is published.
- [ ] **121. `build` — Windows still builds and opens** `[W]`
  Task 26 on the finished code. The assistant is hidden there and chat works as before.
- [x] **122. `docs` — What Windows still needs** `[D]`
  One list in `DESKTOP.md`: each port without a Windows side, what to use, and what has never been tried. Transparent windows come first. A reviewer checks it against the code.
  For Task 49a's windows: the runner sends `focus` on `apollo/windows` before Flutter itself reports the new focus, or the cursor doesn't come back to where it was.
  For Task 49d: when Windows asks Flutter to draw again without a change of size (`OnWindowRepaint`), a window next to others skips it. See whether anything stays blank, and if so, have the runner send the window's metrics.
- [ ] **123. `pilot` — The finished Pilot with the real Skydive** `[Q]`
  On the Mac and on the Android emulator, because Android's code has moved too. Compare Android with Task 20a. The plan isn't done without this.
- [ ] **124. `live` — Live with the real voice** `[Q]`
  The main flows from the VM in a few short calls.
- [ ] **125. `docs` — Guides** `[D]`
  The README, the desktop and assistant guides, the design document, `AGENTS.md`, and the release notes: app and plugin are updated together.
- [ ] **126. `app` — Final adversarial audit** `[D]`
  Fresh read-only reviewers each try to prove one thing wrong: nothing got worse on Android, nothing is implemented twice, nothing closes the door to Windows, nothing leaks a login or the screen. Real findings become tasks here.
- [ ] **127. `app` — Turn it on for the Mac** `[M]`
  The assistant appears in the Mac's settings, off until the user turns it on.
- [ ] **128. `app` — On Jeph's own Mac and phone** `[H]`
  Only with Jeph: echo over speakers, headphones, a real microphone, several displays, how smooth it feels, and battery use on both. Before a release.
  Put the Mac to sleep during a Live call and check that the call ends. The VM refuses sleep.
  Listen to VoiceOver and TalkBack in the sheet, beside Pip and during a Pilot confirmation. The VM and emulator checks covered the accessibility trees, not the spoken announcements. Check that a chat's name disappears when the pointer leaves the sheet quickly: a jump straight into Finder could leave it visible in the VM.
  With the signed release and the macOS firewall on: does the first Live call ask about incoming connections or the local network? Live needs `com.apple.security.network.server`, and the VM can't answer this, because its app isn't signed with a Developer ID.
  On macOS 27.3 or later, check [limited control of specific apps](https://developer.apple.com/news/?id=oqng0zjk), Ask Every Time, denial and revocation. Task 114's VM runs 27.2.

---

## Build order

The steps show what can run side by side. A task doesn't wait for its step, only for the tasks it needs.

**The longest chain decides how long the plan takes,** so its tasks go first: 74, 87, 89, 121, 122, 125, 126, 127, 128.

| Step | Tasks |
| --- | --- |
| 1 | 1, 2, 4, 8, 9, 57, 60, 91d, 100 |
| 2 | 3, 5, 6, 7, 10, 13, 14, 15, 16, 17, 58, 60a, 101 |
| 3 | 7a, 11, 18, 19, 22, 42, 49, 49b, 49c, 59, 60b, 75, 77, 80 |
| 4 | 12, 20, 21, 23, 24, 43, 49a, 50, 61, 78, 79, 108 |
| 5 | 20a, 25, 26, 27, 34, 51, 52, 62, 63, 64, 92, 101a, 102 |
| 6 | 33, 35, 44, 65, 76, 81, 93, 94, 103, 104, 105, 106 |
| 7 | 37, 45, 66, 81a, 95, 97, 107 |
| 8 | 40, 46, 67, 68, 70, 84, 96 |
| 9 | 41, 47, 53, 88, 90, 98, 99 |
| 10 | 48, 49d, 53a, 54, 91, 95a, 109, 110, 111, 113 |
| 11 | 55, 56, 65a, 95b |
| 12 | 65b, 69, 71, 74, 82, 112 |
| 13 | 72, 83, 85, 91c, 114 |
| 14 | 73, 86, 87, 113a |
| 15 | 89, 91a, 91b, 115, 117 |
| 16 | 116, 121 |
| 17 | 118, 119, 120, 122, 123, 124 |
| 18 | 125 |
| 19 | 126 |
| 20 | 127 |
| 21 | 128 |

### What each task needs

- 1: nothing
- 2: nothing
- 3: 1, 2
- 4: nothing
- 5: 4
- 6: 4
- 7: 4
- 7a: 7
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
- 20a: 12, 13
- 21: 18, 19
- 22: 14
- 23: 22
- 24: 22
- 25: 24
- 26: 24
- 27: 1, 23
- 33: 27
- 34: 1, 23
- 35: 27
- 37: 35
- 40: 37
- 41: 2, 3, 33, 34, 40
- 42: 15
- 43: 22, 42
- 44: 27, 43
- 45: 25, 35
- 46: 43, 45
- 47: 37, 46
- 48: 44, 47
- 49: 16, 17
- 49a: 49, 58
- 49b: 17, 58, 60
- 49c: 17
- 49d: 49a, 53
- 50: 49
- 51: 50
- 52: 50
- 53: 40, 46, 49a, 50
- 53a: 33, 53, 75
- 54: 51, 53
- 55: 52, 54
- 56: 54
- 57: nothing
- 58: 57
- 59: 6
- 60: nothing
- 60a: 60
- 60b: 60a
- 61: 49, 49b, 58
- 62: 61
- 63: 61
- 64: 49a, 49b, 50, 58
- 65: 62, 64
- 65a: 54, 65
- 65b: 65a, 84
- 66: 65
- 67: 49c, 66
- 68: 59, 66
- 69: 65a
- 70: 66
- 71: 65a
- 72: 41, 67, 71
- 73: 72
- 74: 53a, 56, 65a
- 75: 4, 58
- 76: 62, 75
- 77: 5, 7, 58
- 78: 7a, 77
- 79: 7a, 77
- 80: 58
- 81: 34
- 81a: 81
- 82: 55, 81
- 83: 82
- 84: 66, 78, 79, 80
- 85: 65a, 74, 82, 84
- 86: 85
- 87: 83, 85
- 88: 75, 84
- 89: 84, 86, 87
- 90: 70
- 91: 84, 90
- 91a: 84, 87
- 91b: 87
- 91c: 74, 90
- 91d: nothing
- 92: 12, 23
- 93: 92
- 94: 92
- 95: 93, 94
- 95a: 98
- 95b: 95a, 111
- 96: 95
- 97: 35, 94
- 98: 96, 97
- 99: 25, 96
- 100: nothing
- 101: 100
- 101a: 20, 101
- 102: 21
- 103: 102
- 104: 102
- 105: 102
- 106: 102
- 107: 103, 104
- 108: 19, 58
- 109: 78, 99, 100, 108
- 110: 46, 51, 97, 99
- 111: 51, 99
- 112: 56, 99
- 113: 99, 107
- 113a: 114
- 114a: 19, 103, 104, 107
- 114b: 19, 108
- 114c: 114a, 114b
- 114d: 114c
- 114e: 114d
- 114f: 114e
- 114g: 114e
- 114h: 114e
- 114: 49d, 84, 101a, 105, 106, 109, 110, 111, 112, 113, 114f, 114g, 114h
- 115: 20, 113a, 114
- 116: 44, 48, 49d, 63, 65b, 67, 68, 69, 71, 76, 88, 89, 91, 91a, 91b, 91c, 91d, 114
- 117: 48, 68, 73, 75, 78, 81, 95a, 95b, 98, 101
- 118: 60a, 116
- 119: 116
- 120: 116
- 121: 26, 89, 114
- 122: 121
- 123: 20a, 115, 116, 117
- 124: 115, 116
- 125: 116, 117, 122
- 126: 118, 119, 120, 123, 124, 125
- 127: 126
- 128: 127

## Changes

- **2027-01-01.** Written with Jeph. He wants one implementation of Pip, no loss on Android, and Windows kept possible. He asked for a real Skydive test with as little of the allowance as possible.
- **2027-01-01.** Apollo's window stays open and up to date behind the sheet. Hiding it was only a way around having one Flutter view, and Jeph saw no need for it. The first shortcut is ⇧⌥Space, because ⌥Space is taken on his Mac.
- **2027-01-01.** On Android, Pip stays and the sheet opens while Apollo itself is open, as on the desktop. Hiding Pip there was a choice. The sheet couldn't open because Flutter's view can be in only one window on Android, so it is drawn inside Apollo instead. Jeph agreed to ⇧⌥Space.
- **2027-01-01.** Closing Apollo's window on the Mac doesn't quit it, with or without the assistant. Jeph wants it to follow the Mac's convention.
- **2027-01-01.** Agents share a working file that is never committed, and may write to each other and to the orchestrator at any time. Jeph asked for both.
- **2027-01-01.** Task 15: Pip's shaders can be generated for Flutter. Task 42 starts early, because it needs nothing else.
- **2027-01-01.** Task 16: Pip's window works on the Mac as two windows, without permissions. His processor time still has to be measured on a quiet Mac.
- **2027-01-01.** Old and new Pip are measured in turns instead of against old numbers, because the Mac is rarely quiet.
- **2027-01-01.** Task 14: one Kotlin module works for Android, Mac and Windows. Tasks 28 to 32 became part of 27, and the module no longer waits for the other experiments, because their results can't change it.
- **2027-01-01.** Task 17: three windows of one app work on the Mac, and will on Windows. It also showed what breaks: streaming to two chats, freezing when a window closes, typing, VoiceOver, dropped files and drawing too much. Tasks 49a to 49d are new, and 49 no longer waits for the remaining experiments.
- **2027-01-01.** An account reset ended the shortage. Real Skydive sessions are no longer counted, and Android's Pilot is recorded against the real service before its code moves (Task 20a).
- **2027-01-01.** Two older faults with accessibility on a Mac became Task 60a. Buttons without a name became Task 60b.
- **2027-01-01.** Opening the sheet no longer waits for Pip's drawing: Task 65 opens it, and Task 65a brings Pip into it.
- **2027-01-01.** Task 18 showed that Live's sound works on the Mac with the package Apollo already has. Loudness needs a little native code on each system.
- **2027-01-01.** Task 21: every experiment worked, so the plan goes on as it was. Skydive accepts a Mac with its own keys (Task 101a), which ends the plan to translate a PC's. Pilot's tasks on the Mac now say what Task 19 found about permissions, keys and pictures.
- **2027-01-02.** The real sessions of Task 20a showed two faults in today's Android Pilot: it loses the results of finished steps when the user touches the screen, and it scrolls sideways the wrong way round. Both are fixed on purpose in Task 95, in commits of their own.
- **2027-01-02.** Jeph allowed the remaining real-service tests to go past 80% of the weekly allowance. The command's default stays the same.
- **2027-01-02.** Jeph agreed to two changes of Android's Pilot, so that it behaves as on the Mac: the first picture waits until the sheet is gone (Task 95a), and no answer to a question that doesn't fit on the screen means no (Task 95b).
- **2027-01-02.** Jeph wants Skydive to type into password fields on the Mac as well, as it does on Android (Task 113a). Its limits on Android stay as they are.
- **2027-01-02.** Jeph: the Mac's features and defaults match Android's. A comparison found Tasks 65b and 91a to 91d. These differences stay: Skydive gets bigger pictures from a Mac, because small text on a large display can't be read at 1568 pixels. Pip remembers his place over a restart, because there are several displays. He doesn't make way for Apollo's own text field, because Apollo is one window among many there. **Take photo** isn't in Apollo's Mac app at all.
- **2027-01-02.** The final audit waits for Task 123 as well as Task 124, so turning on the Mac assistant requires the finished Pilot to have worked with real Skydive on both platforms.
- **2027-01-02.** Task 87: on the Mac, changing a microphone or speaker can leave the call silent or crash the app. Even calling back automatically can leave the microphone silent. Live and Pilot end the call and offer **Try again** instead.
- **2027-01-02.** Task 115: real Skydive sent commands just after the user took over. On both Android and the Mac, dropping the queue isn't enough: an order based on an earlier picture can still arrive and type into the field the user just touched. On Android, forget any drag or key saved for the next touch too, so letting go can't finish the old gesture.
- **2027-01-02.** Jeph wants Apollo's own tools for both Pilot and the regular Hermes bridge, following Codex on the Mac. Tasks 114a to 114g replace the plan to let only Pilot operate the Mac. In the VM a click to revoke control released Shift and the mouse button before permission went away. Revoking without a click ended Pilot and capture, but macOS left both inputs down despite Apollo trying to release them. Prove isolation before enabling control.
- **2027-01-02.** The Mac picker isolated the picture but the public APIs we tried couldn't drive a background window reliably. Jeph chose explicit foreground control for both Pilot and Hermes, with visible takeover and recovery for stuck inputs (114h). Keep control hidden until proven.
