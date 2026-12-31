package io.jeph.apollo.pilot

import android.accessibilityservice.AccessibilityService
import android.os.SystemClock
import android.view.KeyCharacterMap
import android.view.KeyEvent
import io.jeph.apollo.control.ServiceKeyboard

private val KEY_CODES = mapOf(
    "backspace" to KeyEvent.KEYCODE_DEL,
    "delete" to KeyEvent.KEYCODE_FORWARD_DEL,
    "down" to KeyEvent.KEYCODE_DPAD_DOWN,
    "end" to KeyEvent.KEYCODE_MOVE_END,
    "enter" to KeyEvent.KEYCODE_ENTER,
    "home" to KeyEvent.KEYCODE_MOVE_HOME,
    "left" to KeyEvent.KEYCODE_DPAD_LEFT,
    "right" to KeyEvent.KEYCODE_DPAD_RIGHT,
    "tab" to KeyEvent.KEYCODE_TAB,
    "up" to KeyEvent.KEYCODE_DPAD_UP
)

/** Presses keys in the text field that has the cursor. */
internal class FieldKeystrokes(private val service: AccessibilityService) : Keystrokes {
    override fun press(key: String, held: Set<String>): Boolean {
        val input = service.inputMethod?.currentInputConnection
        val code = KEY_CODES[key] ?: characterCode(key)
        if (input == null || code == null) return false
        val state = held.fold(0) { state, modifier -> state or modifier.metaState }
        val at = SystemClock.uptimeMillis()
        listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP).forEach { action ->
            input.sendKeyEvent(KeyEvent(at, at, action, code, 0, state))
        }
        return true
    }

    override fun type(text: String) = withKeyboard { enter(text, replacedLength = null) }

    override fun enter() = withKeyboard { send() }

    private inline fun withKeyboard(use: ServiceKeyboard.() -> Unit): Boolean {
        val editor = service.inputMethod?.currentInputEditorInfo
        val input = service.inputMethod?.currentInputConnection
        if (editor == null || input == null) return false
        ServiceKeyboard(input, editor).use()
        return true
    }

    private fun characterCode(key: String): Int? = key.singleOrNull()?.let { character ->
        KeyCharacterMap.load(KeyCharacterMap.VIRTUAL_KEYBOARD)
            .getEvents(charArrayOf(character.lowercaseChar()))
            ?.firstOrNull()?.keyCode
    }
}

private val String.metaState
    get() = when (this) {
        "ctrl" -> KeyEvent.META_CTRL_ON or KeyEvent.META_CTRL_LEFT_ON
        "shift" -> KeyEvent.META_SHIFT_ON or KeyEvent.META_SHIFT_LEFT_ON
        else -> 0
    }
