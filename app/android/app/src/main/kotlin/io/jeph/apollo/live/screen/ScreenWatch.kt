package io.jeph.apollo.live.screen

/** The newest frame of the capture. */
internal interface ScreenView {
    /** Null before the first frame, while the user drags the bubble and while the screen turns. */
    fun sample(): ScreenSample?

    fun picture(onTaken: (ScreenLook) -> Unit)
}

internal interface ScreenClock {
    val now: Long

    /** Replaces the wake-up from the last call. */
    fun wakeAt(time: Long, onWake: () -> Unit)

    fun cancel()
}

/** Turns the frames of the capture into changes and pictures, and rests while none come. */
internal class ScreenWatch(
    private val view: ScreenView,
    private val clock: ScreenClock,
    private val emit: (ScreenEvent) -> Unit
) {
    private var changes = ScreenChanges()
    private var lookedAt = 0L
    private var wakeAt: Long? = null
    private var pictureDue: Any? = null
    private var isHidden = false
    private var isClosed = false
    private val asked = mutableListOf<(ScreenLook?) -> Unit>()

    fun frameArrived() {
        if (!isHidden) wakeBy(maxOf(clock.now, lookedAt + ScreenRules.LOOK_EVERY_MS))
    }

    /** What the user shares turned or got another size. */
    fun startOver() {
        changes = ScreenChanges()
        pictureDue = null
        if (!isHidden) emit(ScreenEvent.Changed)
    }

    fun setHidden(isHidden: Boolean) {
        if (this.isHidden == isHidden) return
        this.isHidden = isHidden
        changes = ScreenChanges()
        pictureDue = null
        if (!isHidden) return frameArrived()
        rest()
        val unseen = ScreenLook.Unseen(ScreenObstacle.HIDDEN)
        emit(ScreenEvent.Seen(unseen))
        answer { it(unseen) }
    }

    fun look(onLook: (ScreenLook?) -> Unit) {
        if (isHidden) return onLook(ScreenLook.Unseen(ScreenObstacle.HIDDEN))
        asked += onLook
        wakeBy(clock.now)
    }

    fun close() {
        isClosed = true
        rest()
        pictureDue = null
        answer { it(null) }
    }

    private fun wakeBy(time: Long) {
        if (wakeAt?.let { it <= time } == true) return
        wakeAt = time
        clock.wakeAt(time, ::wake)
    }

    private fun rest() {
        wakeAt = null
        clock.cancel()
    }

    private fun wake() {
        wakeAt = null
        val now = clock.now
        lookedAt = now
        val sample = view.sample()
        if (sample == null) {
            return wakeBy(now + ScreenRules.LOOK_EVERY_MS)
        }
        val finding = changes.look(sample, now)
        if (changes.hasComeToRest) {
            answer { onLook -> view.picture { look -> onLook(look.takeUnless { isClosed }) } }
        }
        when (finding) {
            ScreenFinding.CHANGED -> {
                pictureDue = null
                emit(ScreenEvent.Changed)
            }

            ScreenFinding.STILL -> takePicture()

            ScreenFinding.NOTHING -> Unit
        }
        changes.nextLook(now)?.let { wakeBy(maxOf(it, now + ScreenRules.LOOK_EVERY_MS)) }
    }

    private fun takePicture() {
        val due = Any()
        pictureDue = due
        view.picture { look ->
            if (pictureDue !== due) return@picture
            pictureDue = null
            emit(ScreenEvent.Seen(look))
        }
    }

    private fun answer(give: ((ScreenLook?) -> Unit) -> Unit) {
        val waiting = asked.toList()
        asked.clear()
        waiting.forEach(give)
    }
}
