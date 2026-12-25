package io.jeph.apollo.keyboard

import android.content.Context
import android.content.res.Configuration
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

internal class KeyboardHost(private val context: Context) : EventChannel.StreamHandler {
    private var events: EventChannel.EventSink? = null

    fun attach(messenger: BinaryMessenger) {
        EventChannel(messenger, "apollo/keyboard").setStreamHandler(this)
    }

    fun detach() {
        events = null
    }

    fun update(configuration: Configuration) {
        events?.success(configuration.hasPhysicalKeyboard())
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        this.events = events
        update(context.resources.configuration)
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }
}

private fun Configuration.hasPhysicalKeyboard() = keyboard == Configuration.KEYBOARD_QWERTY &&
    hardKeyboardHidden == Configuration.HARDKEYBOARDHIDDEN_NO
