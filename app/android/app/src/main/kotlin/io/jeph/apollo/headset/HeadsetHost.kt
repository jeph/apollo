package io.jeph.apollo.headset

import android.app.KeyguardManager
import android.bluetooth.BluetoothDevice
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication

internal class HeadsetHost(private val app: ApolloApplication) {
    private val main = Handler(Looper.getMainLooper())
    private val keyguard = requireNotNull(app.getSystemService(KeyguardManager::class.java))
    private val settings = HeadsetSettings(app)
    private val sounds = HeadsetSounds(app)
    private val link = BluetoothHeadsetLink(app) { session.audioChanged(it) }
    private val session: HeadsetSession =
        HeadsetSession(link, SystemClock::elapsedRealtime, main::schedule, ::onEvent)
    private var channel: MethodChannel? = null
    private var isHeard = false
    private var missedPress = false

    init {
        // Without "Nearby devices" the button would do nothing, and no other app would get it.
        if (!settings.isAllowed) settings.isOn = false
    }

    /** The button started this call, or is about to. */
    val isOn get() = session.isOn

    /** The call can connect already, but the headset's microphone isn't open yet. */
    val isOpening get() = session.isOpening

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/headset").also {
            it.setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        isHeard = false
    }

    fun pressed(device: BluetoothDevice?) {
        // A call that was started on the phone stays as it is.
        if (!isOn && app.live.microphone.isOn) return
        link.pressedBy(device)
        if (!isOn && keyguard.isDeviceLocked && !settings.worksLocked) {
            link.answer()
            sounds.problem()
            return
        }
        session.press()
    }

    fun phoneRang() = session.phoneRang()

    private fun onEvent(event: HeadsetEvent) = when (event) {
        HeadsetEvent.PRESSED -> startDart()

        HeadsetEvent.OPENED -> {
            app.live.microphone.opened()
            sounds.opened()
        }

        HeadsetEvent.RELEASED -> {
            sounds.ended()
            app.live.microphone.hangUp()
            ended()
        }

        HeadsetEvent.FAILED -> {
            sounds.problem()
            app.live.microphone.fail()
            ended()
        }
    }

    private fun startDart() {
        val engine = app.engine()
        if (isHeard) {
            channel?.invokeMethod("pressed", null)
            return
        }
        missedPress = true
        if (engine.dartExecutor.isExecutingDart) return
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        engine.lifecycleChannel.appIsPaused()
    }

    private fun ended() {
        missedPress = false
        channel?.invokeMethod("released", null)
        releaseEngine()
    }

    private fun releaseEngine() {
        // Posted, because Dart may still wait for an answer.
        val _ = main.post(app::releaseEngine)
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "listen" -> {
                isHeard = true
                reply.success(missedPress)
                missedPress = false
            }

            "playListening" -> {
                if (isOn) sounds.listening()
                reply.success(null)
            }

            "close" -> {
                close(hasFailed = call.arguments as Boolean)
                reply.success(null)
            }

            "settings" -> reply.success(settings.toMap())

            "turnOn" -> app.assistant.request(settings.permissionPrompt(), reply) {
                if (settings.isAllowed) settings.isOn = true
                settings.toMap()
            }

            "turnOff" -> {
                settings.isOn = false
                reply.success(settings.toMap())
            }

            "setWorksLocked" -> {
                settings.worksLocked = call.arguments as Boolean
                reply.success(settings.toMap())
            }

            else -> reply.notImplemented()
        }
    }

    private fun close(hasFailed: Boolean) {
        // The sound was heard when the headset ended it.
        if (!isOn) return
        val wasOpening = isOpening
        session.close()
        // A call from the phone that started meanwhile waits for this headset.
        if (wasOpening) app.live.microphone.opened()
        if (hasFailed) sounds.problem() else sounds.ended()
        releaseEngine()
    }
}

private fun Handler.schedule(delayMs: Long, action: () -> Unit): () -> Unit {
    val task = Runnable(action)
    val _ = postDelayed(task, delayMs)
    return { removeCallbacks(task) }
}
