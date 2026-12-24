# Live mode plan

Status: planned, not started. Researched on 2026-12-24.

Live mode lets you talk with Apollo in real time. A voice model listens and answers, and passes anything bigger to Hermes. When Hermes finishes, the result goes straight to the voice, which tells you. You never have to ask whether it is done.

![Live mode from start to hang-up. The conversation beside the phone is only for the mockup.](mockups/renders/live.gif)

The [interactive mockup](mockups/live.html) opens in a browser and connects to nothing.

## First version

- Android, in the assistant.
- Voice through the ChatGPT sign-in on the Hermes computer. No API keys and no paid minutes.
- Screen questions through Hermes, one picture at a time.
- Live [replaces the assistant's microphone and read-aloud](#what-live-replaces). Their code goes.

Left out for now:

- Grok, Gemini, API keys and a provider picker
- Switching models during a call
- Live screen sharing, unless the [test call](#1-test-call) shows that the voice can see it
- iPhone, Mac and Windows. On an iPhone, Live would have to start inside the app.

## Design

**Text has a card. Live is only the bubble.** Live shows no card and no captions, so the app underneath stays in view and usable.

### Starting

![Tap Live, the card closes, then just talk](mockups/renders/live-start.png)

- The empty text field has one button, Live. Tapping it closes the card, and the bubble moves to the bottom corner. Once you type, the button becomes the send arrow.
- **Open in Live** in settings makes the power button start Live right away. It is off at first.
- The first time, a card explains where your voice and screen pictures go.

### Bubble

It is the assistant's bubble as it is today. Its size (64 dp) and shape don't change.

![The bubble's looks](mockups/renders/live-states.png)

| Look | Meaning |
| --- | --- |
| Glows and moves with your voice | Listening. Same as today |
| Sends out ripples | Talking. Same as today |
| A droplet circles it | Hermes is working. You can keep talking |
| The droplet falls in | Hermes has finished, and the voice is about to tell you |
| Gone for a moment | Hermes is taking a picture of the screen. Same as today |
| Grey with a crossed-out microphone | Muted |

### Touch

![Drag it anywhere, drag it onto the X to hang up, approve with a tap](mockups/renders/live-touch.png)

- **Position.** Live starts in the bottom corner, on the side without the chat bubbles. Drag the bubble anywhere. It settles at the nearest edge, as today, and Live starts there next time.
- **Drag onto the X** hangs up. This is how the bubble is dismissed today.
- **Tap** mutes and unmutes.
- **Tap twice** ends Live and opens the chat, to read or type. The first tap mutes at once, so a single tap needs no delay.
- **Talk** to interrupt.
- **Approvals need a tap.** A misheard "yes" is too risky. The question and two buttons appear on the inner side of the bubble. This is the only time Live shows anything else.
- TalkBack needs named actions for mute, open chat and hang up.

### Settings and running out

![First use, settings and what happens when the plan's voice is used up](mockups/renders/live-setup.png)

When the plan's voice runs out, Apollo says so, tells you when it is back, and goes back to Text. Hermes keeps working. You can still dictate with the keyboard's own microphone.

## What Live replaces

Text in the assistant becomes typing and reading only. Live is the only way to talk to it.

| Goes | Stays |
| --- | --- |
| The microphone in the assistant's text field | Typing, and the keyboard's own dictation |
| Speech to text: the recognizer, language downloads and **Send when I stop talking** | The empty `AssistantRecognitionService`. Android only accepts a default assistant that declares one |
| Reading aloud: **Read replies aloud**, the voice list and voice downloads | The microphone permission. Setup stops asking for it, and the first Live call asks instead |
| The assistant's fallback of recording a voice message for Hermes to transcribe | Voice messages in the main chat, on every platform, and playing audio |

In the code, these go with their tests:

- Android: the `speech/` package and its channel in `OverlayPreferences.kt`. The bubble's `orb.level` stays, and Live feeds it instead.
- Dart: `speech.dart`, `android_speech.dart`, `assistant_voice_screen.dart`, `microphone_status.dart`, `voice_labels.dart` and `spoken_text.dart`
- Dictating, recording and speaking in `AssistantController`, and the matching settings, setup step and saved preferences
- The Voice section of the [assistant guide](ANDROID_ASSISTANT.md#voice) and the matching parts of the README

Nothing goes before the [test call](#1-test-call) passes, and the removal ships together with Live. Otherwise the assistant would have no voice at all.

After that, the assistant can't be spoken to without a ChatGPT sign-in or without internet. Today's speech needs neither.

## Behavior

### Who answers

| The voice itself | Hermes |
| --- | --- |
| Small talk | Anything current, such as news, weather or prices |
| Simple facts | Anything personal, such as mail, calendar or memory |
| How Hermes's work is going | Anything on the screen |
| | Anything that does something |

Hermes's own Live prompt hands over every question, so Apollo needs its own.

### Asking for something while Hermes works

- A new request always steers the current work, whatever Hermes's `/busy` mode is. A separate request is passed on as "also do this", so it doesn't replace the first.
- "Stop" or "cancel" ends the work.
- A request that comes too late to steer becomes the next message. The plugin already does this (`PendingKind.DEFERRED_STEER`).

### Results without asking

Apollo's plugin already sends the phone every step, reply and question as it happens. Live passes them to the voice.

1. Hermes finishes, or posts anything else in the chat, such as a background job's result.
2. The phone waits for a short gap in the conversation, about 0.7 seconds.
3. It gives the voice the result as something to say. Progress goes in as a quiet note.
4. The voice's transcript shows that it said it. If it didn't, Apollo tries again, then leaves the result as unread in the chat.

Step 4 matters. In [hermes-talk #283](https://github.com/TheSmokeDev/hermes-talk/issues/283), a result was added and removed in one go, so the voice never saw it, yet the log said it was delivered. Text sent while the voice is still reading an earlier result can also be accepted and never spoken.

The result stays in the chat either way.

### Seeing the screen

The voice says "Let me look" and hands the question to Hermes, which uses its existing [screen tool](ANDROID_ASSISTANT.md#screen). The voice gets Hermes's answer, not the picture. The current limits and the **Hermes can see my screen** setting still apply. [OpenAI recommends the same split](https://developers.openai.com/api/docs/guides/live-delegation#add-images-and-visual-context) when an app brings its own agent.

Each look waits for Hermes, so expect a pause. It hasn't been timed.

## How it connects

```mermaid
flowchart LR
  phone[Apollo on the phone] <-->|voice, WebRTC| openai[OpenAI voice model]
  phone <-->|requests and results| relay[Relay]
  relay <--> plugin[Apollo plugin]
  plugin <--> hermes[Hermes]
  plugin -->|starts the call| openai
```

- **Voice goes directly between the phone and OpenAI.** It never passes through the relay.
- **The plugin only starts the call.** It adds the ChatGPT sign-in to the phone's connection offer and returns the answer, so the sign-in never reaches the phone.
- **Provider code stays separate.** The bubble, hand-offs and results use Apollo's own events, such as listening, talking, hand this over and say this. One ChatGPT adapter translates them. Another provider would be another adapter.

### Model name

The plugin chooses the model, not the app, so a new one needs no app release.

- The default is one constant in the plugin, `gpt-live-1.2-codex`.
- An optional setting on the Hermes computer overrides it from the next call.
- There is no automatic fallback. OpenAI accepted [even a made-up name](https://github.com/colonelpanic8/eva/blob/main/docs/operations.md) and doesn't say which model answered. A call that starts therefore proves nothing about the model.

### ChatGPT route

This comes from the source of Codex and Hermes and from other projects. OpenAI doesn't document it for other apps.

| Part | Detail |
| --- | --- |
| Sign-in | `hermes_cli.plugin_provider_requests.credentialed_provider_request("openai-codex", …)` in Hermes 1.0.0 and later. `plugin.yaml` needs `requires_auth: [openai-codex]` |
| Start | `POST https://chatgpt.com/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas` with `OpenAI-Alpha: quicksilver=v2` and `{sdp, session}` |
| Session | `model`, `instructions`, `audio.output.voice`, `delegation: {type: client}`, `initial_items` |
| Answer | The SDP is the body. The call ID is in `Location` |
| Hand-off | `delegation.created` arrives on the data channel |
| Results | `delegation.context.append` or `session.context.append`, at most 500 bytes each. The `speakable` channel is said aloud, `commentary` is not |
| Heard | `output_transcript.added` |
| Allowance left | `GET https://chatgpt.com/backend-api/wham/usage` gives the percentage used and the reset time. It uses none of the allowance |
| Used up | The start returns 429 with `usage_limit_reached`, `resets_at` and a `voice_limit_message` |

The last two rows were seen with a real sign-in on 2026-12-24. No call has started yet, so the rest is untested.

### On the phone

- `flutter_webrtc` supports Android, iOS, macOS and Windows.
- Live needs a foreground service of type `microphone`, which the manifest doesn't have.
- Live and recording a voice message in the main chat must never hold the microphone together.
- The bubble is already its own window with docking, dragging and the X. Live reuses it.

## Why ChatGPT first

| Subscription | Live voice |
| --- | --- |
| ChatGPT | Works through the sign-in Hermes already uses. On Pro it [counts toward the allowance shared with Codex](https://help.openai.com/en/articles/20001274-chatgpt-voice) |
| SuperGrok, X Premium+ | Hermes supports it, but its sign-in for plugins covers only ChatGPT and Nous |
| Gemini | No plan covers it. It needs a paid API key |
| Claude | No real-time voice API, and other apps can't use the plan's sign-in |

## Risks and open questions

- **Undocumented route.** OpenAI can change or close it. Live would stop until it is fixed. Text and the rest of Apollo would keep working, but the assistant would have no voice until then.
- **Live screen sharing.** ChatGPT's own app has it on Plus and Pro. Through this route, OpenAI accepted video, but the voice couldn't say what was in it in two projects' tests, [Pi Live Voice](https://github.com/IgorWarzocha/howaboua-agent-stuff/blob/main/pi/extensions/live-voice/docs/live-video-investigation.md) on December 18 and [OpenAutark](https://github.com/teydra/OpenAutark/blob/main/apps/desktop/src/runtime/calls/live/voice-sight.ts) on December 22. Nobody has said why.
- **Echo and Bluetooth.** An emulator can't show whether the voice hears itself. This needs a real phone.
- **Battery and data** during long calls are unknown.
- **Allowance.** Voice stops when the Codex allowance is used up, and the other way round. It isn't known how much a minute of voice uses, or what happens when the allowance runs out during a call.
- **One sign-in per account.** Hermes warns that when the same ChatGPT account signs in again, OpenAI revokes the older login. Signing in to Codex elsewhere could stop Live until you sign in to Hermes again.
- **Hanging up when quiet.** The mockup uses two minutes. That is a guess.

## Testing

Everyday work runs against a fake voice service, so it needs no allowance. Real calls only confirm that the fake is right.

| Layer | Voice | Hermes | Uses allowance |
| --- | --- | --- | --- |
| Automated tests and emulator | Fake | The `dev/` stack with its fake model | No |
| Real call from a script | OpenAI | None. The script answers hand-offs | Voice only |
| Real call from the emulator | OpenAI | The `dev/` stack with its fake model | Voice only |
| Real phone | OpenAI | Your own | Voice, and your Hermes model |

**The fake** joins the `dev/` stack next to the fake model. It takes a real WebRTC call and follows a script, with real audio and the messages listed under [ChatGPT route](#chatgpt-route). It must be able to refuse a call as used up, lose a result, send two at once, talk over a result and drop the connection. Its messages start from Codex's public source, then from recordings of the first real calls with anything private removed.

**Speech** is recorded and played into the emulator's microphone, so a run is the same every time.

**Do not touch the production Hermes on the Mac mini.** It is in daily use and is not a test system.

- Never run its `hermes` commands, restart or update it, change its settings, install or change plugins, send it messages, or write anything under `~/.hermes`.
- Test plugin changes only in the `dev/` stack's own Hermes.
- The one exception is reading its current ChatGPT login to start a test call, as described below.

**The sign-in for real calls** stays on the Mac mini. A helper runs there only while it starts a call, separate from Hermes. It reads the login into memory and returns only OpenAI's connection answer, which the emulator uses. It never prints, saves, copies, refreshes or changes the login. Refreshing it would sign Hermes out. If the login has expired or been revoked, stop and ask Jeph to sign in again.

**Before each real call**, check the allowance and stop if it is used up. Keep calls to a minute or two.

Until a real call works, Live stays hidden and the assistant keeps today's speech.

## Steps

Steps 2 and 3 can start before step 1, against the fake.

### 1. Test call

This uses the ChatGPT allowance. Pass means all of these work with Hermes and the plugin:

- [ ] The plugin starts a call with the ChatGPT sign-in
- [ ] A spoken request reaches Hermes
- [ ] A result that arrives while you talk is spoken once, at the next pause
- [ ] Two results that arrive together are both spoken
- [ ] A request made during work steers it
- [ ] Hermes looks at the screen and the voice says the answer

Then find out, without needing a pass:

- [ ] Can the voice read a random word from shared video that it was told nowhere else?
- [x] What happens when the allowance is used up before a call? It is refused, with the reset time.
- [ ] What happens when it runs out during a call?
- [ ] How much of the allowance does a minute use?

### 2. Plugin

- [ ] Start a call, with the model setting and clear errors for not signed in, used up and refused
- [ ] Always steer for requests from Live
- [ ] The fake voice service in `dev/`, and tests against it

### 3. Android

- [ ] The ChatGPT adapter behind Apollo's own voice events
- [ ] Remove [what Live replaces](#what-live-replaces)
- [ ] The microphone service
- [ ] Results spoken at a pause, checked and retried
- [ ] Bubble looks, the bottom corner, mute, double tap, the X and approvals
- [ ] First-use card with the microphone permission, settings and the way back to Text
- [ ] Apollo can still be chosen as the default assistant
- [ ] Voice messages in the main chat still record and play

### 4. Real phone

- [ ] Speaker, wired and Bluetooth, with interruptions
- [ ] A phone call arriving, a lost connection and the screen locking during Live
- [ ] A long call, for battery and data
