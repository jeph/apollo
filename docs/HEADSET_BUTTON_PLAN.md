# Headset button plan

Status: planned, not built. The start, the second press and the locked phone [worked on an emulator](#tested-so-far) with a virtual headset. No real headset has been tried, because there is none yet. That comes [once there is one](#5-physical-headsets).

Press the assistant button of a Bluetooth headset and talk to Apollo, with the phone in your pocket. Press it again to hang up.

**The rule:** the button press starts a [Live](ANDROID_ASSISTANT.md#live) call. The call ends when the headset's microphone audio disconnects.

## First version

- Android 14 or later, with Apollo as the default assistant and Live set up.
- Bluetooth headsets that send the standard voice assistant command. The targets are Nothing Ear (note) and Apple AirPods. [Others](#other-headsets) should work too.
- Live calls started any other way stay exactly as they are.

Left out:

- iPhone. Apple gives apps no such button outside Japan.
- Hold to talk. The Nothing earbuds send nothing when the button is released.
- Hanging up by saying goodbye. The button does that.
- Wired headsets, which send a different command.
- Bluetooth LE Audio. Android's interface for this only covers classic Bluetooth.
- Wake words.

## What the user gets

| Moment | What happens |
| --- | --- |
| Press | A Live call starts. A sound says that Apollo listens |
| Talking | Works like any Live call, with follow-ups. The bubble shows as usual when the phone is unlocked |
| Second press | Hangs up, also while the call is still starting. [A few headsets](#when-the-second-press-does-nothing) may ignore it |
| Quiet for 30 seconds | Hangs up. Hermes working doesn't count as quiet |
| Headset off, out of range or on another device | Hangs up |
| Phone call | Hangs up as soon as it rings |
| Call can't start or fails | The problem sound. The reason is in Apollo |

Hanging up ends only the voice call. If Hermes is still working, it goes on, and the result is in the chat.

### Sounds

| Sound | When |
| --- | --- |
| Listening | The call has started and the headset's microphone is on |
| Ended | You hung up, or it was quiet for too long |
| Problem | The call couldn't start, or ended without you wanting it: the phone is locked and that isn't allowed, setup is missing, no connection, the ChatGPT allowance is used up or OpenAI ended the call |

A phone call and a disconnected headset make no sound.

### Which chat

- A call gets a new chat.
- It continues the chat of the last headset call if that ended less than 10 minutes ago, or if Hermes is still working there.
- It never uses the chat that happens to be open in Apollo.

### Locked phone

- **Use while locked** is off at first. The press then plays the problem sound.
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
4. What to set on the headset. The button has to call the phone's own assistant, not a certain one such as ChatGPT, Google Assistant or Alexa. On AirPods, the stem has to be Siri, not noise control.

Until it is on, Apollo doesn't offer itself to Android for the button.

## How it works

### Start

The same for every headset:

1. The headset sends `AT+BVRA=1`. Android opens Apollo with `ACTION_VOICE_COMMAND`.
2. Apollo starts connecting the call.
3. It calls `startVoiceRecognition()`, which answers the headset, and right after that `stopVoiceRecognition()`.
4. One second after the press, it calls `startVoiceRecognition()` again. This opens the microphone audio and [tells the headset](#why-it-starts-twice) that an assistant is on.
5. Once this audio is connected, the sound plays and the call listens.

- On the emulator, the audio was on 1.6 seconds after the press.
- If the audio doesn't connect, there is no call and the problem sound plays.
- Apollo can pass any connected headset in step 3, because Android uses the one that asked. `ACTION_AUDIO_STATE_CHANGED` names it for step 4.
- The audio of step 3 can connect and disconnect for a moment. That neither starts nor ends the call.
- A second press before step 4 arrives as another `ACTION_VOICE_COMMAND`. Apollo answers it as in step 3 and drops step 4, so there is no call.
- A press that starts no call, for example on a locked phone, is still answered as in step 3. Otherwise the headset waits 5 seconds and the next press is lost.

### Only from Android's Bluetooth

The activity requires the permission `BLUETOOTH_PRIVILEGED`. Android's Bluetooth service has it, and an app from the store can't get it. On the emulator, Android opened Apollo's stand-in for the headset and refused another app, both with its name and without.

An app that sends `ACTION_VOICE_COMMAND` itself is refused as well while Apollo has the button. LibrePods does that for AirPods.

### Locked phone

This needs nothing special. With a PIN set and the screen off, the press opened the app, the microphone service started, Android didn't mute the microphone and the screen stayed off. The activity only needs `showWhenLocked`. Android also [exempts](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start) the default assistant from its limits on the microphone in the background.

### End

1. You press again. The headset sends `AT+BVRA=0` or `AT+BVRA=1`, and Android closes the audio for either.
2. `ACTION_AUDIO_STATE_CHANGED` with `STATE_AUDIO_DISCONNECTED` ends the call, once the audio of step 4 was connected. Nothing else about the headset matters.

- When Apollo ends the call itself, after silence or a problem, it plays the sound and calls `stopVoiceRecognition()`. The audio closes and step 2 follows.
- A phone call needs no code of its own. Android closed the audio when the phone rang.
- A short dropout of the audio also hangs up. The next press continues the same chat.

### Why it starts twice

`+BVRA: 1` is the standard Bluetooth message for "an assistant is on". When the headset asks for the session, Android only answers `OK`. It sends `+BVRA: 1` when the app starts the session, which is what step 4 does.

The firmware of Ear (note) 1.0.2.85 and Ear (3) 1.0.1.69 needs that message, or the second press does nothing:

| | Ear (note) | Ear (3) |
| --- | --- | --- |
| Long press | `AT+BVRA=1` | `AT+BVRA=1` |
| Release | Nothing | Nothing |
| Second press after `+BVRA: 1` | `AT+BVRA=1` | `AT+BVRA=0` |
| Second press without it | Nothing | Nothing |

- Both forget their own request after one second. They then take the open audio for a phone call and ignore the button.
- They forget a `+BVRA: 1` within that second too, which is why step 4 waits.
- This comes from reading the firmware, not from trying the earbuds.
- `stopVoiceRecognition()` alone isn't enough in step 3. Before Android 16 QPR2 it doesn't clear the headset's request, and Android then answers step 4 with `OK` too.
- If real headsets turn out not to need this, step 3 and the wait can go. The call then listens about a second sooner.

### Changes in Apollo

| Part | Change |
| --- | --- |
| `AndroidManifest.xml` | An activity for `ACTION_VOICE_COMMAND` that requires `BLUETOOTH_PRIVILEGED`, disabled until the setting is on, and `BLUETOOTH_CONNECT` |
| `live/VoiceCallAudio.kt`, `CallRoute.kt` | A second kind of `CallAudio` for headset calls. It must never call `setCommunicationDevice()`, because Android would treat that as a phone call and end the session |
| `live/LiveMicrophone.kt` | Which audio a call uses, and hanging up when the headset's audio disconnects |
| `assistant_live.dart` | Starting without a sheet, on a locked phone too, and choosing the chat. Today, a call that can't start says so only in an open sheet or in Apollo |
| `live_settings.dart` | The new settings. Quiet times are only shown in whole minutes today |
| The plugin's `voice_prompt.py` | Telling the voice that the phone is locked |

## Other headsets

Nothing in the design depends on a brand. `AT+BVRA` is part of the Bluetooth hands-free standard, and a headset that follows it can both start a session and stop one. What decides is what its button is set to:

| The button calls | Works | Examples |
| --- | --- | --- |
| The phone's own assistant | Expected | Sony's touch panel without Google Assistant or Alexa, the Bose QuietComfort Ultra's shortcut, Nothing |
| Google Assistant or Alexa built into the headset | No. That goes to Google's or Amazon's app | Sony and older Bose headphones set to one of them, probably Pixel Buds |
| The maker's own assistant | Only once its app no longer has the button | Galaxy Buds on a Samsung phone, where Bixby has it |
| Something else, such as noise control | Not until it is changed | AirPods, most earbuds |

These come from the makers' guides and users' reports, not from tests.

### Sony WH-1000XM

- **Starting.** Hold a finger on the touch panel for about 1 second on the [XM5](https://helpguide.sony.net/mdr/wh1000xm5/v1/en/contents/TP1000534708.html) or 2 on the [XM4](https://helpguide.sony.net/mdr/wh1000xm4/v1/en/contents/TP0002752761.html). On the [XM6](https://helpguide.sony.net/mdr/2984/v1/en/contents/TP1001856871.html), hold it too.
- **Setup.** In Sony's app, neither the CUSTOM button nor the touch panel may be set to Google Assistant or Alexa. Sony then turns this function off.
- **Release.** The XM6's [guide](https://helpguide.sony.net/mdr/2984/v1/en/contents/TP1001867598.html) says to release the finger to finish voice input. If that sends a stop, a long hold ends the call on release. A stop within the first second does nothing: on the emulator, one after 0.3 seconds was ignored and the call started.
- **Second press.** Sony doesn't say what it does.
- **LE Audio.** The XM6 has no assistant while connected that way, so it has to use classic Bluetooth.

### When the second press does nothing

Some headsets may ignore the button during a session, although Android told them about it. The call still ends after 30 seconds of silence, when the headset is turned off or disconnected, and from the phone. Apollo doesn't keep a list of headsets.

## Tested so far

On an Android 16 emulator on 2026-12-27, with a throwaway app and a virtual headset made with [Bumble](https://github.com/google/bumble). Android's own Bluetooth service handled the button.

| Case | Result |
| --- | --- |
| Starting once | The audio was on after half a second. Android answered `OK` and sent no `+BVRA: 1` |
| Starting twice, as planned | `+BVRA: 1` came 1.1 seconds after the press and the audio was on after 1.6 seconds |
| Second press, both as `AT+BVRA=0` and `AT+BVRA=1` | The audio closed at once |
| Locked with the screen off | Worked, also when the app wasn't the default assistant |
| App not running | Worked |
| Another app sending `ACTION_VOICE_COMMAND` | Refused |
| Phone rings | The audio closed |
| Several apps for the button | Android asked which one, and **Always** kept the choice |
| Nobody answers the headset | Android sent `ERROR` after 5 seconds. Its source says that it takes no other press meanwhile |

A second press before step 4 still has to be tried. The throwaway app didn't drop step 4, so its call started after all.

The emulator has no Bluetooth microphone for apps, so the recordings came from the phone's own. **Whether the sound goes through the headset is still open.**

## Open questions

All of these need a physical phone and headset:

- Does Live's audio go through the headset, with working echo cancellation? If Android keeps using the phone's microphone, the audio has to be chosen in another way that doesn't end the session.
- Does the second press hang up on Ear (note), Sony and AirPods?
- Does the AirPods stem's Siri setting survive on Android?
- Does the short audio of step 3 make a sound in the headset?
- How long does it take until Apollo listens?
- Does the Ear (note)'s Super Mic work during a session? The Nothing app only describes it for calls.
- Cars send the same command. Try one before promising it.

## Tasks

Tasks 1 to 4 need only the emulator. The setting stays off at first, so nothing changes for anyone meanwhile.

### 1. Press to talk

The virtual headset in `apollo-dev`, the activity, the headset audio, starting and hanging up, the sounds, and new chats. Unlocked phone only.

### 2. Setup and settings

The settings page with its setup steps, and the check which app gets the button.

### 3. Endings and chats

The shorter quiet time and continuing the last headset chat.

### 4. Locked phone

**Use while locked**, and what the voice says about approvals and the screen.

### 5. Physical headsets

Once there is one, with Ear (note), AirPods and a Sony WH-1000XM as far as they are at hand:

- Whether the sound comes from the headset's microphone and goes to the headset. This comes first, because a call is of little use without it.
- Press, release, second press after 0.5, 2 and 10 seconds.
- Unlocked, and locked with the screen off.
- Taking the headset off, a phone call, and music playing before.

If a second press does nothing on a headset, silence and disconnecting are left there. Decide then whether that is enough.

### 6. Finish

The assistant guide with the headsets that were tried, and the README.

## Testing

- Unit tests with a fake headset cover the rule: connected then disconnected, never connected, a press while starting and a press during a call.
- `apollo-dev voice` covers silence and the chat choice.
- A virtual headset in `apollo-dev` presses the button on the emulator, so that this can be tested again without hardware. It adds Bumble as a dependency of the test tools only.
- The sound and each real headset's button need a physical phone.

| Case | Expected |
| --- | --- |
| Second press while the voice talks | Silence at once, the call is over |
| Second press while Hermes works | The call is over, Hermes goes on, the next press continues that chat |
| No internet or Hermes not reachable | The problem sound within 10 seconds |
| The connection is lost during a call | The problem sound, the call is over |
| A Live call from the phone is already on | It stays as it is |
| Headset connected to two devices | The press reaches Apollo only when the headset picks the phone |
