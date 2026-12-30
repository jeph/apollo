package io.jeph.apollo.control

internal enum class TapGesture { TAP, DOUBLE_TAP, LONG_PRESS }

internal enum class ScrollDirection { UP, DOWN, LEFT, RIGHT }

internal enum class AndroidKey { BACK, HOME, RECENTS, ENTER, NOTIFICATIONS, QUICK_SETTINGS }

internal data class PicturePoint(val x: Int, val y: Int)

internal sealed interface TapTarget {
    data class Element(val number: Int) : TapTarget

    data class Point(val point: PicturePoint) : TapTarget
}

internal sealed interface AndroidAction {
    data class OpenApp(val name: String) : AndroidAction

    data class OpenLink(val link: String) : AndroidAction

    data class Tap(val target: TapTarget, val gesture: TapGesture) : AndroidAction

    data class TypeText(
        val text: String,
        val element: Int?,
        val replace: Boolean,
        val submit: Boolean
    ) : AndroidAction

    data class Scroll(val direction: ScrollDirection, val element: Int?) : AndroidAction

    data class Swipe(val from: PicturePoint, val to: PicturePoint, val hold: Boolean) :
        AndroidAction

    /** Without a [target], it is in the middle of the screen. */
    data class Pinch(val target: TapTarget?, val scale: Float, val rotation: Int) : AndroidAction

    data class PressKey(val key: AndroidKey) : AndroidAction

    data class Perform(val element: Int, val name: String, val value: String?) : AndroidAction
}
