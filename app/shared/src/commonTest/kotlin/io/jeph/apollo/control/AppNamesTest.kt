package io.jeph.apollo.control

import kotlin.test.Test
import kotlin.test.assertEquals

class AppNamesTest {
    private data class App(override val id: String, override val names: List<String>) : NamedApp {
        override val isApollo = false
    }

    private fun app(name: String, id: String = "app.${name.hashCode()}") = App(id, listOf(name))

    private val cafe = app("Café Müller")
    private val decomposed = app("Se\u0301ance")
    private val greek = app("Χάρτες")
    private val japanese = app("カレンダー")
    private val whatsApp = app("Whats\u200bApp")
    private val maps = app("Maps")
    private val mapsGo = app("Maps Go")
    private val photos = app("Google Photos")
    private val workMail = app("Mail", "com.work.mail")
    private val homeMail = app("Mail", "com.home.mail")
    private val calculator = App("/Applications/Calculator.app", listOf("Rechner", "Calculator"))
    private val installed = listOf(
        cafe,
        decomposed,
        greek,
        japanese,
        whatsApp,
        maps,
        mapsGo,
        photos,
        workMail,
        homeMail,
        calculator
    )

    @Test
    fun shouldFindAnAppByTheNamePeopleUse() {
        val expected = mapOf(
            "cafe muller" to cafe,
            "SÉANCE" to decomposed,
            "ΧΑΡΤΕΣ" to greek,
            "ｶﾚﾝﾀﾞｰ" to japanese,
            "whatsapp" to whatsApp,
            "maps" to maps,
            " Maps-Go " to mapsGo,
            "photos" to photos,
            "com.home.mail" to homeMail,
            "calculator" to calculator
        )

        assertEquals(
            expected.mapValues { AppMatch.Found(it.value) },
            expected.mapValues { matchApp(it.key, installed) }
        )
    }

    @Test
    fun shouldTellAppsOfTheSameNameApartByTheirPackages() {
        assertEquals(
            AppMatch.Unclear(listOf("com.work.mail", "com.home.mail")),
            matchApp("mail", installed)
        )
    }

    @Test
    fun shouldSuggestSimilarNamesInsteadOfGuessing() {
        assertEquals(
            listOf(
                AppMatch.Unclear(listOf("Maps", "Maps Go")),
                AppMatch.Unclear(listOf("Rechner")),
                AppMatch.Unclear(emptyList())
            ),
            listOf("Mapz", "Calculater", "🙂").map { matchApp(it, installed) }
        )
    }
}
