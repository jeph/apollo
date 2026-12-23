package io.jeph.apollo.assistant

internal sealed interface CapturedImage

internal class Jpeg(val bytes: ByteArray) : CapturedImage

internal enum class CaptureFailure(val message: String) : CapturedImage {
    CLOSED("The assistant is closed"),
    DENIED("Android has not allowed screen access"),
    BLOCKED("The app hides its screen"),
    FAILED("Android supplied no picture")
}

internal typealias CaptureReply = (image: CapturedImage, app: String?) -> Unit

internal interface CaptureStage<Frame> {
    fun hideSheet(onHidden: () -> Unit)

    fun requestFrame()

    fun showSheet()

    fun encode(frame: Frame, onEncoded: (CapturedImage) -> Unit)

    fun discard(frame: Frame)

    fun appLabel(packageName: String): String?

    fun startDeadline(onExpired: () -> Unit)
}

internal class AssistantCaptures<Frame : Any>(private val stage: CaptureStage<Frame>) {
    private var current: Capture? = null
    private var ready = false

    fun request(reply: CaptureReply) {
        val running = current
        if (running != null) {
            running.replies += reply
            return
        }
        val capture = Capture()
        capture.replies += reply
        current = capture
        if (ready) capture.start()
    }

    fun onSheetReady() {
        if (ready) return
        ready = true
        current?.start()
    }

    fun onShown(allowed: Boolean) {
        current?.onShown(allowed)
    }

    fun onFrame(frame: Frame?) {
        if (current?.accept(frame) != true && frame != null) stage.discard(frame)
    }

    fun onApp(packageName: String?) {
        current?.onApp(packageName)
    }

    fun close() {
        ready = false
        current?.finish(CaptureFailure.CLOSED)
    }

    private enum class Step { HIDING, REQUESTED, SHOWN, FRAMED }

    private inner class Capture {
        val replies = mutableListOf<CaptureReply>()
        private var step = Step.HIDING
        private var image: Jpeg? = null
        private var appKnown = false
        private var app: String? = null

        fun start() {
            stage.startDeadline { finish(image ?: CaptureFailure.FAILED) }
            stage.hideSheet {
                if (current !== this) return@hideSheet
                step = Step.REQUESTED
                stage.requestFrame()
            }
        }

        fun onShown(allowed: Boolean) {
            if (step != Step.REQUESTED) return
            // Android 17 drops requests made before it considers a new sheet visible.
            if (allowed) step = Step.SHOWN else stage.requestFrame()
        }

        fun accept(frame: Frame?): Boolean {
            // Android reports a refusal before it shows the session again. A frame that
            // arrives that early answers an older request and may contain the sheet.
            val expected = step == Step.SHOWN || (step == Step.REQUESTED && frame == null)
            if (!expected) return false
            step = Step.FRAMED
            stage.showSheet()
            if (frame == null) {
                finish(CaptureFailure.FAILED)
            } else {
                stage.encode(frame, ::onEncoded)
            }
            return true
        }

        fun onApp(packageName: String?) {
            if (step < Step.SHOWN || appKnown) return
            appKnown = true
            app = packageName?.let(stage::appLabel)
            image?.let(::finish)
        }

        private fun onEncoded(result: CapturedImage) {
            image = result as? Jpeg
            if (image == null || appKnown) finish(result)
        }

        fun finish(result: CapturedImage) {
            if (current !== this) return
            current = null
            stage.showSheet()
            replies.forEach { it(result, app) }
        }
    }
}
