# Apollo

Apollo is a chat app for people who use [Hermes](https://github.com/NousResearch/hermes-agent) as a personal assistant.

Apollo is available under the [MIT License](LICENSE). See [Licensing](#licensing) for third-party notices.

## Install the Hermes plugin

Your device and Hermes both connect to the same relay. If you don't have a relay URL yet, [set up the relay](#set-up-the-relay) first.

Apollo requires Hermes 1.0.1 or later. Run `hermes --version` to check your installation. Switch to the profile you use for your assistant before installing the plugin.

```bash
hermes plugins install jeph/apollo#plugin
```

1. When Hermes asks for `APOLLO_RELAY_URL`, enter the relay's WebSocket address, such as `wss://relay.example.com`. Leave out credentials, query strings and fragments.
2. Answer `y` to enable `apollo`, then `y` to let Hermes prepare its Python dependencies. If you skipped activation, run `hermes plugins enable apollo`.
3. Run `hermes gateway restart` if the gateway runs as a service. To run it in the foreground, use `hermes gateway run` and leave that terminal open.
4. Run `hermes apollo status`. Look for `Connection: connected`.

If the relay [requires a password](#optional-require-a-password), set `APOLLO_RELAY_PASSWORD` to the same value in the profile's `.env` file and restart the gateway. With a missing or wrong password, `hermes apollo status` shows `Last error: RelayPasswordRejectedError`.

Hermes skips the URL prompt if `APOLLO_RELAY_URL` is already set. To change it, edit the profile's `.env` file and restart the gateway.

To see the model's thinking while it works, turn on reasoning streaming for plugins and restart the gateway. Apollo shows thinking only for models that stream it.

```bash
hermes config set plugins.stream_reasoning_deltas true
```

If Apollo cannot verify the Hermes version or reports a missing API at startup, update to a tagged Hermes release and restart the gateway.

For a non-interactive install, set `APOLLO_RELAY_URL` in the profile's `.env` file first. If you trust the plugin and approve its dependencies, add `--enable --yes-deps` to the install command.

To install a specific version, use the `hermes plugins install` command in that [release's notes](https://github.com/jeph/apollo/releases). Use the app and relay from the same release.

### Live and your ChatGPT sign-in

[Live](#use-apollo-as-the-android-assistant), the voice on Android, uses the ChatGPT account that Hermes is signed in to. It needs no API key. Sign in on the Hermes machine with

```bash
hermes auth add openai-codex
```

That is why Hermes shows `Uses your sign-in for: openai-codex` when it installs the plugin. Hermes adds the sign-in to the plugin's requests itself, only to OpenAI's addresses. The plugin and the device never get it. Everything but Live works without it.

The plugin chooses the OpenAI models. To use others, set `plugins.entries.apollo.settings.live_model` for the voice or `live_check_model` in the same place for checking whether you heard an interrupted result, with `hermes config set`.

The voice also follows the [voice instructions](https://hermes-agent.nousresearch.com/docs/user-guide/features/voice#voice-instructions) you give Hermes, from the next call. Use them for how it talks, such as its tone, pace or language, and keep them short:

```bash
hermes config set voice.instructions "Be relaxed and a little dry. Always answer in English."
```

### Update Apollo

Update the app and the plugin together. After an update that changes how they talk to each other, they don't connect until both have it. The [release notes](https://github.com/jeph/apollo/releases) say when a release has more to do.

1. In the app, wait until your queued messages are sent. An update can clear the device's copy of your chats, including unsent messages. The chats come back from Hermes.
2. On the relay's server, put the new digest into `compose.yaml` if you pinned the relay. Then run `docker compose pull` and `docker compose up -d`.
3. On the Hermes machine, run `hermes plugins update apollo` and answer `y` to let Hermes prepare the Python dependencies. With any other answer, the old version stays.
4. If Hermes says that the plugin is pinned, run the install command from the release notes with `--force` instead.
5. Run `hermes gateway restart`, then `hermes apollo status`. Look for `Connection: connected`.
6. Install the new app on your phones and computers. They stay paired.

Hermes doesn't update this plugin by itself, not even with `/plugins update` or automatic plugin updates.

### Conversation emoji

Apollo gives each chat a stable color in the conversation list and Android bubbles. After the first successful text turn with a topic, the plugin asks Hermes’s configured model to choose one emoji using up to 500 characters of the message. This extra background request can incur model usage charges. Apollo skips slash commands, empty messages and common greetings.

The emoji syncs across devices and stays the same when you rename a chat. If the model is unavailable or returns an invalid emoji, the chat keeps its color without further requests. Existing conversations get their first attempt when you next send a qualifying message.

## Install the app

### Android

Apollo needs Android 17 or later. Download `apollo-v<version>.apk` from the [latest release](https://github.com/jeph/apollo/releases/latest) on your device. Open the file and tap **Install**. If Android prompts you, allow installs from the browser or file manager you used to open the APK. You can turn that permission off again afterward.

If your relay is on your own network, Android asks whether Apollo may use nearby devices when you pair. Tap **Allow**, or Apollo can't reach the relay. If you refused, open Android's **Settings → Apps → Apollo → Permissions → Nearby devices** and tap **Allow** there.

When a daily check finds a new version, Apollo shows a one-time message in the app, even if Android notifications are off. Tap **View** to see the release notes. Purple dots on **Settings** and **Updates** stay visible while an update is available.

To check for updates in Apollo, open **Settings → Updates → Check now**. You can check manually once a minute. The button shows how long to wait before checking again. If Apollo says that it's too old for your Hermes, **Check again** looks for an update too.

### iPhone

Apollo needs iOS 27 or later. There's no prebuilt iOS release. To install from source, use a Mac with Flutter and Xcode 27 or later. From the repository root, run

```bash
cd app
flutter pub get
open ios/Runner.xcworkspace
```

In Xcode, select the **Runner** project. Under **Signing & Capabilities**, choose the same team for **Runner**, **NotificationService** and **ShareExtension**. Set `APP_BUNDLE_IDENTIFIER` in `ios/Flutter/Prod.xcconfig` to an ID registered to your team. Enable Push Notifications for the app and allow Runner and NotificationService to use the shared Keychain group ending in `.previews`. Register the App Group `group.<app bundle ID>` for Runner and ShareExtension. Use separate groups for development and production.

Connect your iPhone, select the `prod` scheme and your device in Xcode, then choose **Product → Run**.

### Desktop

Apollo needs macOS 27 or later, which only runs on Macs with Apple silicon. Install it with [Homebrew](https://brew.sh/).

```bash
brew install --cask jeph/tap/apollo
```

You can also download Apollo from the [latest release](https://github.com/jeph/apollo/releases/latest).

- **macOS** — Open `apollo-v<version>-macos-arm64.dmg` and drag Apollo to Applications. The app is signed and notarized.
- **Windows x64** — Extract the entire `apollo-v<version>-windows-x64.zip` archive and open `Apollo\apollo.exe`. Keep the DLLs and `data` folder beside it. Windows may show a SmartScreen warning because the executable is unsigned.

Apollo checks GitHub daily while the desktop app is running. Open **Settings → Updates** or choose **Updates** on the pairing screen to check manually or change update settings.

- **macOS** — Apollo downloads signed updates in the background and installs them when you quit, including for Homebrew installs. Choose **Update now** to install sooner, or turn off **Install automatically** to review each update first.
- **Windows** — Choose **Download update** or turn on automatic downloads. Apollo verifies the ZIP before opening it. Quit Apollo and extract the complete folder to a new location before starting the new copy.

Run `hermes apollo pair` on the Hermes machine, then type or paste the full `apollo://pair` link in the desktop app and press Enter. Each computer needs its own one-time code. See the [desktop guide](docs/DESKTOP.md) for shortcuts and source builds.

### Pair your device

On the Hermes machine, run

```bash
hermes apollo pair
```

Open Apollo, tap **Pair with Hermes** and scan the QR code. You can also tap **Paste pairing code** and paste the full `apollo://pair` link. Keep the code private. It works once and expires after five minutes by default. Run the command again if it expires. If the relay requires a password, the code includes it, so you don't type it on the device. The password in an old code keeps working until you change it on the relay.

On Android, [Google ML Kit](https://developers.google.com/ml-kit/terms) reads the QR code on your device. It sends performance and usage metrics to Google. The scanner does not send camera images or scan results to Google. You can use **Paste pairing code** to skip the scanner.

With a keyboard attached to your phone or tablet, press Return to send and Shift+Return for a new line. The [keyboard shortcuts](docs/DESKTOP.md#keyboard-shortcuts) from the desktop app work too.

Run `hermes apollo devices` to see paired devices. To disconnect one, run `hermes apollo revoke <device-id>`. This leaves the chat history on that device.

### Name your agent

If your agent goes by another name, such as Jarvis, open **Settings → Agent name** and enter it. Apollo then uses it wherever it means the agent, such as **Ask Jarvis**, and the voice in Live introduces itself with it. The app itself is still called Apollo. Each phone or computer has its own setting, and leaving it empty brings back the default.

The name doesn't change how Hermes answers typed messages. Give Hermes its persona on the Hermes machine.

### Send to Apollo

On Android, share a link, photo, PDF or selected text and choose **Send to Apollo**. You can also choose **Ask Apollo** in supported text selection menus. An open bubble keeps its conversation. A collapsed bubble opens a new chat. Otherwise the draft opens in the app.

On iPhone, choose **Share → Apollo** (under **More** if needed). Tap **Save to Apollo**, then open Apollo to review the draft.

Tap **To** to search recent conversations or choose **New chat**. You can add a question, preview the item or remove it. Nothing goes to Hermes until you tap **Send**.

### Use Apollo as the Android assistant

![Asking Apollo over a web page, a Live call as a bubble over it, and an approval beside the bubble](docs/mockups/renders/assistant-live.png)

1. In Apollo, open **Settings → Assistant** and tap **Open settings**. Choose Apollo as the default digital assistant app. Android has no one-tap prompt for this.
2. Under **Hermes can see my screen**, tap **Allow** if Android asks for it.
3. To talk with Apollo, [sign Hermes in to ChatGPT](#live-and-your-chatgpt-sign-in). **Live** in the same settings shows whether it worked.

Hold the power button, or swipe up from a bottom corner, and ask Apollo. If the power button still opens the power menu, change it in Android under **Settings → System → Gestures**. The name varies by device.

**Live** is a real-time conversation. Tap **Live** at the top of the sheet. The sheet closes and only Apollo's bubble stays, so you can go on using your device.

- An OpenAI voice answers small talk itself and passes everything else to your Hermes. When Hermes finishes, the voice tells you by itself. You can keep talking meanwhile.
- Tap the bubble to type during the call, to mute, or to hang up. Drag it onto the X to hang up and remove it. Approvals appear beside it and need a tap.
- The assistant button of a Bluetooth headset can start and end a call too. [Turn it on](docs/ANDROID_ASSISTANT.md#headset-button) first. It works with the Sony WH-1000XM6. Other headsets haven't been tried yet.
- A call that goes on in an open chat gives OpenAI the latest messages of that chat, so that the voice knows what you talk about.
- Ask about what's on your screen, and Hermes takes one picture of it to answer.
- Your voice goes from the device straight to OpenAI and counts toward your ChatGPT plan. The guide explains [the cost](docs/ANDROID_ASSISTANT.md#what-it-costs), [what goes where](docs/ANDROID_ASSISTANT.md#privacy) and [what to do when something doesn't work](docs/ANDROID_ASSISTANT.md#when-something-doesnt-work).

You can also type.

- While the assistant's bubble is on the screen, the assistant opens where you left it: in the same chat, in a new chat or in the list of chats. Otherwise it starts with a new chat. Your earlier chats are in the list.
- The row above the assistant has the chats you started or opened there, until you drop the assistant on the X. Apollo's bubble in it starts a new chat, and the last button opens all chats and the Inbox. Tap either again to close the assistant. Drag the row sideways to see more chats and the buttons at its ends, or drag a chat down onto the X to take it out of the row. To have idle chats leave the row by themselves, choose a time under **Auto-dismiss chats** in **Settings → Assistant**. Drag the bubble or the last button onto the X to close the assistant without leaving its bubble on the screen.
- To add a picture of the app under Apollo, tap **+** and choose **Screenshot**.
- Hermes can look at the app under Apollo when a question needs it, only while it works on something you asked in the assistant. The chat's activity lists each look, and tapping it opens the picture. The picture goes to your model provider and stays in the chat. Turn off **Hermes can see my screen** in **Settings → Assistant** to prevent this.
- When you close the assistant after asking something, its bubble waits at the edge of the screen. It waves when one of your chats or the Inbox has something new, and a tap opens it. In Apollo itself it makes way for the text field. It goes away when you drag it onto the X. Turn on **Keep the bubble** in **Settings → Assistant** to keep it also when you close the assistant without asking anything.

Hermes can also operate other apps for you, such as opening an app, tapping and typing. This is off at first. Turn on **Let Hermes control this device** in **Settings → Assistant**, then turn on Apollo in Android's accessibility settings. Hermes then decides by itself what to do in any app, even to send messages, buy or delete things. Apollo doesn't ask first. Touching the screen pauses Hermes, and **Stop** ends control until you ask something new. What Hermes reads on the screen goes to your model provider. See [Mobile control](docs/ANDROID_ASSISTANT.md#mobile-control) for the setup, risks and limits.

### Follow up while Hermes is working

Send a message while Hermes is working to use its current `/busy` mode. If that interrupts Hermes, or you tap Stop, whatever it already wrote stays in the chat. Use `/queue` for a separate turn, or `/steer` for text guidance without stopping the current work. A message shows as **Sending** above the composer until Hermes accepts it. **Steering** lists pending messages in send order. Each moves into the chat when Hermes adds it to context.

### Report a problem

If Apollo keeps disconnecting or something else goes wrong, open **Settings → Copy logs** and paste the result into your report. The log holds recent warnings and errors with their times, but no messages, addresses or credentials. It stays on your device until you copy it.

## Set up the relay

This example runs the relay and Caddy on one Linux server with Docker Compose v2. Point a DNS record for `relay.example.com` at the server and allow inbound TCP connections on ports 80 and 443. Replace `relay.example.com` with your hostname throughout.

Caddy handles HTTPS and WebSocket upgrades. Only Caddy publishes ports. The relay listens on port 8080 inside the Docker network.

Save this as `compose.yaml` in an empty directory on the server.

```yaml
services:
  relay:
    image: ghcr.io/jeph/apollo-relay:latest
    restart: unless-stopped
    read_only: true
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    environment:
      RELAY_TRUSTED_PROXIES: caddy

  caddy:
    image: caddy:2-alpine
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - caddy_data:/data
      - caddy_config:/config

networks:
  default:
    enable_ipv6: true

volumes:
  caddy_data:
  caddy_config:
```

Save this as `Caddyfile` next to `compose.yaml`.

```caddyfile
{
	log default {
		exclude http.log.access http.log.error
	}
	servers {
		timeouts {
			read_header 5s
			idle 15s
		}
	}
}

relay.example.com {
	reverse_proxy relay:8080 {
		header_up X-Real-IP {remote_host}
	}
}
```

Keep `enable_ipv6`, which needs Docker Engine 27 or later. Without it, Docker makes all IPv6 clients look like one address, so they share a rate limit and one of them can lock out the rest. When adding it to an existing setup, run `docker compose down` before `docker compose up -d`. Otherwise Caddy may no longer find the relay.

This assumes clients connect directly to Caddy. Caddy overwrites `X-Real-IP` with the connecting address. The relay accepts exactly one client IP from a trusted proxy. Other connections use the socket address for rate limiting, even if they send that header.

If you already run a reverse proxy, deploy only the relay on the proxy's Docker network. Enable IPv6 on that network if clients can reach the proxy over IPv6. Keep port 8080 private. Set `RELAY_TRUSTED_PROXIES` to the proxy's service name or fixed IP and use the `header_up` line above. Forward all paths and WebSocket upgrades without a browser login. Exclude relay URLs from access and error logs because the paths and query strings contain routing identifiers.

Allow at least 60 seconds of WebSocket inactivity in both directions with the default relay settings. The relay pings quiet data connections after 30 seconds and can wait up to 45 seconds between probes after a pong. Traffic in both directions can replace probes. Control pings stay 30 seconds apart. For a shorter proxy timeout, set `RELAY_PING_INTERVAL_MS` comfortably below it. An explicit interval also caps the gap on quiet data connections. `RELAY_LIVENESS_TIMEOUT_MS` (default `90000`) must exceed the ping interval. Only incoming frames renew that deadline.

`RELAY_TRUSTED_PROXIES` accepts a comma-separated list of individual IPs and DNS names, such as `caddy,192.0.2.10`. Omit ports, schemes and CIDR ranges. Only use names whose DNS records and network aliases you control. On a shared network, anyone who can claim the proxy name or reuse its address could gain its trust. Use a private network for the proxy and relay if other workloads are untrusted.

The relay looks up names at startup and five seconds after each refresh. It treats names as absolute, so include the full domain for hosts outside Docker. Each name can resolve to one IPv4 and one IPv6 address. A failed, empty or ambiguous lookup removes that name's addresses. Lookups time out after two seconds and retry on the next refresh. Until the name resolves, clients behind that proxy can share a rate limit. Fixed IPs keep working.

Check the relay logs for `trusted proxy addresses updated` after startup. The connection summary counts missing or invalid proxy headers (`rejected_proxy_header`), rate limits (`rejected_rate`) and failed plugin authentication (`rejected_plugin_authentication`) separately.

From the directory with both files, run

```bash
docker compose config --quiet
docker compose up -d
docker compose ps
```

Once Caddy has a certificate, open `https://relay.example.com/health`. The response should include `"status":"ok"`. Use `wss://relay.example.com` for `APOLLO_RELAY_URL` in the [plugin setup](#install-the-hermes-plugin). The health check tests HTTP. Confirm that `hermes apollo status` shows `Connection: connected` to verify the WebSocket connection.

To pin the relay, replace `ghcr.io/jeph/apollo-relay:latest` with the full image name and digest from the release notes. To update, run `docker compose pull` and `docker compose up -d` after changing the pin. Keep the `caddy_data` volume so Caddy can reuse its certificates.

### Optional: require a password

Without a password, anyone who finds the relay can connect to it and use up its connection slots. Generate a long random password and save it in a private `.env` file next to `compose.yaml`.

```bash
(umask 077 && echo "RELAY_PASSWORD=$(openssl rand -hex 32)" >> .env)
```

Pass it to the relay in `compose.yaml`. With `:?`, Docker Compose refuses to start the relay if the password is missing.

```yaml
services:
  relay:
    environment:
      RELAY_PASSWORD: ${RELAY_PASSWORD:?}
```

Run `docker compose up -d`. Set `APOLLO_RELAY_PASSWORD` to the same value in the `.env` file of every Hermes profile that uses the relay and restart its gateway. Then run `hermes apollo pair` and pair each phone and computer again. Do the same when you change the password. Until then, those devices show "Can't reach the relay".

The relay answers any other client with HTTP 401 before it takes a WebSocket slot and counts it in the logs as `rejected_password`. `/health` stays open. If `RELAY_PASSWORD` is unset or blank, anyone can connect. The startup log shows `password_required`. Spaces around the password are ignored. If you use your own reverse proxy, keep the `Apollo-Relay-Password` header out of its logs.

The password doesn't stop someone from flooding the server with traffic. Use a firewall or your hosting provider's protection for that.

### Optional: speed up long-distance connections

Linux slows down sharply when a long connection loses packets, as links between continents often do. BBR copes much better. In a test through this setup with a 230 ms round trip and 1% loss, a download went from 4 to 29 Mbit/s. It speeds up what the server sends, such as history and attachments. Uploads from the device don't change.

Turn it on for the container that devices connect to. With the setup above, add `sysctls` to the `caddy` service in `compose.yaml`.

```yaml
services:
  caddy:
    sysctls:
      net.ipv4.tcp_congestion_control: bbr
```

Then recreate the container and check the setting.

```bash
docker compose up -d
docker compose exec caddy sysctl -n net.ipv4.tcp_congestion_control
```

The last command should print `bbr`. Other containers and the server keep their own setting. If Caddy fails to start with `failed to write sysctl`, the server's kernel doesn't offer BBR. Remove the lines and run `docker compose up -d` again. Docker doesn't allow this setting with `network_mode: host`. BBR has no effect on devices that connect through a tunnel or CDN in front of Caddy.

### Optional push notifications

Chat works with the configuration above. Push notifications require a build of the app [configured for your Firebase project](#mobile-builds). Enable the FCM HTTP v1 API and give a service account permission to send messages in that project.

Store the service account JSON outside the repository. In a private directory, generate a separate grant key once. Use a new filename so you don't overwrite an existing key.

```bash
umask 077
openssl rand -base64 32 > push-grant.key
```

Mount both files read-only in the `relay` container and make them readable by UID 10001. Add `GOOGLE_APPLICATION_CREDENTIALS` and `RELAY_PUSH_GRANT_KEY_FILE` under `relay.environment`. Set them to the paths **inside the container** of the JSON file and grant key respectively. Run `docker compose up -d` again.

Back up the grant key and keep it across restarts. When rotating it, put the new key on the first line and the old key on the second. Removing the old key makes devices that used it verify again. Remove a compromised key immediately.

## Development

Run the commands below from the repository root. The local stack needs Docker Compose v2 and [uv](https://docs.astral.sh/uv/). Install Rust for relay work and Flutter for app work.

App work on a Mac or Windows PC also needs Java, because Flutter builds the Kotlin that Apollo shares between platforms. Android Studio's Java is found by itself if it's installed in the usual place. Otherwise put JDK 21 on the `PATH`. `JAVA_HOME` alone isn't enough here, because Flutter doesn't pass it on. The first `flutter test` or desktop build downloads Gradle and the Kotlin compiler, about 800 MB, so it takes several minutes.

### Protocol generation

**Regenerate manually after changing a protocol or its generator.** Flutter, Cargo and Docker builds use the files committed to the repository. They skip generation, so a successful build can still use an outdated contract. If you’re building an unchanged checkout, skip this step.

Python owns both protocols. Start with the [app RPC models](plugin/src/apollo_plugin/rpc/wire_models.py) and [method and event bindings](plugin/src/apollo_plugin/rpc/contract.py), or the [relay control models](plugin/src/apollo_plugin/relay/wire_models.py).

Before building or testing, run these commands in order from the repository root. The first exports both schemas and the Rust types. The second reads the app schema and generates the Dart models, serializers and RPC bindings.

```bash
uv run --project plugin apollo-export-schema
(cd app && dart run tool/generate_wire_types.dart)
```

Commit any changes to `schema/wire_schema.json`, `schema/relay_schema.json`, `relay/src/mailbox/wire.rs` and `app/lib/rpc/data/wire_types.g.dart` with the source changes. Always regenerate these files instead of editing them by hand.

To check for stale files without rewriting them, run both commands with `--check`. If either check fails, rerun the commands above without `--check` and review the generated changes.

### Pip's shaders

Android draws Pip and his hats with the `.agsl` files in `app/android/app/src/main/res/raw`. The Mac and Windows apps need them in Flutter's shader language. The hats themselves are listed in `PipHat` in `app/shared`, and Flutter's list comes from there. After changing one of Android's files or that list, generate the rest again:

```bash
(cd app && dart run tool/generate_pip_shaders.dart)
```

This writes `app/shaders/pip`, the list of shaders in `app/pubspec.yaml`, `PipHat` in `app/lib/assistant/domain/pip_hat.dart`, and `PipUniforms.kt` in `app/shared`, which says where each value for a shader goes. Commit them with your change, and don't edit them by hand. `flutter test` and `./gradlew androidQuality` fail if they are out of date, and so does the command with `--check`.

`flutter test` compiles all of these shaders again after any change to an asset or `app/pubspec.yaml`. That takes about 50 seconds of processor time, spread over the cores.

Not everything in Android's shader language has a counterpart. If something can't be converted, the command names the file and the line.

### Local Docker stack

Pick a unique task ID in place of `my-task`. Each `apollo-<task-id>` Compose project gets its own network, Hermes volume and loopback ports. You can run several stacks at once.

| Container | What runs there |
| --- | --- |
| `relay` | The relay built from `relay/`, available to other containers at `ws://relay:8080` |
| `hermes` | `nousresearch/hermes-agent:stable` with `plugin/` mounted read-only at `/opt/apollo-plugin` and installed in editable mode |
| `fake-llm` | An OpenAI-compatible server at `http://fake-llm:8000/v1` that answers Hermes requests for `fake-gpt` without an API key |
| `fake-voice` | A stand-in for ChatGPT's realtime voice at `http://fake-voice:8000`. It takes real WebRTC calls and follows a script |

```bash
uv run --project dev apollo-dev stack up my-task
uv run --project dev apollo-dev stack info my-task
uv run --project dev apollo-dev stack health my-task
```

`up` prints the endpoints as JSON. `info` also shows container status. `health` checks `/health` on the relay, `fake-llm` and `fake-voice`. To load the addresses into your shell, use `--format env` with `up` or `info`.

```bash
eval "$(uv run --project dev apollo-dev stack info my-task --format env)"
```

| JSON field | Shell variable |
| --- | --- |
| `project` | `PROJECT` |
| `relay_port` | `RELAY_PORT` |
| `relay_http_url` | `RELAY_HTTP_URL` |
| `relay_ws_url` | `RELAY_WS_URL` |
| `fake_llm_port` | `FAKE_LLM_PORT` |
| `fake_llm_url` | `FAKE_LLM_URL` |
| `fake_voice_port` | `FAKE_VOICE_PORT` |
| `fake_voice_url` | `FAKE_VOICE_URL` |
| `android_adb_reverse` | `ANDROID_ADB_REVERSE` |

Read logs from all containers or name a service. `exec-hermes` runs commands as the `hermes` user.

```bash
uv run --project dev apollo-dev stack logs my-task
uv run --project dev apollo-dev stack logs my-task hermes --tail 100
uv run --project dev apollo-dev stack exec-hermes my-task hermes gateway status
uv run --project dev apollo-dev stack exec-hermes my-task hermes apollo status
```

### Script a reply

Queue a reply before you send a message. Use `requests` to see what Hermes sent to `/v1/chat/completions`. `reset` clears both the queue and the recorded requests.

```bash
uv run --project dev apollo-dev llm health my-task
uv run --project dev apollo-dev llm models my-task
uv run --project dev apollo-dev llm queue my-task --content "The meeting is at noon."
uv run --project dev apollo-dev stack exec-hermes my-task hermes chat -q "When is the meeting?"
uv run --project dev apollo-dev llm requests my-task
uv run --project dev apollo-dev llm reset my-task
```

You can also queue reasoning, tool calls, errors or a sequence of replies.

```bash
uv run --project dev apollo-dev llm queue my-task \
  --reasoning "Checking the calendar" --content "You're free until noon."
uv run --project dev apollo-dev llm queue my-task \
  --tool-call '{"id":"call_1","name":"get_weather","arguments":{"city":"Paris"}}'
uv run --project dev apollo-dev llm queue my-task \
  --status-code 503 --error-message "Upstream overloaded"
uv run --project dev apollo-dev llm queue my-task \
  --json '{"replies":[{"content":"First"},{"content":"Second","chunk_size":4}]}'
```

Use `--file replies.json` or `--file -` for stdin in place of `--json`. Invalid payloads exit with code `2` before the CLI sends a request. To use a standalone `fake-llm`, replace `my-task` in `llm` commands with `--url http://127.0.0.1:<port>`. The server supports streaming and non-streaming replies.

### Script a voice call

Live calls in the stack go to `fake-voice`, so they need no ChatGPT sign-in and use no allowance. Without a script, it waits until you speak, always understands "Please find me a table for two tonight, around eight.", hands that over, and says "I'm on it."

Queue one script per call, before the call starts. The simplest script sets only what the voice understands the first time you speak.

```bash
uv run --project dev apollo-dev voice health my-task
uv run --project dev apollo-dev voice queue my-task --hears "Is my parcel here?"
uv run --project dev apollo-dev voice queue my-task --refuse not_signed_in
uv run --project dev apollo-dev voice allowance my-task --used-percent 100
uv run --project dev apollo-dev voice reset my-task
```

At `100` percent, every call is refused as used up. Add `--resets-at` with a Unix time to choose when the allowance comes back. `reset` hangs up and forgets all scripts, calls, checks and the allowance. Both also apply to [Pilot](#script-a-pilot-session).

`calls` lists the calls and the audio they received. `inspect` shows every message of one call in both directions, and `audio` saves what the microphone sent as a WAV file. Both use the latest call unless you pass `--call <id>`.

```bash
uv run --project dev apollo-dev voice calls my-task
uv run --project dev apollo-dev voice inspect my-task
uv run --project dev apollo-dev voice audio my-task --output call.wav
```

After an interruption, or when the voice's words don't match a result, Live asks a fast model whether the user has heard all of it. Without a script, `fake-voice` says no. Queue one `check` for each answer that should differ.

```bash
uv run --project dev apollo-dev voice check my-task --told
uv run --project dev apollo-dev voice check my-task --delay 4
uv run --project dev apollo-dev voice check my-task --refuse used_up
uv run --project dev apollo-dev voice checks my-task
```

`--refuse` also takes `not_signed_in`, `refused` and `broken_off`. `checks` shows what was asked, with the result and what was said since.

For anything else about a call, write the scripts as JSON and pass them with `--json`, `--file scripts.json` or `--file -` for stdin.

```json
{
  "scripts": [
    {
      "steps": [
        { "do": "wait_for_speech" },
        { "do": "transcribe", "text": "Is my parcel here?" },
        { "do": "hand_over", "say": "Let me check." },
        { "do": "wait_for_result" },
        { "do": "end" }
      ],
      "results": [{ "do": "cut_off", "after_words": 2, "user_says": "Wait." }]
    }
  ]
}
```

| Script field | Meaning |
| --- | --- |
| `hears` | List of requests. The voice waits for speech before each one and then hands it over |
| `steps` | The exact course of the call, instead of `hears` |
| `results` | What the voice does with each result it gets, in order. After the last entry it decides by itself |
| `commentary` | The same for messages on the `commentary` channel, which are otherwise never spoken |
| `refuse` | Refuse the call: `{"as": "not_signed_in"}` or `{"as": "used_up"}`, with optional `resets_at` |
| `answers_after` | Seconds until the call is answered (default `0`) |
| `interruptible` | Whether speaking stops the voice (default `true`) |
| `repeat` | Start over after the last step (default `false`, or `true` without `steps` and `hears`) |

| Step | Meaning |
| --- | --- |
| `wait_for_speech`, `wait_for_silence`, `wait_for_result` | Wait until the user speaks, is quiet, or a result is dealt with |
| `wait_for_cue` | Wait for `voice cue my-task`, so that your test decides when the call goes on |
| `wait` | Wait for `seconds` |
| `transcribe` | Understand `text` as said by the user. `"wait": false` goes on at once |
| `hand_over` | Hand over `requests` (default: the last `transcribe`) and `say` something (default "I'm on it.", `null` for nothing) |
| `say` | Say `text`. `"over_user": true` talks over the user, `"wait": false` goes on at once |
| `end` | Close the call with `reason` (default `expired`) |
| `drop` | Vanish without a word, as when the network fails |

Each entry in `results` and `commentary` is one of these:

| Reaction | Meaning |
| --- | --- |
| `speak` | Say it, or say the words in `say` instead |
| `ignore` | Confirm it but never say it |
| `cut_off` | Stop after `after_words` (default `3`) because the user says `user_says` |
| `talk_over` | Finish although the user says `user_says` |

Without an entry, the voice does what real calls showed:

- It says a result that tells it to, such as `Tell the user now: <result>` or `Ask the user now: <question>`. When asked for `the key points: …`, it says only the first 30 words.
- It says a bare result only as the first answer to a request. Real calls often skip later ones, so the fake always does.
- A reminder such as `The user has not heard this yet. Tell them now: <result>` is spoken only as far as the user hasn't heard it.
- Texts above about 500 tokens are rejected, and a call that never sends audio expires after 30 seconds.

To send a stack's calls somewhere else, export `APOLLO_LIVE_DEV_URL` before `stack up`. For a server on your Mac, use `http://host.docker.internal:<port>`.

### Script a Pilot session

Pilot's sessions in the stack go to a fake Skydive, which is part of `fake-voice`. Without a script, it takes the picture and the microphone and does nothing until you stop it. As with voice calls, queue one script per session, before it starts.

```bash
uv run --project dev apollo-dev skydive queue my-task --refuse not_signed_in
uv run --project dev apollo-dev skydive queue my-task --file scripts.json
uv run --project dev apollo-dev skydive sessions my-task
uv run --project dev apollo-dev skydive inspect my-task
uv run --project dev apollo-dev skydive picture my-task --output screen.png
uv run --project dev apollo-dev skydive reset my-task
```

`sessions` shows for each session whether the pictures had the promised size and came in order, and what became of each command. `inspect` adds every message in both directions, and `picture` saves the latest picture. Both use the latest session unless you pass `--session <id>`. `reset` and the allowance are the same as for `voice`.

```json
{
  "scripts": [
    {
      "steps": [
        { "do": "wait_for_picture" },
        {
          "do": "order",
          "commands": [
            { "type": "computer.move", "x": { "absolute": 349 }, "y": { "absolute": 800 } },
            { "type": "computer.click", "button": "left" }
          ]
        },
        { "do": "wait_for_results" },
        { "do": "wait_for_picture" },
        { "do": "order", "commands": [{ "type": "computer.scroll", "dx": 0, "dy": 600 }] },
        { "do": "call_tool", "name": "read_screen" },
        { "do": "wait_for_results" },
        { "do": "end" }
      ]
    }
  ]
}
```

| Step | Meaning |
| --- | --- |
| `wait_for_picture` | Wait for a picture that was taken `after` seconds from now or later (default `0.2`). Use it before a click when the screen has just moved, because Pilot refuses to click by an older picture |
| `wait_for_input` | Wait for a text, such as the answer of Hermes. One that came earlier counts too, but each only once |
| `wait_for_results` | Wait for the result of every command and tool call so far, except `computer.confirm`. Nobody reports that one when it was carried out, so use `wait` after it |
| `wait_for_cue` | Wait for `skydive cue my-task`, so that your test decides when the session goes on |
| `wait` | Wait for `seconds` |
| `order` | Send `commands` in one batch. `"in_pieces": true` sends their texts bit by bit, as Skydive does with long ones |
| `call_tool` | Call the tool `name` with `arguments` |
| `send` | Send `message` as it is, for any other event |
| `end` | Close the session with `reason` (default `expired`). Pilot also knows `client_closed` and shows any other as a lost connection |
| `drop` | Vanish without a word, as when the network fails |

`order` and `call_tool` also take:

- `seen_ago`: how many seconds before the latest picture the one was taken that Skydive decided on (default `0`). `null` names no picture.
- `delay`: seconds until it is sent, while the script goes on. So it arrives late, or after something that was decided later. What is still waiting when the session ends is never sent.

Commands look as in the [recordings of real sessions](dev/fake-voice/recordings/skydive/README.md), which also say what the fake only assumes.

### Call the real voice

Use `fake-voice` for everything it can show. When you need OpenAI's real voice, for example to try a new prompt, `voice real` starts real calls for a stack and lets the real fast model check interrupted results. It borrows the ChatGPT login of a Hermes you can reach over SSH, and the calls use up that plan's allowance.

```bash
uv run --project dev apollo-dev voice real --login-host my-hermes --port 18000
APOLLO_LIVE_DEV_URL=http://host.docker.internal:18000 \
  uv run --project dev apollo-dev stack up my-task
```

Keep the first command running while you test. It prints when a call starts and ends and when ChatGPT refuses the fast model, and nothing about what was said. Stop it with Ctrl+C, which also ends open calls.

| Option | Meaning |
| --- | --- |
| `--login-host` | SSH host with the Hermes that is signed in. It needs `/usr/bin/python3` and a key that works without a password prompt |
| `--login-path` | Where that Hermes keeps its login (default `~/.hermes/auth.json`) |
| `--port` | Port on your Mac (default: a free one, shown at the start) |
| `--max-seconds` | End each call after this time (default `120`) |
| `--max-used-percent` | Refuse calls and checks once this much of the allowance is used (default `80`). It asks before each call, and at most once a minute for checks |

- Ask the owner of the login first, and keep calls short.
- The login never leaves its host. A small script reads it there for each request, sends the request to OpenAI and returns only the answer. It stores nothing, never renews the login and doesn't touch Hermes itself. When the login has expired, sign in again on that host.
- When a call reaches its time limit, the command says how it went: `closed` means that it was still running, `already over` and `over for a while` that it had ended before.
- If you see `MAY STILL BE RUNNING`, or if the command was killed or lost its connection, end the call on the device yourself.
- Pilot's calls to OpenAI's Skydive go through the same command, with the same login, but have [limits of their own](#call-the-real-skydive).
- Never save or share recordings of real calls that contain addresses, account details or private speech.

#### Call the real Skydive

The command can't hang up Pilot. So a debug build of the app ends each session by itself, two minutes after it asked for it. For another time, build it with `--dart-define=APOLLO_PILOT_SECONDS=<seconds>`, which can be at most `300`. End a session of any other build on the device.

One session runs at a time, across restarts and for all stacks of your Mac. The command never learns when a session ends, so it refuses another one for five minutes. If you saw that it's over, because Pilot's bar is gone from the device or Skydive sent `session.closed`, say so and the next one can start:

```bash
curl -X DELETE http://127.0.0.1:18000/realtime/sd
```

The command prints how much of the allowance is used before each session, and again after it.

All sessions so far are in `~/.local/state/apollo-dev/real-pilot-sessions.json`, with the allowance used before and after each.

### Check what the real voice says

`voice cases` holds whole calls by itself and judges them. Run it after changing the voice's instructions, the model, or how the app hands over results. Each case plays a user's speech, sends results or types messages in the middle of it, and checks the transcript. A case can begin with earlier messages of the chat.

```bash
uv run --project dev apollo-dev voice cases --login-host my-hermes
uv run --project dev apollo-dev voice cases --login-host my-hermes \
  --case interrupt --case nod --runs 5 --instructions prompt.txt
uv run --project dev apollo-dev voice cases --recordings /path/to/recordings
```

It needs macOS, which speaks for the user, and Flutter, because the app's own code decides what the voice is told and when. Like the app, it has the [fast model](#script-a-voice-call) check what was told. All 29 cases take about 15 minutes, two calls at a time. The command exits with `1` unless every call passed.

| Option | Meaning |
| --- | --- |
| `--login-host` | Call the real voice, as in [Call the real voice](#call-the-real-voice). `--login-path` and `--max-used-percent` work the same |
| `<task-id>` or `--url` | Call a stack's `fake-voice` or a running `voice real` instead. The fake knows nothing about the cases, so queue a script for it first |
| `--recordings` | Judge the recordings in a folder again without calling, for example after changing a case |
| `--case` | Name of a case. Repeat it for more (default: all) |
| `--runs` | Calls per case (default `1`) |
| `--cases-file` | Your own cases, in the format of `dev/src/apollo_dev/voice_cases/cases.json` |
| `--instructions`, `--model`, `--voice` | Try these instead of what the plugin uses |
| `--speaker` | macOS voice that speaks for the user (default `Samantha`) |
| `--output` | Folder for the recordings (default: a new temporary one) |

| Verdict | Meaning |
| --- | --- |
| `pass` | Every fact was told once, questions were answered and nothing else went wrong |
| `FAIL` | Something was left out, repeated or made up, the voice spoke without a reason or went on with an approval by itself, requests were handed over wrongly, or the app took words for a signal that were none |
| `broken` | The call says nothing about the voice, because it was lost or a step missed its moment |

Each call leaves a `.json` recording and a `.txt` transcript that ends with the reasons. The judge finds invented numbers and the phrases a case forbids, but no other invention, so read some transcripts of passed calls too.

### Run an Android emulator

`apollo-dev device` runs one emulator per task ID. It needs the Android SDK and JDK 21. If they aren't in the usual places, set `ANDROID_HOME` and `JAVA_HOME`.

```bash
(cd app && flutter build apk --debug --flavor dev --target-platform android-arm64)
uv run --project dev apollo-dev stack up my-task
uv run --project dev apollo-dev device up my-task
uv run --project dev apollo-dev device install my-task
uv run --project dev apollo-dev device pair my-task
uv run --project dev apollo-dev device tap my-task "Conversations"
uv run --project dev apollo-dev device shot my-task /tmp/conversations.png
uv run --project dev apollo-dev device record my-task /tmp/scroll.mp4 --seconds 5
uv run --project dev apollo-dev device down my-task
```

| Command | What it does |
| --- | --- |
| `up` | Creates the emulator, boots it and returns when Android is ready. Add `--android 38` for another API level whose system image is installed. The default is 37, the lowest that Apollo runs on |
| `install` | Installs this checkout's debug dev build, or the APK you name, and grants its runtime permissions. Add `--no-grant` to test the permission prompts |
| `pair` | Pairs a freshly installed app with the stack of the same task through the emulator's clipboard, then opens a new chat |
| `tap` | Finds a button or text by its label and taps it. It looks for a whole label first, then a line of one, then part of one. If several match, choose with `--nth` |
| `shot`, `record` | Save a PNG, or an MP4 of up to 180 seconds |
| `down` | Stops the emulator and deletes it |

The emulator keeps running in the background after `up` returns. All commands print JSON, including the `serial` to pass to `adb -s` for anything else. `tap` returns as soon as it has tapped, so give the app a moment before `shot`, or `record` the change instead. If `tap` finds nothing, the error lists the labels on screen. It reads only the window in front, so it can't see bubbles or panels that float over another app.

### Run the Mac app in a VM

`apollo-dev mac` runs one throwaway macOS VM per task ID, so that nothing touches your own desktop. It needs an Apple silicon Mac and [Tart](https://tart.run). The first `up` downloads the base image, about 40 GB.

```bash
(cd app && flutter build macos --debug --flavor dev)
uv run --project dev apollo-dev mac up my-task
uv run --project dev apollo-dev mac install my-task
uv run --project dev apollo-dev mac pair my-task
uv run --project dev apollo-dev mac sound my-task talk.aiff
uv run --project dev apollo-dev mac run my-task
uv run --project dev apollo-dev mac shot my-task /tmp/apollo.png
uv run --project dev apollo-dev mac record my-task /tmp/apollo.mp4 --seconds 5
uv run --project dev apollo-dev mac press my-task cmd+v
uv run --project dev apollo-dev mac click my-task 740 480
uv run --project dev apollo-dev mac windows my-task
uv run --project dev apollo-dev mac cost my-task /tmp/costs
uv run --project dev apollo-dev mac down my-task
```

| Command | What it does |
| --- | --- |
| `up` | Creates a fresh VM, boots it without a window and returns when its desktop is ready. macOS runs two Mac VMs at a time, for all projects together, so it may have to wait for up to an hour. It says so. If it fails or you stop it, it deletes the VM again |
| `install` | Copies this checkout's debug dev build, or the `.app` you name, into the VM's Applications folder and lets it use the microphone, record the screen, and post and watch input. Add `--no-grant` to test what macOS asks. Installing a newer build keeps the pairing and the permissions, also those you allowed by hand |
| `pair` | Starts the app without its earlier pairing, connects the VM with the stack of the same task, or of the one you name with `--stack`, and pairs them. Run it again after the stack was created anew, because its ports have changed |
| `sound` | Gives the VM a made-up microphone and speaker, and plays the sound file into the microphone if you name one. Returns when it has been played. `say -o talk.aiff "Hello"` makes such a file |
| `run` | Opens the app, after quitting an earlier run of it. Add `--app "Apollo.app"` for another installed app, `--env NAME=VALUE` for an environment variable, and `-- --flag value` at the end for arguments |
| `shot`, `record` | Save a PNG, or an MP4 of up to 180 seconds |
| `press` | Presses a key or a shortcut, such as `escape` or `shift+alt+space`, as a US keyboard has it. Hold `cmd`, `ctrl`, `alt`, `shift` or `fn` |
| `click` | Clicks at a point. Add `--right` or `--double` |
| `drag` | Drags with the left button from one point to another, as in `drag my-task 100 200 300 400`. Add `--seconds 2` to go slower than half a second |
| `windows` | Lists the windows on the screen, the one in front first, with their app, title, layer, place and size. Ordinary windows are on layer 0 and what floats over other apps is higher. `front_app` is the app whose menu bar shows. A floating window can take the keyboard without becoming it, so press a key to see who gets the typing |
| `cost` | Measures the app with the assistant off, with Pip at rest and asleep, and in a silent call: processor time, memory, wake-ups, how often the screen changes, and what keeps the Mac awake. Pair the app before (`pair`), and give the VM a microphone for the call (`sound`). It fails if Pip or the call isn't there. It changes the app's settings, leaves them changed and quits the app at the end. In the folder, which must exist, you find a picture and a recording of each, to see whether Pip was as he should be. Name one with `--situation rest`. The clock in the menu bar alone changes the screen 60 times a minute |
| `down` | Stops the VM and deletes it, even if `up` is still starting it. You can repeat it |

The VM keeps running in the background after `up` returns, and takes one of the two places until you run `down`. All commands print JSON. For anything else, run `tart exec apollo-my-task <command>`. The app's output is in `/tmp/apollo-dev-app.log` in the VM. `click`, `drag` and `windows` count in points from the top left corner of the display, which has 1024 × 768. A screenshot has two pixels per point, so halve what you measure in it. After `pair`, the VM reaches the stack's relay, fake LLM and fake voice at `192.168.64.1`, on the same ports as on your computer, until you run `down` or the stack ends. Only one VM at a time can use a stack. To make macOS forget an app's permissions, run `tart exec apollo-my-task tccutil reset All io.jeph.apollo.dev`. `run` returns when the app has started, so give its window a moment before `shot`. The VM has no microphone or speakers, because they would be your own. It also has no notifications, widgets or Spotlight search, because they would cover or slow down the app.

### Compare pictures of Pip

`apollo-dev pip draw` builds this checkout and draws Pip on a task's emulator in over 1,400 fixed situations: every look and the ways between them, every idle move and change of hats at fixed times, the wand, sleep, and every hat at rest, tilted and while he is moved. `apollo-dev pip compare` finds every pixel that differs between two such sets. Use both to show that a change to Pip's code left his looks alone.

```bash
uv run --project dev apollo-dev device up my-task
uv run --project dev apollo-dev pip draw my-task /tmp/pip-before
# Change something, then
uv run --project dev apollo-dev pip draw my-task /tmp/pip-after
uv run --project dev apollo-dev pip compare /tmp/pip-before /tmp/pip-after
```

`draw` needs Flutter, but no stack and no paired app. It installs the debug dev build and a second app that draws. That one is a test, so nothing of it is in Apollo itself. Time and chance are fixed, so the same code draws exactly the same pixels, also on a new emulator. Draw both sets on the same computer, because another graphics chip or emulator version may round differently.

Each picture is a PNG with a clear background, and its name stays the same when Pip changes. `pictures.json` lists what each one shows: Pip's edge, mood, hat and so on, and how many milliseconds into it he was drawn. New hats, moves and looks get pictures by themselves.

`compare` prints every picture that differs, the largest difference first, and the largest of all. A difference is how far one colour or the opacity of a pixel is off, from 0 to 255. `pixels` counts how many are off. It exits with 1 if anything differs, including a picture that only one set has or that now shows something else. Add `--tolerance 2` to accept differences of up to 2.

The Mac draws Pip with Flutter, from the same Kotlin and shaders. `apollo-dev pip draw-mac` draws the same pictures that way, on this Mac's own graphics chip and without opening a window. Compare them with Android's after every change to Pip:

```bash
uv run --project dev apollo-dev pip draw-mac /tmp/pip-mac
uv run --project dev apollo-dev pip compare --tolerance 2 /tmp/pip-after /tmp/pip-mac
```

`draw-mac` needs Flutter, Xcode and an Apple silicon Mac, and takes a few minutes. It fails if a shader doesn't load or no picture shows it. Android and Flutter smooth the edges of stars, the wand and the mute badge differently. There, `compare` accepts a pixel whose value lies between those of its neighbours. The folder `shaders` in the Mac's pictures shows it where that is.

### Play Live calls and Pilot on the emulator

`apollo-dev live run` plays Live calls, Pilot sessions and the assistant without a call on a task's emulator by itself and checks what the device shows, what the voice says and what Hermes gets. For Pilot, it opens a practice page in Chrome, or in Safari on a Mac, that reports each touch and what is typed, and also checks which results Skydive gets back. The fake voice and the fake model are scripted, so nothing leaves your computer. Run the scenes that your change touches. For a change to Pilot, those are all that start with `pilot-`. A release doesn't need a run of all of them, which takes over an hour.

```bash
uv run --project dev apollo-dev live list
uv run --project dev apollo-dev live run my-task --scene start-button --scene talk-result
uv run --project dev apollo-dev live run my-task --output /tmp/live-scenes
```

`live list` prints each scene with what must be seen in it, and names the few that you have to play by hand. `live run` needs the task's stack, its emulator and a paired debug build, as set up above. It changes the emulator's settings, starts the app again for each scene and resets the fake voice and the fake model, so don't use that task for anything else meanwhile.

Many scenes also play on a Mac, and a few only there. `live list` says which, and why the others don't. Use a VM whose app is a debug build, with a made-up microphone, and pair it with the stack first. `live run` closes Safari and TextEdit there without saving anything, and locks the screen in some scenes. For a change to Pilot, play `mac-pilot-` scenes too:

```sh
uv run --project dev apollo-dev mac sound my-task
uv run --project dev apollo-dev mac pair my-task
uv run --project dev apollo-dev live run my-task --mac my-task --scene mac-mute-at-once
```

The output folder gets `results.md` with a table of all results, screenshots, and for each failed scene a `.txt` with what was on the screen and what the voice was told. If you use the folder again, only the scenes you repeat are replaced. The table shows how busy your computer was, because a busy one can make scenes fail. Look at the screenshots of passed scenes too: the command can't judge how something looks. The emulator hears only silence, so check with a real phone that the voice understands speech.

### Measure what Pip costs on Android

`apollo-dev pip cost` measures release builds on a task's emulator while Pip is at rest, asleep, in Battery Saver, without animations, in a silent call and while he talks. It counts the frames he draws, the Java memory he allocates for each and the processor time of each. To see what a change costs, build both commits and let it measure them in turn:

```bash
(cd app && flutter build apk --debug --flavor dev --target-platform android-arm64)
(cd app && flutter build apk --release --flavor dev --target-platform android-arm64)
uv run --project dev apollo-dev pip cost my-task /tmp/pip.json --before-apk /path/to/old/app-dev-release.apk
```

It needs the task's stack, its emulator and a paired app, [set up as above](#run-an-android-emulator). The command installs the debug build to write Pip's settings, measures the release builds, and then brings the debug build and the old settings back. Don't use the task for anything else meanwhile. All six situations with both builds take about an hour and a half.

| Option | What it does |
| --- | --- |
| `--before-apk` | The old build. Its numbers go to `pip.before.json`. Without it, only one build is measured |
| `--release-apk`, `--debug-apk` | Other builds than those of this checkout |
| `--situation` | One of `rest`, `asleep`, `battery-saver`, `no-animations`, `silent-call` and `talking`. Repeat it for more |
| `--repeats`, `--seconds` | How often to measure each situation, and how long each time |
| `--hat` | The hat he wears, or `none`. By default it is the Santa hat, because a soft tip makes the most work |

The command makes sure that Pip is in each situation: that his window is visible, that he blinks at rest and never does while asleep, that Battery Saver is on, and that the call listens or talks. Look at the pictures beside the file too. Where he stands still there are no frames, so nothing per frame either.

`pip compare-cost before.json after.json` compares two files again. A number is `worse` or `better` only if the change is larger than the noise between runs of the same build, and only if every pair of measurements agrees. `unclear` means that the noise could hide a change, or that the computer was too busy to believe one. The exit code is 1 if anything is `worse` or `unclear`. You can also compare files from different runs, but then only the memory and the wanted frames are of much use, because the computer's load changes.

| Number | How far to trust it on an emulator |
| --- | --- |
| Objects and bytes per frame | Exact, however busy the computer is. Android records every Java object made while drawing. Native and graphics memory isn't included |
| Wanted frames per minute | Good. This is how often Pip would draw if nothing held him up, and at rest without his blinks and moves |
| Frames per minute | Rough. A busy computer drops frames, and at rest it depends on which moves he happens to make |
| Processor time per frame, on the main and the render thread | Only between builds measured in turn. The emulator leaves the GPU's work to the computer, and a phone takes another time |
| Frames per minute and objects per frame while moving | At rest only, for blinks and moves. The frames are good and the objects rough, because he picks another move each time. `pip compare` checks how long each move takes |
| Other Java memory and processor time per minute | Rough. This is everything that the app does between his frames, also when he stands still. In a call it counts the main thread only, because others work on the sound |
| Battery | Not at all. Use a phone |

The dev release build is the one that ships, except for its name, its colors, the missing updater, and a manifest entry that lets `adb` record its memory. Android compiles all of it before the measurement. A phone at first compiles only what it uses often, so it can be slower.

### Pair a simulator or emulator by hand

Use a debug `dev` build and load the shell variables from [the local stack](#local-docker-stack). The iOS Simulator shares the Mac's loopback address. On Android, run `adb reverse tcp:$RELAY_PORT tcp:$RELAY_PORT` for the emulator first.

The device can't resolve Docker's `relay` hostname. Override the URL just for the pairing command so the gateway keeps its internal address.

```bash
uv run --project dev apollo-dev stack exec-hermes my-task \
  env APOLLO_RELAY_URL="$RELAY_WS_URL" hermes apollo pair
```

Paste the code into Apollo Dev. On Android you can skip `adb reverse` by using `ws://10.0.2.2:$RELAY_PORT` in place of `$RELAY_WS_URL`.

### Rebuild and clean up

If you changed the plugin ↔ relay protocol, [regenerate the protocol files](#protocol-generation) before rebuilding the relay image.

Restart the Hermes container after editing the mounted Python source. Run `stack up` again after changing dependencies, the relay, `fake-llm` or `fake-voice`. It runs `docker compose up --build`.

```bash
docker compose -f dev/docker-compose.yml -p apollo-my-task restart hermes
uv run --project dev apollo-dev stack up my-task
```

The relay defaults to a debug build with console logs. Set `APOLLO_RELAY_PROFILE=release` for an optimized build with JSON logs. Set `APOLLO_RELAY_LOG` to override the log filter. The stack also passes through these settings if you export them before `stack up`.

| Container | Settings |
| --- | --- |
| `relay` | `RELAY_PASSWORD` (also given to `hermes`), `RELAY_MAX_SESSIONS_PER_MAILBOX`, `RELAY_PING_INTERVAL_MS`, `RELAY_LIVENESS_TIMEOUT_MS`, `RELAY_PROOF_TIMEOUT_MS` |
| `hermes` | `APOLLO_PLUGIN_MAX_DATA_SESSIONS`, `APOLLO_PLUGIN_NOISE_HANDSHAKE_TIMEOUT_SECONDS`, `APOLLO_LIVE_DEV_URL` |

When you're done, remove the task's containers, network, volume and local images. This deletes the stack's Hermes data, including pairings.

```bash
uv run --project dev apollo-dev stack down my-task
```

### Mobile builds

If you changed the app RPC protocol, [regenerate the protocol files](#protocol-generation) before running or building the app.

`dev` is the default flavor. Apollo Dev (`io.jeph.apollo.dev`) and Apollo (`io.jeph.apollo`) can be installed side by side. Only non-release `dev` builds accept `ws://`. The local stack sets `APOLLO_ALLOW_INSECURE_WS=1` for Hermes.

```bash
(cd app && flutter run --flavor dev)
(cd app && flutter build apk --debug --flavor dev)
(cd app && flutter build ios --debug --flavor dev --simulator)
(cd app && flutter build apk --release --flavor prod)
(cd app && flutter build ios --release --flavor prod --no-codesign)
```

For push notifications, register the flavor's application ID in the relay's Firebase project. Put the client config in the matching path, replacing `<flavor>` with `dev` or `prod`.

- Android uses `app/android/app/src/<flavor>/google-services.json`.
- iOS uses `app/ios/Firebase/<flavor>/GoogleService-Info.plist`. Upload the APNs authentication key to Firebase and configure [iOS signing](#iphone).

Without a client config the app skips notification setup.

### Static checks and unit tests

Run the script checks from the repository root. They use `uvx` for ShellCheck and shfmt and require Ruby to check the Homebrew cask template. The PowerShell check requires PowerShell 7.4 or later and installs the pinned PSScriptAnalyzer module for the current user if needed.

```bash
bash dev/check-scripts.sh
pwsh -NoProfile -File dev/check-powershell.ps1
(cd plugin && uv run ruff format --check && uv run ruff check && uv run ty check && uv run pytest)
(cd relay && cargo fmt --check && cargo clippy --all-targets --all-features -- -D warnings && cargo test)
(cd app && dart format --output=none --set-exit-if-changed hook lib test integration_test tool && dart analyze --fatal-infos && flutter test)
(cd app && flutter build apk --config-only --flavor prod --release && cd android && ./gradlew androidQuality)
(cd dev && uv run ruff format --check && uv run ruff check && uv run ty check && uv run pytest)
(cd dev/fake-llm && uv run ruff format --check && uv run ruff check && uv run ty check && uv run pytest)
(cd dev/fake-voice && uv run ruff format --check && uv run ruff check && uv run ty check && uv run pytest)
```

The Android checks require JDK 21 and the Android SDK. They run ktlint, Detekt, Android Lint for `devDebug` and `prodRelease`, and the native JUnit tests for both flavors. They also lint the Kotlin that Android, Mac and Windows share and run its tests on the JVM. To format Kotlin and Gradle scripts, run `./gradlew ktlintFormat` from `app/android` after Flutter generates the wrapper.

To check that shared Kotlin for Mac and Windows too, run this on a Mac. It only needs JDK 21, and the first run downloads Kotlin's native compiler:

```bash
(cd app/shared && ./gradlew allTests checkExports)
```

On macOS, install Xcode with an iOS Simulator runtime and SwiftLint (`brew install swiftlint`). Run the Apple checks from the repository root with

```bash
bash dev/check-swift.sh
bash dev/test-apple.sh
(cd app && flutter build macos --release --flavor prod)
```

The release workflow runs these checks on pushes to `main`, except the Python checks in `dev/`, `dev/fake-llm/` and `dev/fake-voice/`. SwiftLint and Xcode’s `swift-format` run in strict mode. Apollo’s Swift targets use Swift 6 with complete concurrency checking and treat warnings as errors. The native tests use a temporary iPhone simulator and the local Mac. The iOS release build runs without signing and produces no published iOS artifact.

To try a change on Windows without a Windows PC, push it to a branch named `windows-check/<name>`. GitHub builds the Windows app, opens it, tests the shared Kotlin and draws with every shader of Pip. It publishes nothing. Delete the branch afterwards.

### Dependency updates

Dependabot checks weekly for versions released at least seven days ago and opens pull requests against `dev`. It groups minor and patch updates and leaves major updates separate. Security fixes skip the waiting period.

GitHub checks `main` for vulnerable dependencies and opens security fixes against that branch. A GitHub Actions workflow changes the base of those pull requests to `dev`. If a conflict prevents the workflow from running, change the base to `dev` before merging. The alert stays open until a release brings the fix to `main`.

## Licensing

Apollo’s original code and documentation are [MIT licensed](LICENSE). Keep the copyright and license notice with copies or substantial portions you redistribute. Third-party materials retain their own terms.

- Open **Settings → Licenses** in the app or **Licenses** on the desktop pairing screen. The app includes Flutter and package notices, the [SIL Open Font License 1.1 for Plus Jakarta Sans and Geist Mono](app/assets/fonts/OFL.txt), and [notices for Catppuccin, Highlight.js and native libraries](app/NOTICES). The mockups also use the Catppuccin palette.
- The relay image contains Apollo’s license and Rust dependency notices in `/usr/share/doc/apollo-relay/`. Debian package copyright files are under `/usr/share/doc/<package>/copyright`.
- The Hermes plugin includes its own copy of [Apollo’s license](plugin/LICENSE). Hermes installs the Python dependencies separately.
- The [development guides](.agents/skills/) credit their sources individually. They condense and adapt Google’s [Python](https://google.github.io/styleguide/pyguide.html) and [Rust](https://google.github.io/styleguide/rustguide.html) guides under [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/), and [Effective Dart](https://dart.dev/effective-dart) and the [Android Kotlin style guide](https://developer.android.com/kotlin/style-guide) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
