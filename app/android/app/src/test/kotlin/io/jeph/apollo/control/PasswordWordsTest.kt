package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class PasswordWordsTest {
    private fun missed(vararg wording: String) = wording.filterNot(PASSWORD_WORDS::matches)

    @Test
    fun shouldRecogniseTheNamesOfPasswordFieldsInManyLanguages() {
        assertEquals(
            emptyList<String>(),
            missed(
                "Password",
                "Enter your passcode",
                "Passwort eingeben",
                "Mot de passe",
                "Contraseña",
                "Şifreniz",
                "Введите пароль",
                "请输入密码",
                "パスワードを入力",
                "비밀번호"
            )
        )
    }

    @Test
    fun shouldSeeThroughCaseAccentsAndHiddenCharacters() {
        assertEquals(
            emptyList<String>(),
            missed(
                "PASSWORD",
                "Pass\u200Bword",
                "Ｐａｓｓｗｏｒｄ",
                "CONTRASEN\u0303A",
                "ŞİFRE",
                "  →Password!  "
            )
        )
    }

    @Test
    fun shouldNotTakeOtherFieldsForPasswordFields() {
        val others = listOf("Passport number", "Username", "Passwordless", "Message", "")

        assertEquals(others, missed(*others.toTypedArray()))
    }
}
