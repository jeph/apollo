package io.jeph.apollo.control

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

private const val STEPS = 24
private const val HALF_TURN = 180f

/** Of the first finger as seen from the pivot. A hand finds the earlier ones easier. */
private val DIRECTIONS = listOf(-45, -60, -75, -30, 90, -15, 0, 15, 30, 45, 60, 75)
private const val ENOUGH_ROOM = 0.9f

/** Of the room that there is. A smaller gesture may miss the buttons that a larger one hits. */
private val SIZES = listOf(1f, 0.8f, 0.6f, 0.4f)

// Of the shorter side of the display. Fingers at the edge would go back or home.
private const val EDGE = 0.1f
private const val CLOSEST = 0.08f
private const val WIDEST = 0.8f
private const val ROOM_NEEDED = 1.5f

/** What a finger would come down on. */
internal enum class Footing { FREE, CONTROL, BLOCKED }

/** The two fingers are always opposite each other, as far from the [pivot] as they have room. */
internal class PinchPath(private val display: ScreenArea, private val pivot: ScreenPoint) {
    private val side = minOf(display.width, display.height)

    /**
     * Both fingers come down in [startIn], and not on another control if they can help it. Returns
     * their ways, or null if they have no room.
     */
    fun fingers(
        scale: Float,
        rotation: Int,
        startIn: ScreenArea,
        room: ScreenArea,
        footing: (ScreenPoint) -> Footing
    ): List<List<ScreenPoint>>? {
        val spread = Spread(minOf(1f, 1f / scale), minOf(1f, scale))
        val inset = (side * EDGE).roundToInt()
        val inside = room.within(display.shrunk(inset))
        val gestures = DIRECTIONS.flatMap { direction ->
            val turn = Turn(direction.toFloat(), rotation.toFloat())
            gestures(turn, spread, reach = turn.reach(spread, startIn, inside))
        }
        val possible = gestures.groupBy { gesture -> gesture.starts.maxOf(footing) }
        val best = possible[Footing.FREE] ?: possible[Footing.CONTROL] ?: return null
        val enough = best.maxOf { it.radius } * ENOUGH_ROOM
        return best.first { it.radius >= enough }.ways
    }

    private fun gestures(turn: Turn, spread: Spread, reach: Float): List<Gesture> {
        val radius = minOf(side * WIDEST, reach)
        return SIZES.filter { it == 1f || radius * it * spread.least >= side * CLOSEST }
            .map { Gesture(turn, spread, radius * it) }
            .filter { it.radius >= side * CLOSEST * ROOM_NEEDED }
    }

    private inner class Gesture(turn: Turn, spread: Spread, val radius: Float) {
        val ways = turn.ways(radius, spread)
        val starts get() = ways.map { it.first() }
    }

    /** Shares of the greatest distance from the pivot. */
    private class Spread(val first: Float, val last: Float) {
        val least get() = minOf(first, last)

        fun at(share: Float) = mix(first, last, share)
    }

    private inner class Turn(private val from: Float, private val by: Float) {
        private fun angleAt(share: Float) = (from + by * share) * PI.toFloat() / HALF_TURN

        fun reach(spread: Spread, startIn: ScreenArea, room: ScreenArea): Float {
            val whole = shares.minOf { room.reach(angleAt(it), spread.at(it)) }
            return minOf(whole, startIn.reach(angleAt(0f), spread.first))
        }

        private fun ScreenArea.reach(angle: Float, spread: Float): Float {
            val across = minOf(pivot.x - left, right - 1 - pivot.x)
            val down = minOf(pivot.y - top, bottom - 1 - pivot.y)
            return minOf(
                across / (abs(cos(angle)) * spread + Float.MIN_VALUE),
                down / (abs(sin(angle)) * spread + Float.MIN_VALUE)
            )
        }

        fun ways(radius: Float, spread: Spread): List<List<ScreenPoint>> =
            listOf(1, -1).map { opposite ->
                shares.map { share ->
                    val angle = angleAt(share)
                    val distance = opposite * maxOf(radius * spread.at(share), side * CLOSEST)
                    ScreenPoint(
                        pivot.x + (cos(angle) * distance).roundToInt(),
                        pivot.y + (sin(angle) * distance).roundToInt()
                    )
                }
            }
    }

    private companion object {
        val shares = List(STEPS + 1) { it.toFloat() / STEPS }
    }
}

private fun ScreenArea.shrunk(by: Int) = ScreenArea(left + by, top + by, right - by, bottom - by)
