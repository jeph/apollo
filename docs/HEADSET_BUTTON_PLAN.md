# Headset button plan

Status: planned. Nothing is built or tested on a headset yet. [The prototype](#1-prototype) comes first, because the hang-up press depends on it.

Hold the assistant button of a Bluetooth headset and talk to Apollo, with the phone in your pocket. Press it again to hang up.

**The rule:** the button press starts a [Live](ANDROID_ASSISTANT.md#live) call. The call ends when the headset's microphone audio disconnects.

## First version

- Android 14 or later, with Apollo as the default assistant and Live set up.
- Bluetooth headsets that send the standard voice assistant command. The targets are Nothing Ear (note) and Apple AirPods.
- Live calls started any other way stay exactly as they are.

Left out:

- iPhone. Apple gives apps no such button outside Japan.
- Hold to talk. The Nothing earbuds send nothing when the button is released.
- Wired headsets, which send a different command.
- Bluetooth LE Audio. Android's interface for this only covers classic Bluetooth.
- Wake words.

## What the user gets

| Moment | What happens |
| --- | --- |
| Press | A Live call starts. A sound says that Apollo listens |
| Talking | Works like any Live call, with follow-ups. The bubble shows as usual when the phone is unlocked |
| Second press | Hangs up, also while the call is still starting |
| "Goodbye" | The voice says goodbye and hangs up |
| Quiet for 30 seconds | Hangs up. Hermes working doesn't count as quiet |
| Headset off, out of range or on another device | Hangs up |
| Phone call | Hangs up |
| Call can't start | A different sound. The reason is in Apollo |

Hanging up ends only the voice call. If Hermes is still working, it goes on, and the result is in the chat.

### Which chat

- A call gets a new chat.
- It continues the chat of the last headset call if that ended less than 10 minutes ago, or if Hermes is still working there.
- It never uses the chat that happens to be open in Apollo.

### Locked phone

- **Use while locked** is off at first. The press then plays the "can't start" sound.
- When it is on, anyone who holds the headset can ask Hermes and hear the answers. The setting has to say so.
- Approvals, screen questions and phone control still need the phone unlocked. The voice says to unlock it instead of pointing at buttons.

### Settings

In **Settings → Assistant → Live → Headset button**:

| Setting | Choices | At first |
| --- | --- | --- |
| Headset button | On, off | Off |
| Use while locked | On, off | Off |
| Continue the last headset chat | Never, 5, 10 or 30 minutes, 1 hour | 10 minutes |
| Hang up when it's quiet | 30 seconds, 1, 2, 5, 10, 15 or 30 minutes, never | 30 seconds |

Turning it on does the whole setup, because nothing can be asked later with the phone in a pocket:

1. Live's own introduction and the microphone, if they are still missing.
2. The "Nearby devices" permission (`BLUETOOTH_CONNECT`).
3. Which app gets the button. Being the default assistant isn't enough: Android shows a chooser, or uses an app chosen before, often Google's. Apollo checks which app it is and explains how to change it.
4. What to set on the headset. On Nothing earbuds, the button has to be the default voice assistant, not ChatGPT. On AirPods, the stem has to be Siri, not noise control.

Until it is on, Apollo doesn't offer itself to Android for the button.

## How it works

### Start

1. The headset sends `AT+BVRA=1`. Android opens Apollo with `ACTION_VOICE_COMMAND` and says which headset it was.
2. Apollo starts connecting the call right away.
3. It calls `stopVoiceRecognition()`, which clears the headset's request.
4. At least one second after the press, it calls `startVoiceRecognition()`. This opens the microphone audio and tells the headset that a session is on.
5. Once the audio is connected, the sound plays and the call listens.

If the audio doesn't connect in time, the call uses Live's normal audio. The second press then doesn't hang up, but everything else does.

### Why not just answer the headset

That is the documented way: call `startVoiceRecognition()` once, within 5 seconds. Android then answers `OK` but doesn't send `+BVRA: 1`, which it only does when the app starts the session.

The firmware of Ear (note) 1.0.2.85 and Ear (3) 1.0.1.69 needs that message:

| | Ear (note) | Ear (3) |
| --- | --- | --- |
| Long press | `AT+BVRA=1` | `AT+BVRA=1` |
| Release | Nothing | Nothing |
| Second press after `+BVRA: 1` | `AT+BVRA=1` | `AT+BVRA=0` |
| Second press without it | Nothing | Nothing |

- Both forget their own request after one second. They then take the open audio for a phone call and ignore the button.
- A `+BVRA: 1` within that second is forgotten too, which is why step 4 waits.
- Android ends the session for either command. For the repeated `AT+BVRA=1` it doesn't tell the app, but the audio disconnects, which is all that Apollo looks at.

This comes from reading the firmware and Android's source, not from a test. AirPods can behave differently.

### End

- `ACTION_AUDIO_STATE_CHANGED` with `STATE_AUDIO_DISCONNECTED` hangs up, but only once the audio was connected.
- When Apollo ends the call itself, after "goodbye" or silence, it closes the audio and so ends up in the same place.
- A press that arrives as another `ACTION_VOICE_COMMAND` during a headset call hangs up too. That covers a press before the audio is open.
- A short dropout of the audio also hangs up. The next press continues the same chat.

### Changes in Apollo

| Part | Change |
| --- | --- |
| `AndroidManifest.xml` | An activity for `ACTION_VOICE_COMMAND`, disabled until the setting is on, and `BLUETOOTH_CONNECT` |
| `live/VoiceCallAudio.kt`, `CallRoute.kt` | A second kind of `CallAudio` for headset calls. It must never call `setCommunicationDevice()`, because Android would treat that as a phone call and end the session |
| `live/LiveMicrophone.kt` | Which audio a call uses, and hanging up when the headset's audio disconnects |
| `assistant_live.dart` | Starting without a sheet, on a locked phone too, and choosing the chat. Today, a call that can't start says so only in an open sheet or in Apollo |
| `live_settings.dart` | The new settings. Quiet times are only shown in whole minutes today |
| `stop_signal.dart`, the plugin's `voice_prompt.py` | "Goodbye" as a fixed phrase of the voice, like "Hermes, stop." The voice has no tools, so the app acts on its words |
| `voice_prompt.py` | Telling the voice that the phone is locked |

The microphone may start from the background: Android [exempts](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start) the app that provides the `VoiceInteractionService`.

## Open questions

| Question | How to answer it |
| --- | --- |
| Does the second press hang up on Ear (note)? | Prototype |
| What do AirPods send on a second long press, and does the stem's Siri setting survive on Android? | Prototype |
| Do the earbuds play an error sound in step 3? | Prototype. If so, compare it with the documented way |
| Does Live's audio go through the headset session, with working echo cancellation? | Prototype |
| Does the start work with the screen off and Apollo not running, and how long until it listens? | Prototype |
| Does the Ear (note)'s Super Mic work during a session? The Nothing app only describes it for calls | Prototype |
| Does a phone call end the session by itself? | Prototype |
| Any app can send `ACTION_VOICE_COMMAND`. Can Apollo accept it only from Android's Bluetooth? | Try requiring a permission that only system apps hold. Otherwise start only when the named headset is connected |
| Cars send the same command. Is that welcome? | Try one before promising it |
| What if two headsets are connected? | Use the one named in the press |

## Tasks

### 1. Prototype

A small throwaway app with only the button, the session, a recording played back and a log. No Live and no Hermes.

- Both ways to start, on Ear (note) and AirPods: press, release, second press after 0.5, 2 and 10 seconds.
- Unlocked, locked, and locked with the screen off.
- Taking the earbuds out, a phone call, and music playing before.

**Go on if** one press starts and a second one hangs up on both. **If the second press doesn't work on a headset**, that headset still gets "goodbye", silence and disconnecting. Decide then whether that is enough.

### 2. Press to talk

The activity, the headset audio, starting and hanging up, the sounds, and new chats. Unlocked phone only.

### 3. Setup and settings

The settings page with its setup steps, and the check which app gets the button.

### 4. Endings and chats

"Goodbye", the shorter quiet time and continuing the last headset chat.

### 5. Locked phone

**Use while locked**, and what the voice says about approvals and the screen.

### 6. Finish

The assistant guide, the README and a full test on both headsets.

## Testing

- Unit tests with a fake headset cover the rule: connected then disconnected, never connected, a press while starting, a press during a call and a phone call.
- `apollo-dev voice` covers "goodbye", silence and the chat choice.
- The button itself needs a physical phone and headset. An emulator has no headset.

| Case | Expected |
| --- | --- |
| Second press while the voice talks | Silence at once, the call is over |
| Second press while Hermes works | The call is over, Hermes goes on, the next press continues that chat |
| No internet or Hermes not reachable | The "can't start" sound within 10 seconds |
| A Live call from the phone is already on | It stays as it is |
| Headset connected to two devices | The press reaches Apollo only when the headset picks the phone |
