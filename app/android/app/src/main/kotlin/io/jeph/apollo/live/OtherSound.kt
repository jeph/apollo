package io.jeph.apollo.live

/** A video that loads or changes to the next one is silent for a moment. */
private const val ENDS_AFTER_MS = 3_000L

/** Notices the end of a sound that took audio for good. Android doesn't report it. */
internal class OtherSound(
    private val schedule: (delayMs: Long, action: () -> Unit) -> (() -> Unit),
    private val onEnd: () -> Unit
) {
    private var cancelEnd: (() -> Unit)? = null

    fun changed(isPlaying: Boolean) {
        if (isPlaying) return forget()
        if (cancelEnd != null) return
        cancelEnd = schedule(ENDS_AFTER_MS) {
            cancelEnd = null
            onEnd()
        }
    }

    fun forget() {
        cancelEnd?.invoke()
        cancelEnd = null
    }
}
