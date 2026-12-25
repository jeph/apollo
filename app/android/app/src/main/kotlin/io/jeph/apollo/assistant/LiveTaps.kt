package io.jeph.apollo.assistant

/** What the user did with the bubble during a Live call. Dart decides what it means. */
internal enum class BubbleGesture(val wireName: String) {
    TAP("tap"),
    DOUBLE_TAP("doubleTap"),
    DROP("drop"),
    SHARE_SCREEN("shareScreen"),
    STOP_SHARING("stopSharing")
}

/** Reports the first tap at once, and the second one of a double tap as such. */
internal class LiveTaps(private val doubleTapMs: Int, private val longPressMs: () -> Int) {
    private var lastTap: Long? = null

    /** Someone who holds the bubble and lets go without moving it changed their mind. */
    fun gesture(pressed: Long, released: Long): BubbleGesture? {
        val gesture = when {
            released - pressed >= longPressMs() -> null
            lastTap?.let { pressed - it <= doubleTapMs } == true -> BubbleGesture.DOUBLE_TAP
            else -> BubbleGesture.TAP
        }
        lastTap = released.takeIf { gesture == BubbleGesture.TAP }
        return gesture
    }
}
