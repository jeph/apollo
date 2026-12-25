package io.jeph.apollo.live

import android.content.Intent
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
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

internal class LiveHost(app: ApolloApplication) {
    private var channel: MethodChannel? = null
    val consent = ScreenConsent(app)
    val microphone = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
        null
    } else {
        LiveMicrophone(ForegroundMicrophone(app), VoiceCallAudio(app), ::send)
    }
    private val screenChannel = ScreenShareChannel { screenShare }
    val screenShare: ScreenShare<Intent>? = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
        null
    } else {
        ScreenShare(
            consent,
            ForegroundSharing(app),
            ProjectedScreen(app, FloatingApollo(app)),
            screenChannel::send
        )
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/live-microphone").apply {
            setMethodCallHandler(::handle)
        }
        screenChannel.attach(messenger)
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        screenChannel.detach()
        microphone?.stop()
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        val microphone = microphone ?: return reply.notImplemented()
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
        val channel = channel ?: return
        when (event) {
            is LiveMicrophoneEvent.Interrupted ->
                channel.invokeMethod("interrupted", event.interruption.wire())

            LiveMicrophoneEvent.Resumed -> channel.invokeMethod("resumed", null)

            LiveMicrophoneEvent.HungUp -> channel.invokeMethod("hungUp", null)
        }
    }
}

internal fun Enum<*>.wire() = name.lowercase(Locale.ROOT)
