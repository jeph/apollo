package io.jeph.apollo.control

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

private val NOTHING_TYPED = Attempt.Refused(
    "The field doesn't take text this way and doesn't have the cursor, so nothing was typed."
)

private class FakeField(
    private val takesSetText: Boolean = true,
    private val submitsItself: Boolean = true,
    private val hasCursor: Boolean = true,
    private val isKeyboardForPassword: Boolean = false
) : TextField {
    val keyboardInput = mutableListOf<String>()
    var text = ""
        private set
    var submitted: String? = null
        private set

    override suspend fun content() = FieldContent(text, text.length, text.length, isFocused = true)

    override suspend fun hasCursor() = hasCursor

    override suspend fun focus() = Unit

    override suspend fun set(text: TypedText): Boolean {
        if (takesSetText) this.text = text.text
        return true
    }

    override suspend fun submit(): Boolean {
        if (submitsItself) submitted = text
        return submitsItself
    }

    override fun keyboard() = object : FieldKeyboard {
        override val isForPassword = isKeyboardForPassword

        override fun enter(text: String, replacedLength: Int?) {
            keyboardInput += text
            if (hasCursor) this@FakeField.text = text
        }

        override fun send() {
            keyboardInput += "Enter"
            if (hasCursor) submitted = text
        }
    }

    override suspend fun awaitText(isExpected: (String) -> Boolean) = isExpected(text)
}

class TextFieldTest {
    private val action =
        AndroidAction.TypeText("hello", element = null, replace = false, submit = true)
    private val result = TypedText("hello", cursor = 5)

    @Test
    fun shouldFallBackToTheKeyboardWhenAFieldIgnoresItsNewText() = runTest {
        val field = FakeField(takesSetText = false)

        val attempt = field.type(action, result)

        assertEquals(Attempt.Done to "hello", attempt to field.submitted)
    }

    @Test
    fun shouldNotTypeWithTheKeyboardWhenTheCursorIsInADialogAboveTheField() = runTest {
        val field = FakeField(takesSetText = false, hasCursor = false)

        val attempt = field.type(action, result)

        assertEquals(NOTHING_TYPED to emptyList<String>(), attempt to field.keyboardInput)
    }

    @Test
    fun shouldNotTypeWithTheKeyboardOfAPasswordField() = runTest {
        val field = FakeField(takesSetText = false, isKeyboardForPassword = true)

        val attempt = field.type(action, result)

        assertEquals(NOTHING_TYPED to emptyList<String>(), attempt to field.keyboardInput)
    }

    @Test
    fun shouldSubmitWithTheKeyboardWhenAFieldCannotDoItItself() = runTest {
        val field = FakeField(submitsItself = false)

        val attempt = field.type(action, result)

        assertEquals(Attempt.Done to "hello", attempt to field.submitted)
    }

    @Test
    fun shouldTellThatTheTextStaysUnsentWhenTheCursorIsInAnotherField() = runTest {
        val field = FakeField(submitsItself = false, hasCursor = false)

        val attempt = field.type(action, result)

        assertEquals(
            Attempt.Refused("The text is in the field, but it was not sent.") to "hello",
            attempt to field.text
        )
        assertEquals(emptyList<String>(), field.keyboardInput)
    }
}
