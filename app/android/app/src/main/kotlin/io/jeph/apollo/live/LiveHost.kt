package io.jeph.apollo.live

import android.content.Intent
import android.os.SystemClock
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.live.screen.FloatingApollo
import io.jeph.apollo.live.screen.ForegroundSharing
import io.jeph.apollo.live.screen.ProjectedScreen
import io.jeph.apollo.live.screen.ScreenConsent
import io.jeph.apollo.live.screen.ScreenShare
import io.jeph.apollo.live.screen.ScreenShareChannel
import io.jeph.apollo.overlay.ApolloApplication
import java.util.Locale
import java.util.TimeZone

internal class LiveHost(app: ApolloApplication) {
    private var channel: MethodChannel? = null
    val consent = ScreenConsent(app)
    val microphone = LiveMicrophone(
        ForegroundMicrophone(app),
        VoiceCallAudio(app),
        SystemClock::elapsedRealtime,
        ::send
    )
    private val loudnessChannels = listOf(
        // Without the echo of the voice.
        LoudnessChannel("apollo/live-microphone-loudness", chunksPerLevel = 5) {
            it.capturePostProcessing
        },
        // As often as the bubble is drawn, for a mouth that moves with the syllables.
        LoudnessChannel("apollo/live-voice-loudness", chunksPerLevel = 3) {
            it.renderPreProcessing
        }
    )
    private val screenChannel = ScreenShareChannel { screenShare }
    val screenShare: ScreenShare<Intent> = ScreenShare(
        consent,
        ForegroundSharing(app),
        ProjectedScreen(app, FloatingApollo(app)) { app.isTakingScreenshot },
        screenChannel::send
    )

    fun attach(engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        channel = MethodChannel(messenger, "apollo/live-microphone").apply {
            setMethodCallHandler(::handle)
        }
        screenChannel.attach(messenger)
        MethodChannel(messenger, "apollo/time-zone").setMethodCallHandler { call, reply ->
            when (call.method) {
                "name" -> reply.success(TimeZone.getDefault().id)
                else -> reply.notImplemented()
            }
        }
        loudnessChannels.forEach { it.attach(engine) }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        screenChannel.detach()
        loudnessChannels.forEach(LoudnessChannel::detach)
        microphone.stop()
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "start" -> microphone.start { reply.success(it?.wire()) }

            "stop" -> {
                microphone.stop()
                reply.success(null)
            }

            "resume" -> {
                microphone.resume()
                reply.success(null)
            }

            else -> reply.notImplemented()
        }
    }

    private fun send(event: LiveMicrophoneEvent) {
        channel?.invokeMethod(event.wireName, null)
    }
}

internal fun Enum<*>.wire() = name.lowercase(Locale.ROOT)
