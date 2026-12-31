package io.jeph.apollo.pilot

import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.util.Log
import android.view.WindowManager
import io.jeph.apollo.control.ControlledPhone
import io.jeph.apollo.control.Pace
import io.jeph.apollo.control.toScreenArea
import io.jeph.apollo.overlay.ActionReceiver
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import org.json.JSONException
import org.json.JSONObject

private const val TAG = "Pilot"
private const val NS_PER_SECOND = 1_000_000_000.0
private const val WIPED = "The user touched the screen, which cleared your ink."
private const val TURNED = "The screen turned, which cleared your ink."
private const val TAKEN_OVER =
    "The user touched the screen, so what you were about to do was dropped and your ink " +
        "was cleared. Don't do it again on your own. Wait for the user."

internal interface PilotSessionListener {
    fun offered(sdp: String, picture: PictureFrame)

    fun tell(event: String, argument: Any? = null)

    /** The session has to be closed now. */
    fun ended(event: String)
}

/** What Apollo's own windows allow Pilot at the moment. */
internal class Surroundings(val mayAct: () -> Boolean, val apollo: ApolloWindows)

/** One session of Skydive. It does nothing before the user has agreed to [share]. Main thread only. */
internal class PilotSession(
    context: Context,
    private val phone: ControlledPhone,
    surroundings: Surroundings,
    private val scope: CoroutineScope,
    private val listener: PilotSessionListener
) : PilotOverlayListener {
    private val windows = requireNotNull(phone.service.getSystemService(WindowManager::class.java))
    private val picture = PictureFrame.of(windows.maximumWindowMetrics.bounds.toScreenArea())
    private val overlay =
        PilotOverlay(phone.service, windows, picture, surroundings.apollo, this)
    private val hands = phone.hands(overlay.ownGesture)
    private val tools = PilotTools(phone.tools, hands, surroundings.mayAct)
    private val runner = PilotRunner(
        scope,
        picture,
        PilotPhone(
            hands,
            FieldKeystrokes(phone.service),
            picture,
            overlay,
            PilotReach(
                overlay::display,
                surroundings.mayAct,
                awaitRest = { phone.tools.activity.settle(Pace.SCROLL) },
                SystemClock::uptimeMillis
            )
        ),
        overlay,
        Reports(),
        System::currentTimeMillis
    )
    private val behindApollo = BehindApollo(
        phone.camera,
        picture,
        overlay::display,
        hiding = { if (surroundings.mayAct()) overlay.hiding else emptyList() },
        onSeen = { line.pictures.cover(it) }
    )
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
        phone.control.pictures.watchForControl(true)
        if (!overlay.open()) return listener.ended("closed")
        runner.start()
        val _ = behindApollo.watch(scope)
    }

    fun accept(answer: String) = line.accept(answer)

    fun send(message: String) = line.send(message)

    fun mute(isMuted: Boolean) {
        line.mute(isMuted)
        if (isMuted) send(clientEvent("audio_clear"))
    }

    fun close() {
        screenOff.unregister()
        runner.stop()
        scope.cancel()
        overlay.close()
        line.close()
        phone.control.pictures.watchForControl(false)
    }

    override fun onStop() = listener.ended("stopped")

    override fun onUserTouched() {
        phone.tools.seen.touched()
        val wasBusy = runner.isBusy
        if (wasBusy) runner.interrupt()
        val hadInk = runner.contentMoved()
        when {
            wasBusy -> send(noteEvent(TAKEN_OVER))
            hadInk -> send(noteEvent(WIPED))
        }
    }

    override fun onTurned() {
        if (runner.contentMoved()) send(noteEvent(TURNED))
    }

    private fun send(event: JSONObject) = line.send(event.toString())

    private inner class Reports : PilotReports {
        override fun report(results: List<OrderResult>, held: Set<String>) {
            val seconds = SystemClock.elapsedRealtimeNanos() / NS_PER_SECOND
            send(resultsEvent(results, held, seconds))
            line.pictures.await()
        }

        override fun acts() = overlay.castMagic()

        override fun wrote(text: String) = listener.tell("said", text)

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

        override fun screenChanged() = behindApollo.screenChanged()

        override fun received(message: String) {
            val event = try {
                JSONObject(message)
            } catch (_: JSONException) {
                Log.w(TAG, "Skydive sent something else than an event")
                return
            }
            val isForPhone = event.optString("name") in PilotTools.NAMES
            when (event.optString("type")) {
                "computer.commands" -> obey(event)
                "tool.call" if isForPhone -> use(event)
                else -> listener.tell("message", message)
            }
        }

        private fun obey(event: JSONObject) {
            val orders = readyOrders(event)
            if (orders.isEmpty()) return
            listener.tell("acted")
            runner.take(orders)
        }

        private fun use(event: JSONObject) {
            listener.tell("acted")
            val name = event.optString("name")
            if (name in PilotTools.CHANGING) overlay.castMagic()
            val arguments = event.optJSONObject("arguments")
            val argument = arguments?.keys()?.asSequence()?.firstOrNull()?.let(arguments::optString)
            val _ = scope.launch {
                val answer = tools.use(name, argument.orEmpty())
                send(toolResultEvent(event.optString("call_id"), answer))
                line.pictures.await()
            }
        }
    }
}
