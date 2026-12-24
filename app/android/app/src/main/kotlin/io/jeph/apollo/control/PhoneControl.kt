package io.jeph.apollo.control

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** Controls the phone for one task at a time. Everything runs on the thread of [scope]. */
internal class PhoneControl(private val scope: CoroutineScope, private val tools: ControlTools) {
    private val ports = tools.ports
    private val endedTasks = mutableMapOf<String, PhoneError>()
    private val requests = mutableListOf<Request>()
    private var task: String? = null
    private var session: Session? = null
    private var latest: Job? = null
    private var resting: Job? = null
    private val cover = PillCover(scope, ports.display) { session?.show() }

    val pictures = PictureTaker(scope, tools)

    fun perform(order: ControlOrder, reply: (PhoneOutcome) -> Unit) {
        if (!ports.presence.isAway) finish(PhoneError.CLOSED, order.task)
        endedTasks[order.task]?.let { return reply(PhoneOutcome.Refused(it)) }
        val session = enter(order.task) ?: Session().also { session = it }
        val request = Request(isLook = false) { error -> reply(PhoneOutcome.Refused(error)) }
        start(request) { previous ->
            val turn = SessionTurn(session, request)
            val outcome = ActionRun(tools, order, turn).outcome {
                previous?.join()
                session.show()
            }
            request.finish { reply(outcome) }
            if ((outcome as? PhoneOutcome.Refused)?.error == PhoneError.CLOSED) {
                finish(PhoneError.CLOSED, order.task)
            }
        }
    }

    /** Reads the screen, and keeps the overlay out of the picture that Dart takes with it. */
    fun describe(task: String, reply: (ScreenDescription?) -> Unit) {
        if (!ports.presence.isAway) finish(PhoneError.CLOSED, task)
        if (task in endedTasks) return reply(null)
        val _ = enter(task)
        val listing = tools.seen.startListing()
        val isFree = requests.isEmpty()
        if (isFree) coverPicture()
        val request = Request(isLook = true) { reply(null) }
        start(request) { previous ->
            previous?.join()
            if (!isFree) coverPicture()
            val sight = listing.look()
            val isReadable = ports.presence.isAway && sight.screen.packageName != null
            val description = if (isReadable) tools.seen.share(sight) else null
            request.finish { reply(description) }
        }
    }

    fun onPicture(step: PictureStep) {
        when (step) {
            PictureStep.STARTED -> {
                tools.seen.startPicture()
                if (requests.all { it.isLook }) ports.display.stepAside()
            }

            PictureStep.TAKEN -> Unit

            PictureStep.FAILED -> tools.seen.losePicture()
        }
        cover.takingPicture(step == PictureStep.STARTED)
    }

    private fun coverPicture() {
        if (!pictures.isReady) cover.awaitPicture()
    }

    /** Ends control for good until the user asks something new, also after a mere look. */
    fun finish(error: PhoneError, task: String? = this.task) {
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
    fun end(error: PhoneError = PhoneError.CLOSED) {
        val ended = requests.toList()
        requests.clear()
        session = null
        cover.lift()
        resting?.cancel()
        ended.forEach { it.job?.cancel() }
        tools.seen.forget()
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

    private inner class Request(
        val isLook: Boolean,
        private val onAbandoned: (PhoneError) -> Unit
    ) {
        var job: Job? = null
        var hasBegun = false

        fun abandon(error: PhoneError) =
            onAbandoned(if (hasBegun) PhoneError.INTERRUPTED else error)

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
            cover.lift()
            val step = step
            when {
                paused.value -> ports.display.showPaused()
                step != null -> ports.display.showStep(step)
            }
        }

        fun pause() {
            if (paused.value) return
            paused.value = true
            if (!cover.isOn) show()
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
