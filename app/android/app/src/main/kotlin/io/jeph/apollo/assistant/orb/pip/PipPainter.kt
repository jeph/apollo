package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.RuntimeShader
import androidx.core.graphics.withSave
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.ORB_BODY_RATIO
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.overlay.BUBBLE_RADIUS

/**
 * Draws Pip, with the picture of his hat between his head and his hands. It also has the [oldHat]
 * while he changes hats.
 */
internal class PipPainter(resources: Resources, hat: PipHat?, oldHat: PipHat? = null) {
    private val hat = hat?.let { HatPainter(resources, it) }
    private val oldHat = oldHat?.let { HatPainter(resources, it) }
    private val hasHats = hat != null || oldHat != null
    private val back =
        PipLayer(resources, if (hasHats) R.raw.pip_back else R.raw.pip_whole)
    private val front = if (hasHats) PipLayer(resources, R.raw.pip_front) else null
    private val inner = RectF()
    private val outer = RectF()

    /** Beyond [reach] dp the window of a docked bubble would cut the glow off in a straight line. */
    fun draw(canvas: Canvas, side: Float, motion: PipMotion, reach: Int) {
        if (motion.inner.isBehind || motion.outer.isBehind) {
            front?.follow(motion, side, reach, isBehind = true)
            front?.draw(canvas, 0f, 0f, side, side)
        }
        back.follow(motion, side, reach)
        back.draw(canvas, 0f, 0f, side, side)
        if (front == null) return
        canvas.withSave {
            moveToHead(side, motion)
            oldHat?.draw(this, motion.oldHat, side, motion.grey)
            hat?.draw(this, motion.hat, side, motion.grey)
        }
        front.follow(motion, side, reach)
        front.drawHands(canvas, side, motion)
    }

    private fun HatPainter.draw(canvas: Canvas, worn: WornHat?, side: Float, grey: Float) {
        if (worn?.isShown == true) draw(canvas, worn.motion, side * HEAD_SHARE, grey)
    }

    /** Hands are small, so this skips the rest of the picture while there is nothing in it. */
    private fun PipLayer.drawHands(canvas: Canvas, side: Float, motion: PipMotion) {
        inner.surround(motion.inner, side, motion)
        outer.surround(motion.outer, side, motion)
        val isSwapping = motion.handed != 0f && motion.handed != 1f
        if (isSwapping || motion.idle.hasBubbles || RectF.intersects(inner, outer)) {
            return draw(canvas, 0f, 0f, side, side)
        }
        draw(canvas, inner.left, inner.top, inner.right, inner.bottom)
        draw(canvas, outer.left, outer.top, outer.right, outer.bottom)
    }

    private fun RectF.surround(hand: PipHand, side: Float, motion: PipMotion) {
        val radius = side * ORB_BODY_RATIO / 2
        val x = side / 2 + hand.x * (2 * motion.handed - 1) * radius
        val y = side / 2 - (hand.y + motion.rise) * radius
        set(x, y, x, y)
        inset(-HAND_REACH * radius, -HAND_REACH * radius)
    }

    /** From here on, the head is a ball of radius 1 around 0, as the shader has it. */
    private fun Canvas.moveToHead(side: Float, motion: PipMotion) {
        translate(side / 2, side / 2)
        scale(side * HEAD_SHARE, side * HEAD_SHARE)
        translate(0f, 1 - motion.rise / PIP_SIZE)
        scale(1 + PIP_WIDENING * motion.squash, 1 - motion.squash)
        translate(0f, -1f)
        rotate(Math.toDegrees(-motion.lean.toDouble()).toFloat())
    }
}

private class PipLayer(resources: Resources, main: Int) {
    private val shader = resources.shader(R.raw.shader_tools, R.raw.assistant_pip, main).apply {
        setFloatUniform("bodyRatio", ORB_BODY_RATIO)
        setFloatUniform("bodySize", PIP_SIZE)
        setFloatUniform("widening", PIP_WIDENING)
    }
    private val paint = Paint().also { it.shader = shader }

    fun draw(canvas: Canvas, left: Float, top: Float, right: Float, bottom: Float) =
        canvas.drawRect(left, top, right, bottom, paint)

    /** It shows either the hands that are [isBehind] the body or the others. */
    fun follow(motion: PipMotion, side: Float, reach: Int, isBehind: Boolean = false) {
        shader.setFloatUniform("side", side)
        shader.setFloatUniform("reach", reach.toFloat() / BUBBLE_RADIUS)
        shader.setFloatUniform("news", motion.news)
        shader.setFloatUniform("cheer", motion.cheer)
        shader.setFloatUniform("light", motion.light)
        shader.setFloatUniform("mute", motion.mute)
        shader.setFloatUniform("grey", motion.grey)
        shader.setFloatUniform("listening", motion.listening)
        shader.setFloatUniform("talking", motion.talking)
        shader.setFloatUniform("heard", motion.heard)
        shader.setFloatUniform("said", motion.said)
        shader.setFloatUniform("opening", motion.mouth.opening)
        MouthShape.entries.forEach { shader.setFloatUniform(it.uniform, motion.mouth[it]) }
        shader.setFloatUniform("breath", motion.breath)
        shader.setFloatUniform("blink", motion.blink)
        shader.setFloatUniform("facing", motion.facing)
        shader.setFloatUniform("spun", motion.spin)
        shader.setFloatUniform("handed", motion.handed)
        shader.setFloatUniform("aside", motion.aside)
        shader.setFloatUniform("gaze", motion.gazeX, motion.gazeY)
        shader.setFloatUniform("rise", motion.rise)
        shader.setFloatUniform("lean", motion.lean)
        place("inner", motion.inner, isBehind)
        place("outer", motion.outer, isBehind)
        shader.setFloatUniform("innerTurn", motion.turn)
        shader.setFloatUniform("squash", motion.squash)
        setIdle(motion.idle)
    }

    private fun place(name: String, hand: PipHand, isBehind: Boolean) {
        val away = if (hand.isBehind == isBehind) 0f else OUT_OF_SIGHT
        shader.setFloatUniform(name, hand.x + away, hand.y + away)
    }

    private fun setIdle(idle: PipIdle) {
        shader.setFloatUniform("joy", idle[IdlePart.JOY_INNER], idle[IdlePart.JOY_OUTER])
        shader.setFloatUniform("doze", idle[IdlePart.DOZE_INNER], idle[IdlePart.DOZE_OUTER])
        shader.setFloatUniform(
            "dreams",
            idle.whole(IdlePart.DREAM_ONE),
            idle.whole(IdlePart.DREAM_TWO)
        )
        shader.setFloatUniform("dreaming", idle.dreaming)
        shader.setFloatUniform("drowsy", idle.drowsy)
        shader.setFloatUniform("yawn", idle[IdlePart.YAWN])
        shader.setFloatUniform("snore", idle[IdlePart.SNORE])
    }
}

/** Puts the [sources] together into one program. */
internal fun Resources.shader(vararg sources: Int) = RuntimeShader(
    sources.joinToString("\n") { source ->
        openRawResource(source).bufferedReader().use { it.readText() }
    }
)

/** The radius of the head, in sides of the square that Pip is in. */
private const val HEAD_SHARE = ORB_BODY_RATIO * PIP_SIZE / 2

/** In radii of the bubble. */
private const val OUT_OF_SIGHT = 9f

/** The radius of the largest hand with its smoothed edge, in radii of the bubble. */
private const val HAND_REACH = 0.28f
