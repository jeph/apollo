package io.jeph.apollo.overlay

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.hypot

enum class TouchPhase { DOWN, MOVE, UP, CANCEL }

/**
 * The part of a display that a docked bubble can rest in, and the bubble's window there. Everything
 * is in pixels from the top left corner of that area.
 */
interface DockStage {
    val width: Float
    val height: Float

    /** What a resting bubble leaves free. */
    val taken: List<StagePart> get() = emptyList()

    /** Where the bubble is right now. */
    val bubbleX: Float
    val bubbleY: Float

    /** Updates [width] and [height]. */
    fun measure()

    /** Ends every movement at once, as [BubbleDrag.stop] and [BubbleHold.cancel] do. */
    fun stop()

    /** The bubble is docked here now. */
    fun rest(x: Float, y: Float)

    /** The user starts to drag the bubble from here. */
    fun lift(x: Float, y: Float)

    fun drag(x: Float, y: Float)

    /**
     * At the end of the [flight], or at once if the user wants no animations, [BubbleDock.reposition]
     * docks the bubble.
     */
    fun fly(flight: Flight)

    /**
     * The bubble goes into the X, which ends with [BubbleDock.stop]. Otherwise it would have gone
     * [right].
     */
    fun sink(right: Boolean)
}

/** In pixels, as on the [DockStage]. */
class StagePart(val left: Float, val top: Float, val right: Float, val bottom: Float)

/** A bubble that rests at an edge. The user can tap, drag, flick and catch it. */
class BubbleDock(
    private val surface: DragSurface,
    private val drag: BubbleDrag,
    internal val stage: DockStage,
    private val home: () -> DockPlace,
    avoided: () -> DockPlace? = { null }
) {
    internal val density get() = surface.density
    private val spot = DockSpot(surface, stage, home, avoided)
    private var downX = 0f
    private var downY = 0f
    private var startX = 0f
    private var startY = 0f

    /** A finger is on the bubble. */
    var isTouched = false
        private set

    /** Also on its way to the edge or into the X. */
    var isDragged = false
        private set
    private var moved = false

    /** The user stopped the bubble in flight. */
    private var caught = false
    val dockX get() = spot.x
    val dockY get() = spot.y
    val isAtRightEdge get() = home().rightEdge
    val isBusy get() = isDragged || isTouched

    fun stop() {
        isTouched = false
        isDragged = false
        stage.stop()
    }

    /** Docks the bubble at once, as when the area has changed. */
    fun reposition() {
        stop()
        stage.measure()
        stage.rest(dockX, dockY)
    }

    /**
     * The user dragged the bubble into the area of another display, which [DockStage] already has.
     * Every point and touch counts this much more from there.
     */
    fun changeArea(dx: Float, dy: Float) {
        downX += dx
        downY += dy
        startX += dx
        startY += dy
        drag.shift(dx, dy)
        stage.lift(stage.bubbleX, stage.bubbleY)
    }

    /**
     * Whether a touch this far from the middle of the bubble is for it. Once let go, only a finger
     * that catches it is.
     */
    fun takes(phase: TouchPhase, dx: Float, dy: Float) = !isDragged || isTouched ||
        (drag.flight != null && phase == TouchPhase.DOWN && hypot(dx, dy) <= DOCK_INSET * density)

    /**
     * Returns whether this ended a tap. Needs a touch that it [takes], in pixels from any point that
     * doesn't move. The speeds only count for [TouchPhase.UP], in pixels per second.
     */
    fun touch(
        phase: TouchPhase,
        x: Float,
        y: Float,
        speedX: Float = 0f,
        speedY: Float = 0f
    ): Boolean {
        drag.hold.track(x, y, moves = phase == TouchPhase.MOVE)
        when (phase) {
            TouchPhase.DOWN -> {
                downX = x
                downY = y
                stopFlight()
                isTouched = true
                moved = false
                drag.hold.await(x, y)
            }

            TouchPhase.MOVE -> if (isTouched) move(x, y, awaitsHold = true)

            TouchPhase.UP -> return isTouched && letGo(x, y, speedX, speedY)

            TouchPhase.CANCEL -> {
                isTouched = false
                if (isDragged || caught) {
                    drag.cancel()
                    fly()
                }
            }
        }
        return false
    }

    /** Holds the bubble where it is, or docks it at once if it has nearly landed. */
    private fun stopFlight() {
        val x = stage.bubbleX
        val y = stage.bubbleY
        val flying = drag.flight != null
        caught = flying && hypot(x - dockX, y - dockY) >= NEAR_DOCK * density
        if (flying && !caught) reposition()
        startX = if (caught) x else dockX
        startY = if (caught) y else dockY
        if (!caught) return
        stage.stop()
        isDragged = false
    }

    /** The finger has been still for a moment, so the bubble can be dropped on the X. */
    fun held() {
        drag.hold.end()
        if (!isDragged) lift()
    }

    private fun move(x: Float, y: Float, awaitsHold: Boolean) {
        val dx = x - downX
        val dy = y - downY
        if (exceedsSlop(dx, dy, surface.slop)) moved = true
        if (moved && !isDragged) {
            lift()
            if (awaitsHold) drag.hold.await(x, y)
        }
        if (isDragged) stage.drag(startX + dx, startY + dy)
    }

    private fun letGo(x: Float, y: Float, speedX: Float, speedY: Float): Boolean {
        move(x, y, awaitsHold = false)
        isTouched = false
        if (!moved && !caught) {
            if (isDragged) reposition()
            return true
        }
        isDragged = true
        val release = stage.release(density, speedX, speedY)
        val place = if (moved) spot.landing(release, x - downX) else home()
        if (drag.letGo(y, speedX, speedY)) {
            stage.sink(place.rightEdge)
        } else {
            fly(place, release)
        }
        return false
    }

    private fun lift() {
        isDragged = true
        stage.lift(startX, startY)
    }

    /** The bubble flies from where it is, unless a finger catches it. */
    fun fly(
        place: DockPlace = home(),
        release: Release = stage.release(density, speedX = 0f, speedY = 0f),
        drifts: Boolean = true
    ) {
        isDragged = true
        home().moveTo(place.rightEdge, place.verticalPosition)
        stage.fly(
            if (drifts) {
                spot.flight(release)
            } else {
                release.backTo(dockX / density, dockY / density)
            }
        )
    }
}

