package io.jeph.apollo.live

import android.content.Context
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

internal class LiveHost(context: Context) {
    private var channel: MethodChannel? = null
    val microphone = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
        null
    } else {
        LiveMicrophone(ForegroundMicrophone(context), VoiceCallAudio(context), ::send)
    }

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/live-microphone").apply {
            setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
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

private fun Enum<*>.wire() = name.lowercase(Locale.ROOT)
