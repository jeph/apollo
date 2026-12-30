package io.jeph.apollo.control

import android.graphics.Path
import android.graphics.PathMeasure

/** The way of one finger. */
internal class Track(points: List<ScreenPoint>) {
    private val measure = PathMeasure(points.path(), false)
    private val place = FloatArray(2)
    private val heading = FloatArray(2)

    /** Puts the part between two shares of the way into [path]. */
    fun part(from: Float, to: Float, path: Path) {
        path.rewind()
        val _ = measure.getSegment(measure.length * from, measure.length * to, path, true)
    }

    fun <T> at(share: Float, draw: (x: Float, y: Float) -> T): T {
        val _ = measure.getPosTan(measure.length * share, place, null)
        return draw(place[0], place[1])
    }

    /** In degrees clockwise from the right. */
    fun headingAtEnd(): Float {
        val _ = measure.getPosTan(measure.length, null, heading)
        return Math.toDegrees(kotlin.math.atan2(heading[1], heading[0]).toDouble()).toFloat()
    }
}

internal val Mark.tracks get() = (this as? Mark.Way)?.fingers.orEmpty().map(::Track)
