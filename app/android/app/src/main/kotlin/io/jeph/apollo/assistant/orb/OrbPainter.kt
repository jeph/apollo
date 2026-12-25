package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RuntimeShader
import io.jeph.apollo.R
import io.jeph.apollo.overlay.BUBBLE_RADIUS
import io.jeph.apollo.overlay.DOCK_REACH

/** Any further out, the window of a docked bubble would cut the glow off in a straight line. */
private const val GLOW_REACH = ORB_BODY_RATIO * DOCK_REACH / BUBBLE_RADIUS

internal class OrbPainter(resources: Resources) {
    private val shader = RuntimeShader(
        resources.openRawResource(R.raw.assistant_orb).bufferedReader().use { it.readText() }
    ).apply {
        setFloatUniform("bodyRatio", ORB_BODY_RATIO)
        setFloatUniform("glowReach", GLOW_REACH)
    }
    private val paint = Paint().also { it.shader = shader }

    fun draw(canvas: Canvas, side: Float, motion: OrbMotion) {
        shader.setFloatUniform("side", side)
        shader.setFloatUniform("time", motion.time)
        shader.setFloatUniform("flow", motion.flow)
        shader.setFloatUniform("swirl", motion.swirl)
        shader.setFloatUniform("sway", motion.sway)
        shader.setFloatUniform("heard", motion.heard)
        shader.setFloatUniform("working", motion.working)
        shader.setFloatUniform("speaking", motion.speaking)
        shader.setFloatUniform("unread", motion.unread)
        shader.setFloatUniform("facing", motion.facing)
        shader.setFloatUniform("unstretch", motion.liquid.unstretch)
        shader.setFloatUniform("lag", motion.liquid.lagX, motion.liquid.lagY)
        val droplet = motion.droplet
        shader.setFloatUniform("grey", motion.grey)
        shader.setFloatUniform(
            "droplet",
            droplet.x * motion.facing * BODY_REACH,
            droplet.y * BODY_REACH,
            droplet.radius * BODY_REACH
        )
        shader.setFloatUniform("depth", droplet.depth)
        shader.setFloatUniform("fallen", droplet.fall)
        canvas.drawRect(0f, 0f, side, side, paint)
    }
}
