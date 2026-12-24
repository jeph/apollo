package io.jeph.apollo.control

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.InputMethod
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeInfo.AccessibilityAction
import android.view.inputmethod.EditorInfo
import androidx.annotation.RequiresApi
import androidx.core.os.bundleOf
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

private const val LOOK_AGAIN_MS = 100L

private val SENDING_ACTIONS = setOf(
    EditorInfo.IME_ACTION_GO,
    EditorInfo.IME_ACTION_SEARCH,
    EditorInfo.IME_ACTION_SEND,
    EditorInfo.IME_ACTION_DONE
)

/** A text field in another app. Android hides the text of password fields, so it isn't for them. */
@RequiresApi(Build.VERSION_CODES.S)
internal class ServiceField(
    private val service: AccessibilityService,
    private val node: AccessibilityNodeInfo,
    private val reading: CoroutineDispatcher
) : TextField {
    override suspend fun content(): FieldContent? = withContext(reading) {
        if (!node.refresh()) return@withContext null
        FieldContent(
            text = if (node.isShowingHintText) "" else node.text?.toString().orEmpty(),
            start = node.textSelectionStart,
            end = node.textSelectionEnd,
            isFocused = node.isFocused
        )
    }

    override suspend fun focus() {
        if (content()?.isFocused != false) return
        if (!act(AccessibilityAction.ACTION_FOCUS)) act(AccessibilityAction.ACTION_CLICK)
        val _ = await { it.isFocused }
    }

    override suspend fun hasCursor(): Boolean = withContext(reading) {
        node.refresh() && node.isFocused && node.window?.isFocused == true
    }

    override suspend fun set(text: TypedText): Boolean {
        val argument = AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE
        val isSet = act(AccessibilityAction.ACTION_SET_TEXT, bundleOf(argument to text.text))
        if (isSet && text.cursor < text.text.length) {
            act(
                AccessibilityAction.ACTION_SET_SELECTION,
                bundleOf(
                    AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT to text.cursor,
                    AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT to text.cursor
                )
            )
        }
        return isSet
    }

    override suspend fun submit(): Boolean = act(AccessibilityAction.ACTION_IME_ENTER)

    override fun keyboard(): FieldKeyboard? =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) null else connectedKeyboard()

    override suspend fun awaitText(isExpected: (String) -> Boolean): Boolean =
        await { isExpected(it.text) }

    private suspend fun await(isExpected: (FieldContent) -> Boolean): Boolean {
        repeat((ControlTiming.TEXT_ARRIVES_MS / LOOK_AGAIN_MS).toInt()) {
            if (content()?.let(isExpected) == true) return true
            delay(LOOK_AGAIN_MS)
        }
        return false
    }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun connectedKeyboard(): FieldKeyboard? {
        val method = service.inputMethod
        val editor = method?.currentInputEditorInfo?.takeIf { it.packageName == node.packageName }
        val input = method?.currentInputConnection
        return if (editor == null || input == null) null else ServiceKeyboard(input, editor)
    }

    private suspend fun act(action: AccessibilityAction, arguments: Bundle? = null): Boolean =
        withContext(reading) { node.performAction(action.id, arguments) }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private class ServiceKeyboard(
    private val input: InputMethod.AccessibilityInputConnection,
    private val editor: EditorInfo
) : FieldKeyboard {
    override val isForPassword get() = isPasswordInput(editor.inputType)

    override fun enter(text: String, replacedLength: Int?) {
        if (replacedLength != null) input.setSelection(0, replacedLength)
        input.commitText(text, 1, null)
    }

    override fun send() {
        val action = editor.imeOptions and EditorInfo.IME_MASK_ACTION
        val isSending = action in SENDING_ACTIONS &&
            editor.imeOptions and EditorInfo.IME_FLAG_NO_ENTER_ACTION == 0
        if (isSending) {
            input.performEditorAction(action)
        } else {
            input.sendKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_ENTER))
            input.sendKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_ENTER))
        }
    }
}
