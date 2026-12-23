package io.jeph.apollo.speech

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Test

private const val BRITISH = "en-gb-x-rjs-local"
private const val AMERICAN = "en-us-x-iog-local"
private const val GERMAN = "de-de-x-deb-local"

class SpeechVoiceTest {
    @Test
    fun shouldOfferThePhonesAccentFirstAndTheOthersByName() {
        val voices = listOf(
            voice(AMERICAN, "en-US"),
            voice(BRITISH, "en-GB"),
            voice("en-au-x-aub-local", "en-AU"),
            voice("en-au-x-aua-local", "en-AU")
        )

        assertEquals(
            listOf(BRITISH, "en-au-x-aua-local", "en-au-x-aub-local", AMERICAN),
            voices.choices(Locale.UK).map { it.name }
        )
    }

    @Test
    fun shouldKeepVoicesThatSoundAlikeTogetherAndUnknownOnesLast() {
        val voices = listOf(
            voice("en-gb-new", "en-GB"),
            voice("en-gb-x-gbb-local", "en-GB"),
            voice("en-gb-x-gbc-local", "en-GB"),
            voice("en-gb-x-gbd-local", "en-GB")
        )

        assertEquals(
            listOf(
                "en-gb-x-gbc-local",
                "en-gb-x-gbb-local",
                "en-gb-x-gbd-local",
                "en-gb-new"
            ),
            voices.choices(Locale.US).map { it.name }
        )
    }

    @Test
    fun shouldNotOfferOtherLanguagesOrASecondNameForTheSameVoice() {
        val voices = listOf(
            voice("en-US-language", "en-US").copy(alias = true),
            voice(AMERICAN, "en-US"),
            voice(GERMAN, "de-DE")
        )

        assertEquals(listOf(AMERICAN), voices.choices(Locale.US).map { it.name })
    }

    @Test
    fun shouldNameTheRegionWhenAnAccentHasNoCountry() {
        assertEquals("English", voice("en-voice", "en").accent)
    }

    @Test
    fun shouldTryTheChosenVoiceBeforeTheAutomaticOne() {
        val voices = listOf(voice(AMERICAN, "en-US"), voice(BRITISH, "en-GB"))

        assertEquals(listOf(BRITISH, AMERICAN), voices.replyNames(BRITISH))
    }

    @Test
    fun shouldUseTheAutomaticVoiceWhenTheChosenOneIsGone() {
        val voices = listOf(voice(AMERICAN, "en-US"))

        assertEquals(listOf(AMERICAN), voices.replyNames(BRITISH))
    }

    @Test
    fun shouldUseTheAutomaticVoiceWhileTheChosenOneIsNotDownloaded() {
        val voices = listOf(
            voice(AMERICAN, "en-US"),
            voice(BRITISH, "en-GB").copy(installed = false)
        )

        assertEquals(listOf(AMERICAN), voices.replyNames(BRITISH))
    }

    @Test
    fun shouldUseTheAutomaticVoiceAfterThePhoneChangedLanguage() {
        val voices = listOf(voice(AMERICAN, "en-US"), voice(GERMAN, "de-DE"))

        assertEquals(listOf(AMERICAN), voices.replyNames(GERMAN))
    }

    @Test
    fun shouldPreferThePhonesAccentOverABetterVoiceWhenAutomatic() {
        val voices = listOf(
            voice(BRITISH, "en-GB").copy(quality = 500),
            voice(AMERICAN, "en-US").copy(quality = 400)
        )

        assertEquals(listOf(AMERICAN), voices.replyNames(chosen = null))
    }

    private fun List<SpeechVoice>.replyNames(chosen: String?) =
        forReply(chosen, Locale.US).map { it.name }

    private fun voice(name: String, tag: String) = SpeechVoice(name, Locale.forLanguageTag(tag))
}
