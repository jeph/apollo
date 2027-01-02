package io.jeph.apollo.assistant.orb

import io.jeph.apollo.drawing.Pen
import io.jeph.apollo.drawing.Studio
import io.jeph.apollo.drawing.faded
import io.jeph.apollo.drawing.saved

/** A small sign that the user is muted. */
internal class MuteBadge(studio: Studio) {
    /** The same as Android's `ic_microphone_off`. */
    private val icon = studio.icon(side = 24f, lineWidth = 1.8f) {
        moveTo(9f, 9f)
        lineTo(9f, 12f)
        conicTo(9.0231f, 13.93195f, 10.79157f, 14.71007f, weight = 0.84073f)
        conicTo(12.56004f, 15.4882f, 14f, 14.2f, weight = 0.84073f)
        moveTo(15f, 11f)
        lineTo(15f, 5f)
        conicTo(14.99391f, 2.61344f, 12.66709f, 2.08276f, weight = 0.78257f)
        conicTo(10.34027f, 1.55208f, 9.3f, 3.7f, weight = 0.78257f)
        moveTo(5f, 11f)
        conicTo(4.9756f, 15.47313f, 9.02462f, 17.37441f, weight = 0.84264f)
        conicTo(13.07365f, 19.27569f, 16.5f, 16.4f, weight = 0.84264f)
        moveTo(19f, 11f)
        conicTo(18.99254f, 12.46269f, 18.4f, 13.8f, weight = 0.97886f)
        moveTo(12f, 18f)
        lineTo(12f, 22f)
        moveTo(3f, 3f)
        lineTo(21f, 21f)
    }

    /** Fills the [place]. */
    fun draw(pen: Pen, place: OrbPlace, strength: Float) {
        val radius = place.diameter / 2
        val inside = radius * (1 - 2 * RING_SHARE)
        pen.saved {
            translate(place.centerX, place.centerY)
            circle(radius, faded(RING_COLOR, strength))
            circle(inside, faded(DISC_COLOR, strength))
            icon(icon, side = 2 * (inside * ICON_SHARE).toInt(), faded(ICON_COLOR, strength))
        }
    }
}

private const val DISC_COLOR = 0xff1e1e2e.toInt()
private const val ICON_COLOR = 0xffffffff.toInt()
private const val ICON_SHARE = 0.56f
private const val RING_COLOR = 0xffcba6f7.toInt()
private const val RING_SHARE = 0.07f
