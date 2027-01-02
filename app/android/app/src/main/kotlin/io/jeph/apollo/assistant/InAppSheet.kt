package io.jeph.apollo.assistant

import android.app.Activity
import android.graphics.Point
import android.view.ViewGroup
import io.flutter.view.TextureRegistry
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.OrbTile
import io.jeph.apollo.overlay.ActionReceiver
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.SYSTEM_DIALOGS_CLOSED
import io.jeph.apollo.overlay.boundsOnScreen

/**
 * The sheet over the page that is open in Apollo. Flutter's view can only be in one window, so Dart
 * draws this one between its own pages. Only the bubble comes from here.
 */
internal class InAppSheet(
    app: ApolloApplication,
    private val activity: Activity,
    private val textures: TextureRegistry,
    private val prompts: AssistantPrompts
) : BubbleSheet(app, inApp = true) {
    override val container: ViewGroup by lazy { activity.findViewById(android.R.id.content) }
    override val orb by lazy { SheetOrb(activity, assistant.orb) }
    public override val corner get() = container.boundsOnScreen.run { Point(left, top) }
    private var picture: InAppPicture? = null

    /** The user chooses a file for the sheet, for which Android opens a page of its own. */
    var picking = false
    private val staysBehind get() = picking || prompts.asking
    val isInFront get() = app.overlayPreferences.activityVisible
    override val canLeave get() = visible && isInFront

    // Once Android's own page covers Apollo, nothing else tells that the user leaves.
    private val systemDialogs = ActionReceiver(activity, SYSTEM_DIALOGS_CLOSED) {
        if (isOpen && staysBehind) close()
    }

    override fun appear(waiting: OrbPlace?, resume: Boolean, startsOver: Boolean) {
        val picture = picture ?: InAppPicture(OrbTile(activity, textures, assistant.orb)).also {
            picture = it
            handover.card = it
            container.addView(it.bubble.view, 1, 1)
            container.addView(orb.view)
        }
        picture.bubble.endFlight()
        systemDialogs.register()
        waiting?.let(orb::hold)
    }

    // Dart does that as soon as it hears that the sheet is closed.
    override fun slideOut(onEnd: () -> Unit) = onEnd()

    override fun on(step: SheetStep) = when (step) {
        SheetStep.VANISHING -> close()
        SheetStep.CLOSED -> assistant.bubble.prepareNextHat()
        else -> Unit
    }

    /** Nobody sees Apollo anymore. */
    fun leaveApp() {
        if (isOpen && !staysBehind) close()
    }

    override fun endOpening() {
        systemDialogs.unregister()
        super.endOpening()
    }

    fun dispose() {
        val picture = picture ?: return
        close()
        container.removeView(picture.bubble.view)
        container.removeView(orb.view)
        picture.bubble.release()
    }
}

/** The card's own pictures are always on the screen, as they are part of Apollo's page. */
private class InAppPicture(override val bubble: OrbTile) : SheetPicture {
    override val shown = true

    override fun reveal(onShown: () -> Unit) = onShown()
}
