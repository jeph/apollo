package io.jeph.apollo.live

internal enum class Refusal { PERMISSION, BACKGROUND, CALL }

/** A brief interruption ends by itself. After a lasting one, audio has to be asked for again. */
internal enum class Interruption { BRIEF, LASTING }

internal sealed interface LiveMicrophoneEvent {
    data class Interrupted(val interruption: Interruption) : LiveMicrophoneEvent

    data object Resumed : LiveMicrophoneEvent

    data object HungUp : LiveMicrophoneEvent
}

internal interface MicrophoneService {
    fun start(): Refusal?

    fun stop()
}

internal interface CallAudio {
    /** Reports null once an interruption is over. */
    fun open(onInterruption: (Interruption?) -> Unit): Boolean

    fun close()
}

internal class LiveMicrophone(
    private val service: MicrophoneService,
    private val audio: CallAudio,
    private val emit: (LiveMicrophoneEvent) -> Unit
) {
    private var starting: ((Refusal?) -> Unit)? = null
    private var held = false
    private var interruption: Interruption? = null

    fun start(answer: (Refusal?) -> Unit) {
        if (held) return answer(null)
        val refusal = service.start()
        if (refusal == null) starting = answer else answer(refusal)
    }

    /**
     * Returns whether to keep the service. A stop waits for this, because Android crashes an app
     * that ends the service before it is in the foreground.
     */
    fun serviceStarted(refusal: Refusal?): Boolean {
        val answer = starting ?: return held
        starting = null
        held = refusal == null && audio.open(::onInterruption)
        answer(if (held) null else refusal ?: Refusal.CALL)
        return held
    }

    fun stop() {
        starting = null
        if (!held) return
        held = false
        interruption = null
        audio.close()
        service.stop()
    }

    fun hangUp() {
        if (!held) return
        stop()
        emit(LiveMicrophoneEvent.HungUp)
    }

    fun resume() {
        if (interruption != Interruption.LASTING) return
        if (audio.open(::onInterruption)) onInterruption(null)
    }

    private fun onInterruption(current: Interruption?) {
        if (!held || interruption == current) return
        interruption = current
        emit(current?.let(LiveMicrophoneEvent::Interrupted) ?: LiveMicrophoneEvent.Resumed)
    }
}
