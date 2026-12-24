package io.jeph.apollo.assistant

import android.content.Context
import android.content.res.Configuration
import android.graphics.Rect
import android.util.Log
import android.view.ContextThemeWrapper
import android.view.WindowManager
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.OVERLAY_TYPE
import io.jeph.apollo.overlay.fitSafeArea
import io.jeph.apollo.overlay.floatingWindow
import kotlin.math.roundToInt

/** Where the [bubble] is on the screen, and the [area] of the screen that may be used. */
internal class CardSpot(
    val bubble: OrbPlace,
    val onRight: Boolean,
    val area: Rect,
    val alpha: Float
)

/** The question beside the bubble. It has its own window, so touches next to it pass. */
internal class ApprovalCard(
    private val context: Context,
    private val onChoice: (approval: String, choice: String) -> Unit,
    private val onOpenChat: () -> Unit
) {
    private data class Look(
        val approval: LiveApproval,
        val dark: Boolean,
        val room: CardRoom,
        val density: Int,
        val fontScale: Float
    )

    private val windows = requireNotNull(context.getSystemService(WindowManager::class.java))
    private val frame = ApprovalFrame(context).apply {
        onCovered = { shown?.let(::showCovered) }
    }
    private val params = floatingWindow(OVERLAY_TYPE).apply {
        title = context.getString(R.string.live_approval_window)
    }
    private var shown: Look? = null
    private var content: ApprovalContent? = null
    val window get() = frame.takeIf { it.isAttachedToWindow }

    fun show(approval: LiveApproval, dark: Boolean, spot: CardSpot) {
        val look = Look(
            approval,
            dark,
            CardRoom(
                spot.area.width(),
                spot.area.height(),
                context.resources.displayMetrics.density
            ),
            context.resources.configuration.densityDpi,
            context.resources.configuration.fontScale
        )
        if (look != shown) render(look)
        if (frame.parent == null) frame.alpha = spot.alpha
        val height = height(look.room)
        val wanted = spot.bubble.centerY.roundToInt() - spot.area.top - height / 2
        place(look.room, look.room.left(spot.onRight), wanted, height)
    }

    private fun height(room: CardRoom) = requireNotNull(content).height.coerceAtMost(room.maxHeight)

    private fun render(look: Look) {
        shown = look
        val whole = content(look, notWhole = null)
        val fits = whole.height <= look.room.maxHeight
        put(if (fits) whole else content(look, R.string.live_approval_too_long))
    }

    private fun showCovered(look: Look) {
        if (content?.isWhole != true) return
        put(content(look, R.string.live_approval_covered))
        val height = height(look.room)
        place(look.room, params.x, params.y + params.height - height, height)
    }

    private fun put(content: ApprovalContent) {
        this.content = content
        frame.show(content)
    }

    private fun content(look: Look, notWhole: Int?): ApprovalContent {
        val night = if (look.dark) {
            Configuration.UI_MODE_NIGHT_YES
        } else {
            Configuration.UI_MODE_NIGHT_NO
        }
        val themed = ContextThemeWrapper(context, R.style.NormalTheme).apply {
            applyOverrideConfiguration(Configuration().apply { uiMode = night })
        }
        return ApprovalContent(
            themed,
            frame,
            look.approval,
            notWhole,
            look.room.width,
            onChoice = { frame.choose { onChoice(look.approval.id, it.id) } },
            onOpenChat = { frame.choose(onOpenChat) }
        )
    }

    private fun place(room: CardRoom, x: Int, wantedY: Int, height: Int) {
        val y = room.top(wantedY, height)
        val isPlaced = params.x == x && params.y == y &&
            params.width == room.width && params.height == height
        if (isPlaced && frame.parent != null) return
        params.x = x
        params.y = y
        params.width = room.width
        params.height = height
        params.fitSafeArea()
        if (frame.parent != null) return windows.updateViewLayout(frame, params)
        frame.rest()
        try {
            windows.addView(frame, params)
        } catch (error: WindowManager.BadTokenException) {
            Log.w("ApprovalCard", "Android rejected the window", error)
        }
    }

    fun hide() {
        if (frame.parent != null) windows.removeViewImmediate(frame)
        shown = null
        content = null
        frame.removeAllViews()
    }
}
