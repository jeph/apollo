package io.jeph.apollo.assistant

import android.content.Context
import android.content.res.Configuration
import android.graphics.Rect
import android.util.Log
import android.view.ContextThemeWrapper
import android.view.WindowManager
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import io.jeph.apollo.overlay.OVERLAY_TYPE
import io.jeph.apollo.overlay.fitSafeArea
import io.jeph.apollo.overlay.floatingWindow
import kotlin.math.roundToInt

private const val MAX_WIDTH = 320f
private const val LEAST_MAX_HEIGHT = 480f
private const val MAX_HEIGHT_SHARE = 0.75f
private const val MARGIN = 8f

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
        val width: Int,
        val maxHeight: Int,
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
        val density = context.resources.displayMetrics.density
        val margin = MARGIN * density
        val bubbleWidth = BUBBLE_DIAMETER * density
        val room = spot.area.width() - bubbleWidth - 2 * margin
        val maxHeight =
            (spot.area.height() * MAX_HEIGHT_SHARE).coerceAtLeast(LEAST_MAX_HEIGHT * density)
        val look = Look(
            approval,
            dark,
            width = (MAX_WIDTH * density).coerceAtMost(room).roundToInt(),
            maxHeight = maxHeight.coerceAtMost(spot.area.height() - 2 * margin).roundToInt(),
            context.resources.configuration.densityDpi,
            context.resources.configuration.fontScale
        )
        if (look != shown) render(look)
        val height = requireNotNull(content).height.coerceAtMost(look.maxHeight)
        if (frame.parent == null) frame.alpha = spot.alpha
        val x = if (spot.onRight) room - look.width + margin else bubbleWidth + margin
        val y = (spot.bubble.centerY - spot.area.top - height / 2f)
            .coerceIn(margin, spot.area.height() - margin - height)
        place(x.roundToInt(), y.roundToInt(), look.width, height)
    }

    private fun render(look: Look) {
        shown = look
        val whole = content(look, notWhole = null)
        val fits = whole.height <= look.maxHeight
        put(if (fits) whole else content(look, R.string.live_approval_too_long))
    }

    private fun showCovered(look: Look) {
        if (content?.isWhole != true) return
        put(content(look, R.string.live_approval_covered))
        val height = requireNotNull(content).height.coerceAtMost(look.maxHeight)
        place(params.x, params.y + params.height - height, look.width, height)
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
            look.width,
            onChoice = { frame.choose { onChoice(look.approval.id, it.id) } },
            onOpenChat = { frame.choose(onOpenChat) }
        )
    }

    private fun place(x: Int, y: Int, width: Int, height: Int) {
        val isPlaced = params.x == x && params.y == y &&
            params.width == width && params.height == height
        if (isPlaced && frame.parent != null) return
        params.x = x
        params.y = y
        params.width = width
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
