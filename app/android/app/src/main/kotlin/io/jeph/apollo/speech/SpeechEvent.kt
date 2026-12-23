package io.jeph.apollo.speech

internal enum class ListenFailure { SILENCE, PERMISSION, LANGUAGE, UNAVAILABLE, FAILED }

internal sealed interface SpeechEvent {
    data class Partial(val id: Int, val text: String) : SpeechEvent

    data class Heard(val id: Int, val text: String) : SpeechEvent

    data class ListenFailed(val id: Int, val reason: ListenFailure) : SpeechEvent

    data class Progress(val id: Int, val start: Int, val end: Int) : SpeechEvent

    data class Spoken(val id: Int) : SpeechEvent

    data class SpeechFailed(val id: Int) : SpeechEvent
}
