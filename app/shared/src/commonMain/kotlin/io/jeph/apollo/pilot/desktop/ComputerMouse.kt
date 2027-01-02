package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.pilot.Miss
import io.jeph.apollo.pilot.MouseButton
import io.jeph.apollo.pilot.PictureFrame
import io.jeph.apollo.pilot.SkydiveCommand
import io.jeph.apollo.pilot.Step
import kotlin.math.ceil
import kotlin.math.hypot
import kotlinx.coroutines.delay

/** Clicks at the same place that are closer together count as a double click. */
private const val DOUBLE_CLICK_MS = 500L

/** Many apps only notice a drag that begins in steps, and only take what rests over them. */
private const val MOST_DRAG_STEPS = 10

/** Skydive draws with many short moves, and soon it would be too late for the last ones. */
private const val DRAG_STEP_LENGTH = 40.0
private const val DRAG_STEP_MS = 15L
private const val DROP_MS = 100L

/** Windows glide on for a moment after they were scrolled. */
private const val SCROLL_MS = 200L

/** A picture still shows the old place of things for a moment. */
private const val PICTURE_LAG_MS = 100L

internal class ComputerMouse(
    private val picture: PictureFrame,
    private val hands: ComputerHands,
    private val display: () -> ScreenArea,
    private val now: () -> Long
) {
    private class Click(
        val button: MouseButton,
        val place: ScreenPoint,
        val at: Long,
        val count: Int
    )

    private var x = picture.width / 2.0
    private var y = picture.height / 2.0
    var isDragging = false
        private set
    private var hasDragged = false
    private var lastClick: Click? = null

    /** Null if the user may have moved the real pointer. */
    private var realPlace: ScreenPoint? = null
    private val place get() = picture.onDisplay(pointer, display())
    val pointer get() = PicturePoint(x.toInt(), y.toInt())
    var movedAt = 0L
        private set

    suspend fun act(command: SkydiveCommand.Pointing): Miss? = when (command) {
        is SkydiveCommand.Move -> {
            move(command.x, command.y)
            if (isDragging) drag() else reach()
        }

        is SkydiveCommand.Click -> click(command.button)

        SkydiveCommand.Grab -> reach() ?: grab()

        SkydiveCommand.Release -> drop()

        is SkydiveCommand.Scroll -> reach() ?: scroll(command)
    }

    fun move(x: Step, y: Step) {
        this.x = x.from(this.x, picture.width)
        this.y = y.from(this.y, picture.height)
    }

    suspend fun click(button: MouseButton): Miss? {
        reach()?.let { return it }
        val place = place
        val before = lastClick?.takeIf {
            it.button == button && it.place == place && now() - it.at <= DOUBLE_CLICK_MS
        }
        val count = (before?.count ?: 0) + 1
        lastClick = Click(button, place, now(), count)
        return hands.pressButton(button, count) ?: hands.releaseButton(button, count)
    }

    /** The user did something with the real pointer, and maybe to what is under it. */
    fun userActed(hasOnlyMoved: Boolean) {
        realPlace = null
        if (!hasOnlyMoved) movedAt = now() + PICTURE_LAG_MS
    }

    fun forgetDrag() {
        isDragging = false
    }

    private suspend fun reach(): Miss? {
        val place = place
        return if (place == realPlace) null else go(place)
    }

    private suspend fun go(to: ScreenPoint): Miss? {
        // Nobody knows where it is if this is cancelled.
        realPlace = null
        return hands.moveTo(to) ?: null.also { realPlace = to }
    }

    private suspend fun grab(): Miss? {
        lastClick = null
        isDragging = true
        hasDragged = false
        return hands.pressButton(MouseButton.LEFT, clickCount = 1)
    }

    private suspend fun drag(): Miss? {
        val to = place
        val from = realPlace ?: to
        val steps = if (hasDragged) from.dragStepsTo(to) else MOST_DRAG_STEPS
        hasDragged = true
        for (step in 1..steps) {
            delay(DRAG_STEP_MS)
            go(from.towards(to, step, steps))?.let { return it }
        }
        return null
    }

    private suspend fun drop(): Miss? {
        if (!isDragging) return null
        delay(DROP_MS)
        val miss = hands.releaseButton(MouseButton.LEFT, clickCount = 1)
        isDragging = false
        movedAt = now() + PICTURE_LAG_MS
        return miss
    }

    private suspend fun scroll(command: SkydiveCommand.Scroll): Miss? {
        val scale = picture.scale(display()).toDouble()
        // Skydive's dx says what to show, but its dy says where the content goes.
        val miss = hands.scroll(right = command.dx / scale, down = -command.dy / scale)
        delay(SCROLL_MS)
        movedAt = now() + PICTURE_LAG_MS
        return miss
    }
}

private fun ScreenPoint.dragStepsTo(goal: ScreenPoint): Int {
    val distance = hypot((goal.x - x).toDouble(), (goal.y - y).toDouble())
    return ceil(distance / DRAG_STEP_LENGTH).toInt().coerceIn(1, MOST_DRAG_STEPS)
}

private fun ScreenPoint.towards(goal: ScreenPoint, step: Int, steps: Int) =
    ScreenPoint(x + (goal.x - x) * step / steps, y + (goal.y - y) * step / steps)
