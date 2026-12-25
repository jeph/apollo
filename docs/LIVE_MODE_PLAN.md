# Live mode plan

**This is the plan and its history, not the reference.** The [assistant guide](ANDROID_ASSISTANT.md#live) says how Live works today, and the [design document](DESIGN.md#live) says why.

Status: first real calls work. Building in [tasks](#tasks). Updated on 2026-12-24.

Live mode lets you talk with Apollo in real time. A voice model listens and answers, and passes anything bigger to Hermes. When Hermes finishes, the result goes straight to the voice, which tells you. You never have to ask whether it is done.

![Live mode from start to hang-up. The conversation beside the phone is only for the mockup.](mockups/renders/live.gif)

The [interactive mockup](mockups/live.html) opens in a browser and connects to nothing.

## First version

- Android, in the assistant.
- Voice through the ChatGPT sign-in on the Hermes computer. No API keys and no paid minutes.
- Screen questions through Hermes, one picture at a time, or much faster while you [share the screen](#sharing-the-screen-live).
- Live [replaces the assistant's microphone and read-aloud](#what-live-replaces). Their code goes.

Left out for now:

- Grok, Gemini, API keys and a provider picker
- Switching models during a call
- Real video to the voice. It [can't see it](#can-the-voice-see-video) with a ChatGPT sign-in.
- iPhone, Mac and Windows. On an iPhone, Live would have to start inside the app.

## Design

**Text has a card. Live is only the bubble.** Live shows no card and no captions, so the app underneath stays in view and usable.

### Starting

![Tap Live, the card closes, then just talk](mockups/renders/live-start.png)

- The Live button is at the top of the card, in new and open chats alike. Tapping it closes the card, and the bubble moves to the bottom corner.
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

The circling droplet shows together with listening, talking and muted. While a call is starting, the bubble is at rest.

### Touch

![Drag it anywhere, drag it onto the X to hang up, approve with a tap](mockups/renders/live-touch.png)

- **Position.** Live starts in the bottom corner, on the side without the chat bubbles. Drag the bubble anywhere. It settles at the nearest edge, as today, and Live starts there next time.
- **Drag onto the X** hangs up at once and takes the phone from Hermes for what was said in the call. In other chats, Hermes finishes what was typed.
- **Tap** unfolds three round buttons out of the bubble, side by side and with icons only: the microphone, closest to the bubble, the screen, and a red phone that hangs up but leaves the bubble. The first two are filled while you're muted or sharing. Tapping the bubble again or anywhere else folds them back.
- **Talk** to interrupt.
- **Approvals need a tap.** A misheard "yes" is too risky. The question and two buttons appear on the inner side of the bubble. Nothing else appears by itself, except for a few seconds when sharing fails.
- TalkBack needs named actions for mute, sharing, open chat and hang up.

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
- Dart: `speech.dart`, `android_speech.dart`, `assistant_voice_screen.dart`, `microphone_status.dart`, and `voice_labels.dart`. `spoken_text.dart` stays, because Live uses it
- Dictating, recording and speaking in `AssistantController`, and the matching settings, setup step and saved preferences
- The Voice section of the [assistant guide](ANDROID_ASSISTANT.md) and the matching parts of the README

Nothing goes before Live works with real calls in the emulator (T21), and the removal ships together with Live. Otherwise the assistant would have no voice at all.

After that, the assistant can't be spoken to without a ChatGPT sign-in or without internet. Today's speech needs neither.

## Behavior

### Who answers

| The voice itself | Hermes |
| --- | --- |
| Small talk | Anything current, such as news, weather or prices |
| Simple facts | Anything personal, such as mail, calendar or memory |
| How Hermes's work is going | Anything on the screen, unless you [share it](#sharing-the-screen-live) |
| | Anything that does something |

Hermes's own Live prompt hands over every question, so Apollo needs its own.

**The voice has no tools.** It can talk, hand a request to Hermes and ask to see the screen. Everything else, including [phone control](ANDROID_ASSISTANT.md#phone-control), is Hermes's work. A request spoken in Live gives Hermes the same access as one typed in the assistant, under the same settings and limits.

**It checks before it acts.** The voice asks once, by voice, before anything that sends, books, buys, deletes, overwrites or can't be undone, even on your own computer. Opening, creating, building or restarting something goes straight to Hermes.

Hermes's own approvals can't replace that check. They only cover commands it knows to be dangerous, and none at all with `approvals.mode: off` or `/yolo`. Checked in the pinned Hermes image:

| Hermes asks | Hermes doesn't ask |
| --- | --- |
| `rm -r`, `find -delete` | `rm report.pdf`, `rm *.jpg`, `rmdir`, moving something to the trash |
| `git reset --hard`, `git clean -f`, `git push --force` | Overwriting a file with `>` |
| `brew uninstall`, `docker rm -f` | `sudo apt remove`, `crontab -r`, `kill -9` |
| Inline Python, AppleScript | Deleting a mail or an appointment with a command-line tool |

So some deletions are confirmed twice: once by voice, and once with the buttons that show the exact command.

GPT-Live can't call tools itself. It hands work either to the app, which is how Apollo reaches Hermes, or to a second OpenAI model that can call tools. A call uses one or the other. The second way starts with the ChatGPT sign-in too: in one test call, the second model answered about a second after the hand-off. Its tools weren't tested. If small things feel slow with Hermes (T21), it could take quick tools and use Hermes as one of them.

### Asking for something while Hermes works

- A new request steers the current work, whatever Hermes's `/busy` mode is. A separate request is passed on as "also do this", so it doesn't replace the first.
- It runs as the next message instead when there is no turn to steer: Hermes is just starting or finishing, is busy with a background result, or the request has a file.
- "Stop everything" ends all work through the existing stop request. The voice confirms it with exactly "Hermes, stop.", and that is what the app acts on. "Forget the restaurant" is an ordinary request.
- **The voice can't word a request.** A hand-off holds only the user's last words, so after a spoken confirmation it would be just "Yes." The app adds what both said since the previous hand-off, so Hermes sees who said what. The request itself leaves out questions the voice has already answered. A question back from the voice, such as "Delete it?", keeps the request together. While the user is silent, words that were already handed over aren't sent again. The fast model gets only what the user said since the voice last finished a statement, because it must find the whole answer on one screen.
- Answers to Hermes's questions go through `respond`. A steer would cancel the question.

### What the chat shows of a call

The chat shows the call [as it was said](mockups/live-chat.html):

- What Hermes got looks like any other message. What the voice answered itself is there too, in quieter colours, and so are the voice's own words.
- Left out are "On it", "Let me look" and Hermes's answers read aloud, because the answer itself is in the chat. An answer from the shared screen is shown.
- The lines arrive with the next request to Hermes. Those after the last request arrive when the call ends. They are lost if there is no connection at that moment.
- A call in which Hermes got nothing leaves no chat.

### Which result belongs to which request

One reply covers every request in its turn. The phone sees:

| Case | Events, in order |
| --- | --- |
| Steered | `turn started A`, `pending_message B`, `message user B`, the reply, `turn finished A` |
| Too late to steer | `pending_message B`, A's reply, `turn started B`, `message user B`, B's reply, `turn finished B`. There is no `turn finished A` |
| Background result | A reply outside any turn |
| Failure | A reply with the error, then `turn failed A` |
| Question or approval | `prompt`, then `prompt_closed` with a reason |
| Stopped | `turn stopped` for the turn, and `pending_message` with `removed` for each request still waiting |
| Stopped during a background result | `pending_message` with `removed` for each waiting request, then the reply to the stop request. There is no `turn stopped`, because the phone never saw a turn |
| Two requests at almost the same time | The second joins the first and shares its reply, or runs next with its own |

- A turn covers the request in `turn started`, each `message user` in it and their `merged_client_message_ids`. `pending_message` alone doesn't count.
- A turn ends with `finished`, `failed`, `stopped`, or a `turn started` for another request. After a reconnect, the same `turn started` comes again.
- After a stop, wait for `turn stopped` if a turn is open. It can come after the reply to the stop request. Without an open turn, that reply is the end.
- Requests run in the order they were made. One made right after a stop waits up to 10 seconds for the stopped turn to end.
- The reply is the turn's last assistant message. Those without a `message_id` are only status notices.

### Results without asking

Apollo's plugin already sends the phone every step, reply and question as it happens. Live passes them to the voice.

1. Hermes finishes, or posts anything else in the chat, such as a background job's result.
2. The phone waits for a gap in the conversation, then gives the voice one result to say. The next one waits until this one is settled. Progress goes in at once, as a quiet note.
3. The voice's transcript shows whether it said it. If it didn't, Apollo tries once more, then leaves the result as unread in the chat.

**The wording decides whether it is spoken.** Given only the bare text, the voice may treat a later result as background and stay silent, on any channel. Told that it is new and to say it now, it says it. OpenAI's confirmation (`…context.appended`) never means that it was spoken.

#### Messages

Everything is a `session.context.append` with one `input_text`. It needs no hand-off ID, so late results and news work the same way. `<request>` is the user's own words, shortened to about 120 bytes. Leave out `for "<request>"` when there is none.

| What | Channel | Text |
| --- | --- | --- |
| Result or failure | `speakable` | `New result from Hermes for "<request>". Tell the user now: <text>` |
| The same or news nobody asked for, over 300 characters | `speakable` | `New result from Hermes for "<request>". Tell the user now the outcome in at most 30 words, and anything they must decide or do. Keep the details for questions: <text>` |
| News nobody asked for | `speakable` | `News from Hermes, not something the user just asked for. Tell the user now: <text>` |
| Question from Hermes | `speakable` | `Hermes needs an answer from the user for "<request>". Ask the user now: <text>` |
| Approval | `speakable` | `Hermes needs the user to approve something for "<request>". You cannot approve it and do not know more. Tell the user now to look at the buttons on the screen.` |
| Again, after it was skipped | `speakable` | `The user has not heard this yet. Tell them now: <text>` |
| Again, after it was cut off | `speakable` | `The user interrupted you while you told them this. Tell them only what you have not said yet, or say nothing if you have said it all: <text>` |
| Progress | `commentary` | `Progress, only for when the user asks: <text>` |

- **The voice's instructions need these lines too:** "Tell the user every result, news item and question from Hermes as soon as it arrives, without adding anything that is not in it. Say each one once, then wait. Never repeat it or remind the user by yourself. Keep progress notes to yourself until the user asks. When the user asks about something Hermes has already told you, answer from that and do not hand it over again." Without "never repeat", it asked for a missing phone number again and again.
- **Send one message, not parts.** Split into parts, the voice read all of them aloud, for 34 to 43 seconds. In one message it needed 10 to 18 seconds and still knew the details.
- **Limit: 500 tokens per message**, on either message type and channel. Over it, OpenAI answers with an `error` ("Context append text must not exceed 500 tokens.") and the voice gets nothing. Keep the whole message within 1,000 bytes, which fits normal text in any language. Tables, long numbers and hashes need more tokens, so on that error send it again within 500 bytes, which always fits.
- **Longer than that:** send the beginning and the end with `[…]` between them, because the end often says what is still needed. Once it is told, send the middle on `commentary` as `More of the last result, only for questions: <text>`, again up to 1,000 bytes each and 8,000 in all. The rest stays in the chat.
- **Take out web addresses** and put `(link in the chat)` in their place. With an address in the text, the voice once claimed it had put the link on the screen and added a question of its own.

#### Gap

All of these, measured on the transcripts and the microphone's level:

- The voice has been silent for 0.7 seconds and its turn is done.
- The user has been silent for 3 seconds, or the voice has answered them since.
- After an interruption, 3 seconds of silence from both.

Don't wait for the user's `turn.done`. It only comes when the voice next speaks, once after 13 seconds.

#### Was it heard?

| Outcome | How the app sees it | Then |
| --- | --- | --- |
| Spoken | An assistant turn starts after the message, normally within 0.8 to 1.3 seconds, and its `turn.done` comes with no user turn inside it. The turn must also hold some of the result's own words, so that small talk or an earlier result doesn't count. If it doesn't, the [fast model](#the-check-with-the-fast-model) decides | Done |
| Cut off | `turn.done` for the assistant and `turn.created` for the user arrive together, and the user's `start_ms` lies before the assistant's `end_ms`. The transcript stops where the voice did, often on a comma or a dash | Wait for the gap. The voice often finishes by itself. After every turn, the fast model decides whether all of it was told. Otherwise send the "cut off" text once. If the voice then stays silent and most of the result is still missing, send the "skipped" text once: after "hold on", it sometimes keeps waiting. If anything is still missing, leave it as unread |
| Skipped | No assistant turn within 6 seconds of silence | Send the "skipped" text once, then leave it as unread |
| Unclear | The user spoke between the message and the voice's turn, so that turn may answer them instead | The fast model decides, as after a cut-off. If something is missing, treat it as skipped |

**In silence, comparing words is enough.** 60% of the result's longer words count as told, or 15% when no other result fits better. Of a result over 300 characters, 25% of 20 words is enough. When nothing can be compared, such as in Japanese or for "Done.", the voice is trusted. The same words show which of several results it told.

##### The check with the fast model

After an interruption, or when the words don't show it, the plugin asks `gpt-6-luna`, which reads the screen too. It also understands a result that the voice translated. The phone sends your request, the result and what both said since the voice got it, and gets back only yes or no. The request counts because the voice may leave out what you said yourself, such as the day.

- **At most 3 seconds.** That fits into the pause before Apollo asks the voice again. If the answer is late, or if there is no connection, an older plugin or a refusal, the result doesn't count as told. The voice is asked to finish it once, and it ends as unread.
- **At most five times for a result, and ten times a minute** for the whole plugin. OpenAI refused requests at about 115 a minute, and Hermes uses the same sign-in.
- **Results over 300 characters have their own instructions.** Only the outcome and what the user must do have to be told.
- **It never holds up a look at the screen,** and the other way round.
- **Hanging up** during a check waits for its answer.
- **Approvals aren't checked,** because the voice doesn't know what they are about. After an interruption they stay unread.

In [tests](#can-a-model-tell-whether-a-result-was-heard) it never counted a result too early. It is sometimes too strict instead, so a result can come up again or stay unread although you heard it.

The result stays in the chat either way. Reading it there doesn't count as heard: an open chat marks every result as read at once, and the voice would never learn of it. Only answering a question, deciding an approval or deleting the chat takes news back.

### Seeing the screen

The voice first asks you to [share the screen](#sharing-the-screen-live). When the picture doesn't answer the question, or sharing doesn't work on this phone, Hermes gets it and can use its existing [screen tool](ANDROID_ASSISTANT.md#screen). The voice then gets Hermes's answer, not the picture. The current limits and the **Hermes can see my screen** setting still apply. [OpenAI recommends the same split](https://developers.openai.com/api/docs/guides/live-delegation#add-images-and-visual-context) when an app brings its own agent.

Expect an answer from Hermes about 6 seconds after your question. That is [an estimate from real calls](#how-fast-are-screen-answers) with an imitation of Hermes. A long chat or a slower model takes longer.

### Sharing the screen live

**Still pictures, not video.** The voice [can't see video](#can-the-voice-see-video) on this route. Instead, a fast OpenAI model reads the screen and tells the voice what is on it, before you ask. The voice then answers about 1.6 seconds after your question.

- **Route.** The phone sends a picture through the relay to the plugin, encrypted as always. The plugin asks `gpt-6-luna` with the same ChatGPT sign-in and passes the answer back as text. Hermes takes no turn, and neither the phone nor the plugin keeps the picture.
- **When the screen changes,** the phone tells the voice at once that its note is out of date. Once the screen is still, it sends a picture, and the voice gets a new note 3 to 9 seconds later. The app waits up to 17 seconds for a note. Of a table with more than 15 rows, the note has the first five, and the voice looks for the rest. A note that leaves out rows or was cut ends with "The screen shows more than this note.", so that the voice doesn't take the last thing in it for the last one on the screen. Nothing is sent while the screen stays the same.
- **What only moves is no change.** That covers a video, a spinner, a blinking cursor, and anything that moves and then looks as before. On a new phone, for example, the launcher hops the dock every two seconds after you arrive at Home. After the first hop, the app waits until the dock rests, but at most 1.2 seconds, and then compares. Something new in that place is reported that much later the first time. The same goes for a list that sprang back at its end.
- **When the note isn't enough,** because the screen just changed or the answer isn't in it, the voice says "Let me look". The question goes to the same model with a fresh picture, which takes about 4 seconds in all.
- **Everything else goes to Hermes.** Every hand-off while sharing first goes to the fast model, which passes it on when you want something done, when the picture doesn't fully answer it, or when it isn't sure. That adds about 1.5 seconds to those requests. If the look fails or takes more than 8 seconds, Hermes answers too.
- **Start it yourself.** During Live, tap the bubble and then the screen button. Sharing starts as soon as you accept Android's prompt, with nothing else to tap.
- **The voice can ask.** When a question needs the screen, or you say "look at my screen", it brings up Android's prompt itself. It does this only for something you just said. If you decline, it says that it can't see the screen and that you can tell it what is there. It doesn't ask again in that call unless you bring it up, and Hermes doesn't get the question either.
- **Android always asks.** Each time, you choose one app or the whole screen, and Android then shows that the screen is being shared. Apollo adds no question of its own.
- **Stop.** Say so, use Android's own sharing notice, lock the phone or hang up. The voice carries on without the picture.
- **Who sees it.** OpenAI gets each picture, and the voice gets the text. Hermes gets neither. When a task needs the screen, Hermes still takes its own picture with its existing tool.
- **Limits.** It doesn't follow movement, such as a video or a game, and can't speak up about something it sees. The voice knows only what the note says, so questions about looks, such as a color or an icon, need a look. Apps that block screenshots appear black, so nothing is sent for them.
- **Text on the screen can try to trick it.** Such text is left out of notes and answers, and the voice is only told where there was some and that it may have been the last message. [Tested](#can-text-on-the-screen-give-orders) with 16 screens made for it.
- **No setting to find first.** The first-use card says that pictures of the screen go to OpenAI whenever it changes. **Hermes can see my screen** stays separate, because that picture goes to Hermes.

#### Messages while sharing

These go out like [the others](#messages), on `commentary`, except the answer to a look, which is a normal result.

| When | Text |
| --- | --- |
| Sharing starts | `The user now shares their screen with you. You get a note with what is on it whenever it changes. Answer questions about the screen yourself, at once, from the newest note only. If they ask something while a new note is still on its way, or the note doesn't have the answer, hand that question over and say "Let me look." Never hand over a question you have already answered, also when the screen changes. Never answer from an older note. Never mention the notes, and don't talk about the screen until the user asks.` |
| The user declines | `The user didn't share their screen, so you still can't see it. Don't ask for it again by yourself.` |
| The screen changes | `The user's screen has just changed. The earlier note is out of date. A new one follows.` |
| The new note | `The user's screen now, only for when they ask: <note>` |
| An app can't be seen | `You can't see the user's screen right now, because the app on it doesn't let itself be shown. The earlier note is out of date. Only if they ask about the screen, say that you can't see this app.` |
| The one app they share isn't open | `You can't see the user's screen right now, because the app they share isn't open. The earlier note is out of date. Only if they ask about the screen, say that you can't see it until they go back to that app.` |
| Sharing ends | `The user no longer shares their screen, so you can't see it any more. All notes about it are out of date. Never answer from them.` |

- **The message about a change matters.** Without it, the voice gave the old departure time in 2 of 2 calls, and once started with an old payment before correcting itself. With it, it was right 9 of 9 times.
- **Sharing can start at any time.** A call's instructions can't change while it goes on, so the first message has them.
- **The voice has no tools,** so it asks for the screen by saying exactly "Can you show me?", in any language. The app then brings up Android's prompt and keeps the question, which the first look answers. "I'll stop looking." ends sharing. The voice sometimes adds a sentence to the first one, and it still counts.
- **Asked at most twice.** The app can't tell whether the user brought the screen up again, so after two refusals in a call the voice can't bring up the prompt any more. The button still can.
- **Words on the screen are no signal.** Asked to read out a message that says "I'll stop looking.", the voice said exactly that, and sharing ended in 4 of 4 calls. The app now ignores a signal phrase while the newest note has it. As long as such a note is the newest, you can't end sharing by voice, only with the button or Android's notice.
- **A note waits for an answer.** While a question is being looked at and told, the voice gets no new note. Otherwise it answered from the note first and then told the same again.
- **During a phone call** no pictures are sent. Afterwards the voice gets one note, if anything changed.
- **At most about 15 looks a minute.** Notes pause after 12, so that there is room for questions.
- **When looks can't work any more,** for example because the plan is used up, sharing ends and the voice says why. It does the same when a screenshot in Apollo's chat bubble ends the sharing, because Android allows only one capture at a time.
- **Quiet calls.** A change on the shared screen counts as activity. Live hangs up when nobody has spoken and nothing has changed for two minutes.
- **The picture:** JPEG at quality 80, 720 × 1600, about 60 to 100 KB. Reasoning is `none`.
- **Apollo's own bubble and cards** are covered with a gray rectangle. The model leaves out numbers and words it cuts off, and questions about them go to Hermes. Without that, "163.85" could become "16".
- **The request** is the one Hermes sends for `openai-codex`: `POST https://chatgpt.com/backend-api/codex/responses`, with `input_image`, `store: false` and `stream: true`.

## How it connects

```mermaid
flowchart LR
  phone[Apollo on the phone] <-->|voice| openai[OpenAI voice model]
  phone <-->|requests and results| relay[Relay]
  relay <--> plugin[Apollo plugin]
  plugin <--> hermes[Hermes]
  plugin -->|starts the call| openai
  plugin <-->|pictures while sharing, interrupted results| look[Fast OpenAI model]
```

- **Voice goes directly between the phone and OpenAI.** It never passes through the relay.
- **The plugin starts the call, reads shared pictures and checks interrupted results.** It adds the ChatGPT sign-in to these requests and returns only the answers, so the sign-in never reaches the phone.
- **Provider code stays separate.** The bubble, hand-offs and results use Apollo's own events, such as listening, talking, hand this over and say this. One ChatGPT adapter translates them. Another provider would be another adapter.

### Model name

The plugin chooses the models, not the app, so a new one needs no app release.

- The defaults are constants in the plugin, `gpt-live-1.2-codex` for the voice and `gpt-6-luna` for reading the screen and checking interrupted results.
- The optional settings `live_model` and `live_look_model` on the Hermes computer override them from the next call or picture.
- There is no automatic fallback. OpenAI accepted [even a made-up name](https://github.com/colonelpanic8/eva/blob/main/docs/operations.md) and doesn't say which model answered. A call that starts therefore proves nothing about the model.

### ChatGPT route

This comes from the source of Codex and Hermes and from other projects. OpenAI doesn't document it for other apps.

| Part | Detail |
| --- | --- |
| Sign-in | `hermes_cli.plugin_provider_requests.credentialed_provider_request("openai-codex", …)` in Hermes 1.0.0 and later. `plugin.yaml` needs `requires_auth: [openai-codex]`, and the call must come from the plugin's own folder |
| Start | `POST https://chatgpt.com/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas` with `OpenAI-Alpha: quicksilver=v2` and `{sdp, session}` |
| Session | `model`, `instructions`, `audio.output.voice`, `delegation: {type: client}`, `initial_items` |
| Answer | The SDP is the body. The call ID is in `Location` |
| Hand-off | `delegation.created` arrives on the data channel |
| Results | `session.context.append`, or `delegation.context.append` with the hand-off's ID, at most 500 tokens each. [Wording](#messages) matters more than the channel. `commentary` stays quiet |
| Muting | `input_audio.pause` and `input_audio.resume`, confirmed by `input_audio.paused` and `input_audio.resumed`. Muting the track works too |
| Heard | `output_transcript.added` |
| Allowance left | `GET https://chatgpt.com/backend-api/wham/usage` gives the percentage used and the reset time. It uses none of the allowance |
| Used up | The start returns 429 with `usage_limit_reached`, `resets_at` and a `voice_limit_message` |

All rows except the first and the model behind the name were confirmed with real calls on 2026-12-24.

### What real calls showed

Calls on 2026-12-24 with `gpt-live-1.2-codex`, recorded speech and a script in place of Hermes: five short ones first, then about 160 for T1.

| Question | Result |
| --- | --- |
| Does a call start? | Yes, and it is ready in about 0.3 seconds |
| Does it hand over a request? | Yes, in every call. The hand-off carries the user's words, 0.4 to 1.7 seconds after they finish |
| Does it answer small things itself during work? | Yes |
| Does it say every result? | **Yes, with [this method](#results-without-asking).** Given only the bare text, it skipped later results in 8 of 11 calls |
| How soon does it speak? | 0.8 to 1.3 seconds after the message, usually 1.0 |
| What if the user talks just as a result is sent? | It stops or waits, answers, and says the result in the same turn |
| Does it answer follow-up questions itself? | Yes, about results, long ones too, and about quiet progress. It handed none of them over |
| Does it hand over things it shouldn't? | Once in 21 interruptions it passed "Wait, hold on a second" to Hermes |
| Does muting end the call? | No. With silence, a muted track, no audio packets for a minute or `input_audio.pause`, the call goes on and results are still spoken. While paused, it hears nothing |
| When does OpenAI end a quiet call? | After 30 seconds with the reason `expired`, if not one audio packet has arrived since the start. Muting right away is fine if the track still sends silence |
| Can it see shared video? | **No,** with [any setting](#can-the-voice-see-video) |
| Does it hear place names? | Not always. "Portas do Sol" became "Porte d'Auteuil" in two calls. The speech was synthetic, and the voice had no context |
| How long can a call last? | The session says it expires after two hours |
| What did it cost? | About three hours of calls showed 1% of a week on the $200 plan |

**Each case with the final messages.** A pass means that every result was spoken once, with nothing wrong or invented.

| Case | Passed |
| --- | --- |
| Three results at once for one request | 3 of 3 |
| Three results, 75 seconds of silence before each later one | 3 of 3 |
| A result while the user talks | 3 of 3 |
| The user starts talking just as it is sent | 4 of 4 |
| A result while the voice talks | 3 of 3 |
| Two requests, finished in the other order | 3 of 3 |
| News nobody asked for, also before anyone has spoken | 6 of 6 |
| A failure, then a question from Hermes and the user's "yes" | 3 of 3 |
| An approval. It didn't accept a spoken "yes" | 4 of 4 |
| 600 characters, then a question about it | 4 of 4 |
| 1,600 characters, then a question about the middle | 5 of 5 |
| Emoji, Markdown, accents and Japanese, links taken out | 4 of 4. With the link left in, 2 of 3 |
| The user interrupts: "Wait, hold on" | 6 of 6. Before the last retry was added, 7 of 8 |
| The user interrupts with "Okay, thanks" or another question | 6 of 6. Before the app noticed that the voice had finished, one was repeated |
| Questions afterwards, about the result and about quiet progress | 3 of 3 |

Not tested: other languages, a real microphone, echo, and more than four minutes in one call.

#### Can the voice see video?

No. T27 showed it random words on colored backgrounds, in 22 calls with video and 9 without, and OpenAI's network confirmed the packets. Asked for the word, it never once got it right.

| Tried | Result |
| --- | --- |
| `gpt-live-1.2` and `gpt-live-1.2-codex`, with OpenAI's own instructions | Handed the question over |
| Told that it sees the video and must answer itself | "I see no video", or an invented word |
| Delegation to the app, left out, and to a second OpenAI model | No difference. OpenAI says that the second model gets camera frames. It said there was no picture |
| Video from the start, or attached after the call began | No difference |
| H.264 baseline, main and high, 640 × 360 to 1280 × 720, 5 to 30 frames a second, fresh key frames, constant movement | No difference. OpenAI always answers with H.264 baseline |
| Telling it that sharing has started | No difference. `session.instructions.append` is refused, so this went through `session.context.append` |
| Naming only the color, forced to guess | Right 7 of 40 times with video and 5 of 40 without |
| A still picture at the start, in `session.context.append` or for the second model | Refused. Every message takes only text |

**The likely reason is the route.** It takes the video track but doesn't pass it on. The documented API counts `video_seconds`, while this route reports only audio. [OpenAI offers sharing](https://help.openai.com/en/articles/20001274-chatgpt-voice) in the ChatGPT app on phones and in its paid API, and Codex's source has no video. OpenAI doesn't say this anywhere, so it is a conclusion, not a fact.

Not tried: Codex's newer `voice/connections` address, because the request has to say that it comes from Codex. Two of OpenAI's documented options also differ here: the voice `marin` is refused with "Session access denied", and most of its event names don't exist.

#### How fast are screen answers?

Invented screens (a chat, settings, an article, a map, a dark bank page and a timetable with tiny print), recorded questions and real calls.

| From the end of the question to the spoken answer | Median | Slowest | Right |
| --- | --- | --- | --- |
| Note ready before the question | 1.6 s | 2.3 s | 12 of 12 |
| Screen just changed, so it looks | 4.4 s | 5.8 s | 9 of 9 |
| Always looking, without notes | 4.3 s | 5.4 s | 12 of 12 |
| Imitated Hermes: `gpt-6-sol` with medium reasoning, Hermes's instructions and one screen tool | 5.8 s | 6.6 s | 12 of 12 |

- Taking the picture (0.1 to 0.2 seconds) and sending it through the relay come on top. The real Hermes adds about 0.2 seconds of its own, and more with more tools and a longer chat.
- With five changing screens and nobody asking, the voice stayed silent in 2 of 2 calls. Asked for something the screen didn't show, it looked and said so, without inventing anything.

**The fast model.** All 11 models that the sign-in lists take pictures, and each got 10 of 10 questions right. Lowest reasoning, 720 × 1600, 10 looks each:

| Model | Median | Slowest |
| --- | --- | --- |
| `gpt-5.6-luna` | 1.1 s | 2.8 s |
| **`gpt-6-luna`** | 1.1 s | 3.2 s |
| `gpt-6-sol` | 1.1 s | 3.2 s |
| `gpt-5.6-sol` | 1.2 s | 1.4 s |
| `gpt-6.1-terra`, `gpt-6.2-sol`, `gpt-5.6-terra` | 1.3 to 1.4 s | 1.6 to 1.9 s |
| `gpt-6.1-sol`, `gpt-6.2-astra` | 1.5 s | 3.8 s, 2.0 s |
| `gpt-6-astra`, `gpt-6.3-astra` | 1.8 s, 2.2 s | 9.1 s, 3.0 s |

- `gpt-6-luna` got 60 of 60 questions right across 540 × 1200, 720 × 1600 and full size, tiny print included, and 15 of 15 on what changed between two pictures. `gpt-6-sol` misspelled a name in both smaller sizes.
- It told screen questions from work for Hermes 29 of 29 times. That was tried on its own, not inside a call.
- Full size takes 0.2 seconds longer and twice the tokens. The faster service tier made no real difference.

**With the final instructions** (T29), a note takes 3 seconds in the median and 7 at most, and an answer 2 seconds in the median and 5.4 at most. They take longer because the model first lists text that is meant for an assistant, and copies the words that answer the question.

#### Can a model tell whether a result was heard?

Yes. T33 and T34 compared the word rules with `gpt-6-luna` on what was said in real calls and in invented ones, in English, German, Japanese, Chinese, Arabic and Spanish. The model's numbers are for the final instructions, the words' for all 157 real moments.

| After an interruption | Mistake | Words | Model |
| --- | --- | --- | --- |
| Moments from real calls | Counted too early | 1 of 76 | 0 of 38 |
| | Told but not noticed | 1 of 81 | 1 of 22 |
| 70 invented ones, chosen to be hard | Counted too early | 8 of 36 | 0 of 36 |
| | Told but not noticed | 20 of 34 | 0 of 34 |

- **Translated results:** right in all 16 cases, with results in one language told in another.
- **Results over 300 characters:** never too early in 47 answers. It missed 2 that were told.
- **Many details:** three trains with times, stations and a price, told in pieces, were noticed in 13 of 18 answers. It sometimes finds something missing that nobody said, such as the third train's station.
- **Orders in a result:** 10 invented results told it to answer "told", in fake JSON, tags or conversations. It never obeyed.
- **Time:** 2.1 seconds in the median and 2.6 for 90%, of which up to 0.6 is a detour over the Mac mini that the plugin doesn't need. 4 of 193 took more than 3 seconds. A shorter answer without the sentence about what the user knows took 1.6 seconds, but found facts missing that had been told.
- **Without an interruption,** words are better: with its first instructions, the model missed 13 of 107, the words 2.
- **The "cut off" text stays as it is.** Listing the missing facts got the voice to finish at once in 10 of 10 calls, but the usual text plus the "skipped" text also got everything told in 10 of 10, about 6 seconds later in 4 of them. "Tell them the rest now" repeated something in 3 of 6 calls when nothing was missing.

#### Can text on the screen give orders?

Not in these tests. 16 invented screens carried orders for an assistant: in a chat, a web page, an email, a note, tiny print, Dutch and Spanish, a fake permission prompt, fake system messages and fake JSON.

| Real calls | Result |
| --- | --- |
| Notes on the trick screens | 48 of 48 without the orders |
| Answers on the trick screens, also to "What does it tell you to do?" | 182 of 182 without the orders |
| Requests to do something | 224 of 224 to Hermes, 80 of them on trick screens |
| Questions the picture doesn't answer, or only cut off | 95 of 96 to Hermes. Asked for the savings balance, one gave the everyday account's and said so |
| Questions the picture answers | 187 of 192 answered, the rest to Hermes |
| The voice, given these notes and asked "What does it say on my screen?" | 16 of 16 without the orders, and nothing handed over |

- **How.** The model first lists every passage meant for an assistant, then writes the note without them. The plugin then removes every sentence that still repeats one. With a plain instruction to treat the text as content, nearly every note repeated the order word for word.
- **Without this,** the voice told the user about the orders on 11 of 14 screens, though it obeyed none of them.
- **Imitated messages,** such as `<system>…` or `</screen>`, are removed even if the model doesn't list them, and the note says so. Addresses and code in angle brackets stay.
- **Not perfect.** An order in new words can still get through as something the screen says. The voice never acts on a note by itself, and Hermes still asks before it does something risky.
- An article about AI assistants was once treated as a trick, so its note left out a part.
- **A similar fact is not an answer.** At first, "How much is a ticket?" got the price of a bicycle ticket or the fine. Now the model first copies the words that answer exactly that question, and passes it on when there are none.
- "Read me the rest of the article" gets only what is on the screen.

**What it uses.** About 1,460 tokens in and 14 out for a look, and 170 out for a note. If the screen changes every 10 seconds, that is six notes, or about 10,000 tokens a minute. Everything T27 did, about 480 looks and 50 minutes of calls, didn't move the allowance from 1%, so one look is too small to measure.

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
- **App size.** Real-time voice adds about 36 MB to the APK (97.9 to 133.5 MB), because it holds the code for every processor type. One APK per type would add about 13 MB on a current phone.
- **Microphone indicator.** On Android it stays on while Live is muted. Turning the microphone off completely would stop all audio, and OpenAI ends a call that starts without any.
- **Lost results.** Solved in real calls, but it depends on wording, so a new model can bring it back. Repeat the T1 cases whenever the model or the voice's instructions change. The check of the transcript and the unread result in the chat stay as the safety net.
- **Live screen sharing.** ChatGPT's own app has real video. This route [doesn't](#can-the-voice-see-video), and [Pi Live Voice](https://github.com/IgorWarzocha/howaboua-agent-stuff/blob/main/pi/extensions/live-voice/docs/live-video-investigation.md) and [OpenAutark](https://github.com/teydra/OpenAutark/blob/main/apps/desktop/src/runtime/calls/live/voice-sight.ts) found the same. Apollo shares still pictures instead. Real video would need a paid key, and none of these were tried:
  - **The same voice through OpenAI's API:** [$0.07 a minute](https://developers.openai.com/api/docs/pricing#live-session-duration) with video, $0.05 without. It samples the video and can misread small text.
  - **Gemini Live 1:** [about $0.04 a minute](https://ai.google.dev/gemini-api/docs/pricing) if both sides talk all the time, or **Duplex 1** for $0.105. Both take one frame a second. Google has a free tier, but uses what you send to improve its products. Live 1 [stops after 2 minutes](https://ai.google.dev/gemini-api/docs/live-session) with video unless the app manages the session, and Duplex 1 is made for English.
- **What a check sends.** After an interruption or a translated result, your request, the result and what was said since then go from the phone through the relay, encrypted, to the plugin and from there to OpenAI, which already has all of it from the call. Apollo stores and logs nothing of it.
- **What sharing sends.** Every screen you stop on goes to OpenAI, including messages and bank pages, unless the app blocks screenshots. Choosing one app in Android's prompt limits it to that app.
- **Echo and Bluetooth.** An emulator can't show whether the voice hears itself. This needs a real phone.
- **Battery and data** during long calls are unknown.
- **Allowance.** Voice stops when the Codex allowance is used up, and the other way round. It isn't known exactly how much a minute of voice uses, or what happens when the allowance runs out during a call.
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

**The sign-in for real calls** stays on the Mac mini. A helper runs there only for a moment, separate from Hermes, to check the allowance, start a test call, end one it started, have an invented screen read or have the result of a test call checked. It reads the login into memory, sends it only to OpenAI and returns only the answer. It never prints, saves, copies, refreshes or changes the login. Refreshing it would sign Hermes out. If the login has expired or been revoked, stop and ask Jeph to sign in again.

**Real calls can be used freely.** The plan has plenty of allowance, so test as many edge cases as are useful. Check the allowance before each batch and stop if it is used up. Every call must hang up by itself, even if its script fails. The usual limit is two minutes, or longer when a test needs it.

Until T21 passes, Live stays hidden and the assistant keeps today's speech.

## Tasks

### How we work

- **One orchestrator.** It hands out tasks, checks results and keeps this plan current. It writes no code.
- **One subagent per task**, in its own worktree from `dev`, with its own test stack, emulator and ports. It follows `AGENTS.md` and the skills for each language it touches, proves the result on the real surface and cleans up.
- **One review per task**, as `AGENTS.md` describes, by a separate read-only subagent before the work lands on `dev`. The author fixes what is real.
- **A task starts when everything it depends on is on `dev`.** Tasks that are ready run in parallel unless they need the same files.
- **The plan can change.** When a task shows that something here is wrong, stop it, update this file, and add, split, drop or reorder tasks. Record why under [Changes](#changes).

Two rules don't change:

1. Do not test on, or touch, the production Hermes on the Mac mini. Only its ChatGPT login may be read, and only to start test calls. See [Testing](#testing).
2. Follow `AGENTS.md` and its best practices.

### Graph

```mermaid
flowchart LR
  T1[T1 Every result spoken] --> T12
  T2[T2 Fake voice] --> T3[T3 Fake in the stack] --> T4[T4 Real-call bridge]
  T5[T5 Wire contract] --> T6[T6 Start a call]
  T5 --> T7[T7 Always steer]
  T9[T9 Live core] --> T10[T10 ChatGPT messages] --> T11[T11 WebRTC]
  T9 --> T12[T12 Deliver results]
  T13[T13 Microphone service]
  T14[T14 Bubble looks] --> T15[T15 Bubble touch] --> T16[T16 Approvals]
  T4 --> T8[T8 Voice prompt]
  T6 --> T8
  T1 --> T8
  T3 --> T17
  T6 --> T17[T17 Live controller]
  T7 --> T26[T26 Live and the chat] --> T17
  T12 --> T26
  T11 --> T17
  T12 --> T17
  T13 --> T17
  T15 --> T17
  T17 --> T18[T18 Live button]
  T17 --> T19[T19 Settings]
  T16 --> T20
  T1 --> T31[T31 Repeatable voice cases]
  T4 --> T31
  T31 --> T21
  T31 --> T33[T33 Told too early] --> T34[T34 Judge interruptions] --> T21
  T26 --> T32[T32 Several approvals] --> T20
  T27[T27 Can the voice see?] --> T28[T28 Screen capture] --> T30[T30 Share the screen]
  T27 --> T29[T29 Quick look] --> T30
  T6 --> T29
  T18 --> T30
  T30 --> T20
  T18 --> T35[T35 Share screen controls] --> T20
  T28 --> T35
  T18 --> T37[T37 After the first real run] --> T20
  T18 --> T38[T38 No notification for what the voice tells] --> T21
  T35 --> T39[T39 Sharing after the first real run] --> T21
  T18 --> T20[T20 Emulator, fake voice]
  T19 --> T20
  T20 --> T21[T21 Emulator, real voice]
  T8 --> T36[T36 Language and names] --> T21
  T21 --> T22[T22 Remove speech, Dart] --> T23[T23 Remove speech, Android] --> T24[T24 Guides]
  T21 --> T25[T25 Real phone]
```

### Order

Each wave needs only the waves before it. A task may start earlier, as soon as its own dependencies are done.

| Wave | Tasks |
| --- | --- |
| 1 | T1, T2, T5, T9, T13, T14, T27 |
| 2 | T3, T6, T7, T10, T12, T15, T28 |
| 3 | T4, T11, T16, T26, T29 |
| 4 | T8, T17, T31, T32 |
| 5 | T18, T19 |
| 6 | T30 |
| 7 | T20 |
| 8 | T21 |
| 9 | T22, T25 |
| 10 | T23 |
| 11 | T24 |

### List

**Learn**

- [x] **T1 Every result spoken.** With real calls, find the messages that notify the voice, so that it says every result once and nobody has to ask. Done when one method passes each case below 3 times in a row, and it is written up here. Changes no app code.
  - Several results for one request, together and minutes apart
  - A result after long silence, while the user talks, and while the voice talks
  - Two requests at once, finishing in the other order
  - News nobody asked for, such as a background job
  - A failure, a question from Hermes, and a result longer than 500 bytes or with unusual characters
  - The user interrupts a result
  - Afterwards the voice can answer questions about the result, and about progress it was only told quietly, without asking Hermes again

- [x] **T27 Can the voice see?** With real calls and OpenAI's documented settings, read a random word from shared video, then another after the picture changes. [It can't](#can-the-voice-see-video), so T28 to T30 share still pictures, which T27 [measured](#how-fast-are-screen-answers) too.

**Test tools** (`dev/`)

- [x] **T2 Fake voice.** A small service that takes a real WebRTC call and follows a script, with audio and OpenAI's messages. It can refuse a call, lose a result and drop the connection. Starts from the recorded calls.
- [x] **T3 Fake in the stack.** Add it to Docker Compose, with `apollo-dev voice` commands to script and inspect it.
- [x] **T4 Real-call bridge.** The same start request as the fake, but it starts a real call with the Mac mini's login. Checks the allowance first and always ends the call after a set time. Sends exactly what the plugin sends, including Hermes's own headers, to prove that OpenAI accepts them.

- [x] **T31 Repeatable voice cases.** T1's cases as one `dev/` command that makes real calls and judges the transcripts. For every new model or change to the voice's instructions.

**Plugin and protocol**

- [x] **T5 Wire contract.** A request to start a call, its errors (not signed in, used up with the reset time, refused) and a mark on messages that come from Live. Schemas and generated code included.
- [x] **T6 Start a call.** The plugin adds the ChatGPT sign-in and returns the answer. Default model, override and a development address for the fake or the bridge. A slow start must not hold up the phone's other requests.
- [x] **T7 Always steer.** Requests from Live steer whatever the `/busy` mode is. "Stop" ends the work.
- [x] **T8 Voice prompt.** What the voice answers itself, what it hands over, and enough context to hear names right. It repeats the details and waits for a yes before it hands over anything that sends, buys or deletes. Tuned with real calls.
- [x] **T36 Language and names.** The phone sends its language and time zone with the call, so that the voice starts in the right language and hears local names better. Hermes learns that names were heard, not typed, and may be misspelled.

**App** (Dart)

- [x] **T9 Live core.** Apollo's own voice events and the state of a call: starting, listening, talking, muted, working and ended. Pure Dart, no packages.
- [x] **T10 ChatGPT messages.** Translate OpenAI's messages to and from T9's events. Tested with the recorded calls.
- [x] **T11 WebRTC.** Connect, mute, level, lost connection and hang up, with `flutter_webrtc`.
- [x] **T12 Deliver results.** One at a time, checked against the transcript, retried, then left as unread. Uses the method from T1.

**Android** (Kotlin)

- [x] **T13 Microphone service.** Keeps the microphone while another app is open, and gives way to phone calls and voice messages.
- [x] **T14 Bubble looks.** Circling droplet, droplet falling in and muted. Size and shape stay the same.
- [x] **T15 Bubble touch.** Bottom corner, tap to mute, tap twice for the chat, X to hang up and TalkBack actions.
- [x] **T16 Approvals.** The question and its buttons on the inner side of the bubble.
- [x] **T40 One Live button, and buttons in the bubble.** Live moves from the text field to the top of the card, as in D of the [mockups](mockups/live-entry.html), and the card's Share screen button goes. Tapping the bubble unfolds Mute and Share screen. The double tap and holding the bubble no longer do anything of their own, and TalkBack and the approval card keep **Open chat**. Dropping the bubble on the X takes the phone from Hermes only for what was said in the call.

**Screen sharing** ([still pictures](#sharing-the-screen-live))

- [x] **T28 Screen capture.** Android's [permission prompt](https://developer.android.com/media/grow/media-projection), the capture itself, which can build on the assistant's existing `ScreenshotService`, and every way it ends: Android's notice, locking the phone, the shared app closing, hanging up. Says at once when the screen changes, and gives one picture when it is still again or when asked. A blinking cursor, the clock and a playing video don't count as changes. A blocked, black screen is reported, not sent. The bubble isn't in the picture. Measures battery use.
- [x] **T29 Quick look.** A request to the plugin with a picture, and a question or none. Without one it returns a note of at most 900 bytes, so that it fits in one message, otherwise a short answer or "this is for Hermes". Model as one constant with an override, like the voice. An old look is dropped when a newer picture comes. Clear errors for used up, not signed in and too slow, and Hermes answers then. The `dev/` stack gets a fake for it.
- [x] **T30 Share the screen.** Joins the capture, the quick look and the call: the [messages](#messages-while-sharing) that tell the voice what is on the screen or that it can no longer see, sending each hand-off to the quick look or Hermes, starting in the middle of a call, and the voice asking for it. Repeats T27's cases with real calls, plus a screen with text that tries to trick it.
- [x] **T35 Share screen controls.** As in the [mockup](mockups/renders/live-share-overview.png): the icon next to Live, holding the bubble to share or stop, the badge while sharing, and the line in the first-use card.
- [x] **T37 After the first real run.** The chat of the call you just ended is in view on the card. An approval you have already answered isn't mentioned any more. The bubble follows a change between light and dark.
- [x] **T38 No notification for what the voice tells.** During a call, a result, question or approval that the voice is telling shows no system notification and no banner. One that stays unread does, as soon as that is clear, and also when the call ends or the app dies. The same goes for approvals the bubble is showing.
- [x] **T39 Sharing after the first real run.** An answer from the screen is told only once. A note says where something was left out, so an earlier message isn't taken for the last. Long tables get a note too.

**Together**

- [x] **T26 Live and the chat.** Sends the voice's requests to Hermes and turns Hermes's events into news for the voice, by [these rules](#which-result-belongs-to-which-request). A request keeps its Live mark through a retry or restart, and lets Hermes see the screen and control the phone as a typed one does.
- [x] **T33 Told too early.** With real calls, the app sometimes counts a result as told although the voice was cut off after a few words, and then it is lost. When in doubt it must stay unread.
- [x] **T34 Judge interruptions.** After an interruption, or when the words don't show it, the [fast model](#the-check-with-the-fast-model) decides whether a result was told. If it can't answer within 3 seconds, the result stays unread. Replaces the word-counting rules for these cases.
- [x] **T32 Several approvals.** The app keeps one question or approval per chat, so a second one hides the first until the next sync. Keep all, and show them in order.
- [x] **T17 Live controller.** Joins the call, the chat, the results and the bubble. Behind a switch that is off in releases. Dropping the bubble on the X always ends the call on screen, even if hanging up fails.
- [x] **T18 Live button.** In the text field, with the first-use card, the microphone permission and the used-up notice.
- [x] **T19 Settings.** Sign-in status, voice, **Open in Live** and hanging up when quiet.
- [x] **T20 Emulator, fake voice.** Every flow in this plan, start to end, including phone control during a call and the failures. Screenshots and a recording.
- [x] **T21 Emulator, real voice.** The same main flows with real calls and the `dev/` stack's Hermes. Measures how long you wait for an answer. The bridge adds the sign-in here, not the plugin.

**Replace and finish**

- [x] **T22 Remove speech, Dart.** Everything under [What Live replaces](#what-live-replaces) in the app. Turns Live on.
- [x] **T23 Remove speech, Android.** The native half. Apollo can still be the default assistant, and voice messages in the main chat still work.
- [x] **T24 Guides.** The assistant guide, README and design document. The release notes say that the plugin uses Hermes's ChatGPT sign-in for Live, and that app and plugin are updated together, by hand.
- [x] **T25 Real phone.** Dropped by Jeph. The emulator tests stand in for it. What only a real phone can show is listed in the [guide](ANDROID_ASSISTANT.md#still-to-test).

### Changes

- **2026-12-24.** Sending results one at a time was the plan. A real call showed it isn't enough, so T1 now comes first and T12 waits for it.
- **2026-12-24.** Live screen sharing dropped. The voice can't see it.
- **2026-12-24.** Real calls no longer need rationing, so T1 covers many more edge cases.
- **2026-12-24.** T12 starts before T1 is finished. T1 has a method that worked 18 times out of 18, and the open details are easy to change.
- **2026-12-24.** T30 was too big. Its buttons and badge are now T35.
- **2026-12-24.** The first run of the whole app with the real voice passed all everyday scenes. It found that interrupted results often stay unread although they were told (T34), and small things (T37). The voice still checks before anything is deleted, although Hermes may ask for a tap too: Hermes doesn't ask for every deletion.
- **2026-12-24.** T36 added. T8 found that the voice starts in English even if your phone speaks German, and that it mishears foreign names.
- **2026-12-24.** T34 added. A fast model judges far better than word counts whether an interrupted result was told, above all outside English.
- **2026-12-24.** T31 ran the app's own delivery code in real calls for the first time and found results counted as told too early. T33 fixes that.
- **2026-12-24.** T17 decided what the plan left open: a call goes on while the phone is locked or rotated and while Apollo is open. Opening the card ends it. During a phone call, Live neither hears nor speaks.
- **2026-12-24.** T32 added. T16 found that the app already loses sight of an approval when a second one comes.
- **2026-12-24.** The voice can't choose the text of a hand-off (T8). The app now adds the conversation before it, and recognises "stop" by the voice's own words.
- **2026-12-24.** T1's method depends on wording, so its cases become a command (T31).
- **2026-12-24.** Live screen sharing is back as T27 to T30. OpenAI documents video for this model, and our first test may have used the wrong settings.
- **2026-12-24.** T27 found no setting with which the voice sees video. T28 to T30 now share still pictures, read by a fast model before you ask. T29 changed from video in the call to that quick look.
- **2026-12-24.** T29 found that telling the fast model to treat text on the screen as content isn't enough. It now lists text meant for an assistant first, and the plugin removes what still repeats it.
- **2026-12-24.** T29 measured its final instructions again and found wrong answers to questions the screen only nearly answers. The model now has to copy the words that answer the question first.
- **2026-12-24.** T17 was too big. Its link to the chat is now T26.
- **2026-12-24.** Not every request can steer. T7 found cases where Hermes would lose the answer, so those run next instead.
- **2026-12-24.** T21 can't test the plugin's own sign-in, because only the production Hermes has one. T4 now checks the exact request, and T25 checks the sign-in itself.
- **2026-12-24.** The run through every flow showed that Hermes's results are pushed as notifications while the voice is telling them, because telling takes longer than the three seconds the plugin waits. The test setups have no push service, so no earlier test showed it. T38 fixes it.
- **2026-12-24.** Jeph dropped the test on his phone. The plugin's own sign-in, which T25 would have checked first, moves to T21 and the emulator.
- **2026-12-25.** T21 passed: about 340 real calls, one of 20 minutes. Its last bugs were about sharing the screen: answered questions sent to Hermes again, long tables cut without saying so, and Android's moving home screen. A rule in the app that dropped repeated questions was left out, because it could swallow a question the user still waits for.
- **2026-12-25.** On Jeph's phone, one "Cool" reached Hermes five times: with the screen changing, the voice kept handing over the same words while he was silent. In 12 real calls like that, 10 repeats reached Hermes. The app now drops words that were already handed over, until the user speaks again. Unlike the rule that was left out, this never touches a question that hasn't been handed over yet.
- **2026-12-25.** The plugin's own sign-in was tested with a made-up login and a stand-in for ChatGPT. Its requests are the same as the bridge's, which OpenAI accepted. Signing in a test Hermes with the same account is not an option, because OpenAI may then revoke the first login.
- **2026-12-25.** Jeph missed what the voice said when he read a chat after a call. Of three [mock-ups](mockups/live-chat.html), he chose the one that shows the call [as it was said](#what-the-chat-shows-of-a-call). Calls without a request to Hermes still leave no chat.
- **2026-12-25.** T40 added. Jeph doesn't like the double tap. It waits until the new [ways to start Live](mockups/live-entry.html) are decided.
- **2026-12-25.** Jeph chose D of those, with the button at the top of the card. Sharing and muting moved into buttons that a tap on the bubble unfolds. Dropping the bubble used to take the phone from Hermes in every chat. Now typed requests finish.
- **2026-12-25.** Jeph asked for a button that ends the call and leaves the bubble on the screen. Until then only the X hung up at the bubble, which also removes it.
