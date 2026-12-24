package io.jeph.apollo.control

internal enum class TapGesture { TAP, DOUBLE_TAP, LONG_PRESS }

internal enum class ScrollDirection { UP, DOWN, LEFT, RIGHT }

internal enum class PhoneKey { BACK, HOME, RECENTS, ENTER, NOTIFICATIONS, QUICK_SETTINGS }

internal data class PicturePoint(val x: Int, val y: Int)

internal sealed interface TapTarget {
    data class Element(val number: Int) : TapTarget

    data class Point(val point: PicturePoint) : TapTarget
}

internal sealed interface PhoneAction {
    data class OpenApp(val name: String) : PhoneAction

    data class OpenLink(val link: String) : PhoneAction

    data class Tap(val target: TapTarget, val gesture: TapGesture) : PhoneAction

    data class TypeText(
        val text: String,
        val element: Int?,
        val replace: Boolean,
        val submit: Boolean
    ) : PhoneAction

    data class Scroll(val direction: ScrollDirection, val element: Int?) : PhoneAction

    data class Swipe(val from: PicturePoint, val to: PicturePoint, val hold: Boolean) : PhoneAction

    data class PressKey(val key: PhoneKey) : PhoneAction

    data class Perform(val element: Int, val name: String, val value: String?) : PhoneAction
}
