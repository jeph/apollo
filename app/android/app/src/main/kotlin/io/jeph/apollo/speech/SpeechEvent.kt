package io.jeph.apollo.speech

internal enum class ListenFailure { SILENCE, PERMISSION, LANGUAGE, UNAVAILABLE, FAILED }

internal sealed interface SpeechEvent {
    /** How loud it is, from 0 to 1. The first one means that the microphone is on. */
    data class Level(val id: Int, val value: Float) : SpeechEvent

    data class Partial(val id: Int, val text: String) : SpeechEvent

    data class Heard(val id: Int, val text: String) : SpeechEvent

    data class ListenFailed(val id: Int, val reason: ListenFailure) : SpeechEvent

    data class Progress(val id: Int, val start: Int, val end: Int) : SpeechEvent

    data class Spoken(val id: Int) : SpeechEvent

    data class SpeechFailed(val id: Int) : SpeechEvent
}
