# Apollo as the Android assistant

A proposal. Nothing here is built yet.

[Open the mockups](mockups/assistant.html) · [Try it](mockups/renders/assistant-try.png) · [Talk](mockups/renders/assistant-talk.png) · [Bubble](mockups/renders/assistant-bubble.png) · [Set up](mockups/renders/assistant-setup.png) · [Limits](mockups/renders/assistant-limits.png)

Hold the power button over any app. A small Apollo sheet opens in a new chat and starts listening. Ask a question, hear or read the answer in place, then close the sheet. It shrinks into a bubble that stays on screen.

![The assistant bubble resting, listening, working, speaking and with a new reply](mockups/renders/assistant-bubble.gif)

## Voice

Speech runs on the phone in both directions. Hermes receives and sends text, so there is no voice model to add.

| Step | What happens |
| --- | --- |
| You talk | Android's on-device recognizer shows the words as you speak. The message sends when you pause. |
| Hermes answers | The reply appears as text. If you asked by voice, Android's text-to-speech also reads it aloud. |
| You interrupt | Talk over the reply or tap the bubble. The voice stops and Apollo listens. The written reply stays. If Hermes was still working, your new message interrupts it. |
| The reply ends | The microphone stays off. Tap the bubble to ask something else. |

- **Language download.** The recognizer needs a language pack, 62 MB for US English. Apollo offers it during setup.
- **No recognizer or pack.** Apollo records a voice message and Hermes transcribes it. That audio leaves the phone, and Hermes needs a speech-to-text provider.
- **Offline voices only.** Android's text-to-speech lists some voices that need the internet. Apollo skips those.
- **Talking over the reply** depends on the phone removing its own sound from the microphone. Where it can't, tapping still works. Headphones avoid the problem.
- **Interrupting work** relies on Hermes's default `busy_input_mode: interrupt`. If that was changed to queue or steer, Apollo has to stop the current work before sending.

## Screen

The plugin gives Hermes a tool for looking at the screen. Hermes uses it when a question needs it, without asking. Opening Apollo is the consent. The chat shows each look, such as **Looked at Chrome**, and tapping that opens the picture.

- Hermes can only look while the sheet is open. Android 17 enforces this. Apollo applies the same rule on older versions, where Android does not.
- **Hermes can see my screen** in Settings turns the tool off.
- Android 17 asks once whether Apollo may use screen data. Apollo can't skip that prompt.
- Each look is one still picture. There is no video stream.
- A picture that reaches Hermes is a normal [attachment](DESIGN.md#attachments). It stays in the chat history, syncs to paired devices and goes to the model provider.
- Hermes needs a model that can read images, or its separate image-description tool.
- Apps can block screenshots. Android then supplies a black picture, so Apollo must detect that and tell Hermes the app hides its screen.
- Text on the screen can contain instructions meant to trick Hermes. Treat it as untrusted. With no question before each look, this matters more.

## Chats

- The power button always opens a new chat. The title menu switches to an earlier one.
- Tapping the assistant bubble returns to the chat it came from. A new chat takes over the bubble. The old chat stays in Conversations.
- Closing the sheet stops listening and reading aloud. Hermes finishes its work, and the bubble changes when the reply arrives.
- On a locked phone, Apollo asks you to unlock before showing chats or taking a question.

## Bubble

The assistant gets one animated bubble in the logo's colours. Chat bubbles keep their logo or emoji. In the sheet, the same bubble is the only voice control. When the sheet closes, it floats to the edge of the screen.

| Mood | Looks like | Tap |
| --- | --- | --- |
| Resting | Drifts slowly | Talk |
| Listening | Moves with your voice | Send now |
| Working | Swirls | Stop |
| Speaking | Sends out ripples | Interrupt |
| New reply | A droplet splits off | Read it |

Those taps apply inside the sheet. On the edge of the screen, a tap opens the sheet.

- Android's built-in notification bubbles only take a fixed icon. Apollo already draws its own floating bubbles, so the animation goes there.
- The mockup draws the bubble with a shader. Android 13 and later can run the same kind through `RuntimeShader`. Older versions get a simpler bubble.
- It stops moving when the screen is off, when the phone's animations are off, and after a few seconds of resting.

## Checked on Android

Run on 2026-12-22 with a throwaway app on Android 16 and Android 17 (API 37.0) emulators. The app was not kept. No physical phone was used.

| Question | Android 16 | Android 17 |
| --- | --- | --- |
| Can Apollo ask to become the assistant with a system dialog? | No, from the AOSP source | No. Android refuses the request, so the user has to pick Apollo in Settings |
| Does the role allow the floating bubble? | Yes, from the AOSP source | Yes, without the separate overlay permission |
| Does opening the assistant supply a screenshot? | Yes, without Apollo's sheet in it | Yes, after the user allows screen access |
| Can the assistant take a fresh picture while its sheet is open? | Yes, in about 25 ms | Yes, in about 30 to 110 ms |
| Can it take one with the sheet closed? | Yes, silently | No, even with a bubble on screen |
| What does an app that blocks screenshots give? | A black picture | Not looked at |
| Does the microphone work from the sheet? | Not looked at | Yes, once microphone permission is granted |
| Does speech recognition work without internet? | Not looked at | Yes, in airplane mode after downloading the language pack |
| Does text-to-speech work without internet? | Not looked at | Yes, with 28 of its 51 English voices |

The recognition test played one recorded sentence. The first words appeared within 0.7 seconds, and the phone noticed the end of speech 0.3 seconds after it stopped. It heard "river view" as "Riverview".

What the implementation has to do:

- Request the app's structure together with the screenshot. Asking for the screenshot alone returned nothing on Android 16.
- Hide the sheet's content for a moment before a fresh picture. Otherwise the sheet is in it.
- On Android 17, declare `usesAssistData` and `usesAssistScreenshots` in the service's metadata, then request access with `VoiceInteractionManager.createRequestReadScreenContextIntent`. After ten refusals Android stops showing the prompt.
- From a bubble, open the sheet first and take the picture second.
- Send the last partial text when speech ends. In the test, the recognizer's final result was empty.
- Provide a `RecognitionService`, which the role requires. On phones without a default speech recognizer, Android can disconnect the assistant after a reboot, as [Home Assistant found](https://github.com/home-assistant/android/issues/7869). Compare `RoleManager.isRoleHeld` with `VoiceInteractionService.isActiveService` and explain how to select Apollo again.

From the Hermes source in `nousresearch/hermes-agent:stable`, not run: plugins can register tools, limit them to one platform and return images from them.

## Build order

1. **Assistant, sheet and bubble.** Setup, the power button, speech to text and the animated bubble. This changes only the Android app.
2. **Hermes can look.** The plugin tool and a request and answer in the app protocol.
3. **Spoken replies and interrupting.** Tapping first, then talking over the reply on phones that support it.

Later: a wake word and operating other apps. Android reserves both for preinstalled assistants today. [Android 18 Beta 1 contains disabled code](https://www.androidauthority.com/android-18-beta-1-ai-assistant-roles-apk-teardown-3746753/) that would open them to others.

## Still to test

- Talking over a reply on a physical phone. The emulator has no echo cancellation.
- Speech recognition with real voices, accents and background noise, and how long a pause should count as finished.
- The sheet with Apollo's real Flutter interface, including how long it takes to appear when Apollo is not running. The bubble already shows Flutter outside an activity.
- Holding the power button on Pixel, Samsung and OnePlus phones. The emulator test sent the assistant key directly.
- A picture requested by Hermes, from the tool call to the answer.
- Battery use of the animated bubble.
