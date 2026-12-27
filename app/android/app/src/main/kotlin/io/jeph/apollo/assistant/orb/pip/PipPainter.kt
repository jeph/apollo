package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RuntimeShader
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.HAT_REACH
import io.jeph.apollo.assistant.orb.ORB_BODY_RATIO
import io.jeph.apollo.assistant.orb.pip.hat.HatMotion
import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import io.jeph.apollo.overlay.BUBBLE_RADIUS

internal class PipPainter(resources: Resources, private val hat: PipHat?) {
    private val shader = RuntimeShader(
        sources(hat).joinToString("\n") { source ->
            resources.openRawResource(source).bufferedReader().use { it.readText() }
        }
    ).apply {
        setFloatUniform("bodyRatio", ORB_BODY_RATIO)
        setFloatUniform("bodySize", PIP_SIZE)
        setFloatUniform("widening", PIP_WIDENING)
        hat?.fit?.let {
            setFloatUniform("glass", it.glass)
            setFloatUniform("shine", if (it.shines) 1f else 0f)
        }
    }
    private val paint = Paint().also { it.shader = shader }

    /** Beyond [reach] dp the window of a docked bubble would cut the glow off in a straight line. */
    fun draw(canvas: Canvas, side: Float, motion: PipMotion, reach: Int) {
        shader.setFloatUniform("side", side)
        shader.setFloatUniform("reach", reach.toFloat() / BUBBLE_RADIUS)
        shader.setFloatUniform("news", motion.news)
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
        shader.setFloatUniform("handed", motion.handed)
        shader.setFloatUniform("aside", motion.aside)
        shader.setFloatUniform("gaze", motion.gazeX, motion.gazeY)
        shader.setFloatUniform("rise", motion.rise)
        shader.setFloatUniform("lean", motion.lean)
        shader.setFloatUniform("inner", motion.inner.x, motion.inner.y)
        shader.setFloatUniform("outer", motion.outer.x, motion.outer.y)
        shader.setFloatUniform("innerTurn", motion.turn)
        shader.setFloatUniform("squash", motion.squash)
        setIdle(motion.idle)
        motion.hat?.let { setHat(it.motion) }
        val headroom = if (hat == null) 0f else side * HEADROOM
        canvas.drawRect(0f, -headroom, side, side, paint)
    }

    private fun setHat(hat: HatMotion) {
        shader.setFloatUniform("hatTurn", hat.turn.columns)
        shader.setFloatUniform("hatLow", hat.shape.low)
        shader.setFloatUniform("hatHigh", hat.shape.high)
        shader.setFloatUniform("lift", hat.lift)
        shader.setFloatUniform("lag", hat.lag.x, hat.lag.y, hat.lag.z)
        shader.setFloatUniform("spin", hat.spin)
        shader.setFloatUniform("clock", hat.clock)
        shader.setFloatUniform("joints", hat.shape.knots)
        shader.setFloatUniform("ways", hat.shape.ways)
        shader.setFloatUniform("halves", hat.shape.halves)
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

private fun sources(hat: PipHat?) = if (hat == null) {
    listOf(R.raw.assistant_pip, R.raw.hat_none)
} else {
    listOf(R.raw.assistant_pip, R.raw.hat_shapes, hat.shader, R.raw.hat_draw)
}

/** How much farther up a hat can reach than the square that Pip is in, in sides of that. */
private const val HEADROOM = (HAT_REACH * ORB_BODY_RATIO / BUBBLE_RADIUS - 1) / 2
