package io.jeph.apollo.assistant

import android.view.View
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.assistant.orb.OrbPlace

// Flutter's next picture is on the screen after this many frames of the window.
private const val TAKEOVER_FRAMES = 2

/** Passes the bubble between Android and Flutter, which draw it in the same place meanwhile. */
internal class SheetHandover(private val container: View, private val orb: SheetOrb) {
    private var giving: Any? = null
    var card: SheetCard? = null

    /** Where Flutter shows the bubble. */
    var seat: OrbPlace? = null
    val givingBack get() = giving != null

    fun handle(call: MethodCall, reply: MethodChannel.Result) {
        val card = requireNotNull(card)
        when (call.method) {
            "enter" -> enter(card, reply)

            "takeOver" -> takeOver(card, reply)

            "showFlight" -> {
                card.bubble.fly(requireNotNull(call.arguments<Map<String, Number>>()).toOrbPlace())
                reply.success(null)
            }

            "touchBubble" -> {
                card.bubble.touch()
                reply.success(null)
            }
        }
    }

    private fun enter(card: SheetCard, reply: MethodChannel.Result) {
        orb.freeze()
        card.bubble.live = true
        val from = orb.place
        from?.let(card.bubble::fly)
        reply.success(mapOf("bubble" to card.bubble.id, "from" to from?.toMap()))
    }

    private fun takeOver(card: SheetCard, reply: MethodChannel.Result) = card.reveal {
        container.afterFrames(TAKEOVER_FRAMES) {
            orb.hide()
            reply.success(null)
        }
    }

    fun giveBack(card: SheetCard, place: OrbPlace, onGiven: () -> Unit) {
        card.bubble.endFlight()
        orb.hold(place)
        val turn = Any()
        giving = turn
        container.afterFrames(1) {
            if (giving !== turn) return@afterFrames
            card.bubble.clear()
            container.afterFrames(TAKEOVER_FRAMES) {
                if (giving !== turn) return@afterFrames
                giving = null
                onGiven()
            }
        }
    }

    fun cancel() {
        giving = null
        orb.hide()
    }
}

private fun OrbPlace.toMap() = mapOf(
    "centerX" to centerX.toDouble(),
    "centerY" to centerY.toDouble(),
    "diameter" to diameter.toDouble()
)
