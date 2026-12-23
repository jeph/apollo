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
    fun hideApollo(onHidden: () -> Unit)

    fun requestFrame()

    fun showApollo()

    fun encode(frame: Frame, onEncoded: (CapturedImage) -> Unit)

    fun appLabel(packageName: String): String?

    fun onFinished()
}

internal class AssistantCaptures<Frame : Any>(
    private val startDeadline: (onExpired: () -> Unit) -> Unit
) {
    private var stage: CaptureStage<Frame>? = null
    private var current: Capture? = null
    val staged get() = stage != null
    val waiting get() = stage == null && current?.framed == false

    fun request(reply: CaptureReply) {
        val running = current
        if (running != null) {
            running.replies += reply
            return
        }
        val capture = begin(mutableListOf(reply))
        stage?.let(capture::start)
    }

    fun enter(stage: CaptureStage<Frame>) {
        if (staged) return
        this.stage = stage
        current?.start(stage)
    }

    // The sheet is about to cover the bubble or the other way round, so an unfinished capture
    // has to hide Apollo again on the next stage.
    fun leaveStage() {
        val left = stage ?: return
        stage = null
        left.showApollo()
        val running = current ?: return
        if (!running.framed) begin(running.replies)
    }

    fun onShown(allowed: Boolean) {
        current?.onShown(allowed)
    }

    fun onFrame(frame: Frame?): Boolean = current?.accept(frame) == true

    fun onApp(packageName: String?) {
        current?.onApp(packageName)
    }

    fun close() {
        current?.finish(CaptureFailure.CLOSED)
        leaveStage()
    }

    private fun begin(replies: MutableList<CaptureReply>) = Capture(replies).also { capture ->
        current = capture
        startDeadline { capture.expire() }
    }

    private enum class Step { WAITING, HIDING, REQUESTED, SHOWN, FRAMED }

    private inner class Capture(val replies: MutableList<CaptureReply>) {
        private var stage: CaptureStage<Frame>? = null
        private var step = Step.WAITING
        private var image: Jpeg? = null
        private var appKnown = false
        private var app: String? = null
        val framed get() = step == Step.FRAMED

        fun start(stage: CaptureStage<Frame>) {
            if (step != Step.WAITING) return
            step = Step.HIDING
            this.stage = stage
            stage.hideApollo {
                if (current !== this) return@hideApollo
                step = Step.REQUESTED
                stage.requestFrame()
            }
        }

        fun onShown(allowed: Boolean) {
            if (step != Step.REQUESTED) return
            // Android 17 drops requests made before it considers a new session visible.
            if (allowed) step = Step.SHOWN else stage?.requestFrame()
        }

        fun accept(frame: Frame?): Boolean {
            // Android reports a refusal before it shows the session again. A frame that
            // arrives that early answers an older request and may contain Apollo.
            val expected = step == Step.SHOWN || (step == Step.REQUESTED && frame == null)
            if (!expected) return false
            step = Step.FRAMED
            stage?.showApollo()
            if (frame == null) {
                finish(CaptureFailure.FAILED)
            } else {
                stage?.encode(frame, ::onEncoded)
            }
            return true
        }

        fun onApp(packageName: String?) {
            if (step < Step.SHOWN || appKnown) return
            appKnown = true
            app = packageName?.let { stage?.appLabel(it) }
            image?.let(::finish)
        }

        private fun onEncoded(result: CapturedImage) {
            image = result as? Jpeg
            if (image == null || appKnown) finish(result)
        }

        fun expire() = finish(image ?: CaptureFailure.FAILED)

        fun finish(result: CapturedImage) {
            if (current !== this) return
            current = null
            val stage = this@AssistantCaptures.stage
            stage?.showApollo()
            replies.forEach { it(result, app) }
            stage?.onFinished()
        }
    }
}
