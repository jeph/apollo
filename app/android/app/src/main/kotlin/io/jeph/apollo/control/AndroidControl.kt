package io.jeph.apollo.control

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

private const val LOOKING = "Looking at the screen"

/** Controls the device for one task at a time. Everything runs on the thread of [scope]. */
internal class AndroidControl(private val scope: CoroutineScope, private val tools: ControlTools) {
    private val ports = tools.ports
    private val endedTasks = mutableMapOf<String, AndroidControlError>()
    private val requests = mutableListOf<Request>()
    private var task: String? = null
    private var session: Session? = null
    private var latest: Job? = null
    private var resting: Job? = null

    val pictures = PictureTaker(scope, tools)

    fun perform(order: ControlOrder, reply: (ControlOutcome) -> Unit) {
        if (!ports.presence.isAway) finish(AndroidControlError.CLOSED, order.task)
        endedTasks[order.task]?.let { return reply(ControlOutcome.Refused(it)) }
        val session = enter(order.task) ?: Session().also { session = it }
        val request = Request { error -> reply(ControlOutcome.Refused(error)) }
        start(request) { previous ->
            val turn = SessionTurn(session, request)
            val outcome = ActionRun(tools, order, turn).outcome {
                previous?.join()
                session.show()
            }
            request.finish { reply(outcome) }
            if ((outcome as? ControlOutcome.Refused)?.error == AndroidControlError.CLOSED) {
                finish(AndroidControlError.CLOSED, order.task)
            }
        }
    }

    fun describe(task: String, reply: (ScreenDescription?) -> Unit) {
        if (!ports.presence.isAway) finish(AndroidControlError.CLOSED, task)
        if (task in endedTasks) return reply(null)
        enter(task)?.look()
        val listing = tools.seen.startListing()
        val request = Request { reply(null) }
        start(request) { previous ->
            previous?.join()
            val sight = listing.look()
            val isReadable = ports.presence.isAway && sight.screen.packageName != null
            val description = if (isReadable) tools.seen.share(sight) else null
            // With a picture, the glow has to wait until it is taken.
            if (isReadable && !listing.isPictured) ports.marks.glow()
            request.finish { reply(description) }
        }
    }

    /** Ends control for good until the user asks something new, also after a mere look. */
    fun finish(error: AndroidControlError, task: String? = this.task) {
        if (task != null) {
            val _ = endedTasks.putIfAbsent(task, error)
        }
        end(error)
    }

    fun resume() {
        session?.resume()
    }

    fun userTouched() {
        tools.seen.touched()
        session?.pause()
    }

    /** Nothing that was asked for before does anything after this. */
    fun end(error: AndroidControlError = AndroidControlError.CLOSED) {
        val ended = requests.toList()
        requests.clear()
        session = null
        resting?.cancel()
        ended.forEach { it.job.cancel() }
        tools.seen.forget()
        ports.marks.finish(isDone = false)
        ports.display.hide()
        watch(false)
        ended.forEach { it.abandon(error) }
    }

    /** Leaves the session of another task, and returns the one of this task if there is one. */
    private fun enter(task: String): Session? {
        if (this.task != task) end()
        this.task = task
        return session
    }

    private fun start(request: Request, work: suspend (previous: Job?) -> Unit) {
        val previous = latest
        val job = scope.launch(start = CoroutineStart.LAZY) { work(previous) }
        request.job = job
        requests += request
        latest = job
        resting?.cancel()
        watch(true)
        val _ = job.start()
    }

    private fun watch(on: Boolean) {
        pictures.watchForControl(on)
        ports.display.watchTouches(on)
    }

    private inner class Request(private val onAbandoned: (AndroidControlError) -> Unit) {
        lateinit var job: Job
        var hasBegun = false

        fun abandon(error: AndroidControlError) =
            onAbandoned(if (hasBegun) AndroidControlError.INTERRUPTED else error)

        fun finish(answer: () -> Unit) {
            if (!requests.remove(this)) return
            if (session == null && requests.isEmpty()) rest()
            answer()
        }

        /** Until Hermes acts on what it saw, touches of the user may change it. */
        private fun rest() {
            if (tools.seen.isEmpty) return watch(false)
            resting = scope.launch {
                delay(ControlTiming.LOOK_LASTS_MS)
                end()
            }
        }
    }

    private inner class Session {
        val paused = MutableStateFlow(false)
        var step: String? = null

        fun show() {
            val step = step
            when {
                paused.value -> ports.display.showPaused()
                step != null -> ports.display.showStep(step)
            }
        }

        fun look() {
            step = LOOKING
            show()
        }

        fun pause() {
            if (paused.value) return
            paused.value = true
            ports.marks.finish(isDone = false)
            show()
        }

        fun resume() {
            paused.value = false
            show()
        }
    }

    private inner class SessionTurn(private val session: Session, private val request: Request) :
        Turn {
        override val isPaused get() = session.paused.value
        override val hasBegun get() = request.hasBegun

        override suspend fun awaitResume() {
            val _ = session.paused.first { !it }
        }

        override fun showStep(text: String) {
            session.step = text
            session.show()
        }

        override fun begin() {
            request.hasBegun = true
        }

        override fun disturbed() = userTouched()
    }
}
