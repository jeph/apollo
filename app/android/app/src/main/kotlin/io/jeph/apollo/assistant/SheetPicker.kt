package io.jeph.apollo.assistant

import android.service.voice.VoiceInteractionSession
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.BubbleAction
import io.jeph.apollo.overlay.FILE_PICKER

/** Lends the sheet an activity for the pickers of Android, which would open underneath it. */
internal class SheetPicker(
    private val session: VoiceInteractionSession,
    private val sheetOpen: () -> Boolean
) {
    var action: BubbleAction? = null
        private set

    fun handle(engine: FlutterEngine, call: MethodCall, reply: MethodChannel.Result) {
        if (call.method == FILE_PICKER && call.arguments == true && action == null) {
            action = BubbleAction(FILE_PICKER, reply, engine) {
                action = null
                if (sheetOpen()) session.window.show()
            }.also { it.start(session.context, recording = false) }
            session.window.hide()
            return
        }
        close()
        reply.success(null)
    }

    fun close() {
        action?.close()
    }
}
