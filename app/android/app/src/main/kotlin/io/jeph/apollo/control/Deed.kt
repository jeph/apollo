package io.jeph.apollo.control

internal enum class TouchManner {
    TAP,
    DOUBLE_TAP,
    LONG_PRESS,
    SWIPE,

    /** Rests before it lets go, so that what it moves stops at once. */
    GLIDE,
    DRAG
}

/** One thing to do on the device, with everything that is needed to do it. */
internal sealed interface Deed {
    /** Without an [app], Android lets the user choose one for the [link]. */
    data class Launch(val app: InstalledApp?, val link: SafeLink?) : Deed

    data class Click(val element: ScreenElement) : Deed

    data class LongClick(val element: ScreenElement) : Deed

    data class Act(val element: ScreenElement, val actionId: Int, val progress: Float? = null) :
        Deed

    data class Touch(val from: ScreenPoint, val to: ScreenPoint, val manner: TouchManner) : Deed

    /** Each finger goes through its places at the same time as the other. */
    data class Pinch(val fingers: List<List<ScreenPoint>>) : Deed

    data class Type(
        val field: ScreenElement,
        val wanted: AndroidAction.TypeText,
        val result: TypedText
    ) : Deed

    data class Submit(val field: ScreenElement) : Deed

    data class Press(val key: AndroidKey) : Deed
}

/** Where fingers come down. */
internal val Deed.fingertips: List<ScreenPoint>
    get() = when (this) {
        is Deed.Touch -> listOf(from)
        is Deed.Pinch -> fingers.map { it.first() }
        else -> emptyList()
    }

internal sealed interface Attempt {
    data object Done : Attempt

    data class Refused(val detail: String) : Attempt

    data class Unsure(val detail: String) : Attempt

    /** The user touched the screen meanwhile, so the gesture may have ended early. */
    data object Disturbed : Attempt
}
