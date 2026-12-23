package io.jeph.apollo.speech

import io.jeph.apollo.speech.VoiceGender.FEMALE
import io.jeph.apollo.speech.VoiceGender.MALE
import java.text.Collator
import java.util.Locale

internal enum class VoiceGender { FEMALE, MALE }

// Android does not say who a voice sounds like. These are Google's English voices, each measured
// from its own synthesized speech. Voices that nobody measured stay out.
private val measuredGenders = mapOf(
    "en-au-x-aua-local" to FEMALE,
    "en-au-x-aub-local" to MALE,
    "en-au-x-auc-local" to FEMALE,
    "en-au-x-aud-local" to MALE,
    "en-gb-x-gba-local" to FEMALE,
    "en-gb-x-gbb-local" to MALE,
    "en-gb-x-gbc-local" to FEMALE,
    "en-gb-x-gbd-local" to MALE,
    "en-gb-x-gbg-local" to FEMALE,
    "en-gb-x-rjs-local" to MALE,
    "en-in-x-ena-local" to FEMALE,
    "en-in-x-enc-local" to FEMALE,
    "en-in-x-end-local" to MALE,
    "en-in-x-ene-local" to MALE,
    "en-ng-x-tfn-local" to FEMALE,
    "en-us-x-iob-local" to FEMALE,
    "en-us-x-iog-local" to FEMALE,
    "en-us-x-iol-local" to MALE,
    "en-us-x-iom-local" to MALE,
    "en-us-x-sfg-local" to FEMALE,
    "en-us-x-tpc-local" to FEMALE,
    "en-us-x-tpd-local" to MALE,
    "en-us-x-tpf-local" to FEMALE
)

internal data class SpeechVoice(
    val name: String,
    val locale: Locale,
    val installed: Boolean = true,
    val quality: Int = 0,
    val latency: Int = 0,
    val default: Boolean = false,
    val alias: Boolean = false
) {
    val gender get() = measuredGenders[name]
    val accent: String get() = locale.displayCountry.ifEmpty { locale.displayName }
}

internal fun Collection<SpeechVoice>.choices(device: Locale): List<SpeechVoice> =
    filter { it.locale.language == device.language && !it.alias }
        .sortedWith(
            compareBy<SpeechVoice> { it.locale.country != device.country }
                .thenBy(Collator.getInstance()) { it.accent }
                .thenBy(nullsLast()) { it.gender }
                .thenBy { it.name }
        )

internal fun Collection<SpeechVoice>.forReply(chosen: String?, device: Locale): List<SpeechVoice> {
    val ready = filter { it.installed && it.locale.language == device.language }
    val automatic = ready.maxWithOrNull(
        compareBy(
            { it.locale.country == device.country },
            { it.quality },
            { it.default },
            { -it.latency }
        )
    )
    return listOfNotNull(ready.find { it.name == chosen }, automatic).distinct()
}
