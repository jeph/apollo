package io.jeph.apollo.speech

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Test

private val missing = SpeechVoice("en-gb-x-rjs-local", Locale.UK, installed = false)
private val arrived = missing.copy(installed = true)

class VoiceDownloadTest {
    private val timers = ArrayDeque<() -> Unit>()
    private val catalog = FakeCatalog()
    private val download = VoiceDownload(catalog) { _, action -> timers += action }
    private val replies = mutableListOf<List<SpeechVoice>?>()

    @Test
    fun shouldReplyOnceTheVoiceHasArrived() {
        request()
        timers.removeFirst()()
        assertEquals(emptyList<List<SpeechVoice>?>(), replies)

        catalog.voices = listOf(arrived)
        timers.removeFirst()()

        assertEquals(listOf(missing.name), catalog.downloads)
        assertEquals(listOf(listOf(arrived)), replies)
        assertEquals(0, timers.size)
    }

    @Test
    fun shouldGiveUpWhenTheVoiceNeverArrives() {
        request()
        while (timers.isNotEmpty()) timers.removeFirst()()

        assertEquals(listOf(listOf(missing)), replies)
    }

    @Test
    fun shouldNotWaitWithoutANetwork() {
        catalog.canDownload = false
        request()

        assertEquals(listOf(listOf(missing)), replies)
        assertEquals(0, timers.size)
    }

    @Test
    fun shouldReportThatTheVoicesCannotBeRead() {
        catalog.voices = null
        request()

        assertEquals(listOf(null), replies)
    }

    @Test
    fun shouldLeaveTheEngineAloneOnceClosed() {
        request()
        download.close()
        timers.removeFirst()()

        assertEquals(1, catalog.checks)
        assertEquals(emptyList<List<SpeechVoice>?>(), replies)
    }

    @Test
    fun shouldDownloadAgainAfterBeingClosed() {
        request()
        download.close()
        request()
        catalog.voices = listOf(arrived)
        while (timers.isNotEmpty()) timers.removeFirst()()

        assertEquals(listOf(listOf(arrived)), replies)
    }

    private fun request() = download.request(missing.name) { replies += it }
}

private class FakeCatalog : VoiceCatalog {
    override var canDownload = true
    var voices: List<SpeechVoice>? = listOf(missing)
    var checks = 0
    val downloads = mutableListOf<String>()

    override fun voices(reply: (List<SpeechVoice>?) -> Unit) {
        checks += 1
        reply(voices)
    }

    override fun download(name: String) {
        downloads += name
    }
}
