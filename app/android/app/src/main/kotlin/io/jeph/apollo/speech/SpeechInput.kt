package io.jeph.apollo.speech

private const val QUIET_MS = 1500L
private const val CANCEL_TIMEOUT_MS = 300L

internal interface Recognizer {
    fun start(listener: Listener, cancelEcho: Boolean)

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
    val isSettled get() = text == settled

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

    fun keep(words: String) {
        settled = words
        text = words
    }
}

private class Request(val id: Int, reply: SpokenReply?) {
    val interruption = reply?.let(::Interruption)
    val transcript = Transcript()
    var ready = false
    var finishing = false

    val text get() = interruption?.userWords(transcript.text) ?: transcript.text

    fun outcome(): SpeechEvent {
        val text = text
        val nothingToSend = text.isEmpty() || interruption?.onlyStops(text) == true
        return if (nothingToSend) {
            SpeechEvent.ListenFailed(id, ListenFailure.SILENCE)
        } else {
            SpeechEvent.Heard(id, text)
        }
    }
}

internal class SpeechInput(
    private val recognizer: Recognizer,
    schedule: Schedule,
    private val onLevel: (Float) -> Unit,
    private val onInterrupted: () -> Unit,
    private val emit: (SpeechEvent) -> Unit
) {
    private val reports = Reports()
    private val quiet = Timer(schedule)
    private var current: Request? = null

    // A cancelled recognizer still reports the end of its session and sometimes a few more words.
    // The next request waits for the end, then ignores words until the recognizer is ready again.
    private val cancellation = Timer(schedule)

    private val active get() = current.takeIf { !cancellation.running }

    /** Reports nothing until the user talks over [reply], if there is one. */
    fun listen(id: Int, reply: SpokenReply? = null) {
        stop()
        val request = Request(id, reply)
        current = request
        if (!cancellation.running) start(request)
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

    private fun start(request: Request) =
        recognizer.start(reports, cancelEcho = request.interruption != null)

    private fun heard(request: Request) {
        if (onlyReplyHeard(request)) return
        emit(SpeechEvent.Partial(request.id, request.text))
        if (request.finishing) return
        quiet.start(QUIET_MS) {
            stop()
            emit(request.outcome())
        }
    }

    private fun onlyReplyHeard(request: Request): Boolean {
        val interruption = request.interruption?.takeIf { !it.started } ?: return false
        val interrupted = interruption.hear(request.transcript.text)
        if (interrupted) {
            onInterrupted()
        } else {
            quiet.start(QUIET_MS) {
                // The recognizer repeats an unsettled phrase from its first word.
                if (request.transcript.isSettled) interruption.forget()
                request.transcript.keep("")
            }
        }
        return !interrupted
    }

    private fun end(event: SpeechEvent) {
        current = null
        quiet.cancel()
        onLevel(0f)
        emit(event)
    }

    private fun cancelled() {
        cancellation.cancel()
        current?.let(::start)
    }

    private inner class Reports : Recognizer.Listener {
        override fun ready() {
            active?.ready = true
        }

        override fun level(value: Float) {
            val request = active ?: return
            if (request.interruption?.started != false) onLevel(value)
        }

        override fun partial(text: String?) {
            val request = active ?: return
            if (request.ready && request.transcript.hear(text)) heard(request)
        }

        override fun segment(text: String?) {
            val request = active?.takeIf { it.ready } ?: return
            if (request.transcript.settle(text)) heard(request)
            val interruption = request.interruption?.takeIf { !it.started } ?: return
            request.transcript.keep(interruption.withoutEcho(request.transcript.text))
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
