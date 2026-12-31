package io.jeph.apollo.live

import android.content.Context
import android.os.SystemClock
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.headset.HeadsetHost
import java.util.Locale
import java.util.TimeZone

/** The call may connect, but nobody is heard before [LiveMicrophoneEvent.OPENED]. */
private const val OPENING = "opening"

internal class LiveHost(context: Context, private val headset: () -> HeadsetHost) {
    private var channel: MethodChannel? = null
    val microphone = LiveMicrophone(
        ForegroundMicrophone(context),
        VoiceCallAudio(context, headset),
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

    fun attach(engine: FlutterEngine) {
        val messenger = engine.dartExecutor.binaryMessenger
        channel = MethodChannel(messenger, "apollo/live-microphone").apply {
            setMethodCallHandler(::handle)
        }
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
        loudnessChannels.forEach(LoudnessChannel::detach)
        microphone.stop()
    }

    private fun start(call: MethodCall, reply: MethodChannel.Result) =
        microphone.start(listensThroughout = call.arguments as Boolean) { refusal ->
            reply.success(refusal?.wire() ?: OPENING.takeIf { headset().isOpening })
        }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.method) {
            "start" -> start(call, reply)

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

private fun Enum<*>.wire() = name.lowercase(Locale.ROOT)
