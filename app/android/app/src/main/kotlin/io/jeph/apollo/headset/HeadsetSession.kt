package io.jeph.apollo.headset

/** The Nothing earbuds forget a session that the phone announces sooner after the press. */
private const val ANNOUNCE_AFTER_MS = 1_000L
private const val RETRY_MS = 100L
private const val OPENS_WITHIN_MS = 5_000L

internal enum class HeadsetAudio { CONNECTING, CONNECTED, DISCONNECTED }

internal enum class HeadsetEvent { PRESSED, RELEASED, FAILED }

internal interface HeadsetLink {
    /** Takes the headset's request and ends it, because the headset waits for that. */
    fun answer()

    /** Opens the headset's microphone and tells it that an assistant is on. */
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
    private enum class Stage { OFF, ANSWERED, OPENING, OPEN }

    private var stage = Stage.OFF
    private var audio = HeadsetAudio.DISCONNECTED
    private var mayAnnounce = false
    private var waiting: ((Boolean) -> Unit)? = null
    private var cancelAnnouncement = {}
    private var cancelDeadline = {}

    val isOn get() = stage != Stage.OFF

    fun press() {
        link.answer()
        if (isOn) return end(HeadsetEvent.RELEASED)
        stage = Stage.ANSWERED
        mayAnnounce = false
        cancelAnnouncement = schedule(ANNOUNCE_AFTER_MS) {
            mayAnnounce = true
            announce()
        }
        cancelDeadline = schedule(OPENS_WITHIN_MS) {
            link.stop()
            end(HeadsetEvent.FAILED)
        }
        emit(HeadsetEvent.PRESSED)
    }

    /** Answers once the microphone audio is open, or with false when that fails. */
    fun whenOpen(answer: (Boolean) -> Unit) = when (stage) {
        Stage.OPEN -> answer(true)
        Stage.OFF -> answer(false)
        Stage.ANSWERED, Stage.OPENING -> waiting = answer
    }

    fun stopWaiting() = settle(isOpen = false)

    fun audioChanged(audio: HeadsetAudio) {
        this.audio = audio
        when {
            stage == Stage.ANSWERED -> announce()

            stage == Stage.OPENING && audio == HeadsetAudio.CONNECTED -> {
                cancelDeadline()
                stage = Stage.OPEN
                settle(isOpen = true)
            }

            stage == Stage.OPEN && audio == HeadsetAudio.DISCONNECTED ->
                end(HeadsetEvent.RELEASED)
        }
    }

    fun close() {
        if (!isOn) return
        link.stop()
        end(null)
    }

    private fun announce() {
        // Audio that is still left from answering would look like a second press.
        if (!mayAnnounce || audio != HeadsetAudio.DISCONNECTED) return
        if (link.start()) {
            stage = Stage.OPENING
        } else {
            cancelAnnouncement()
            cancelAnnouncement = schedule(RETRY_MS, ::announce)
        }
    }

    private fun end(event: HeadsetEvent?) {
        cancelAnnouncement()
        cancelDeadline()
        stage = Stage.OFF
        settle(isOpen = false)
        event?.let(emit)
    }

    private fun settle(isOpen: Boolean) {
        val answer = waiting
        waiting = null
        answer?.invoke(isOpen)
    }
}
