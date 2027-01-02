package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.pilot.Miss
import io.jeph.apollo.pilot.MouseButton

internal sealed interface ComputerKey

/** The key that types this in the keyboard layout in use. */
internal data class CharacterKey(val character: String) : ComputerKey

/** [skydiveNames] are what Skydive calls it on different computers. */
internal enum class SpecialKey(vararg val skydiveNames: String) : ComputerKey {
    ALT("alt", "option"),
    CONTROL("ctrl"),
    META("cmd", "win"),
    SHIFT("shift"),
    FUNCTION("fn"),
    BACKSPACE("backspace"),
    DELETE("delete"),
    DOWN("down"),
    END("end"),
    ENTER("enter"),
    ESCAPE("escape"),
    HOME("home"),
    LEFT("left"),
    PAGE_DOWN("pagedown"),
    PAGE_UP("pageup"),
    RIGHT("right"),
    SPACE("space"),
    TAB("tab"),
    UP("up"),
    F1("f1"),
    F2("f2"),
    F3("f3"),
    F4("f4"),
    F5("f5"),
    F6("f6"),
    F7("f7"),
    F8("f8"),
    F9("f9"),
    F10("f10"),
    F11("f11"),
    F12("f12")
}

internal enum class SystemShortcut(val skydiveName: String) {
    SEARCH("spotlight"),
    ALL_WINDOWS("mission_control"),
    SHOW_DESKTOP("show_desktop"),
    PREVIOUS_DESKTOP("space_left"),
    NEXT_DESKTOP("space_right")
}

/** The real mouse and keyboard. Places are on the display that Skydive sees. */
internal interface ComputerHands {
    /** All of them return null once it is done. */
    suspend fun moveTo(place: ScreenPoint): Miss?

    suspend fun pressButton(button: MouseButton, clickCount: Int): Miss?

    suspend fun releaseButton(button: MouseButton, clickCount: Int): Miss?

    /** Shows what is about so many points further right and down. */
    suspend fun scroll(right: Double, down: Double): Miss?

    suspend fun pressKey(key: ComputerKey): Miss?

    suspend fun releaseKey(key: ComputerKey): Miss?

    suspend fun useShortcut(shortcut: SystemShortcut): Miss?

    suspend fun type(text: String): Miss?

    /** At once, whatever else is still going on. */
    fun releaseAll()
}
