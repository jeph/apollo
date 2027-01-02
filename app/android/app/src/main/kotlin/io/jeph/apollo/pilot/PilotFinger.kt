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
    private val touches: FingerTouches,
    private val show: (PicturePoint) -> Unit,
    private val now: () -> Long
) : PilotHands {
    private class Grip(val from: PicturePoint) {
        var restedMs = 0L
    }

    private var x = picture.width / 2.0
    private var y = picture.height / 2.0
    private var grip: Grip? = null
    override val held = linkedSetOf<String>()

    // It only remembers them for the next touch.
    override val isHolding get() = false
    override val pointer get() = PicturePoint(x.toInt(), y.toInt())

    override var movedAt = 0L
        private set

    override fun letGo() {
        grip = null
        held.clear()
    }

    override fun rest(ms: Long) {
        val grip = grip ?: return
        if (grip.from == pointer) grip.restedMs += ms
    }

    override fun contentMoved() {
        movedAt = now() + PICTURE_LAG_MS
    }

    override fun move(x: Step, y: Step) {
        this.x = x.from(this.x, picture.width)
        this.y = y.from(this.y, picture.height)
        show(pointer)
    }

    override suspend fun click() = tap()

    private suspend fun tap(isLong: Boolean = false): Miss? =
        touches.touch(pointer, pointer, if (isLong) TouchManner.LONG_PRESS else TouchManner.TAP)

    override suspend fun act(command: SkydiveCommand.OnScreen): Miss? = when (command) {
        is SkydiveCommand.Pointing -> point(command)
        is SkydiveCommand.HoldKey -> done { held += command.key }
        is SkydiveCommand.Press -> touches.press(command.key, held.toSet())
        is SkydiveCommand.Type -> touches.type(command.text)
        is SkydiveCommand.Shortcut -> Miss.UNSUPPORTED
    }

    private suspend fun point(command: SkydiveCommand.Pointing): Miss? = when (command) {
        is SkydiveCommand.Move -> done { move(command.x, command.y) }
        SkydiveCommand.Grab -> done { grip = Grip(pointer) }
        is SkydiveCommand.Click -> tap(isLong = command.button == MouseButton.RIGHT)
        SkydiveCommand.Release -> release()
        is SkydiveCommand.Scroll -> moving { touches.scroll(pointer, -command.dx, command.dy) }
    }

    private suspend fun release(): Miss? {
        val grip = grip
        letGo()
        if (grip == null) return null
        val to = pointer
        val picksUp = grip.restedMs >= PICKS_UP_MS
        val isInPlace =
            abs(to.x - grip.from.x) < SAME_PLACE && abs(to.y - grip.from.y) < SAME_PLACE
        return when {
            isInPlace -> tap(isLong = picksUp)
            picksUp -> moving { touches.touch(grip.from, to, TouchManner.DRAG) }
            else -> moving { touches.touch(grip.from, to, TouchManner.SWIPE) }
        }
    }

    private suspend fun moving(act: suspend () -> Miss?): Miss? {
        val miss = act()
        if (miss == null) touches.awaitRest()
        contentMoved()
        return miss
    }
}
