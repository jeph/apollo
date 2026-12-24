package io.jeph.apollo.assistant.orb

import android.content.res.Resources
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RuntimeShader
import android.os.Build
import androidx.annotation.RequiresApi
import io.jeph.apollo.R

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
internal class ShaderOrbPainter(resources: Resources) : OrbPainter {
    override val animated = true

    private val shader = RuntimeShader(
        resources.openRawResource(R.raw.assistant_orb).bufferedReader().use { it.readText() }
    ).apply {
        setFloatUniform("bodyRatio", ORB_BODY_RATIO)
    }
    private val paint = Paint().also { it.shader = shader }

    override fun draw(canvas: Canvas, side: Float, motion: OrbMotion) {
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
