# Apollo as the Android assistant

Needs Android 12 or later. The [README](../README.md#use-apollo-as-the-android-assistant) explains how to set it up.

[Open the mockups](mockups/assistant.html) · [Try it](mockups/renders/assistant-try.png) · [Talk](mockups/renders/assistant-talk.png) · [Bubble](mockups/renders/assistant-bubble.png) · [Set up](mockups/renders/assistant-setup.png) · [Limits](mockups/renders/assistant-limits.png)

Hold the power button over any app. A small Apollo sheet opens in a new chat and starts listening. Ask a question, read the answer in place or hear it, then close the sheet. It shrinks into a bubble that stays on screen.

![The assistant bubble resting, listening, working, speaking and with a new reply](mockups/renders/assistant-bubble.gif)

## Voice

Speech runs on the phone in both directions. Hermes receives and sends text, so there is no voice model to add.

| Step | What happens |
| --- | --- |
| You talk | Android's on-device recognizer shows the words as you speak. The message sends after 1.5 seconds of quiet. On Android 12 the recognizer decides when you have finished. |
| Hermes answers | The reply appears as text. If you turned on **Read replies aloud** and asked by voice, Android's text-to-speech also reads it. |
| You interrupt | Tap the bubble, or talk over a reply being read aloud on phones that support it. The voice stops and Apollo listens. The written reply stays. If Hermes is still working, your new message stops that work. |
| The reply ends | The microphone stays off. Tap the bubble to ask something else. |

- **Language download.** The recognizer needs a language pack. Apollo offers it in **Settings → Assistant**. US English was 62 MB in the test.
- **No recognizer or pack.** Apollo records a voice message and Hermes transcribes it. That audio leaves the phone, and Hermes needs a speech-to-text provider.
- **Read replies aloud** is off until you turn it on in **Settings → Assistant**.
- **Choosing a voice.** While that is on, **Voice** lists the voices for your phone's language by accent. Tap one to choose it and hear it. Until you choose, your phone's own accent is used.
- **Male and Female** labels come from measuring Google's English voices. Android doesn't say what a voice sounds like, so any other voice is only numbered.
- **Voices that need a download** arrive when you choose them, usually with the rest of their accent. The British, Australian, Indian and Nigerian English downloads were 11 to 17 MB each. Until then, or if your voice is later removed, Apollo uses the automatic one.
- **Offline voices only.** Android's text-to-speech lists some voices that need the internet. Apollo skips those.
- **Talking over the reply** needs Android 13 and a phone that can remove its own sound from the microphone. It takes three words, or one such as "wait". Say "stop" to end the reading without sending anything. These words are English only.
- **Interrupting work.** Apollo stops the current work before sending your message, whatever Hermes's `/busy` mode is.
- **Questions from Hermes.** If Hermes asked a question that takes text, your next message answers it. Approvals and choices need a tap. Anything you say meanwhile is kept as a draft.

## Screen

The plugin gives Hermes a tool for looking at the screen. Hermes uses it when a question needs it, without asking. Asking from the assistant is the consent. The chat shows each look, such as **Looked at Chrome**, and tapping that opens the picture.

- Hermes can look while the sheet is open. After you close it, Hermes can still look while the bubble floats and it is working on what you asked there. So you can ask, open another app and let it look at that.
- Access ends when Hermes finishes or you dismiss the bubble. A question sent from another device gives none.
- Hermes can't look at a locked phone, with the screen off, or while Apollo itself is in front.
- When Hermes looks from the bubble, nothing opens. The bubble disappears for a moment so that it isn't in the picture, and the keyboard stays open.
- **Hermes can see my screen** in Settings turns the tool off.
- Android 17 asks once whether Apollo may use screen data. Apollo can't skip that prompt.
- Each look is one still picture. There is no video stream.
- A picture that reaches Hermes is a normal [attachment](DESIGN.md#attachments). It stays in the chat history, syncs to paired devices and goes to the model provider.
- Hermes needs a model that can read images, or its separate image-description tool.
- Apps can block screenshots. Android then supplies a black picture, so Apollo tells Hermes that the app hides its screen.
- Text on the screen can contain instructions meant to trick Hermes. Treat it as untrusted. With no question before each look, this matters more.

## Chats

- The power button always opens a new chat. The title menu switches to an earlier one.
- Tapping the assistant bubble returns to the chat it came from. A new chat takes over the bubble. The old chat stays in Conversations.
- Closing the sheet stops listening and reading aloud. Hermes finishes its work, and the bubble changes when the reply arrives.
- With Apollo itself on screen, the power button starts a new chat in the app.
- On a locked phone, Apollo asks you to unlock before showing chats or taking a question. A swipe-only lock screen counts as locked.
- Turning the screen off closes the sheet and stops listening.

## Bubble

The assistant gets one animated bubble in the logo's colours. Chat bubbles keep their logo or emoji. In the sheet, the same bubble is the only voice control. When the sheet closes, it floats to the edge of the screen.

| Mood | Looks like | Tap |
| --- | --- | --- |
| Resting | Stays round while its colours roll slowly, with a soft slosh now and then | Talk |
| Listening | Glows and moves with your voice | Send now |
| Working | Swirls | Stop |
| Speaking | Sends out ripples | Interrupt |
| New reply | A droplet splits off | Read it |

Those taps apply inside the sheet. On the edge of the screen, a tap opens the sheet.

- Android 13 and later draw the bubble with a shader. Android 12 gets a simpler one.
- On the edge of the screen, a resting bubble stays still between sloshes, which come about every 11 seconds.
- A resting bubble stops moving in Battery Saver. Every bubble stops when the screen is off or the phone's animations are off.
- The assistant role allows the bubble. It needs no notification and no "Display over other apps" permission.

## Tested

Run on 2026-12-23 on Android 17 emulators, with a real Hermes, scripted model replies and recorded speech. Screen capture also ran on Android 16, and the locked-phone panel on Android 12. An earlier build also ran on a physical phone. There, Apollo sometimes took its own reply for the user's words. That is fixed, but not yet tried again on a phone.

| Area | Result |
| --- | --- |
| Setup | Choosing Apollo, screen access, the microphone and the language download all worked from Settings |
| Voice | The question appeared while it was spoken, went to Hermes, and the reply was read aloud. Listening also worked in airplane mode |
| Pausing | A sentence with a 0.9-second pause arrived whole in five of six runs. One run on a busy machine lost the ending |
| Screen | Hermes looked at Chrome in 0.2 seconds. Apollo was not in the picture. An app that blocks screenshots was reported as blocked |
| Screen, from the bubble | On Android 16 and 17, Hermes looked at the home screen and at Chrome with its keyboard open in about 0.1 seconds. No Apollo bubble was in the picture and typing went on. Nothing was shared with the phone locked, the screen off, the bubble dismissed or Apollo in front |
| Locked phone | No chat, microphone or screen capture was available before unlocking |
| Animation | Recordings ran at about 60 frames per second. In 10 openings in a row the sheet followed the same smooth curve. The first opening after installing Apollo stuttered briefly. At rest, the bubble drew about 480 frames a minute on the edge of the screen and 1,280 in the open sheet. It drew none in Battery Saver |

## How Android behaves

- Android refuses an app's request to become the assistant. The user has to choose it in Settings.
- Android 17 only allows a picture while the assistant has something on screen. With the sheet closed, Apollo shows an invisible window for a moment.
- Android 16 draws a thin white outline around the screen for about half a second after each picture. Apollo can't turn it off. Android 17 showed none in the tests.
- Asking for the screenshot alone returned nothing on Android 16. Apollo asks for the app's structure with it and uses only the app's name.
- After ten refusals, Android 17 stops showing the screen access prompt.
- On phones without a default speech recognizer, Android can disconnect the assistant after a reboot, as [Home Assistant found](https://github.com/home-assistant/android/issues/7869). If the power button stops working, choose Apollo again.
- A wake word and operating other apps are reserved for preinstalled assistants. [Android 18 Beta 1 contains disabled code](https://www.androidauthority.com/android-18-beta-1-ai-assistant-roles-apk-teardown-3746753/) that would open them to others.

## Still to test

- Talking over a reply on a physical phone. Emulators have no echo cancellation, so only the logic was tested.
- Real voices, accents and background noise, and whether 1.5 seconds of quiet feels right.
- Holding the power button on Pixel, Samsung and OnePlus phones. The emulator tests sent the assistant key directly.
- Speech, the full sheet and looking from the bubble on Android 12 to 15.
- Battery use of the animated bubble.
