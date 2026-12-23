package io.jeph.apollo.speech

private const val START_GRACE_MS = 3000L
private const val STALL_MS = 60_000L

internal interface LanguagePacks {
    fun status(reply: (LanguageStatus) -> Unit)

    fun download(tag: String, listener: Listener)

    interface Listener {
        fun progress()

        fun ended()
    }
}

internal class LanguageDownload(private val packs: LanguagePacks, schedule: Schedule) :
    LanguagePacks.Listener {
    private val waiting = mutableListOf<(LanguageStatus) -> Unit>()
    private val giveUp = Timer(schedule)
    private var running = false

    fun request(reply: (LanguageStatus) -> Unit) {
        waiting += reply
        if (running) return
        giveUp.cancel()
        packs.status(::start)
    }

    // Android reports a refusal, but nothing when the user leaves its dialog for another app.
    fun userReturned() {
        if (waiting.isNotEmpty() && !running) giveUp.start(START_GRACE_MS, ::ended)
    }

    fun close() {
        waiting.clear()
        giveUp.cancel()
        running = false
    }

    override fun progress() {
        if (waiting.isEmpty()) return
        running = true
        giveUp.start(STALL_MS, ::ended)
    }

    override fun ended() {
        running = false
        giveUp.cancel()
        if (waiting.isNotEmpty()) packs.status(::answer)
    }

    private fun start(status: LanguageStatus) {
        when {
            waiting.isEmpty() -> Unit
            status.recognition == Recognition.DOWNLOAD -> packs.download(status.tag, this)
            else -> answer(status)
        }
    }

    private fun answer(status: LanguageStatus) {
        val replies = waiting.toList()
        waiting.clear()
        replies.forEach { it(status) }
    }
}
