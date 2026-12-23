package io.jeph.apollo.speech

private const val CHECK_MS = 1000L
private const val MAX_CHECKS = 60

internal interface VoiceCatalog {
    val canDownload: Boolean

    fun voices(reply: (List<SpeechVoice>?) -> Unit)

    fun download(name: String)
}

// Android neither reports progress nor says when a voice has arrived, so this looks again.
internal class VoiceDownload(private val catalog: VoiceCatalog, private val schedule: Schedule) {
    private var session = Any()

    fun request(name: String, reply: (List<SpeechVoice>?) -> Unit) {
        catalog.download(name)
        check(name, if (catalog.canDownload) MAX_CHECKS else 0, reply)
    }

    fun close() {
        session = Any()
    }

    private fun check(name: String, checksLeft: Int, reply: (List<SpeechVoice>?) -> Unit) {
        val started = session
        catalog.voices { voices ->
            val missing = voices.orEmpty().any { it.name == name && !it.installed }
            if (missing && checksLeft > 0) {
                schedule(CHECK_MS) { if (session === started) check(name, checksLeft - 1, reply) }
            } else {
                reply(voices)
            }
        }
    }
}
