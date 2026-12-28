package io.jeph.apollo.live

internal enum class Refusal { PERMISSION, CALL, UNAVAILABLE }

/** Why the call has to pause. Only a phone call can't be talked over. */
internal enum class Interruption { OTHER_SOUND, PHONE_CALL }

/** Some apps take audio back at once when they lose it. */
private const val INSISTING_MS = 3_000L

internal enum class LiveMicrophoneEvent(val wireName: String) {
    OPENED("opened"),
    INTERRUPTED("interrupted"),
    RESUMED("resumed"),
    HUNG_UP("hungUp"),
    FAILED("failed")
}

internal interface MicrophoneService {
    fun start(): Refusal?

    fun stop()
}

internal interface CallAudio {
    /** Takes audio from other apps, except from a phone call. Reports null once that is over. */
    fun open(onInterruption: (Interruption?) -> Unit): Boolean

    /** Leaves the phone's sound to the other app. */
    fun pause()

    fun resume()

    fun close()
}

internal class LiveMicrophone(
    private val service: MicrophoneService,
    private val audio: CallAudio,
    private val now: () -> Long,
    private val emit: (LiveMicrophoneEvent) -> Unit
) {
    private var starting: ((Refusal?) -> Unit)? = null
    private var held = false
    private var interruption: Interruption? = null
    private var resumedAt: Long? = null

    /** The other app took audio right back, and Android reports nothing more about it. */
    private var talksOver = false

    val isOn get() = held || starting != null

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
        resumedAt = null
        talksOver = false
        audio.close()
        service.stop()
    }

    fun hangUp() = end(LiveMicrophoneEvent.HUNG_UP)

    /** The headset's microphone, which this call has waited for, doesn't open. */
    fun fail() = end(LiveMicrophoneEvent.FAILED)

    /** The headset's microphone, which this call has waited for, is open. */
    fun opened() {
        if (!held) return
        if (interruption == null) audio.resume()
        emit(LiveMicrophoneEvent.OPENED)
    }

    fun resume() {
        if (interruption != Interruption.OTHER_SOUND || !audio.open(::onInterruption)) return
        resumedAt = now()
        talksOver = false
        interruption = null
        emit(LiveMicrophoneEvent.RESUMED)
    }

    private fun end(event: LiveMicrophoneEvent) {
        if (!held) return
        stop()
        emit(event)
    }

    private fun onInterruption(reported: Interruption?) {
        if (!held) return
        if (reported == Interruption.OTHER_SOUND && isInsisting()) talksOver = true
        if (reported == null) talksOver = false
        val current = reported.takeUnless { it == Interruption.OTHER_SOUND && talksOver }
        val previous = interruption
        interruption = current
        when {
            previous == null && current != null -> {
                audio.pause()
                emit(LiveMicrophoneEvent.INTERRUPTED)
            }

            previous != null && current == null -> {
                audio.resume()
                emit(LiveMicrophoneEvent.RESUMED)
            }
        }
    }

    private fun isInsisting() = resumedAt?.let { now() - it < INSISTING_MS } == true
}
