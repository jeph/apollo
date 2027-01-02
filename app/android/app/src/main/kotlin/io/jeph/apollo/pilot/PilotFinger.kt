package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.TouchManner
import kotlin.math.abs

/** A finger that rests this long before it moves picks something up. */
private const val PICKS_UP_MS = 400L

/** A picture still shows the old place of things for a moment. */
private const val PICTURE_LAG_MS = 100L

/** Fingers closer together than this in Skydive's picture touch the same place. */
private const val SAME_PLACE = 6

/** Skydive's mouse, which touches the screen where it clicks and drags. */
internal class PilotFinger(
    private val picture: PictureFrame,
    private val hands: PilotHands,
    private val canvas: PilotCanvas,
    private val now: () -> Long
) {
    private class Grip(val from: PicturePoint) {
        var restedMs = 0L
    }

    private var x = picture.width / 2.0
    private var y = picture.height / 2.0
    private var grip: Grip? = null
    val pointer get() = PicturePoint(x.toInt(), y.toInt())

    /** What Skydive saw before this may be somewhere else now. */
    var movedAt = 0L
        private set

    fun letGo() {
        grip = null
    }

    fun rest(ms: Long) {
        val grip = grip ?: return
        if (grip.from == pointer) grip.restedMs += ms
    }

    /** Nothing is where Skydive saw it any more. */
    fun contentMoved() {
        movedAt = now() + PICTURE_LAG_MS
    }

    fun move(toX: Step, toY: Step) {
        x = toX.from(x, picture.width)
        y = toY.from(y, picture.height)
        canvas.point(pointer)
    }

    suspend fun tap(isLong: Boolean = false): Miss? =
        hands.touch(pointer, pointer, if (isLong) TouchManner.LONG_PRESS else TouchManner.TAP)

    suspend fun act(command: SkydiveCommand.Pointing): Miss? = when (command) {
        is SkydiveCommand.Move -> done { move(command.x, command.y) }
        SkydiveCommand.Grab -> done { grip = Grip(pointer) }
        is SkydiveCommand.Click -> tap(isLong = command.button == MouseButton.RIGHT)
        SkydiveCommand.Release -> release()
        is SkydiveCommand.Scroll -> moving { hands.scroll(pointer, command.dx, command.dy) }
    }

    private suspend fun release(): Miss? {
        val grip = grip ?: return null
        letGo()
        val to = pointer
        val picksUp = grip.restedMs >= PICKS_UP_MS
        val isInPlace =
            abs(to.x - grip.from.x) < SAME_PLACE && abs(to.y - grip.from.y) < SAME_PLACE
        return when {
            isInPlace -> tap(isLong = picksUp)
            picksUp -> moving { hands.touch(grip.from, to, TouchManner.DRAG) }
            else -> moving { hands.touch(grip.from, to, TouchManner.SWIPE) }
        }
    }

    private suspend fun moving(act: suspend () -> Miss?): Miss? {
        val miss = act()
        if (miss == null) hands.awaitRest()
        contentMoved()
        return miss
    }
}
