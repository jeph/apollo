# Apollo as the Android assistant

Needs Android 12 or later. The [README](../README.md#use-apollo-as-the-android-assistant) explains how to set it up.

Hold the power button over any app. A small Apollo sheet opens in a new chat with the keyboard up. Type, or tap the microphone and talk. Read the answer in place or hear it, then close the sheet. Apollo's bubble stays on screen.

![The assistant bubble resting, listening, working, speaking and with a new reply](mockups/renders/assistant-bubble.gif)

## Voice

Speech runs on the phone in both directions. Hermes receives and sends text, so there is no voice model to add.

| Step | What happens |
| --- | --- |
| You tap the microphone | Above the text field, Apollo says when the microphone is on and shows "Hearing you" with moving bars while you speak. Android's on-device recognizer writes the words into the text field. |
| You stop | After 1.5 seconds of quiet the microphone turns off and the words wait, so you can fix or add something. Tap the microphone to turn it off sooner. On Android 12 the recognizer decides when you have finished. |
| You send | Tap the arrow. It also works while you talk, and your last words still make it into the message, even if you close the sheet right after. |
| Hermes answers | The reply appears as text. If you turned on **Read replies aloud** and asked by voice, Android's text-to-speech also reads it. |
| You interrupt | Tap the microphone. The voice stops and Apollo listens. The written reply stays. If Hermes is still working, your new message stops that work. |

- **Send when I stop talking** in **Settings → Assistant** sends your words after the quiet moment instead of letting them wait. It is off at first.
- **Typing while Apollo listens** turns the microphone off and keeps the words.
- **Language download.** The recognizer needs a language pack. Apollo offers it in **Settings → Assistant**. US English was 62 MB in the test.
- **No recognizer or pack.** Tapping the microphone records a voice message, and Hermes transcribes it. That audio leaves the phone, and Hermes needs a speech-to-text provider.
- **Read replies aloud** is off until you turn it on in **Settings → Assistant**.
- **Choosing a voice.** While that is on, **Voice** lists the voices for your phone's language by accent. Tap one to choose it and hear it. Until you choose, your phone's own accent is used.
- **Male and Female** labels come from measuring Google's English voices. Android doesn't say what a voice sounds like, so any other voice is only numbered.
- **Voices that need a download** arrive when you choose them, usually with the rest of their accent. The British, Australian, Indian and Nigerian English downloads were 11 to 17 MB each. Until then, or if your voice is later removed, Apollo uses the automatic one.
- **Offline voices only.** Android's text-to-speech lists some voices that need the internet. Apollo skips those.
- **The microphone is off while Apollo reads a reply**, so that Apollo can't take its own voice for yours. You can't talk over a reply.
- **Interrupting work.** Apollo stops the current work before sending your message, whatever Hermes's `/busy` mode is.
- **Questions from Hermes.** If Hermes asked a question that takes text, your next message answers it. Approvals and choices need a tap. A message you send meanwhile stays in the text field.

## Screen

The plugin gives Hermes a tool for looking at the screen. Hermes uses it when a question needs it, without asking. Asking from the assistant is the consent. The chat shows each look, such as **Looked at Chrome**, and tapping that opens the picture.

- Hermes can look only while it works on something you asked in the assistant on this phone, with the sheet open or its bubble floating. So you can ask, open another app and let it look at that.
- Apollo tells Hermes when you start asking from the assistant, and again when you go on in the same chat from Apollo itself or another device. It adds nothing to the messages in between or to other chats. If Hermes tries to look anyway, it is told to carry on without the picture or ask you for a screenshot.
- You can switch chats meanwhile. If Hermes works on several of your questions, it can look for the latest.
- Access ends when Hermes finishes, you stop it or you dismiss the bubble. A question sent from another device gives none, also when that chat is open in the sheet. Neither does a message Hermes sends on its own.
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

- Above the card is a row. Apollo's bubble starts a new chat, and the last button opens all chats and the Inbox. Tap either again to close the sheet.
- Between them are the chats you started or opened in the assistant, like chat bubbles. Drag the row sideways to see more of them.
- A turning ring means Hermes is working in that chat, a dot means there is a new reply, and an outline marks the open chat.
- Text and attachments you haven't sent wait in their own chat, also in a new one, until Apollo restarts. The power button opens a new chat with whatever is waiting there.
- If the connection takes longer than a second, the sheet says "Connecting…" in place of the chat's title, or above the row in a new chat. It tells you at once when Hermes or the relay can't be reached.
- To take a chat out of the row, drag it down onto the X. It stays in All chats and comes back when you open it there. News in a chat outside the row shows as a dot on the last button.
- To add a picture of the app below, tap **+** and choose **Screenshot**. Apollo isn't in the picture. This also works with **Hermes can see my screen** turned off.
- Images, GIFs and stickers from your keyboard are attached like files.
- The button with two arrows opens the same chat, or the list of chats, in Apollo itself.
- Closing the sheet stops listening and reading aloud. Hermes finishes its work, and the bubble changes when the reply arrives.
- With Apollo itself on screen, the power button starts a new chat in the app.
- On a locked phone, Apollo asks you to unlock before showing chats or taking a question. A swipe-only lock screen counts as locked.
- Turning the screen off closes the sheet and stops listening.

## Bubble

The assistant has one animated bubble in the logo's colours. Chat bubbles keep their logo or emoji. In the sheet it is the first button of the row. Its look follows the open chat:

| Look | Meaning |
| --- | --- |
| Round, with colours that roll slowly | Nothing is going on |
| Glows and moves with your voice | Apollo listens |
| Swirls | Hermes works |
| Sends out ripples | Apollo reads a reply aloud |

When you close the assistant, the bubble waits at the edge of the screen.

- There it swirls while Hermes works on your last question. A small droplet means that one of your chats has something new, or that Hermes still waits for your answer in your last chat. That one stays until the question is answered, here or on another device.
- Tap it to open the newest of those chats, or your last chat when there is nothing new.
- **Always show the bubble** in **Settings → Assistant** keeps it there whenever you leave Apollo, with or without chat bubbles. On its own, that gives Hermes no access to the screen.
- Drag it onto the X to hide it until the next time you open the assistant or Apollo.

- Android 13 and later draw the bubble with a shader. Android 12 gets a simpler one.
- On the edge of the screen, a resting bubble stays still between sloshes, which come about every 11 seconds.
- A resting bubble stops moving in Battery Saver. Every bubble stops when the screen is off or the phone's animations are off.
- The assistant role allows the bubble. It needs no notification and no "Display over other apps" permission.

## Tested

Run on 2026-12-23 and 2026-12-24 on Android 17 emulators, with a real Hermes, scripted model replies and recorded speech. Screen capture also ran on Android 16, and the locked-phone panel on Android 12. Earlier builds also ran on a physical phone.

| Area | Result |
| --- | --- |
| Setup | Choosing Apollo, screen access, the microphone and the language download all worked from Settings |
| Voice | The question appeared while it was spoken, went to Hermes, and the reply was read aloud. Listening also worked in airplane mode |
| Pausing | A sentence with a 0.9-second pause arrived whole in five of six runs. One run on a busy machine lost the ending |
| Screen | Hermes looked at Chrome in 0.2 seconds. Apollo was not in the picture. An app that blocks screenshots was reported as blocked |
| Screen, from the bubble | On Android 16 and 17, Hermes looked at the home screen and at Chrome with its keyboard open in about 0.1 seconds. No Apollo bubble was in the picture and typing went on. Nothing was shared with the phone locked, the screen off, the bubble dismissed or Apollo in front |
| Locked phone | No chat, microphone or screen capture was available before unlocking |
| Chats | Switching between chats, All chats and the Inbox, and removing the open chat, all worked over other apps with no chats, one and 50, also at the size of an unfolded phone, with large text and with animations off |
| Row of chats | With eight chats, the row scrolled sideways. Dragging a chat onto the X took it out, also the open one. The card did not move by a pixel while switching between long chats |
| Pictures | A screenshot from the **+** menu, and a sticker and a GIF from Google's keyboard, were attached and sent |
| Unsent messages | Text and a photo from the photo picker stayed in their chat after switching away and back, and after closing the sheet |
| Voice messages | Without a language pack, the microphone recorded a voice message and sent it to Hermes |
| Both bubbles | The chat bubble and the assistant's bubble stayed on opposite edges. A reply that arrived with the sheet closed showed on both, and a tap opened that chat |
| Animation | Openings, closings and switching chats ran at 60 frames per second. The first opening after Apollo has started dropped a few frames. At rest, the bubble drew about 480 frames a minute on the edge of the screen and 1,200 in the open sheet. It drew none in Battery Saver, and still changed its look when Hermes started and finished |

## How Android behaves

- Android refuses an app's request to become the assistant. The user has to choose it in Settings.
- Android 17 only allows a picture while the assistant has something on screen. With the sheet closed, Apollo shows an invisible window for a moment.
- Android 16 draws a thin white outline around the screen for about half a second after each picture. Apollo can't turn it off. Android 17 showed none in the tests.
- Asking for the screenshot alone returned nothing on Android 16. Apollo asks for the app's structure with it and uses only the app's name.
- After ten refusals, Android 17 stops showing the screen access prompt.
- On phones without a default speech recognizer, Android can disconnect the assistant after a reboot, as [Home Assistant found](https://github.com/home-assistant/android/issues/7869). If the power button stops working, choose Apollo again.
- A wake word and operating other apps are reserved for preinstalled assistants. [Android 18 Beta 1 contains disabled code](https://www.androidauthority.com/android-18-beta-1-ai-assistant-roles-apk-teardown-3746753/) that would open them to others.

## Still to test

- Reading replies aloud on a physical phone, where the microphone can hear the speaker.
- Real voices, accents and background noise, and whether 1.5 seconds of quiet feels right.
- Holding the power button on Pixel, Samsung and OnePlus phones. The emulator tests sent the assistant key directly.
- Speech, the full sheet and looking from the bubble on Android 12 to 15.
- Battery use of the animated bubble.
