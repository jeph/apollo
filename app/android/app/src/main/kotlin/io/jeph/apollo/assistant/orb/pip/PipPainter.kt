package io.jeph.apollo.assistant.orb.pip

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RuntimeShader
import io.jeph.apollo.R
import io.jeph.apollo.assistant.orb.ORB_BODY_RATIO
import io.jeph.apollo.overlay.BUBBLE_RADIUS

internal class PipPainter(resources: Resources) {
    private val shader = RuntimeShader(
        resources.openRawResource(R.raw.assistant_pip).bufferedReader().use { it.readText() }
    ).apply {
        setFloatUniform("bodyRatio", ORB_BODY_RATIO)
        setFloatUniform("bodySize", PIP_SIZE)
        setFloatUniform("widening", PIP_WIDENING)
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
        canvas.drawRect(0f, 0f, side, side, paint)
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
