# Apollo as the Android assistant

The [README](../README.md#use-apollo-as-the-android-assistant) explains how to set it up.

Hold the power button over any app, also over Apollo itself. A small Apollo sheet opens in a new chat with the keyboard up. If the assistant's bubble is still on the screen, the sheet opens with what it showed last instead. Type and read the answer in place, or tap **Live** and talk. Live needs no sheet: the app underneath stays in view, and Apollo's bubble floats over it.

![The sheet with its Live button at the top, the bubble in a Live call, and an approval beside it](mockups/renders/assistant-live.png)

## Live

In Live you talk with an OpenAI voice in real time. It handles small talk itself and passes everything else to your own Hermes. When Hermes finishes, the voice tells you by itself. You never have to ask whether it's done.

### What Live needs

- Android 17 or later, with Apollo as the default assistant.
- Hermes 1.0.1 or later with Apollo's plugin.
- Hermes signed in to ChatGPT. On your Hermes computer, run `hermes auth add openai-codex` and sign in. **Settings → Assistant → Live** shows whether that worked.
- The microphone. Android asks at the first call.
- "Display over other apps", because the bubble is how you see that Apollo listens. The assistant role normally brings it. If it's off, Apollo says so and opens Android's setting.

### Start talking

- **Live** is at the top of the sheet. In a new chat, the call gets a chat of its own. In an open chat, it goes on there, and the voice knows the latest messages.
- **Open in Live** in **Settings → Assistant → Live** starts a call in a new chat as soon as you hold the power button, also while you're in Apollo itself. It's off at first.
- The first time, Apollo explains where your voice goes and asks for your OK.
- The sheet closes once the voice listens, and the bubble goes back to where it was. To type or read during the call, [turn on the chat](#chat-during-a-call). Holding the power button opens the sheet too, but ends the call.
- Speak any language. The voice starts in your device's language and then follows yours.
- **Voice** in the same settings has ten voices. Your choice counts from the next call.
- The voice calls itself Apollo, or whatever you enter in **Settings → Agent name**. That counts from the next call too.
- To change how it talks, such as its tone or pace, set `voice.instructions` [in Hermes](../README.md#live-and-your-chatgpt-sign-in). They don't change what it hands to Hermes or what it asks you before.

### Headset button

The assistant button of a Bluetooth headset can start a call, with your phone in your pocket. Press it again to hang up. A sound says that Apollo listens. If connecting takes longer, a shorter one before it says that Apollo got the press. It works with the Sony WH-1000XM6. Other headsets haven't been tried yet.

1. Make one Live call from the assistant first, for Apollo's introduction and the microphone.
2. Turn on **Headset button** in **Settings → Assistant → Live** and allow "Nearby devices".
3. In the headset's own app, let the button call the default assistant, not Google Assistant, Alexa or ChatGPT.
4. Press the button. If Android asks what to open, choose Apollo and **Always**.

- If nothing happens after setting it up, disconnect the headset and connect it again.
- Wait for the sound that says Apollo listens, one to four seconds after the press. Two other sounds say that the call has ended or that there was a problem. Open the assistant to see what the problem was.
- Every call starts a new chat.
- The call also ends when it's quiet for [as long as you chose](#hang-up), two minutes at first, when the headset disconnects and when somebody calls you. Hermes finishes what it's doing.
- **Use while locked** also lets the button work while your phone or tablet is locked. Anyone with your headset can then ask Hermes and hear the answers. Approvals, your screen and mobile control still need it unlocked.
- Android keeps the choice of app. If Google opens instead, clear its choice under **Open by default** in Android's settings for that app.

### The bubble

[Pip](#pip) shows what is going on in the call:

| Look | Meaning |
| --- | --- |
| Glows. The glow is blue while you talk and pink while the voice does | Apollo listens, also while the voice talks or a result waits |
| Holds a hand to its ear | You talk |
| Moves its hands, and its mouth with the syllables | The voice talks |
| Taps its chin and looks up | Hermes is working. You can keep talking. One hand stays at its chin when somebody talks meanwhile |
| Covers its ears, with a small badge at its hand | You're muted. Everything else goes on, and results are still told. Pip still moves its mouth and hands when the voice talks, and taps its chin while Hermes works |
| Gray, covers its ears | Something else has the sound, so the call is on hold |

A result that waits until you pause has no look of its own.

If Pip isn't on the screen when a call starts, for example with the headset button, it pops up at the edge. If nothing was said and you don't keep the bubble on the screen, it pops away after the call. Otherwise it stays and only stops glowing.

| Touch | What it does |
| --- | --- |
| Tap | Brings up three buttons beside it. The speech bubble opens the chat, the microphone mutes you and the red phone hangs up. A filled button is on, and another tap turns it off. Tap the bubble again or anywhere else to put them away. While the chat is on, a tap opens the chat instead |
| Drag | Moves it. Dropped on the X, it hangs up and the bubble goes away |

With TalkBack, the bubble has these buttons as actions with a name. **Hang up and remove bubble** does what the X does.

Swiping Apollo out of the recent apps doesn't end the call. The bubble stays until you hang up. Afterwards the assistant's own bubble can still be there until you drop it on the X, or until you next open the assistant and close it without asking anything. Without the light, nothing is listening.

### Chat during a call

![The chat during a call: what both said, a typed message while muted and its answer](mockups/renders/assistant-live-chat.png)

Tap the bubble and then the speech bubble. The sheet opens with the chat of the call, and the call goes on. Every call starts with the chat off.

- **Type or speak**, in any order. What you type goes to Hermes, also when the voice could have answered it. The voice knows what you typed and reads you the answer. Of a long answer it tells the key points.
- **You can read along.** What you and the voice say appears as it is said. Answers from Hermes aren't written a second time when the voice reads them.
- **The row above** has the bubble and the buttons of the call instead of your chats. The bubble stays on its side of the screen.
- **To see the app underneath**, tap the bubble or beside the sheet. The next tap on the bubble opens the chat again.
- **To turn the chat off**, tap the filled speech bubble. A tap on the bubble then brings up the buttons again.
- The button with two arrows opens the same chat in Apollo itself. The call goes on, and what both of you say appears there too.

### While Hermes works

- **Who answers.** The voice answers small talk, sums, translations and facts that never change. Hermes gets everything current, personal or on your screen, and everything that does something.
- **Keep talking.** Ask how it's going, or ask for more. A new request joins the work in progress.
- **The voice asks first** before it passes on something that sends, books, buys or deletes. Like all instructions to a model, that isn't a guarantee.
- **To stop**, tell the voice to stop everything. It says "Hermes, stop." and all work ends. The call goes on.
- **Questions from Hermes** are read to you. Just answer.
- **Hermes can use the same tools** as for a question you type in the assistant: it can [look at the screen](#screen) and [control the device](#mobile-control), if you allow that.

### Results

- The voice tells one result at a time and waits until nobody is talking. Of a long result it tells the key points in its own words. Ask for the rest, or read it in the chat.
- It also tells you what you can already see, for example when the chat is open in Apollo.
- If you interrupt it, Apollo checks whether you heard all of it. If not, the voice finishes it once.
- What you didn't hear stays unread in the chat. That check is careful, so now and then a result you did hear stays unread too.
- The chat shows the call as it was said. Your requests and Hermes's results look as usual. What the voice answered itself is there in quieter colours, up to the end of the call.
- A call in which Hermes got nothing is saved too: below the chat it was started in, or as a new chat named after your first words. Hermes learns what was said with your next message in that chat.
- In your list of chats, the line below the name is the newest answer, from Hermes or the voice.
- If you hang up while Hermes works, it goes on. The result is in the chat, marked as new.

### Approvals

When Hermes needs your approval, a card with the exact command and its buttons appears beside the bubble. The voice only tells you to look at it. **Only a tap approves.** A spoken yes doesn't count.

### Ask about your screen

Ask about what's in front of you, such as "What does this mean?" or "Look at my screen". The voice can't see it, so it passes the question to Hermes. Hermes takes [one picture of the screen](#screen), and the voice tells you the answer, usually after several seconds.

- **Hermes can see my screen** in Settings has to be on.
- Hermes can't look while Apollo itself is in front, or at apps that block screenshots.
- Each question gets a new picture if it needs one. Nothing is sent while you don't ask.

### Control the device during a call

If [mobile control](#mobile-control) is on, Hermes can use other apps during a call, with the same bar and the same rules. Touching the screen pauses it, and **Stop** ends it while the call goes on. Dropping the bubble on the X hangs up and also ends Hermes's access to the device for what you said in the call. What you typed in a chat goes on. After hanging up any other way, Hermes finishes what it's doing.

### Phone calls, other sound and headphones

- **During a phone call**, Live neither hears nor speaks. It goes on by itself afterwards. You can't start Live during a phone call.
- **When another app plays sound**, such as a video, Live pauses and the bubble turns gray. It goes on by itself a few seconds after the sound stops, and tells what it missed. Chrome keeps its sound open for about 10 seconds after a video, so there it takes that much longer. To go on earlier, tap the bubble and then the filled microphone, which takes the sound back. Most apps then pause. If one goes on or starts something new, Live can pause again, and another tap takes the sound back again.
- **Headphones** are used before the speaker: first Bluetooth, then hearing aids, USB and wired ones. You can connect or remove them during a call.

### Hang up

- **To keep the bubble**, tap it and then the red phone. It stays where it is, and a tap opens the assistant.
- **To remove the bubble too**, drag it onto the X. The power button brings it back.
- You can also hold the power button, or tap the red **Hang Up** button in the notification "Live is on". It also shows on the lock screen and works there without unlocking. If you don't see the button, tap the arrow in the notification first.
- A call from the [headset button](#headset-button) ends with a second press.
- Locking the device doesn't end a call. The voice still listens and tells you results.
- **Hang up when it's quiet** in **Settings → Assistant → Live** ends a call after two minutes in which nobody talks or types, also while you're muted. Choose another time there, from one minute to 30, or **Never**. A short message says so. Calls from the headset button play a sound instead. Touching the assistant counts as activity. Hermes working, a waiting result, a phone call and a pause for other sound don't count as quiet.

### What it costs

- Live needs no API key and has no price per minute. It counts toward your ChatGPT plan. On Pro, voice [shares its allowance with Codex](https://help.openai.com/en/articles/20001274-chatgpt-voice).
- In our tests, about three hours of calls used about 1% of a week's allowance on the $200 plan. Smaller plans have less, and OpenAI can change this.
- Work that Hermes does uses the model you chose for Hermes, as always.
- **When the allowance is used up**, no call starts and a running one can end. Apollo says when it's back, if OpenAI tells it. Typing still works, unless your Hermes model uses the same allowance.

### Privacy

| What | Where it goes |
| --- | --- |
| The sound of the call, in both directions | Directly between the device and OpenAI. It doesn't pass through the relay or Hermes |
| The voice's instructions, your choice of voice, the agent's name, the device's language and time zone | From your Hermes computer to OpenAI when a call starts |
| The latest messages of the chat in which you start a call: at most 100, and about 10,000 characters | The same way |
| What you type during a call | To Hermes and its model provider, and from the device to OpenAI, so that the voice knows it |
| Hermes's results and questions, and during longer work the step it is on, such as a search, a file name or a command | To the device, and from there to OpenAI, so that the voice can tell you |
| An interrupted result, your request for it and what was said since | Through the relay, encrypted, to your Hermes computer and from there to OpenAI, for the check whether you heard it |
| A picture of the screen, when a question needs it | To Hermes and its model provider, as [anywhere in the assistant](#screen). The voice gets only Hermes's answer |
| Your requests, with the latest of what was said in the call before them | To Hermes and its model provider |

- A call in a new chat sends no earlier messages. OpenAI never gets the names of your chats, or messages from chats other than the one you call in. If a message, a result or a step mentions something private, OpenAI gets that too.
- OpenAI sees the device's internet address, because the call goes there directly.
- The ChatGPT sign-in stays on your Hermes computer. The device never gets it.
- Apollo doesn't record the sound of calls. If Hermes got a request, the words of the call are kept in its chat, on your Hermes computer and your devices. How long OpenAI keeps something is up to OpenAI.
- While you're muted, Apollo sends silence. Android still shows its microphone indicator, because the call stays open.

### When something doesn't work

| Apollo says | What helps |
| --- | --- |
| Live needs its bubble | Tap **Allow** and turn on "Display over other apps" for Apollo |
| Live needs the microphone | Tap **Allow** |
| Android keeps the microphone off for Apollo | Tap **Open settings** and allow the microphone under **Permissions** |
| Finish your voice message first | Send or cancel the voice message you're recording in Apollo |
| Live can't start during a phone call | Try again after the phone call |
| Live couldn't use the microphone | Close whatever else is using the microphone and try again |
| Live needs a connection to Hermes | Check the device's internet and that your Hermes computer is on |
| Hermes isn't signed in to ChatGPT | Run `hermes auth add openai-codex` on your Hermes computer. This can also happen after you sign in to Codex somewhere else with the same account |
| Your ChatGPT voice is used up | Wait until the time shown, or keep typing |
| OpenAI didn't start Live | Read the reason below it, if OpenAI gave one, and try again later |
| Live couldn't start, or lost its connection to OpenAI | Check the device's internet and try again |
| This call got as long as OpenAI allows | Start a new one. OpenAI's limit is about two hours |

If the call ended while Hermes was working, its result is still in the chat.

### Known limits

- **The voice can't see your screen.** Hermes looks instead, which takes longer, and it can't follow a video or a game.
- **A quiet call ends after two minutes.** Choose a longer time or **Never** under **Hang up when it's quiet** to prevent that.
- **Android's Settings app hides the bubble**, and so do permission questions. The call goes on. Use the notification to hang up there.
- **A lost connection takes about 20 seconds to notice.** Until then the bubble looks as if it still listened. After a shorter gap, the same call goes on.
- **Unusual names** of people and places are sometimes misheard. Hermes is told that your words were heard, not typed, and to check names. For something important, type it.
- **OpenAI doesn't document this way of using a ChatGPT plan.** It can change or close it. Text would keep working.
- Live exists only on Android.

## Screen

The plugin gives Hermes a tool for looking at the screen. Hermes uses it when a question needs it, without asking. Asking from the assistant, typed or in Live, is the consent. The chat's activity lists each look, such as **Looked at Chrome**. Tap the activity line to see it, then the look to open the picture.

- Hermes can look only while it works on something you asked in the assistant on this device, with the sheet open or closed. So you can ask, open another app and let it look at that.
- Apollo tells Hermes when you start asking from the assistant, and again when you go on in the same chat from Apollo itself or another device. It adds nothing to the messages in between or to other chats. If Hermes tries to look anyway, it is told to carry on without the picture or ask you for a screenshot.
- You can switch chats meanwhile. If Hermes works on several of your questions, it can look for the latest.
- Access ends when Hermes finishes or you stop it. For what you said in a Live call, dropping the bubble on the X ends it too. A question sent from another device gives none, also when that chat is open in the sheet. Neither does a message Hermes sends on its own.
- Hermes can't look at a locked device, with the screen off, or while Apollo itself is in front.
- When Hermes looks from the bubble, nothing opens. The bubble isn't in the picture and the keyboard stays open. With mobile control turned on, the bubble stays on screen. Otherwise it disappears for a moment.
- **Hermes can see my screen** in Settings turns the tool off.
- Android 17 asks once whether Apollo may use screen data. Apollo can't skip that prompt.
- Each look is one still picture. There is no video stream.
- A picture that reaches Hermes is a normal [attachment](DESIGN.md#attachments). It stays in the chat history, syncs to paired devices and goes to the model provider.
- Hermes needs a model that can read images, or its separate image-description tool.
- Apps can block screenshots. Android then supplies a black picture, so Apollo tells Hermes that the app hides its screen.
- Text on the screen can contain instructions meant to trick Hermes. Treat it as untrusted. With no question before each look, this matters more.

## Mobile control

Hermes can also operate other apps while it works on something you asked in the assistant. It can open apps and links, tap, type, scroll, swipe and drag, zoom and rotate with two fingers, press Back or Home, and use actions an app offers, such as archiving a message. It is off until you turn it on.

To turn it on, make Apollo the default assistant first. Then

1. In **Settings → Assistant**, under **Mobile control**, turn on **Let Hermes control this device** and tap **Turn on**, or **Turn on both** if **Hermes can see my screen** is off.
2. Android's accessibility settings open. Choose **Apollo mobile control** and turn it on.
3. If Android says "Restricted setting", go back to Apollo and tap **Open App info**. Tap the menu at the top and choose **Allow restricted settings**. Then repeat step 2. Android does this to apps installed from a file.

It needs **Hermes can see my screen**. If you turn that off later, Hermes can't control the device either.

### While Hermes works

- The assistant's sheet closes and the bubble stays. A small bar slides in and shows each step. It slides out when control ends.
- Hermes shows on the screen what it does, in Apollo's accent colour. You see it a moment before each step:

  | You see | Hermes |
  |---|---|
  | An outline around a button, field or row | taps it or types into it. A name on the outline is an action that the app offers there, such as **Archive** |
  | A ring that closes in on a place | taps there |
  | A ring that fills | holds its finger down |
  | A dotted line with an arrow, then a trail | swipes or drags |
  | Two rings with dotted lines | zooms or rotates with two fingers |
  | A sign with arrows | scrolls that way |
  | A glow along the edge of the screen | has just looked at the screen |

  Opening an app or a link and keys such as Back show nothing but the step in the bar. None of this is in the pictures that Hermes gets, and you can touch right through it. With the device's animations off, it stands still.
- The device is busy meanwhile. Hermes uses the same screen as you, not a copy in the background.
- **Touching the screen** pauses Hermes. Tap **Resume** or **Stop** in the bar. Moving Apollo's bubble doesn't pause it.
- **Stop** ends control until you ask something new. Hermes can still look at the screen and finish its answer.
- **Dragging the bubble onto the X** hides it, and Hermes finishes what you typed, also on the device. Only what you said in a Live call ends there.
- **Opening Apollo**, locking the device or turning the screen off ends control and looking. Hermes can look again once you are back in another app, but it can't control anything until you ask something new. If Hermes had neither looked nor done anything for your question yet, it can still start afterwards.
- What was already done stays done. If something is cut short, Hermes is told that it may or may not have happened and to look before it tries again.
- As with [looking](#screen), a question sent from another device gives Hermes no control.

### Hermes decides by itself

Apollo doesn't ask before Hermes uses an app or takes a step. That includes sending messages, buying and deleting.

- Hermes is told to act on your device only when you ask for something to be done there, so say "on my phone" or "on my tablet" when you mean it. That is an instruction to the model, not a lock. Nothing else checks its steps.
- So turn this on only if you trust your model with what your unlocked device can do. Say clearly what you want, and stay close when it matters. You can touch the screen to pause Hermes or tap **Stop**, but a step can be done before you react.
- Hermes's own approvals are for commands. `/yolo` and `approvals.mode` make no difference here.
- A pause lapses after at most 110 seconds. The step that waited is then not done.

### What Apollo never does

Apollo refuses these. Hermes has to leave them to you.

- Operate Apollo itself.
- Operate Android's permission, installation and credential screens. Apollo knows them by their package name, so it could miss a phone maker's own version.
- Type into password fields. It recognizes them by what Android or the field's name says.
- Tap, type, swipe or pinch in Android's settings on a page that mentions Apollo.
- Type in the notification shade.
- Open links other than web, map, phone, text message and email links. A phone link opens the dialer and doesn't call.

### Privacy and trust

- Hermes gets a list of what is on the screen, with the names of buttons and the text in fields and messages. It gets a new one after each step. The list goes to your model provider, like a picture. It leaves out what is in password fields.
- The chat's activity keeps each step, such as **Opened Gmail**, with the app and the name of what was used. Text that Hermes typed is kept there too. The list is not.
- Text on the screen can try to trick Hermes into doing something you didn't ask for. Hermes is told not to follow it, which is no guarantee, and no question from Apollo would stop it. Be careful with tasks in apps that show messages from strangers.
- The accessibility service reads nothing while Hermes doesn't work on something you asked in the assistant.

### What works poorly

- **Games and apps that draw their own screen** often have no list. Hermes then has to tap by the picture, which is less exact and needs a model that can read images.
- **Apps that hide their screen** from screenshots give no picture, and Apollo never describes them to Hermes either. So Hermes can't work in them.
- **Fields that apps mark as sensitive** are missing from the list, so Hermes can't type there. Android reveals them only to accessibility services declared as tools for people with disabilities, and Apollo's isn't. A picture can still show them.
- **Long pages** are cut off in the list. Hermes has to scroll.
- **Moving content** can change before Hermes gets to tap it. Apollo then refuses the tap and sends a new list.

### Android's limits

- The device has to be unlocked with the screen on. Hermes can't unlock it.
- With Advanced Protection on, [Android 17 allows accessibility services only for verified accessibility tools](https://blog.google/security/android-advanced-protection-updates). Apollo isn't one, so mobile control doesn't work there.
- Advanced Protection also blocks installing and updating apps from outside an app store, which includes Apollo.

## Chats

- On a phone, the card reaches the sides and the bottom of the screen. On a wide screen, such as an unfolded foldable or a tablet, it floats with a small gap around it.
- Above the card is a row. Apollo's bubble starts a new chat, and the last button opens all chats and the Inbox. Tap either again, or the chat that is open, to close the sheet. A tap outside it, also on an empty spot of the row, does the same.
- Between them are the chats you started or opened in the assistant, like chat bubbles. They stay until you drop the assistant on the X, or [leave by themselves](#auto-dismiss-chats) if you want that.
- The row lines up at the right, and another chat goes right before the last button. Once it doesn't fit, drag it sideways to reach either end. The bubble and the last button scroll along, and one comes back into sight when you open its place. If an unread chat would be out of sight, the row starts at the newest one.
- A turning ring means Hermes is working in that chat, a dot means there is a new reply, and an outline marks the open chat.
- While the bubble is on the screen, the sheet opens where you left it. That can be a chat, a new chat, All chats or the Inbox. If that chat was deleted or is no longer in the row, a new one opens.
- If the bubble wasn't on the screen, the power button starts over with a new chat. The others stay beside it, unless you dropped the assistant on the X. They are still in All chats then.
- Text and attachments you haven't sent wait in their own chat, also in a new one, until Apollo restarts.
- If the connection takes longer than a second, the sheet says "Connecting…" in place of the chat's title. It tells you at once when Hermes or the relay can't be reached.
- To take a chat out of the row, drag it down onto the X. It stays in All chats and comes back when you open it there, or when it has something new and you tap the bubble. News in a chat outside the row shows as a dot on the last button.
- To close the sheet without leaving the bubble on the screen, drag Apollo's bubble or the last button onto the X. That does the same as [dropping the bubble](#bubble) there while the sheet is closed. With TalkBack, use the action **Dismiss the assistant** of either one.
- To add a picture of the app below, tap **+** and choose **Screenshot**. Apollo isn't in the picture. This also works with **Hermes can see my screen** turned off. Over Apollo itself the sheet doesn't offer it, because no other app is in sight.
- Images, GIFs and stickers from your keyboard are attached like files.
- If Hermes is still working, a new message follows Hermes's `/busy` mode, as in Apollo itself. With `steer` it joins the work, with `queue` it waits for its turn, and with `interrupt` Hermes turns to it at once. To end the work, tap **Stop**. If Hermes asked a question that takes text, the message answers it. Approvals and choices need a tap, and until then a message stays in the text field.
- The button with two arrows opens the same chat, or the list of chats, in Apollo itself.
- Closing the sheet doesn't stop Hermes. If the bubble is still there, it changes when the reply arrives.
- Over Apollo itself, the sheet opens above the page that is open there, which stays as it is. Leaving Apollo closes the sheet.
- On a locked device, Apollo asks you to unlock before showing chats or taking a question. A swipe-only lock screen counts as locked.
- Turning the screen off closes the sheet. A Live call goes on.

### Auto-dismiss chats

**Auto-dismiss chats** in **Settings → Assistant** takes chats out of the row that you no longer use. It is off at first. Choose from 5 minutes to a week.

- A chat leaves once you haven't opened it in the assistant and nobody has written in it for that long. A message from you on another device or a reply from Hermes starts the time over.
- Unread chats stay. The time starts over once you read them, also in Apollo itself or on another device. Opening a chat there that has nothing new doesn't change its time.
- It does the same as dragging the chat onto the X. The chat stays in All chats.
- The assistant's bubble stays on the screen, also when the last chat leaves. A tap then opens a new chat.
- Chats stay while Hermes works in them or waits for your answer, and during their Live call.
- The row doesn't change while the assistant is open. Chats whose time runs out meanwhile leave when you close it.

## Bubble

The assistant's bubble is [Pip](#pip). Chat bubbles keep their logo or emoji. In the sheet it is the first button of the row. A [Live call](#the-bubble) has looks and touches of its own.

When you close the assistant after asking something, in a new chat or an earlier one, the bubble waits at the edge of the screen. It also stays after you add a chat to the row by opening it from All chats. If you open the assistant with the power button and only look around, also in the chats of the row, the bubble goes away when you close it, even if it was there before. Hermes still finishes an earlier question.

- There Pip taps its chin while Hermes works on something you asked in the assistant. It waves when one of your chats or the Inbox has something new, or when Hermes still waits for your answer in your last chat. It keeps waving until you have read the news, or until the question is answered, here or on another device. Swiping away Android's notifications doesn't change it.
- Tap it to open what waits for you, also while Hermes works in another chat: your last chat if Hermes needs an answer there, otherwise the newest of those chats or the Inbox. When nothing waits, it opens what the assistant showed last. Before you first open the assistant, it opens the newest of all your chats.
- **Keep the bubble** in **Settings → Assistant** also keeps it there when you close the assistant without asking anything, with or without chat bubbles. On its own, that gives Hermes no access to the screen.
- It stays when you open Apollo itself, also with the button with two arrows, even if you didn't ask anything. There it moves away from the keyboard and from where you type and send, and goes back when that is free again. The chats that open out of a chat bubble hide it, except in a Live call.
- Drag it onto the X to remove it. Hermes still finishes what you typed in the assistant, and the bubble returns once you use the assistant again.
- Flick it to throw it. The harder the flick, the farther and faster it flies, and a faint one doesn't cross the screen. It then drifts to the edge, and you can catch it on the way. Chat bubbles fly the same way.
- At rest, Pip stops moving in Battery Saver, and on the edge of the screen also while the device is locked. It always stops when the screen is off or the device's animations are off.
- The assistant role brings "Display over other apps" for Apollo, which the bubble needs. It needs no notification.

### Pip

Pip is a little character with a face and two hands. At the edge of the screen it is turned to the middle and looks at you. In the open assistant it faces you.

![Pip at the edge of the screen, in a chat and in a Live call](mockups/renders/assistant-pip.gif)

![Pip in the open assistant, waiting, while Hermes works and with a new reply](mockups/renders/assistant-pip-open.gif)

| Look | Meaning |
| --- | --- |
| Breathes, blinks and makes a small move now and then | Nothing is going on |
| Taps its chin and looks up | Hermes works, in a chat or in a Live call |
| Turns pink, smiles, raises a hand and gives a small wave every few seconds | Something is new, or Hermes waits for your answer |
| Turns pink and waves with one hand, taps its chin with the other and looks up | The same, while Hermes still works in another chat. Once you have read or answered it, Pip only thinks again |

A [Live call](#the-bubble) has looks of its own.

- When you drag it, it leans back and its hands trail behind.
- Every 8 to 20 seconds at rest it makes one of ten calm moves, such as a wink, a tilt of its head or a look around. A big stretch comes half as often as the others.
- After three quiet minutes it gets sleepy. Its moves are then ten sleepy ones, such as a yawn or a short nap.
- After five sleepy minutes it falls asleep. It breathes slowly with its eyes shut, and z's rise from it.
- **Pip's sleep** in **Settings → Assistant** changes both times. Pip can also skip being sleepy, never fall asleep or never get sleepy.
- Touch, drag or flick it while it sleeps, and it wakes up with a start. When a reply arrives, Hermes works or a Live call begins, it wakes up and shows that right away.
- All of these start its time over, and so does turning the screen off. Typing in the open assistant doesn't. It makes none of these moves and doesn't sleep during a Live call.

![Pip's calm and sleepy moves at the edge of the screen](mockups/renders/assistant-pip-idle.gif)

![The same moves in the open assistant](mockups/renders/assistant-pip-idle-open.gif)

![Pip falling asleep, and waking up with a start](mockups/renders/assistant-pip-sleep.gif)

**Pip's hat** in **Settings → Assistant** gives Pip one of 69 hats, or none, which is the default. Hats for holidays and seasons are in the **Seasonal** group. Search finds hats by name or theme, such as “christmas”.

**Change hats** on the same page lets Pip put on a random hat every time you use the assistant, or every 10 minutes, 30 minutes, hour, 6 hours, day or week. It's off at first.

- It picks from all hats, and never the same one twice in a row. Tap a hat to leave it out. To pick only a few, tap **Clear** first. Hats that come with a later version join by themselves.
- At the edge of the screen, Pip tosses the old hat away and catches the new one, twirls around into it, or squashes the old one until the new one pops up. Which of the three you see is random.
- If Pip sleeps, it wakes up with a start first, and its time until it gets sleepy starts over.
- If Pip waves because something waits for you, it finishes the wave and takes its hand down first. Then it changes hats and waves again.
- While Pip thinks or is in a Live call, it keeps its hat and changes once that is over.
- If you open the assistant while Pip is on the screen, it keeps its hat on the way in and changes after the assistant has closed. Otherwise it arrives in the new hat.
- In Battery Saver and with animations turned off in Android, the hat changes at the same times, but without the move.
- Pip never changes hats in the open assistant or while you hold it. If you grab or throw Pip in the middle of a change, it finishes on the way. If it's out of sight or the device is locked when a change is due, it changes once the next time you see it.
- That needs no timer and never wakes the device.
- After the assistant closes, Apollo prepares the next hat. The first picture of a hat can take half a second, which would hold up the next opening.

**Holiday override** on the same page puts a matching hat on Pip on major US holidays, whether you chose its hat, it changes hats by itself or it has none. It's off at first.

| Holiday | Hat |
| --- | --- |
| New Year's Eve and New Year's Day | New Year's hat |
| Valentine's Day | Heart headband |
| Presidents' Day | Lincoln's hat |
| St. Patrick's Day | Leprechaun hat |
| Easter Sunday | Bunny ears |
| Memorial Day | Poppy crown |
| Juneteenth | Juneteenth cap |
| Independence Day | Uncle Sam hat |
| Labor Day | Hard hat |
| Halloween | Witch hat |
| Veterans Day | Garrison cap |
| Thanksgiving | Turkey hat |
| December 24 and 25 | Santa hat |

- A holiday lasts from midnight to midnight where the device is. Like other changes of hats, this one waits until you next see Pip and never happens in the open assistant.
- Pip also wears the hat of a holiday that you left out of the random ones. It picks no random hat that day.
- The day after, it has its usual hat on again, or a new random one if that is due.
- The days are in `HolidayHats.kt` in `app/android/app/src/main/kotlin/io/jeph/apollo/assistant/`.

**Birthday override** below it puts the birthday cake on Pip on your birthday. Tap it to set the month and day, or to remove them. Apollo doesn't ask for the year and keeps the date on the device.

- If your birthday is a holiday, the cake wins over the holiday's hat, whether **Holiday override** is on or not.
- Otherwise it works like a holiday: it lasts from midnight to midnight, wins over the hat you chose and the random ones, and applies even if you left the cake out of those.
- If you were born on February 29, Pip celebrates on February 28 in years without a leap day.

![Pip's 69 hats](mockups/renders/assistant-pip-hats.png)

![Hats that move with Pip's head: a nightcap, a top hat, a trapper hat, a space helmet and bunny ears](mockups/renders/assistant-pip-hats.gif)

- Pip wears the hat wherever you see it: at the edge of the screen, in the open assistant, in a Live call and on the lock screen.
- A hat sits firmly on Pip's head and turns and tilts with it. Tips, ears, tassels and soft brims sway a little while you drag or throw him, and settle right after.
- The propeller only turns while you move Pip, and comes to a stop.
- A tap on the hat counts as a tap on Pip.
- Pip draws as few frames with a hat as without one. Apollo keeps a picture of the hat and only draws it again when it turns or sways, so a hat uses a little more battery mostly while you move Pip.

To add a move, add an entry to `IdleMove` in `app/shared/src/commonMain/kotlin/io/jeph/apollo/assistant/orb/pip/`. A raised hand, a hand at the chin or the ear and covered ears already mean something, so no move may look like them.

To add a way to change hats, add an entry to `HatMove` in the same folder. `HatChangeTest` checks that no hat is cut off in it.

### Add a hat

1. Write its shape and colours in `app/android/app/src/main/res/raw/hat_<name>.agsl`. `hat` returns the distance to it from a point in the space of the head and the number of its material, and `dye` returns the colour. `hat_shapes.agsl` has shapes to build it from.
2. Add it to `PipHat` in `app/shared/src/commonMain/kotlin/io/jeph/apollo/assistant/orb/pip/hat/`, with how it sits, and its shader to `PipStudio.kt` in `app/android/app/src/main/kotlin/io/jeph/apollo/assistant/orb/pip/`. What sways is a `SoftPart`, and a hat with a soft brim or top `isLimp`. A hat whose pieces don't touch each other isn't `isOnePiece`, so Pip doesn't toss it.
3. Run `dart run tool/generate_pip_shaders.dart` in `app/`, and commit what it writes: the shaders for the Mac and Windows, and the hat in Dart's `PipHat`. See [Pip's shaders](../README.md#pips-shaders).
4. Give it a name, search words and a group in `app/lib/assistant/presentation/pip_hat_page.dart`.
5. Add its picture as `app/assets/bubbles/hats/<name>.webp`. The analyzer and `flutter test` fail while any of this is missing.
6. Try it on a device or an emulator. `STEPS` in the hat's file counts most for how long it takes to draw.
7. Check that the Mac draws it the same. See [Compare pictures of Pip](../README.md#compare-pictures-of-pip).

## Tested

Run from 2026-12-23 to 2026-12-26 on Android 17 emulators, with a real Hermes and scripted model replies. Screen capture also ran on Android 16. Live ran on Android 16, with a scripted voice in place of OpenAI's unless noted. Earlier builds of the assistant without Live also ran on a physical phone.

| Area | Result |
| --- | --- |
| Setup | Choosing Apollo and screen access worked from Settings |
| Live, talking | Calls started with the button, with the power button and in Apollo. Results, two in a row and one after a minute of silence were each told once. A spoken answer reached Hermes. A spoken yes approved nothing, and a tap did |
| Live, chat | Typed messages, also while muted and while Hermes worked, reached Hermes and were answered aloud once. The chat opened and closed over the call on both sides of the screen, and what was said appeared in it. In real calls, the voice knew typed and earlier messages and left the answers to Hermes |
| Live, screen | Asked about the screen during a call, Hermes looked and the voice told its answer. In real calls, the voice handed over every question about the screen without guessing or asking to be shown it |
| Live, interruptions | A phone call and another app's sound paused the call. It went on by itself after the phone call and once a video had stopped, but not in a gap of 1.5 seconds. With a tap it went on earlier, also when the other app had taken the sound only for a while or took it right back. The paused call stayed on the speaker instead of the earpiece. A tap didn't take it from a phone call. After a few seconds offline, the same call went on |
| Live, ending | The X, the power button and the notification ended calls. A quiet call ended after two minutes, but not while Hermes worked or other sound played |
| Live, headset button | On Android 16 with a simulated headset, a press started a call and another one ended it, also with the device locked and with Apollo not running. The [plan](HEADSET_BUTTON_PLAN.md#tested) lists every case. It also worked with a Sony WH-1000XM6 on Android 17 |
| Live, OpenAI's voice | Real calls ran from scripts and with the whole app. The voice told results by itself, and Apollo noticed when it hadn't |
| Screen | Hermes looked at Chrome in 0.2 seconds. Apollo was not in the picture. An app that blocks screenshots was reported as blocked |
| Screen, from the bubble | On Android 16 and 17, Hermes looked at the home screen and at Chrome with its keyboard open in about 0.1 seconds. No Apollo bubble was in the picture and typing went on. Nothing was shared with the device locked, the screen off or Apollo in front |
| Locked device | No chat, Live call or screen capture could start before unlocking. A call that was already going on told its result while the device was locked |
| Chats | Switching between chats, All chats and the Inbox, and removing the open chat, all worked over other apps with no chats, one and 50, also at the size of an unfolded phone, with large text and with animations off |
| Row of chats | With eight chats, the row scrolled sideways. Dragging a chat onto the X took it out, also the open one. The card did not move by a pixel while switching between long chats |
| Pictures | A screenshot from the **+** menu, and a sticker and a GIF from Google's keyboard, were attached and sent |
| Unsent messages | Text and a photo from the photo picker stayed in their chat after switching away and back, and after closing the sheet |
| Both bubbles | The chat bubble and the assistant's bubble stayed on opposite edges. A reply that arrived with the sheet closed showed on both, and a tap opened that chat |
| Throwing the bubble | On Android 16, faint, easy and hard flicks in every direction flew as far as their speed suggests, in a Live call and with four chat bubbles. Catching a bubble in flight, rotating the device meanwhile, the X and turned-off animations worked. Flicks from the edge no longer made the app below go back. For about a third of a second after a hard throw, other apps got no touches |
| Pip | On Android 16, a question in the sheet, dragging, both edges, the lock screen and a restart worked. In Live calls, talking, a result, muting, moving and hanging up did. All 20 moves at rest played at the edge and in the open assistant, and gave way to a drag, an answer and a new reply. At rest it drew about 700 frames a minute at the edge. It drew none in Battery Saver, with animations off or while muted and silent. In a silent call it drew 20 a second. It turned smoothly between the edge and the open assistant. It fell asleep after the chosen time at both edges and in the open assistant. Asleep at the edge it drew about 900 frames a minute. A flick, a short drag, a tap and closing the assistant woke it with a start, and a sent question without one. Typing didn't wake it. With **Never** it stayed awake |
| Pip thinking and waving | On Android 16 and 17, with up to three chats at work, Pip thought and waved at once as soon as a reply, a question or Inbox news waited, and only thought again once that was read or answered, in the assistant or in Apollo. Every tap opened what waited, a question first and then the newest. It worked at both edges, with a hat, in Battery Saver, with animations off, before and after a Live call, for a reply on a locked device and after Android had restarted Apollo |
| Pip's hats | On Android 16, all 30 hats showed at the edge and in the open assistant. Dragging, throwing, both edges, the lock screen, a Live call, a restart, taps right beside the hat and taking it off worked. On Android 14, all 30 drew, and the jester hat worked in a release build. 30 more hats came on 2026-12-27: all 60 drew on Android 14 and 16 and none of the new ones took longer to draw than the slowest of the old. On Android 16, search and one of the new hats worked in a release build. 9 holiday hats came on 2026-12-28: all 69 drew on Android 14, and on Android 16 none of the new ones took longer to draw than the slowest of the old. On a recent flagship phone, drawing Pip in the jester hat took the graphics chip about as long as in a cap, and some seven times as long in the moments when the hat swayed |
| Changing hats | On Android 16, every opening with the power button and every tap on the bubble brought another hat, with and without **Keep the bubble**. With 10 minutes, the hat changed at the edge of the screen, after the screen had been off and after a drag that was going on when the time was up. A restart kept the hat, and the lock screen didn't use up a change. The bubble drew no more frames at rest than before. On a recent flagship phone, the first picture of a new hat took 150 to 300 milliseconds unprepared and 2 to 5 prepared. The three ways to change hats came on 2026-12-29. On Android 16, all 69 hats went through each of them at the edge without being cut off, and on Android 14 all 69 drew while tossed and popped. A drag, a throw to the other edge, a tap and a drop on the X in the middle of a change worked, and a change that came due while Pip was held or the device was locked waited. A sleeping Pip woke up and then tossed, twirled or popped into another hat, also when a holiday began at midnight. Dragged right after it woke up, it changed hats once it had landed. It slept on when no other hat was due. Since 2026-12-30, Pip waits for the right moment. On Android 16, it kept its hat while it thought, in a Live call and through 14 openings in a row, and changed once afterwards, also in Battery Saver and with animations off. At both edges, it finished its wave, took its hand down, changed and waved again. A tap or a drag in between worked. It drew exactly as many frames as before at rest, asleep, thinking, waving and in a call |
| Holiday override | On Android 16 with the clock set to the days around New Year and Christmas, the New Year's hat came on at midnight at the edge of the screen, stayed for both days and gave way to the chosen hat. With a random hat at every opening, the Santa hat stayed on through all openings on December 24 and 25. At midnight in the open assistant, Pip kept it until the assistant closed |
| Birthday override | On Android 17 with **Holiday override** on and a birthday on December 31, Pip wore the chosen hat on December 30, the birthday cake on New Year's Eve, the New Year's hat on January 1 and the chosen hat again on January 2 |
| Mobile control, a whole task | On Android 17, Hermes looked, opened apps, tapped by number and by place, typed emoji, Chinese and German, sent a form, scrolled, went back and answered. The sheet closed at the first step, and neither the bubble nor the bar was in Hermes's pictures. Looking, tapping, typing, pausing and stopping also ran on Android 16 |
| Ending mobile control | Stop, the bubble on the X, a locked device, opening Apollo, stopping the answer, a lost connection and turning the service off each removed the bar. Nothing was done afterwards, and what Hermes was told was true |
| Pausing mobile control | A touch paused it, also before the first step, and Resume went on. Touching the bar, the bubble or the sheet didn't pause it |
| Mobile control in other apps | Lists that moved never led to a tap on the wrong row. Buttons of a playing song and a running stopwatch worked by number. Chrome's Incognito never gave a picture. If several apps could open a link, the choice stayed with the user |
| What Hermes shows on the screen | On Android 16, every tool drew its mark where it acted, in Chrome, Maps, Settings and on the home screen. The same marks also worked in Chrome on Android 14 and 17 and in Maps on Android 17. None of it was in Hermes's pictures. Marks went when the user touched the screen, turned the device or switched the screen off. They worked in landscape, with a dark theme, large text and animations off, and an outline followed a button that moved. The time that a step waits for the screen to settle didn't get longer |
| Zooming and rotating | On Android 16 and 17, Google Maps zoomed in and out and rotated both ways around the chosen place. On Android 14 and 17, a test page measured exactly the size and angle that Hermes had asked for |
| Mobile control under the sheet | A first tap by place worked. A dialog, a menu and a drop-down list that were open in Chrome when the assistant came up were in the first list |
| Mobile control in a release build | On Android 17, looking, tapping by number and by place, typing, pausing and stopping worked in a production build with shrunk code. It was changed only to accept the local test relay without TLS |
| The sheet over Apollo | On Android 17, the power button opened it over the new chat, a chat and Settings, with the keyboard up, on a phone on its side and at the size of an unfolded phone. The two arrows, All chats, Back, attaching a file, turning the device and unlocking it worked. Home closed it, also from Android's file picker. Calls that started there ended there, and their chat opened |
| Pip over Apollo | On Android 17, he stayed when Apollo opened, kept clear of the text field and the keyboard and went back afterwards. A tap opened the sheet there, and the X took him away. He drew as much over Apollo as over other apps |
| Animation | Openings, closings and switching chats ran at 60 frames per second. The first opening after Apollo has started dropped a few frames. |

## How Android behaves

- Android refuses an app's request to become the assistant. The user has to choose it in Settings.
- Android 17 only allows a picture while the assistant has something on screen. With the sheet closed, Apollo shows an invisible window for a moment. With mobile control turned on, it always takes the picture through the accessibility service instead. An open sheet still hides for a moment, because Android doesn't give out an app's screen behind that app's own dialog.
- Asking for the screenshot alone returned nothing on Android 16. Apollo asks for the app's structure with it and uses only the app's name.
- After ten refusals, Android 17 stops showing the screen access prompt.
- Android leaves an app out of what accessibility services see once another window covers it completely. It judges by the area that takes touches. While Hermes reads the list below the assistant's sheet, the sheet lets touches through on lines of one pixel, so that dialogs and menus are listed too. The first list took 0.4 seconds at most in the tests.
- Chrome checks only now and then what an accessibility service wants. When Apollo's service asked for nothing while it rested, clicks in pages opened before did nothing, although Chrome accepted them. The service now keeps its wishes and names no app instead.
- Android reports the clicks of an accessibility service as touches, a few milliseconds late. Apollo tells them from yours by their time and because they come from no finger.
- Android hides Apollo's bubble over its permission dialogs and in its Settings app. The bar with **Stop** stays.
- Android can disconnect the assistant after a reboot on devices without a default speech recognizer, as [Home Assistant found](https://github.com/home-assistant/android/issues/7869). If the power button stops working, choose Apollo again.
- The assistant role gives a wake word and the operation of other apps only to preinstalled assistants. [Android 18 Beta 1 contains disabled code](https://www.androidauthority.com/android-18-beta-1-ai-assistant-roles-apk-teardown-3746753/) that would open them to others. [Mobile control](#mobile-control) doesn't use the role for this. It uses an accessibility service, which the user has to turn on.

## Still to test

- Live on a physical phone: whether the voice hears itself over the speaker, headphones and Bluetooth, real voices, accents and background noise.
- The headset button with other real headsets than the Sony WH-1000XM6.
- Starting Live with the plugin's own ChatGPT sign-in. The tests used other ways to reach OpenAI.
- Battery and data use of long calls.
- What happens when the ChatGPT allowance runs out during a call.
- Holding the power button on Pixel, Samsung and OnePlus phones. The emulator tests sent the assistant key directly.
- Battery use of the animated bubble.
- Mobile control on a physical phone and on other makers' phones.
- Mobile control with a real model. The tests used scripted replies.
