package io.jeph.apollo.control

import io.jeph.apollo.assistant.CaptureFailure
import io.jeph.apollo.assistant.Jpeg
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** Takes pictures that leave Apollo on the screen. The screen is watched as long as they take. */
internal class PictureTaker(private val scope: CoroutineScope, private val tools: ControlTools) {
    private val ports = tools.ports
    private var isControlling = false
    private var running = 0

    fun take(reply: (ScreenPicture) -> Unit) {
        tools.seen.startPicture()
        running++
        watch()
        val _ = scope.launch {
            val taking = scope.async { ports.marks.withoutMarks { ports.camera.take() } }
            val taken = withTimeoutOrNull(ControlTiming.PICTURE_TAKES_MS) { taking.await() }
            taking.cancel()
            val picture = when {
                !ports.presence.isAway -> ScreenPicture(CaptureFailure.CLOSED, null)
                else -> taken ?: ScreenPicture(CaptureFailure.FAILED, null)
            }
            running--
            watch()
            if (picture.image is Jpeg) ports.marks.glow() else tools.seen.losePicture()
            reply(picture)
        }
    }

    fun watchForControl(on: Boolean) {
        isControlling = on
        watch()
    }

    private fun watch() = ports.eyes.watch(isControlling || running > 0)
}
