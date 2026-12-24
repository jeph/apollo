package io.jeph.apollo.control

import android.text.InputType
import org.junit.Assert.assertEquals
import org.junit.Test

class PasswordInputTest {
    @Test
    fun shouldKnowInputTypesOfPasswords() {
        val text = InputType.TYPE_CLASS_TEXT
        val expected = mapOf(
            (text or InputType.TYPE_TEXT_VARIATION_PASSWORD) to true,
            (text or InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD) to false,
            (text or InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD) to true,
            (InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD) to true,
            (text or InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS) to false,
            (text or InputType.TYPE_TEXT_FLAG_MULTI_LINE) to false,
            InputType.TYPE_CLASS_PHONE to false
        )

        assertEquals(expected, expected.mapValues { isPasswordInput(it.key) })
    }
}
