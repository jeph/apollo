# Apollo as the Android assistant

[Try the mobile concept](mockups/assistant.html) · [Screen questions](mockups/renders/assistant-screen.png) · [Chat only](mockups/renders/assistant-chat.png) · [Resume](mockups/renders/assistant-resume.png) · [Setup and limits](mockups/renders/assistant-setup.png)

This is a proposal for paired, unlocked phones. The demo runs locally with scripted questions, pictures and replies. Each phone is an independent point in the story. The mic fills a sample draft. The Android prompt and the shortcut below the travel guide illustrate system actions. No settings change, audio recording or capture takes place.

## Two ways to use it

Call Apollo with the phone’s configured assistant shortcut. The app stays visible behind a small sheet. Type a question or dictate a draft. Send to start a conversation with the paired Hermes. Read the answer, ask another question in place, or expand into the same chat in Apollo.

**Ask about this screen** adds one image of what was visible when you called Apollo. Tap the thumbnail to check the entire image, including other visible windows and sensitive details. Remove it with × or send it with the question. A screenshot sent to Hermes is a normal [chat attachment](DESIGN.md#attachments). It can persist in history, sync to paired devices and reach the configured model provider. A vision-capable Hermes setup is required to interpret it. If image analysis is unavailable, explain that and keep text chat available.

**Try the page change.** Send the sample tram question, dismiss the sheet, choose **Next guide**, then **Call Apollo**. Tap **Resume · Tram 28**. The tram guide is already in the thread. Tap **Attach this screen** to include the walking guide in the next message. Without that step Hermes only has the earlier conversation to go on.

## Which chat opens?

| Event | Proposed Apollo behavior |
| --- | --- |
| Invoke from a hidden state | Show **New chat** with an empty composer and no attachment. Offer one-tap **Resume** for the most recent assistant conversation on this device and mailbox. The title menu can select a saved conversation. Never guess from the foreground app or elapsed time. |
| Dismiss before sending | Discard the unsent assistant draft and any temporary screenshot. Nothing appears in Conversations. |
| Send from New chat | Use a new Apollo conversation ID. The first send creates the thread. Hermes starts its session when it receives that message. |
| Ask again in the sheet, expand, or explicitly resume | Keep the conversation ID. Reopen history, including pending replies and previously sent images. Follow-ups send no new image by default. Expanding opens the normal Apollo thread. |
| Pick New chat or switch chats | Clear the pending attachment. Confirm before discarding a typed draft. Require another explicit attachment in the selected chat. Never forward a pending image to another thread. |
| Invoke while already visible | Keep the active thread and typed text. Invalidate pending screen data. If capture ownership is ambiguous, offer text only until a clean invocation. |
| Close during a reply | Hide the sheet. The submitted turn continues through normal chat and notification handling. Dismissal is separate from stopping Hermes. |
| Navigate or scroll, then want a new image | Dismiss, move to the new screen, invoke again, resume by name and attach the new screenshot. Never silently substitute an older image. |
| Device locked, pairing lost, mailbox changed or conversation deleted | Clear temporary context. Require unlock and a current pairing before showing history. Drop stale resume targets. |

Android controls the **window lifetime**. Apollo owns the **conversation ID**. Hermes may rotate its **model session** during compaction or reset while preserving the thread. An Android callback, process restart or day boundary should never determine which conversation receives a message. See [Apollo’s existing thread model](DESIGN.md#conversations-and-hermes-sessions).

## Public Android API boundary

| Capability | Contract and design consequence |
| --- | --- |
| Become the default | On Android 10+ check [`RoleManager.isRoleAvailable` and `isRoleHeld`](https://developer.android.com/reference/android/app/role/RoleManager) for `ROLE_ASSISTANT`. Request it through `createRequestRoleIntent` from Settings. Android owns consent. Recheck on return and verify [`VoiceInteractionService.isActiveService`](https://developer.android.com/reference/android/service/voice/VoiceInteractionService#isActiveService(android.content.Context,android.content.ComponentName)). If unavailable, declined or revoked, keep ordinary Apollo chat. Gesture, button mapping and system wording vary. |
| Host the sheet | Android [accepts an assist activity or a voice interaction service](https://source.android.com/docs/core/permissions/android-roles). Choose the latter for screenshot callbacks. Declare [`VoiceInteractionService`](https://developer.android.com/reference/android/service/voice/VoiceInteractionService) with `BIND_VOICE_INTERACTION`, its service action and `android.voice_interaction` metadata with `supportsAssist` and a session service. Keep the system-bound service lightweight. Host UI through [`VoiceInteractionSessionService`](https://developer.android.com/reference/android/service/voice/VoiceInteractionSessionService) and [`VoiceInteractionSession.onCreateContentView`](https://developer.android.com/reference/android/service/voice/VoiceInteractionSession#onCreateContentView()). A plain `ACTION_ASSIST` activity alone gives no equivalent screenshot callback. This flow needs no floating bubble permission. |
| Reuse a window | [`onShow`](https://developer.android.com/reference/android/service/voice/VoiceInteractionSession#onShow(android.os.Bundle,int)) may repeat while visible. `hide()` allows reuse. Clear unsent capture state on `onHide` and `onDestroy`. Never key chat history on an Android session object or show ID. |
| Get a picture | `SHOW_WITH_SCREENSHOT` indicates a request. [`onHandleScreenshot`](https://developer.android.com/reference/android/service/voice/VoiceInteractionSession#onHandleScreenshot(android.graphics.Bitmap)) can deliver a bitmap, deliver null, or never run if the flag was absent. Android can supply pixels to Apollo before the user taps Attach. Keep the candidate in memory only, enable attachment only once available and send only on explicit Send. Release unused pixels on dismissal. Reject late or ambiguous results. A preview can contain blank or redacted areas. |
| Get text | [`onHandleAssist(AssistState)`](https://developer.android.com/reference/android/service/voice/VoiceInteractionSession#onHandleAssist(android.service.voice.VoiceInteractionSession.AssistState)) can provide optional structure and app-supplied content. Multiple activities may respond. Text can be incomplete or absent. Leave structure disabled for this screenshot-based design using [`setDisabledShowContext`](https://developer.android.com/reference/android/service/voice/VoiceInteractionService#setDisabledShowContext(int)). Do not forward hidden view data or silently substitute extracted text. |
| Respect protection | [Android settings, secure windows and work policy](https://developer.android.com/training/articles/assistant#excluding_views) can limit context. Keep text available and invite the user to describe what they see. Treat all attached content as untrusted input. Seeing a screen grants no general right to click, scroll or operate another app. |
| Voice and continuous capture | The role alone does not guarantee a custom wake word, speech recognition, microphone access or live screen updates. Keep voice user-initiated with [microphone permission and recognizer availability checks](https://developer.android.com/reference/android/speech/SpeechRecognizer). Live sharing would be a separate [MediaProjection](https://developer.android.com/media/grow/media-projection) flow with consent per session and foreground service requirements. Keep it outside this design. |

Apollo’s [current manifest](../app/android/app/src/main/AndroidManifest.xml) declares bubble and projection services. Neither registers Apollo as an assistant. Keep the assistant integration independent of those features. No accessibility scraping, private interfaces, settings writes or gesture interception.

Before shipping, verify selection and revocation, typing and Back, repeated invocation during a pending capture, disabled screenshots, secure and split-screen apps, screen rotation, process death, and a delayed Hermes reply on actual target devices. Check that no image leaves the phone on a text-only turn and that the paired Hermes configuration can answer a question about an image. The API review establishes the supported path. Device behavior and model support still need that validation.
