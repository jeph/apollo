# Headset button plan

Status: built and [tested on an emulator](#tested) with a virtual headset, and it works with [one real headset](#sony-wh-1000xm6-on-a-real-phone), the Sony WH-1000XM6. It is off at first. The Nothing earbuds and AirPods [come next](#next). [Some of the plan](#not-built-yet) isn't built.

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
| Press | A short sound right away, and a Live call starts. A second sound says that Apollo listens |
| Talking | Works like any Live call, with follow-ups. The bubble shows as usual when the phone is unlocked |
| Second press | Hangs up, also while the call is still starting. [A few headsets](#when-the-second-press-does-nothing) may ignore it |
| Quiet for as long as **Hang up when it's quiet** says, 2 minutes at first | Hangs up, as in any Live call. Hermes working doesn't count as quiet |
| Headset off, out of range or on another device | Hangs up |
| Phone call | Hangs up as soon as it rings |
| Call can't start or fails | The problem sound. The reason is in Apollo |

Hanging up ends only the voice call. If Hermes is still working, it goes on, and the result is in the chat.

### Sounds

| Sound | When |
| --- | --- |
| Press | Apollo got the press. It isn't listening yet |
| Listening | The call has started and the headset's microphone is on |
| Ended | You hung up, or it was quiet for too long |
| Problem | The call couldn't start, or ended without you wanting it: the phone is locked and that isn't allowed, setup is missing, no connection, the ChatGPT allowance is used up or OpenAI ended the call |

A phone call and a disconnected headset make no sound.

### Which chat

Each call gets a new chat. It never uses the chat that happens to be open in Apollo.

### Locked phone

- **Use while locked** is off at first. The press then plays the problem sound.
- When it is on, anyone who holds the headset can ask Hermes and hear the answers. The setting has to say so.
- Approvals, screen questions and phone control still need the phone unlocked. The voice doesn't know yet that the phone is locked, so it can still point at buttons.

### Settings

In **Settings → Assistant → Live**:

| Setting | At first |
| --- | --- |
| Headset button | Off |
| Use while locked | Off, and only shown when the button is on |

- Turning it on asks for Android's "Nearby devices" permission (`BLUETOOTH_CONNECT`).
- Live's own introduction and the microphone question come with the first call on the phone, so the setting says to make one first.
- Being the default assistant isn't enough for the button. Android asks which app to open at the first press, or uses an app chosen before, often Google's.
- The button has to call the phone's own assistant, not a certain one such as ChatGPT, Google Assistant or Alexa. On AirPods, the stem has to be Siri, not noise control.

Until it is on, Apollo doesn't offer itself to Android for the button.

## How it works

### Start

The same for every headset:

1. The headset sends `AT+BVRA=1`. Android opens Apollo with `ACTION_VOICE_COMMAND`.
2. Apollo plays the sound of the press and starts connecting the call. Nothing from a microphone is sent yet.
3. After 0.4 seconds it calls `startVoiceRecognition()`, which answers the headset, and right after that `stopVoiceRecognition()`.
4. One second after the press, it calls `startVoiceRecognition()` again. This opens the microphone audio and [tells the headset](#why-it-starts-twice) that an assistant is on.
5. Once this audio and the call are both connected, the listening sound plays and the call listens.

- On the emulator, the call listened 1.1 seconds after the press. It was 1.9 seconds when Apollo did one thing after the other.
- Step 3 waits because the answer opens the microphone audio, and that cuts off a sound that plays like music.
- Android tells apps about the audio half a second late, or later while Apollo starts. So Apollo asks every 0.05 seconds with `isAudioConnected()` whether the audio is on. Trusting the late messages once ended a call right after its start, because the end of step 3's audio looked like the end of the call.
- If the audio doesn't connect within 5 seconds of the press, there is no call and the problem sound plays.
- Step 4 waits for the audio of step 3 to close and tries again every 0.05 seconds if Android refuses.
- Apollo can pass any connected headset in step 3, because Android uses the one that asked. `ACTION_AUDIO_STATE_CHANGED` names it for step 4.
- The audio of step 3 can connect and disconnect for a moment. That neither starts nor ends the call.
- A second press before step 4 arrives as another `ACTION_VOICE_COMMAND`. Apollo answers it as in step 3 and drops step 4, so there is no call.
- A press that starts no call, for example on a locked phone, is still answered as in step 3. Otherwise the headset waits 5 seconds and the next press is lost.

### Only from Android's Bluetooth

The activity requires the permission `BLUETOOTH_PRIVILEGED`. Android's Bluetooth service has it, and an app from the store can't get it. On the emulator, Android opened Apollo for the headset and refused another app.

An app that sends `ACTION_VOICE_COMMAND` itself is refused as well while Apollo has the button. LibrePods does that for AirPods.

### Locked phone

This needs nothing special. With a PIN set and the screen off, the press opened the app, the microphone service started, Android didn't mute the microphone and the screen stayed off. The activity only needs `showWhenLocked`. Android also [exempts](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start) the default assistant from its limits on the microphone in the background.

### End

1. You press again. The headset sends `AT+BVRA=0` or `AT+BVRA=1`, and Android closes the audio for either.
2. `ACTION_AUDIO_STATE_CHANGED` ends the call if the audio of step 4 was connected and is now off. Nothing else about the headset matters.

- When Apollo ends the call itself, after silence or a problem, it plays the sound and calls `stopVoiceRecognition()`. The audio closes and step 2 follows.
- A ringing phone ends the call through Android's audio mode. The headset's audio is no sign of it, because Android opens it again for the ringtone at once.
- A short dropout of the audio also hangs up.
- The sounds at the end play like music, because the headset's call audio is closed by then.

### Why it starts twice

`+BVRA: 1` is the standard Bluetooth message for "an assistant is on". When the headset asks for the session, Android only answers `OK`. It sends `+BVRA: 1` when the app starts the session, which is what step 4 does.

The firmware of Ear (note) 1.0.2.85 and Ear (3) 1.0.1.69 remembers whether an assistant is on. A press only does something during open audio if it is:

| What happens | What the earbuds remember |
| --- | --- |
| Long press | On, and a timer of one second starts |
| Audio opens | The timer stops, so it stays on |
| The timer runs out first | Off |
| `+BVRA: 1` | On, whether audio is open or not |
| Audio closes, or `+BVRA: 0` | Off |

While it is on, a second press sends `AT+BVRA=1` from Ear (note) and `AT+BVRA=0` from Ear (3). Both hang up. While it is off and audio is open, the earbuds take the audio for a phone call and ignore the press.

- **Audio opens within a second of the press:** opening it once is enough, and `+BVRA: 1` isn't needed.
- **Audio opens later:** they need a `+BVRA: 1` after that second. Android has no way to send it with the audio left open, so Apollo has to close and open it.
- An earlier version of this document missed that opening the audio stops the timer, and said that they always need `+BVRA: 1`.
- This comes from reading the firmware, not from trying the earbuds.
- `stopVoiceRecognition()` alone isn't enough in step 3. Before Android 16 QPR2 it doesn't clear the headset's request, and Android then answers step 4 with `OK` too.
- Whether other headsets, such as the WH-1000XM6, send the second press without `+BVRA: 1` isn't known.

### Where it is in the code

| Part | What it does |
| --- | --- |
| `android/.../headset/HeadsetSession.kt` | The steps above, without any Android in it |
| `BluetoothHeadsetLink.kt`, `HeadsetButtonActivity.kt` | Android's Bluetooth and the press |
| `HeadsetHost.kt` | Connects both with the Flutter side, and starts Apollo if it isn't running |
| `live/VoiceCallAudio.kt` | A headset call never calls `setCommunicationDevice()`, because Android would treat that as a phone call and end the session |
| `lib/live/domain/headset_button.dart`, `assistant_live.dart` | Starting without a sheet, on a locked phone too, and hanging up |

### Apollo in the background

Apollo closes its connection to Hermes after 30 seconds in the background. A press used to trust the closed connection, so the call ended at once. It now connects again first. This only showed when testing with Apollo closed for a while.

## Other headsets

Nothing in the design depends on a brand. `AT+BVRA` is part of the Bluetooth hands-free standard, and a headset that follows it can both start a session and stop one. What decides is what its button is set to:

| The button calls | Works | Examples |
| --- | --- | --- |
| The phone's own assistant | Expected | Sony's touch panel without Google Assistant or Alexa, the Bose QuietComfort Ultra's shortcut, Nothing |
| Google Assistant or Alexa built into the headset | No. That goes to Google's or Amazon's app | Sony and older Bose headphones set to one of them, probably Pixel Buds |
| The maker's own assistant | Only once its app no longer has the button | Galaxy Buds on a Samsung phone, where Bixby has it |
| Something else, such as noise control | Not until it is changed | AirPods, most earbuds |

These come from the makers' guides and users' reports, not from tests.

### Sony WH-1000XM6 on a real phone

Tried on 2026-12-27 with an OPPO phone on Android 17 and Apollo 0.1.73:

- At first Android got nothing from the headphones. After connecting them again, it worked every time.
- Holding the touch panel sent `AT+BVRA=1`, and holding it again sent `AT+BVRA=0`, which hung up. That worked after 24 and after 43 seconds.
- Apollo recorded from the headset's microphone.
- It took 3.3 and 5 seconds from the press until Apollo listened. The headset needed up to 1.2 seconds each time its microphone opened. The faster start hasn't been tried there yet.

### Sony WH-1000XM

- **Starting.** Hold a finger on the touch panel for about 1 second on the [XM5](https://helpguide.sony.net/mdr/wh1000xm5/v1/en/contents/TP1000534708.html) or 2 on the [XM4](https://helpguide.sony.net/mdr/wh1000xm4/v1/en/contents/TP0002752761.html). On the [XM6](https://helpguide.sony.net/mdr/2984/v1/en/contents/TP1001856871.html), hold it too.
- **Setup.** In Sony's app, neither the CUSTOM button nor the touch panel may be set to Google Assistant or Alexa. Sony then turns this function off.
- **Release.** The XM6's [guide](https://helpguide.sony.net/mdr/2984/v1/en/contents/TP1001867598.html) says to release the finger to finish voice input. If that sends a stop, a long hold ends the call on release. A stop within the first second does nothing: on the emulator, one after 0.3 seconds was ignored and the call started.
- **Second press.** Sony doesn't say what it does.
- **LE Audio.** The XM6 has no assistant while connected that way, so it has to use classic Bluetooth.

### When the second press does nothing

Some headsets may ignore the button during a session, although Android told them about it. The call still ends after the chosen quiet time, unless that is **Never**, when the headset is turned off or disconnected, and from the phone. Apollo doesn't keep a list of headsets.

## Tested

On an Android 16 emulator on 2026-12-27, with the whole app, a scripted voice in place of OpenAI's and a virtual headset made with [Bumble](https://github.com/google/bumble). Android's own Bluetooth service handled the button.

| Case | Result |
| --- | --- |
| Press | `+BVRA: 1` came 1 second after the press. The call listened about a second later, and the app in front stayed there |
| Second press, both as `AT+BVRA=0` and `AT+BVRA=1` | The audio closed at once and the call was over |
| Second press after 0.6 seconds | No call started |
| Second press within 0.4 seconds | Either no call, or Android ignored it and the call went on. The headset's microphone was never left on without a call |
| Second press just as the audio opened | The call was over |
| A stop after 0.3 seconds, as a released button might send | Ignored. The call started |
| Apollo in the background for 45 seconds, or not running | The call started |
| Locked with a PIN and the screen off | With **Use while locked**, the call worked, Android didn't mute the microphone and the screen stayed off. Without it, no call started |
| Quiet for the chosen 1 and 2 minutes | Hung up after each |
| Phone rings, also right after the press, or the headset is switched off | Hung up |
| Hang up at the bubble | The headset's audio closed too |
| Hang up on the phone 0.3 to 0.95 seconds after the press | No call, and the next press worked |
| No internet | The problem sound after 1.5 seconds. The first press after it was back worked |
| The assistant's sheet open | It closed and the call started |
| A Live call from the phone is already on | It stayed as it was |
| The sounds of the press and at the end | They arrived at the headset, the first one 0.06 seconds after the press |
| Another app sending `ACTION_VOICE_COMMAND` | Refused |
| Several apps for the button | Android asked which one, and **Always** kept the choice |
| "Nearby devices" refused | The setting stayed off and said what to allow |

The emulator has no Bluetooth microphone for apps, so the recordings came from the phone's own. That the sound goes through the headset is only known from the [WH-1000XM6](#sony-wh-1000xm6-on-a-real-phone).

## Open questions

All of these need a physical phone and headset:

- Does the second press hang up on Ear (note) and AirPods?
- Does the AirPods stem's Siri setting survive on Android?
- Does the short audio of step 3 make a sound in the headset?
- How long does it take until Apollo listens, now that it connects during step 3?
- Does the Ear (note)'s Super Mic work during a session? The Nothing app only describes it for calls.
- Cars send the same command. Try one before promising it.

## Not built yet

- Keeping the first audio open when it opens within a second of the press, which is all that the Nothing earbuds need. The sound for the press delays the answer by 0.4 seconds, and that counts against the second. It needs a try with real headsets, because the WH-1000XM6 took up to 1.2 seconds to open.
- Continuing the last headset chat. The plan: if that call ended less than 10 minutes ago, or if Hermes is still working there, with a setting for the time.
- Telling the voice that the phone is locked, so that it says to unlock it instead of pointing at buttons.
- Checking in the settings which app gets the button.
- The virtual headset as a command of `apollo-dev`. The tests above used a script outside this repository, so nobody can repeat them from here yet. It would add Bumble to the test tools.

## Next

With Ear (note) and AirPods once they are at hand, and the WH-1000XM6 again:

- Whether the sound comes from the headset's microphone and goes to the headset.
- Press, release, second press after 0.5, 2 and 10 seconds.
- Unlocked, and locked with the screen off.
- Taking the headset off, a phone call, and music playing before.
- Connected to two devices.

If a second press does nothing on a headset, silence and disconnecting are left there. Decide then whether that is enough.
