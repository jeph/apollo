package io.jeph.apollo.speech

import org.junit.Assert.assertEquals
import org.junit.Test

class LanguageDownloadTest {
    private val timers = mutableListOf<() -> Unit>()
    private val packs = FakePacks()
    private val download = LanguageDownload(packs) { _, action -> timers += action }
    private val replies = mutableListOf<Recognition>()

    @Test
    fun shouldReplyWithTheStatusWhenTheDownloadEnds() {
        request()
        packs.recognition = Recognition.READY
        packs.listener.ended()

        assertEquals(listOf(Recognition.READY), replies)
    }

    @Test
    fun shouldReplyToEveryoneWhenARunningDownloadEnds() {
        request()
        packs.listener.progress()
        request()
        packs.recognition = Recognition.READY
        packs.listener.ended()

        assertEquals(1, packs.downloads)
        assertEquals(listOf(Recognition.READY, Recognition.READY), replies)
    }

    @Test
    fun shouldReplyAndAllowAnotherTryWhenTheDownloadStalls() {
        request()
        packs.listener.progress()
        timers.last()()
        request()

        assertEquals(listOf(Recognition.DOWNLOAD), replies)
        assertEquals(2, packs.downloads)
    }

    @Test
    fun shouldReplyWhenTheUserReturnsWithoutStartingTheDownload() {
        request()
        download.userReturned()
        timers.last()()

        assertEquals(listOf(Recognition.DOWNLOAD), replies)
    }

    @Test
    fun shouldLeaveTheRecognizerAloneOnceClosed() {
        request()
        packs.listener.progress()
        download.close()
        packs.listener.progress()
        packs.listener.ended()
        timers.forEach { it() }

        assertEquals(1, packs.checks)
        assertEquals(emptyList<Recognition>(), replies)
    }

    private fun request() = download.request { replies += it.recognition }
}

private class FakePacks : LanguagePacks {
    var recognition = Recognition.DOWNLOAD
    var checks = 0
    var downloads = 0
    lateinit var listener: LanguagePacks.Listener

    override fun status(reply: (LanguageStatus) -> Unit) {
        checks += 1
        reply(LanguageStatus(recognition, "en-US"))
    }

    override fun download(tag: String, listener: LanguagePacks.Listener) {
        downloads += 1
        this.listener = listener
    }
}
