package io.jeph.apollo.live

import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

internal class TimeZoneChannel {
    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "apollo/time-zone").apply {
            setMethodCallHandler { call, reply ->
                when (call.method) {
                    "name" -> reply.success(TimeZone.getDefault().id)
                    else -> reply.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
