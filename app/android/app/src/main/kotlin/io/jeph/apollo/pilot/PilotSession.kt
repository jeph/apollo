package io.jeph.apollo.pilot

import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.view.WindowManager
import io.jeph.apollo.control.ControlledPhone
import io.jeph.apollo.control.Pace
import io.jeph.apollo.control.toScreenArea
import io.jeph.apollo.overlay.ActionReceiver
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Until no picture shows Apollo's sheet any more once it has gone. */
private const val SHEET_FADES_MS = 150L
private const val NS_PER_SECOND = 1_000_000_000.0
private val NOTES = PilotNotes(
    takenOver = "The user touched the screen, so what you were about to do was dropped and your " +
        "ink was cleared. Don't do it again on your own. Wait for the user.",
    wiped = "The user touched the screen, which cleared your ink.",
    turned = "The screen turned, which cleared your ink."
)

internal interface PilotSessionListener {
    fun offered(sdp: String, picture: PictureFrame)

    fun tell(event: String, argument: Any? = null)

    /** The session has to be closed now. */
    fun ended(event: String)
}

/** What else of Apollo is on the device, and what it allows Pilot. */
internal class Surroundings(
    val freedom: () -> Freedom,
    /** Waits until Apollo's sheet has gone, but not for long. */
    val sheetLeaves: suspend () -> Unit,
    val leaveApollo: () -> Boolean,
    val apollo: ApolloWindows
)

/** One session of Skydive. It does nothing before the user has agreed to [share]. Main thread only. */
internal class PilotSession(
    context: Context,
    private val phone: ControlledPhone,
    private val surroundings: Surroundings,
    private val scope: CoroutineScope,
    private val listener: PilotSessionListener
) : PilotOverlayListener {
    private val windows = requireNotNull(phone.service.getSystemService(WindowManager::class.java))
    private val picture = PictureFrame.of(windows.maximumWindowMetrics.bounds.toScreenArea())
    private val overlay =
        PilotOverlay(phone.service, windows, picture, surroundings.apollo, this)
    private val hands = phone.hands(overlay.ownGesture)
    private val tools = PilotTools(ControlledDevice(phone.tools, hands), surroundings.freedom)
    private val finger = PilotFinger(
        picture,
        PilotPhone(
            hands,
            FieldKeystrokes(phone.service),
            picture,
            overlay,
            PilotReach(
                overlay::display,
                surroundings.freedom,
                surroundings.leaveApollo,
                awaitRest = { phone.tools.activity.settle(Pace.SCROLL) },
                SystemClock::uptimeMillis
            )
        ),
        overlay::point,
        SystemClock::uptimeMillis
    )
    private val conversation = PilotConversation(
        scope,
        PilotParts(finger, overlay, tools),
        NOTES,
        Answers(),
        SystemClock::uptimeMillis,
        seconds = { SystemClock.elapsedRealtimeNanos() / NS_PER_SECOND }
    )
    private val firstOrders = FirstOrders(scope) { message ->
        conversation.receive(message) { line.clock.uptimeOf(it, SystemClock.uptimeMillis()) }
    }
    private val line: PilotLine = PilotLine(context, picture, Skydive())
    private var isConnected = false
    private var isWorking = false
    var isShared = false
        private set
    private val screenOff =
        ActionReceiver(phone.service, Intent.ACTION_SCREEN_OFF, onAction = ::onStop)

    init {
        screenOff.register()
    }

    /** Returns false if Android refuses. */
    fun share(consent: Intent): Boolean {
        isShared = line.share(consent)
        if (isShared) begin()
        return isShared
    }

    private fun begin() {
        if (isWorking || !isShared || !isConnected) return
        isWorking = true
        line.watchClock()
        phone.control.pictures.watchForControl(true)
        if (!overlay.open()) return listener.ended("closed")
        conversation.start()
        val _ = scope.launch { showScreen() }
    }

    /** Skydive would ask the user to close Apollo's sheet if it saw that. */
    private suspend fun showScreen() {
        surroundings.sheetLeaves()
        delay(SHEET_FADES_MS)
        line.pictures.show()
        firstOrders.sheetLeft()
    }

    fun accept(answer: String) = line.accept(answer)

    fun send(message: String) = line.send(message)

    fun mute(isMuted: Boolean) {
        line.mute(isMuted)
        if (isMuted) send(audioClearEvent())
    }

    fun close() {
        screenOff.unregister()
        conversation.stop()
        scope.cancel()
        overlay.close()
        line.close()
        phone.control.pictures.watchForControl(false)
    }

    override fun onStop() = listener.ended("stopped")

    override fun onUserTouched() {
        phone.tools.seen.touched()
        firstOrders.takeBack().forEach(conversation::refuse)
        conversation.userTouched()
    }

    override fun onTurned() = conversation.displayTurned()

    private inner class Answers : PilotListener {
        override fun send(message: String) = this@PilotSession.send(message)

        override fun acted() = listener.tell("acted")

        override fun castMagic() = overlay.castMagic()

        override fun wrote(text: String) = listener.tell("said", text)

        override fun awaitPicture() = line.pictures.await()

        override fun passOn(message: String) = listener.tell("message", message)

        override fun hungUp() = listener.ended("stopped")
    }

    private inner class Skydive : PilotLineListener {
        override fun offered(sdp: String) = listener.offered(sdp, picture)

        override fun connected() {
            isConnected = true
            listener.tell("connected")
            begin()
        }

        override fun interrupted() = listener.tell("interrupted")

        override fun closed() = listener.ended("closed")

        override fun heard(level: Float) = listener.tell("level", level.toDouble())

        override fun clockShowed() = firstOrders.clockShowed()

        override fun received(message: String) = firstOrders.receive(message)
    }
}
