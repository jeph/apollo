package io.jeph.apollo.control

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

private val NO_ROOM = AndroidControlError.FAILED to
    "There is no room for two fingers there. " +
    "Choose a place further from the edges or a larger element."

class PinchPlanTest {
    private val planner = ActionPlanner(FakeApps())
    private val map = text("Map", bounds = ScreenArea(0, 300, 1080, 1700))
    private val keyboard = ScreenWindow(
        null,
        ScreenArea(0, 1500, 1080, 2400),
        layer = 2,
        root = null,
        kind = WindowKind.KEYBOARD
    )

    private fun Sight.pinch(scale: Float = 1f, rotation: Int = 0, target: TapTarget? = null): Plan {
        val now = this
        var plan: Plan? = null
        val action = AndroidAction.Pinch(target, scale, rotation)
        runTest { plan = planner.plan(action, now, now, now) }
        return requireNotNull(plan)
    }

    private val Plan.fingers get() = (deed as Deed.Pinch).fingers

    private fun List<List<ScreenPoint>>.distance(place: List<ScreenPoint>.() -> ScreenPoint) =
        hypot(
            (first().place().x - last().place().x).toFloat(),
            (first().place().y - last().place().y).toFloat()
        )

    private val List<List<ScreenPoint>>.scale
        get() = distance { last() } / distance { first() }

    private val List<List<ScreenPoint>>.middles
        get() = first().zip(last()) { one, other ->
            ScreenPoint((one.x + other.x) / 2, (one.y + other.y) / 2)
        }.toSet()

    private val List<List<ScreenPoint>>.rotation: Float
        get() {
            val angles = first().zip(last()) { one, other ->
                Math.toDegrees(
                    atan2((one.y - other.y).toDouble(), (one.x - other.x).toDouble())
                ).toFloat()
            }
            return angles.zipWithNext { from, to -> (to - from + 540) % 360 - 180 }.sum()
        }

    @Test
    fun shouldSpreadOrCloseTwoFingersAroundTheMiddleOfTheScreen() {
        val now = sightOf(window(map))

        for (scale in listOf(0.25f, 0.5f, 0.8f, 1.5f, 2f, 4f)) {
            val fingers = now.pinch(scale).fingers

            assertEquals(scale, fingers.scale, scale / 50)
            assertEquals(0f, fingers.rotation, 0.5f)
            assertEquals(setOf(ScreenPoint(540, 1200)), fingers.middles)
        }
    }

    @Test
    fun shouldTurnTwoFingersClockwiseForAPositiveRotation() {
        val now = sightOf(window(map))

        for (rotation in listOf(-180, -90, 15, 90, 180)) {
            val fingers = now.pinch(rotation = rotation).fingers

            assertEquals(rotation.toFloat(), fingers.rotation, 1f)
            assertEquals(1f, fingers.scale, 0.02f)
        }
    }

    @Test
    fun shouldSpreadAndTurnInOneGo() {
        val fingers = sightOf(window(map)).pinch(scale = 2f, rotation = 90).fingers

        assertEquals(2f, fingers.scale, 0.04f)
        assertEquals(90f, fingers.rotation, 1f)
    }

    @Test
    fun shouldKeepBothFingersAwayFromTheEdgesOfTheScreen() {
        val inside = ScreenArea(108, 108, 973, 2293)
        val now = sightOf(window(map))
        val pinches = listOf(0.25f, 1f, 4f).flatMap { scale ->
            listOf(-180, -45, 0, 90).map { now.pinch(scale, it) }
        }

        assertEquals(
            emptyList<ScreenPoint>(),
            pinches.flatMap { it.fingers.flatten() }.filterNot { inside.contains(it.x, it.y) }
        )
    }

    @Test
    fun shouldStartOnTheElement() {
        val photo = ScreenArea(200, 600, 700, 900)
        val now = sightOf(window(text("Photo", bounds = photo)))

        for (scale in listOf(0.5f, 2f)) {
            val plan = now.pinch(scale, target = TapTarget.Element(now.numberOf("Photo")))

            assertEquals("Photo", plan.target)
            assertEquals(setOf(ScreenPoint(450, 750)), plan.fingers.middles)
            assertEquals(
                listOf(true, true),
                plan.fingers.map { it.first() }.map { photo.contains(it.x, it.y) }
            )
        }
    }

    @Test
    fun shouldStartOnTheLargeElementAroundThePlace() {
        val half = ScreenArea(0, 1000, 1080, 1900)
        val now = sightOf(window(text("Map", bounds = half)))

        val starts = now.pinch(scale = 0.5f).fingers.map { it.first() }

        assertEquals(listOf(true, true), starts.map { half.contains(it.x, it.y) })
    }

    @Test
    fun shouldPinchAroundThePlaceThatAPictureShows() {
        val now = sightOf(window(map))

        val plan = now.pinch(scale = 2f, target = TapTarget.Point(PicturePoint(196, 392)))

        assertEquals(1, plan.fingers.middles.size)
        assertEquals(
            true,
            plan.fingers.middles.single().let { abs(it.x - 300) + abs(it.y - 600) } < 4
        )
    }

    @Test
    fun shouldNotStartOnTheKeyboardOrOnApollo() {
        val bubble = ScreenWindow(
            "io.jeph.apollo",
            ScreenArea(560, 400, 800, 740),
            layer = 3,
            root = null,
            kind = WindowKind.APOLLO
        )
        val now = sightOf(window(map), keyboard, bubble)

        val starts = now.pinch(scale = 2f).fingers.map { it.first() }

        assertEquals(
            listOf(WindowKind.APP, WindowKind.APP),
            starts.map { now.screen.windowKindAt(it.x, it.y) }
        )
    }

    @Test
    fun shouldNotStartOnButtonsThatLieOnTheMap() {
        val zoom = button("Zoom", bounds = ScreenArea(600, 500, 1000, 900))
        val directions = button("Directions", bounds = ScreenArea(100, 1500, 1000, 1900))
        val now = sightOf(window(zoom, directions))
        val buttons = listOf(zoom, directions).map { it.bounds }

        val starts = listOf(1f to 60, 2f to 0, 0.5f to 0).flatMap { (scale, rotation) ->
            now.pinch(scale, rotation).fingers.map { it.first() }
        }

        assertEquals(
            emptyList<ScreenPoint>(),
            starts.filter { start -> buttons.any { it.contains(start.x, start.y) } }
        )
    }

    @Test
    fun shouldRefuseWhereTwoFingersHaveNoRoom() {
        val icon = button("Icon", bounds = ScreenArea(500, 500, 560, 560))
        val now = sightOf(window(icon))
        val targets = listOf(
            TapTarget.Element(now.numberOf("Icon")),
            TapTarget.Point(PicturePoint(5, 700))
        )

        assertEquals(
            targets.map { NO_ROOM },
            targets.map { target ->
                assertThrows(ActionRefused::class.java) { now.pinch(0.5f, target = target) }
                    .let { it.error to it.detail }
            }
        )
    }

    @Test
    fun shouldTellWhatItDoes() {
        val now = sightOf(window(map))

        assertEquals(
            listOf("Zooming in", "Zooming out", "Rotating", "Zooming in and rotating"),
            listOf(2f to 0, 0.5f to 0, 1f to 30, 2f to -30)
                .map { (scale, rotation) -> now.pinch(scale, rotation).step() }
        )
    }
}
