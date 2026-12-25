package io.jeph.apollo.live.screen

internal enum class ScreenRefusal { DECLINED, BACKGROUND, UNAVAILABLE }

internal enum class ScreenEnd { STOPPED, LOCKED, SCREENSHOT }

/** Why there is no picture although the screen is shared. */
internal enum class ScreenObstacle { BLOCKED, HIDDEN }

internal sealed interface ScreenLook {
    class Picture(val jpeg: ByteArray) : ScreenLook

    data class Unseen(val obstacle: ScreenObstacle) : ScreenLook
}

internal sealed interface ScreenEvent {
    data object Changed : ScreenEvent

    data class Seen(val look: ScreenLook) : ScreenEvent

    data class Ended(val end: ScreenEnd) : ScreenEvent
}

/** Android's own question, which it asks before every share. */
internal interface ScreenPrompt<Grant : Any> {
    fun ask(onAnswer: (Grant?) -> Unit)

    fun cancel()
}

internal interface SharingService {
    fun start(): ScreenRefusal?

    fun stop()
}

internal interface ScreenCapture<Grant : Any> {
    fun open(grant: Grant, onEvent: (ScreenEvent) -> Unit): Boolean

    /** Answers null when the capture ends first. */
    fun look(onLook: (ScreenLook?) -> Unit)

    fun close()
}

internal class ScreenShare<Grant : Any>(
    private val prompt: ScreenPrompt<Grant>,
    private val service: SharingService,
    private val capture: ScreenCapture<Grant>,
    private val emit: (ScreenEvent) -> Unit
) {
    private class Start<Grant>(val answer: (ScreenRefusal?) -> Unit) {
        var grant: Grant? = null
    }

    private var starting: Start<Grant>? = null
    private var isSharing = false

    fun start(answer: (ScreenRefusal?) -> Unit) {
        stop()
        val start = Start<Grant>(answer)
        starting = start
        prompt.ask { grant ->
            if (starting !== start) return@ask
            start.grant = grant
            val refusal = if (grant == null) ScreenRefusal.DECLINED else service.start()
            if (refusal != null) finishStart(refusal)
        }
    }

    /**
     * Returns whether to keep the service. A stop waits for this, because Android crashes an app
     * that ends the service before it is in the foreground.
     */
    fun serviceStarted(refusal: ScreenRefusal?): Boolean {
        val grant = starting?.grant ?: return isSharing
        isSharing = refusal == null && capture.open(grant, ::onEvent)
        finishStart(if (isSharing) null else refusal ?: ScreenRefusal.UNAVAILABLE)
        return isSharing
    }

    private fun finishStart(refusal: ScreenRefusal?) {
        val answer = starting?.answer
        starting = null
        answer?.invoke(refusal)
    }

    fun look(onLook: (ScreenLook?) -> Unit) {
        if (isSharing) capture.look(onLook) else onLook(null)
    }

    fun stop() {
        if (starting != null) prompt.cancel()
        finishStart(ScreenRefusal.DECLINED)
        if (!isSharing) return
        isSharing = false
        capture.close()
        service.stop()
    }

    fun end(end: ScreenEnd) {
        if (!isSharing) return
        stop()
        emit(ScreenEvent.Ended(end))
    }

    private fun onEvent(event: ScreenEvent) {
        if (event is ScreenEvent.Ended) end(event.end) else emit(event)
    }
}
