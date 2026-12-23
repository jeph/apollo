package io.jeph.apollo.speech

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Test

class RecognitionLanguageTest {
    @Test
    fun shouldUseTheInstalledPackForTheDeviceCountry() {
        val actual = languageStatus(
            Locale.forLanguageTag("en-GB"),
            installed = listOf("en-US", "en-GB"),
            downloadable = listOf("en-AU")
        )

        assertEquals(LanguageStatus(Recognition.READY, "en-GB"), actual)
    }

    @Test
    fun shouldOfferTheDeviceCountryEvenWhenAnotherCountryIsInstalled() {
        val actual = languageStatus(
            Locale.forLanguageTag("en-GB"),
            installed = listOf("en-US"),
            downloadable = listOf("en-US", "en-GB")
        )

        assertEquals(LanguageStatus(Recognition.DOWNLOAD, "en-GB"), actual)
    }

    @Test
    fun shouldUseAnInstalledPackWhenTheDeviceCountryHasNone() {
        val actual = languageStatus(
            Locale.forLanguageTag("en-DE"),
            installed = listOf("en-US"),
            downloadable = listOf("en-AU", "en-US")
        )

        assertEquals(LanguageStatus(Recognition.READY, "en-US"), actual)
    }

    @Test
    fun shouldMatchChineseToGooglesNameForMandarin() {
        val actual = languageStatus(
            Locale.forLanguageTag("zh-Hant-HK"),
            installed = emptyList(),
            downloadable = listOf("cmn-Hans-CN", "cmn-Hant-TW")
        )

        assertEquals(LanguageStatus(Recognition.DOWNLOAD, "cmn-Hant-TW"), actual)
    }

    @Test
    fun shouldReportALanguageWithoutAPackAsUnsupported() {
        val actual = languageStatus(
            Locale.forLanguageTag("sw-KE"),
            installed = listOf("en-US"),
            downloadable = listOf("de-DE")
        )

        assertEquals(LanguageStatus(Recognition.UNSUPPORTED, "sw-KE"), actual)
    }
}
