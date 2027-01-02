package io.jeph.apollo.assistant

import android.graphics.Point
import android.view.ViewGroup
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.changeWith

internal enum class SheetStep { REOPENED, VISIBLE, LEAVING, STAYING, GONE, VANISHING, CLOSED }

/**
 * How the sheet opens and closes, and how the bubble flies into it and back. That is the same over
 * other apps and over Apollo itself.
 */
internal abstract class BubbleSheet(
    protected val app: ApolloApplication,
    private val inApp: Boolean
) {
    protected val assistant = app.assistant

    /** As large as what Flutter draws, above which it has the [orb]. */
    abstract val container: ViewGroup
    protected abstract val orb: SheetOrb

    /** Of the [container] on the display. */
    protected open val corner get() = Point()

    /** Whether the user would see it leave. */
    protected open val canLeave get() = visible
    val handover by lazy { SheetHandover(container, orb) { assistant.openings.leaving(it) } }
    val isOpen get() = assistant.openings.run { if (inApp) openInApp else open }
    var visible = false
        private set

    /** The bubble's window is already up, but stays empty until the bubble has flown there. */
    var landing = false
        private set
    val shown get() = visible || isOpen
    val appearing get() = isOpen && !visible

    /** The bubble was [waiting] on the screen, or comes from nowhere. */
    protected abstract fun appear(waiting: OrbPlace?, resume: Boolean, startsOver: Boolean)

    protected abstract fun slideOut(onEnd: () -> Unit)

    protected abstract fun on(step: SheetStep)

    fun open(resume: Boolean) {
        val appears = !isOpen
        val startsOver = appears && !resume && !assistant.bubble.kept
        // Dart has to cover the app before the lifecycle lets it draw again.
        assistant.openings.opened(resume, startsOver, inApp)
        if (!appears) return if (handover.givingBack) stay() else on(SheetStep.REOPENED)
        val waiting = orb.place ?: assistant.bubble.place?.seenFrom(corner)
        assistant.bubble.hats.assistantOpens(isSeen = waiting != null)
        if (!resume) assistant.bubble.pinned = false
        appear(waiting, resume, startsOver)
        container.afterFrames(1) {
            if (!isOpen) return@afterFrames
            visible = true
            // Until now, the bubble's window may still be there from a landing, and stays empty.
            landing = false
            app.refreshBubbles()
            on(SheetStep.VISIBLE)
        }
    }

    fun hide(keepsBubble: Boolean = true) {
        if (!isOpen || handover.givingBack) return
        if (canLeave) leave(keepsBubble) else on(SheetStep.VANISHING)
        if (!keepsBubble) assistant.bubble.remove()
    }

    private fun leave(keepsBubble: Boolean) {
        val card = handover.card
        val bubble = assistant.bubble
        val dock = if (keepsBubble && bubble.belongsHere) bubble.dock.seenFrom(corner) else null
        val from = handover.place
        on(SheetStep.LEAVING)
        if (card == null || dock == null || from == null) {
            endOpening()
            return slideOut(::left)
        }
        handover.giveBack(card, from) {
            endOpening()
            slideOut {}
            landing = true
            bubble.refresh()
            orb.fly(dock, bubble.edge, ::left)
        }
    }

    private fun stay() {
        handover.card?.bubble?.live = true
        handover.cancel()
        on(SheetStep.STAYING)
    }

    private fun left() {
        on(SheetStep.GONE)
        val showBubble = {
            visible = false
            landing = false
            app.refreshBubbles()
        }
        val bubble = assistant.bubble.window
        if (bubble != null) {
            // The bubble's soft edge would flash if both windows drew it, even for one frame.
            container.changeWith(bubble, change = {
                showBubble()
                orb.hide()
            }) { if (!isOpen) on(SheetStep.CLOSED) }
            return
        }
        showBubble()
        assistant.bubble.afterFrame {
            if (isOpen) return@afterFrame
            orb.hide()
            on(SheetStep.CLOSED)
        }
    }

    /** At once, without anything that moves. */
    open fun close() {
        handover.cancel()
        visible = false
        landing = false
        if (isOpen) endOpening()
        app.refreshBubbles()
    }

    protected open fun endOpening() {
        handover.card?.bubble?.live = false
        handover.seat = null
        assistant.openings.closed()
    }
}

private fun OrbPlace.seenFrom(corner: Point) =
    copy(centerX = centerX - corner.x, centerY = centerY - corner.y)

private fun ApolloApplication.refreshBubbles() {
    val _ = overlayPreferences.refreshBubble?.invoke()
    assistant.bubble.refresh()
}
