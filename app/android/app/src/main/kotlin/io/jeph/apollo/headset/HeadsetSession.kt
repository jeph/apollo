package io.jeph.apollo.headset

/**
 * The button of the Nothing earbuds hangs up only if their audio opens within a second of the press,
 * which Apollo sees a little late.
 */
private const val KEEPS_AUDIO_WITHIN_MS = 800L

/** Android tells apps about the microphone half a second late, so Apollo looks by itself. */
private const val LOOK_AGAIN_MS = 50L
private const val OPENS_WITHIN_MS = 5_000L

internal enum class HeadsetEvent { PRESSED, OPENED, RELEASED, FAILED }

internal interface HeadsetLink {
    /** Whether the headset's microphone is open right now. */
    val hasAudio: Boolean

    /** Takes the headset's request and ends it, because the headset waits for that. */
    fun answer()

    /**
     * Opens the headset's microphone. The first time, this answers the press. After that, it tells
     * the headset that an assistant is on. False while Android isn't ready for it.
     */
    fun start(): Boolean

    /** False if the headset has already ended it. */
    fun stop(): Boolean
}

/** From one press of the headset's assistant button until its microphone audio is gone. */
internal class HeadsetSession(
    private val link: HeadsetLink,
    private val now: () -> Long,
    /** Returns how to cancel it. */
    private val schedule: (delayMs: Long, action: () -> Unit) -> (() -> Unit),
    private val emit: (HeadsetEvent) -> Unit
) {
    private enum class Stage { OFF, PRESSED, OPENING, CLOSING, REOPENING, OPEN }

    private var stage = Stage.OFF
    private var pressedAt = 0L
    private var cancelNext = {}
    private var cancelDeadline = {}

    val isOn get() = stage != Stage.OFF
    val isOpening get() = isOn && stage != Stage.OPEN

    fun press() {
        if (isOn) {
            link.answer()
            return end(HeadsetEvent.RELEASED)
        }
        stage = Stage.PRESSED
        pressedAt = now()
        cancelDeadline = schedule(OPENS_WITHIN_MS) {
            val _ = link.stop()
            end(HeadsetEvent.FAILED)
        }
        look()
        emit(HeadsetEvent.PRESSED)
    }

    /** Android's own message, which is early enough for the end of a call. */
    fun audioChanged(hasOpened: Boolean) {
        if (link.hasAudio) return
        // Android doesn't pass on a second press while the audio opens. It closes it again.
        val wasPressedAgain = stage == Stage.OPENING && hasOpened
        if (stage == Stage.OPEN || wasPressedAgain) end(HeadsetEvent.RELEASED)
    }

    /** Android has already taken the headset's audio for the call. */
    fun phoneRang() {
        if (!isOn) return
        if (stage == Stage.PRESSED) link.answer()
        end(HeadsetEvent.RELEASED)
    }

    fun close() {
        if (!isOn) return
        if (stage == Stage.PRESSED) {
            link.answer()
        } else {
            val _ = link.stop()
        }
        end(null)
    }

    private fun look() {
        when {
            stage == Stage.PRESSED && link.start() -> stage = Stage.OPENING

            stage == Stage.OPENING && link.hasAudio && isTooLateToKeep() -> {
                if (!link.stop()) return end(HeadsetEvent.RELEASED)
                stage = Stage.CLOSING
            }

            stage == Stage.CLOSING && !link.hasAudio && link.start() -> stage = Stage.REOPENING

            (stage == Stage.OPENING || stage == Stage.REOPENING) && link.hasAudio -> return open()
        }
        cancelNext = schedule(LOOK_AGAIN_MS, ::look)
    }

    private fun isTooLateToKeep() = now() - pressedAt > KEEPS_AUDIO_WITHIN_MS

    private fun open() {
        cancelDeadline()
        stage = Stage.OPEN
        emit(HeadsetEvent.OPENED)
    }

    private fun end(event: HeadsetEvent?) {
        cancelNext()
        cancelDeadline()
        stage = Stage.OFF
        event?.let(emit)
    }
}