/** Flies off what the stage has [DockStage.taken] since, or back when that is free again. */
fun BubbleDock.makeWay() {
    if (isBusy) return
    stage.measure()
    val x = stage.bubbleX
    val y = stage.bubbleY
    if (hypot(x - dockX, y - dockY) < 1f) return
    stage.lift(x, y)
    fly(drifts = false)
}

/** Where the bubble rests in the area of the [stage], in pixels. */
private class DockSpot(
    private val surface: DragSurface,
    private val stage: DockStage,
    private val home: () -> DockPlace,
    private val avoided: () -> DockPlace?
) {
    private val density get() = surface.density
    private val inset get() = DOCK_INSET * density
    private val travel get() = (stage.height - 2 * inset).coerceAtLeast(1f)
    val x get() = dockX(stage.width, density, home().rightEdge)
    val y: Float
        get() {
            val place = home()
            val other = avoided()?.takeIf { it.rightEdge == place.rightEdge }
            val free = if (other == null) {
                place.verticalPosition
            } else {
                val spacing = 2 * inset / travel
                clearPosition(place.verticalPosition, other.verticalPosition, spacing)
            }
            return clearOfTaken(dockY(stage.height, inset, free))
        }

    /** The closest place to [y] that leaves free what is taken, or [y] itself without one. */
    private fun clearOfTaken(y: Float): Float {
        val taken = stage.taken.filter { x > it.left - inset && x < it.right + inset }

        fun isFree(y: Float) = taken.none { y > it.top - inset && y < it.bottom + inset }
        if (isFree(y)) return y
        val heights = dockY(stage.height, inset, 0f)..dockY(stage.height, inset, 1f)
        return taken.flatMap { listOf(floor(it.top - inset), ceil(it.bottom + inset)) }
            .filter { it in heights && isFree(it) }
            .minByOrNull { abs(it - y) } ?: y
    }

    /** Where a thrown bubble will rest after a drag that went [draggedX] to the right. */
    fun landing(release: Release, draggedX: Float) = DockPlace(
        release.goesRight(stage.width / density, draggedX / density),
        ((release.stopY * density - inset) / travel).coerceIn(0f, 1f)
    )

    fun flight(release: Release) = release.toEdge(
        x / density,
        y / density,
        home().rightEdge,
        dockY(stage.height, inset, 0f) / density..dockY(stage.height, inset, 1f) / density
    )
}

private fun DockStage.release(density: Float, speedX: Float, speedY: Float) =
    Release(bubbleX / density, bubbleY / density, speedX / density, speedY / density)

/** In dp. From here on, a touch is a tap on a docked bubble. */
const val NEAR_DOCK = 12f
