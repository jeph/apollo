package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class AppNamesTest {
    private fun app(label: String, packageName: String = "app.${label.hashCode()}") =
        InstalledApp(ControlledApp(packageName, label), "Main")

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
        homeMail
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
            "com.home.mail" to homeMail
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
            listOf(AppMatch.Unclear(listOf("Maps", "Maps Go")), AppMatch.Unclear(emptyList())),
            listOf("Mapz", "🙂").map { matchApp(it, installed) }
        )
    }
}
