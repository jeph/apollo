package io.jeph.apollo.speech

private const val QUIET_MS = 1500L
private const val CANCEL_TIMEOUT_MS = 300L

internal interface Recognizer {
    fun start(listener: Listener)

    fun finish()

    fun cancel()

    fun close()

    interface Listener {
        fun ready()

        fun level(value: Float)

        fun partial(text: String?)

        fun segment(text: String?)

        fun result(text: String?)

        fun failure(reason: ListenFailure)
    }
}

private class Transcript {
    private var settled = ""
    var text = ""
        private set

    fun hear(words: String?): Boolean {
        val whole = "$settled ${words.orEmpty().trim()}".trim()
        val changed = !words.isNullOrBlank() && whole != text
        if (changed) text = whole
        return changed
    }

    fun settle(words: String?): Boolean {
        val changed = hear(words)
        settled = text
        return changed
    }
}

private class Request(val id: Int) {
    val transcript = Transcript()
    var ready = false
    var finishing = false

    fun outcome(): SpeechEvent = if (transcript.text.isEmpty()) {
        SpeechEvent.ListenFailed(id, ListenFailure.SILENCE)
    } else {
        SpeechEvent.Heard(id, transcript.text)
    }
}

internal class SpeechInput(
    private val recognizer: Recognizer,
    schedule: Schedule,
    private val onLevel: (Float) -> Unit,
    private val emit: (SpeechEvent) -> Unit
) {
    private val reports = Reports()
    private val quiet = Timer(schedule)
    private var current: Request? = null

    // A cancelled recognizer still reports the end of its session and sometimes a few more words.
    // The next request waits for the end, then ignores words until the recognizer is ready again.
    private val cancellation = Timer(schedule)

    private val active get() = current.takeIf { !cancellation.running }

    fun listen(id: Int) {
        stop()
        current = Request(id)
        if (!cancellation.running) recognizer.start(reports)
    }

    fun finish() {
        val request = current ?: return
        if (cancellation.running) {
            end(request.outcome())
            return
        }
        request.finishing = true
        quiet.cancel()
        recognizer.finish()
    }

    fun stop() {
        val running = active != null
        current = null
        quiet.cancel()
        if (!running) return
        onLevel(0f)
        cancellation.start(CANCEL_TIMEOUT_MS, ::cancelled)
        recognizer.cancel()
    }

    fun close() {
        current = null
        quiet.cancel()
        cancellation.cancel()
        onLevel(0f)
        recognizer.close()
    }

    private fun heard(request: Request) {
        emit(SpeechEvent.Partial(request.id, request.transcript.text))
        if (request.finishing) return
        quiet.start(QUIET_MS) {
            stop()
            emit(request.outcome())
        }
    }

    private fun end(event: SpeechEvent) {
        current = null
        quiet.cancel()
        onLevel(0f)
        emit(event)
    }

    private fun cancelled() {
        cancellation.cancel()
        if (current != null) recognizer.start(reports)
    }

    private inner class Reports : Recognizer.Listener {
        override fun ready() {
            val request = active ?: return
            request.ready = true
            emit(SpeechEvent.Level(request.id, 0f))
        }

        override fun level(value: Float) {
            val request = active?.takeIf { it.ready } ?: return
            onLevel(value)
            emit(SpeechEvent.Level(request.id, value))
        }

        override fun partial(text: String?) {
            val request = active ?: return
            if (request.ready && request.transcript.hear(text)) heard(request)
        }

        override fun segment(text: String?) {
            val request = active?.takeIf { it.ready } ?: return
            if (request.transcript.settle(text)) heard(request)
        }

        override fun result(text: String?) {
            if (cancellation.running) return cancelled()
            val request = current?.takeIf { it.ready } ?: return
            request.transcript.settle(text)
            end(request.outcome())
        }

        override fun failure(reason: ListenFailure) {
            if (cancellation.running) return cancelled()
            val request = current ?: return
            val nothingMoreHeard = request.finishing || reason == ListenFailure.SILENCE
            end(
                if (nothingMoreHeard) {
                    request.outcome()
                } else {
                    SpeechEvent.ListenFailed(request.id, reason)
                }
            )
        }
    }
}
