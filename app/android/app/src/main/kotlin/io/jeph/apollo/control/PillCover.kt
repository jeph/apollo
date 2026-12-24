package io.jeph.apollo.control

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Keeps the pill out of pictures of the screen, and no longer than they take. */
internal class PillCover(
    private val scope: CoroutineScope,
    private val display: ControlDisplay,
    private val onLifted: () -> Unit
) {
    private var isTakingPicture = false
    private var awaitingPicture: Job? = null
    val isOn get() = isTakingPicture || awaitingPicture?.isActive == true

    fun awaitPicture() {
        lift()
        display.stepAside()
        awaitingPicture = scope.launch {
            delay(ControlTiming.PICTURE_STARTS_MS)
            if (!isTakingPicture) onLifted()
        }
    }

    fun takingPicture(isTaking: Boolean) {
        isTakingPicture = isTaking
        lift()
        if (!isTaking) onLifted()
    }

    fun lift() {
        awaitingPicture?.cancel()
        awaitingPicture = null
    }
}
