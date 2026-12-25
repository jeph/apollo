package io.jeph.apollo.live.screen

import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.live.wire

internal class ScreenShareChannel(private val share: () -> ScreenShare<Intent>?) {
    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/live-screen").apply {
            setMethodCallHandler(::handle)
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        share()?.stop()
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        val share = share() ?: return reply.notImplemented()
        when (call.method) {
            "start" -> share.start { reply.success(it?.wire()) }

            "look" -> share.look { reply.success(it?.wire()) }

            "stop" -> {
                share.stop()
                reply.success(null)
            }

            else -> reply.notImplemented()
        }
    }

    fun send(event: ScreenEvent) {
        val channel = channel ?: return
        when (event) {
            ScreenEvent.Changed -> channel.invokeMethod("changed", null)
            is ScreenEvent.Seen -> channel.invokeMethod("seen", event.look.wire())
            is ScreenEvent.Ended -> channel.invokeMethod("ended", event.end.wire())
        }
    }
}

private fun ScreenLook.wire(): Any = when (this) {
    is ScreenLook.Picture -> jpeg
    is ScreenLook.Unseen -> obstacle.wire()
}
