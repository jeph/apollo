package io.jeph.apollo.assistant

import android.view.View
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.assistant.orb.OrbPlace

// Flutter's next picture is on the screen after this many frames of the window.
private const val TAKEOVER_FRAMES = 2

// The sheet has to close even if Dart is too busy to answer.
private const val GIVE_BACK_DEADLINE_MS = 500L

/**
 * Passes the bubble between Android and Flutter, which draw it in the same place meanwhile.
 * [onLeaving] tells Dart where that is once the sheet closes.
 */
internal class SheetHandover(
    private val container: View,
    private val orb: SheetOrb,
    private val onLeaving: (OrbPlace) -> Unit
) {
    /** Each handover replaces it, so that one which was overtaken leaves the bubble alone. */
    private var turn = Any()
    var card: SheetPicture? = null

    /** Where the bubble belongs in the sheet. */
    var seat: OrbPlace? = null
        set(value) {
            if (field == value) return
            field = value
            // During a flight, Dart reports the bubble right after its seat.
            flight = null
        }
    private var flight: OrbPlace? = null

    /** Where the user sees the bubble, which may still be on its way to its [seat]. */
    val place get() = orb.place ?: flight ?: seat
    private var finishGiving: (() -> Unit)? = null
    val givingBack get() = finishGiving != null

    fun handle(call: MethodCall, reply: MethodChannel.Result) {
        val card = requireNotNull(card)
        when (call.method) {
            "enter" -> enter(card, reply)

            "takeOver" -> takeOver(card, reply)

            "giveBack" -> {
                // Flutter has drawn its last picture, which the window still has to show.
                finishGiving?.let { finish -> container.afterFrames(1) { finish.ifCurrent() } }
                reply.success(null)
            }

            "showFlight" -> {
                val place = requireNotNull(call.arguments<Map<String, Number>>()).toOrbPlace()
                flight = place
                card.bubble.fly(place)
                reply.success(null)
            }

            "touchBubble" -> {
                card.bubble.touch()
                reply.success(null)
            }
        }
    }

    private fun enter(card: SheetPicture, reply: MethodChannel.Result) {
        orb.freeze()
        card.bubble.live = true
        val from = orb.place
        from?.let(card.bubble::fly)
        reply.success(mapOf("bubble" to card.bubble.id, "from" to from?.toMap()))
    }

    private fun takeOver(card: SheetPicture, reply: MethodChannel.Result) {
        val turn = nextTurn()
        card.reveal {
            container.afterFrames(TAKEOVER_FRAMES) {
                if (this.turn === turn) orb.hide()
                reply.success(null)
            }
        }
    }

    fun giveBack(card: SheetPicture, place: OrbPlace, onGiven: () -> Unit) {
        card.bubble.endFlight()
        orb.hold(place)
        nextTurn()
        if (!card.shown) return onGiven()
        val finish = {
            finishGiving = null
            card.bubble.clear()
            onGiven()
        }
        finishGiving = finish
        onLeaving(place)
        container.postDelayed({ finish.ifCurrent() }, GIVE_BACK_DEADLINE_MS)
    }

    private fun (() -> Unit).ifCurrent() {
        if (finishGiving === this) this()
    }

    fun cancel() {
        nextTurn()
        finishGiving = null
        orb.hide()
    }

    private fun nextTurn() = Any().also { turn = it }
}
