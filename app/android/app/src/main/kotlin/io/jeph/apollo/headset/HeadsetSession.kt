package io.jeph.apollo.headset

/**
 * The answer opens the headset's microphone, which cuts off the sound of the press. Before Android
 * 16 QPR2, only that microphone names the headset, half a second late.
 */
private const val ANSWER_AFTER_MS = 400L

/** The Nothing earbuds forget a session that the phone announces sooner after the press. */
private const val ANNOUNCE_AFTER_MS = 1_000L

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
     * Opens the headset's microphone and tells it that an assistant is on. False while the audio of
     * the answer isn't closed yet.
     */
    fun start(): Boolean

    fun stop()
}

/** From one press of the headset's assistant button until its microphone audio is gone. */
internal class HeadsetSession(
    private val link: HeadsetLink,
    /** Returns how to cancel it. */
    private val schedule: (delayMs: Long, action: () -> Unit) -> (() -> Unit),
    private val emit: (HeadsetEvent) -> Unit
) {
    private enum class Stage { OFF, PRESSED, ANSWERED, OPENING, OPEN }

    private var stage = Stage.OFF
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
        cancelNext = schedule(ANSWER_AFTER_MS, ::answer)
        cancelDeadline = schedule(OPENS_WITHIN_MS) {
            link.stop()
            end(HeadsetEvent.FAILED)
        }
        emit(HeadsetEvent.PRESSED)
    }

    /** Android's own message, which is early enough for the end of a call. */
    fun audioChanged() {
        if (stage == Stage.OPEN && !link.hasAudio) end(HeadsetEvent.RELEASED)
    }

    /** Android has already taken the headset's audio for the call. */
    fun phoneRang() {
        if (!isOn) return
        if (stage == Stage.PRESSED) link.answer()
        end(HeadsetEvent.RELEASED)
    }

    fun close() {
        if (!isOn) return
        if (stage == Stage.PRESSED) link.answer() else link.stop()
        end(null)
    }

    private fun answer() {
        link.answer()
        stage = Stage.ANSWERED
        cancelNext = schedule(ANNOUNCE_AFTER_MS - ANSWER_AFTER_MS, ::look)
    }

    private fun look() {
        when {
            stage == Stage.OPENING && link.hasAudio -> return open()
            stage == Stage.ANSWERED && !link.hasAudio && link.start() -> stage = Stage.OPENING
        }
        cancelNext = schedule(LOOK_AGAIN_MS, ::look)
    }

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
