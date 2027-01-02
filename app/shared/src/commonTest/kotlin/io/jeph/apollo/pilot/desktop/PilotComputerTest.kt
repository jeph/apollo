package io.jeph.apollo.pilot.desktop

import io.jeph.apollo.control.ScreenArea
import io.jeph.apollo.control.ScreenPoint
import io.jeph.apollo.pilot.Miss
import io.jeph.apollo.pilot.MouseButton
import io.jeph.apollo.pilot.PictureFrame
import io.jeph.apollo.pilot.SkydiveCommand
import io.jeph.apollo.pilot.Step
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest

private class SeenHands : ComputerHands {
    val seen = mutableListOf<String>()
    var misses = emptyMap<String, Miss>()

    private fun see(what: String): Miss? {
        seen += what
        return misses[what]
    }

    override suspend fun moveTo(place: ScreenPoint) = see("move ${place.x},${place.y}")

    override suspend fun pressButton(button: MouseButton, clickCount: Int) =
        see("$button down $clickCount")

    override suspend fun releaseButton(button: MouseButton, clickCount: Int) =
        see("$button up $clickCount")

    override suspend fun scroll(right: Double, down: Double) =
        see("scroll ${right.toInt()},${down.toInt()}")

    override suspend fun pressKey(key: ComputerKey) = see("${key.name} down")

    override suspend fun releaseKey(key: ComputerKey) = see("${key.name} up")

    override suspend fun useShortcut(shortcut: SystemShortcut) = see("$shortcut")

    override suspend fun type(text: String) = see("type $text")

    override fun releaseAll() {
        see("release all")
    }
}

private val ComputerKey.name
    get() = when (this) {
        is CharacterKey -> character
        is SpecialKey -> toString()
    }

@OptIn(ExperimentalCoroutinesApi::class)
class PilotComputerTest {
    private val hands = SeenHands()

    private fun TestScope.computer() = PilotComputer(
        PictureFrame(width = 1_000, height = 500),
        hands,
        display = { ScreenArea(0, 0, 2_000, 1_000) },
        now = { currentTime }
    )

    private fun moveTo(x: Int, y: Int) = SkydiveCommand.Move(Step(x.toDouble()), Step(y.toDouble()))

    private val click = SkydiveCommand.Click(MouseButton.LEFT)

    private suspend fun PilotComputer.doing(vararg commands: SkydiveCommand.OnScreen) =
        commands.map { act(it) }

    @Test
    fun shouldClickTheSamePlaceOnTheDisplayAsInThePicture() = runTest {
        computer().doing(moveTo(100, 50), SkydiveCommand.Click(MouseButton.RIGHT))

        assertEquals(listOf("move 201,101", "RIGHT down 1", "RIGHT up 1"), hands.seen)
    }

    @Test
    fun shouldCountQuickClicksAtTheSamePlace() = runTest {
        val computer = computer()
        computer.doing(moveTo(100, 50), click, click)
        delay(40)
        computer.doing(click)
        delay(1_000)
        computer.doing(click, moveTo(300, 50), click)

        assertEquals(
            listOf("1", "2", "3", "1", "1"),
            hands.seen.filter { "down" in it }.map { it.last().toString() }
        )
    }

    @Test
    fun shouldDragInStepsWithTheKeyStillDownAtTheDrop() = runTest {
        val computer = computer()
        computer.doing(
            moveTo(0, 0),
            SkydiveCommand.HoldKey("option"),
            SkydiveCommand.Grab,
            moveTo(100, 50)
        )
        assertEquals(setOf("option"), computer.held)
        computer.doing(SkydiveCommand.Release)

        val moves = hands.seen.drop(3).takeWhile { it.startsWith("move") }
        assertTrue(moves.size > 5, "$moves")
        assertEquals("move 201,101", moves.last())
        assertEquals(listOf("LEFT up 1", "ALT up"), hands.seen.takeLast(2))
        assertEquals(emptySet(), computer.held)
        assertTrue(computer.movedAt > currentTime)
    }

    @Test
    fun shouldShowWhatIsFurtherRightAndFurtherDown() = runTest {
        computer().doing(moveTo(100, 50), SkydiveCommand.Scroll(dx = 100, dy = -300))

        assertEquals("scroll 200,600", hands.seen.last())
    }

    @Test
    fun shouldPressKeysBySkydivesNames() = runTest {
        val misses = computer().doing(
            SkydiveCommand.HoldKey("cmd"),
            SkydiveCommand.Press("a"),
            SkydiveCommand.Press("pagedown"),
            SkydiveCommand.Release,
            SkydiveCommand.Shortcut("mission_control")
        )

        assertEquals(
            listOf(
                "META down",
                "a down",
                "a up",
                "PAGE_DOWN down",
                "PAGE_DOWN up",
                "META up",
                "ALL_WINDOWS"
            ),
            hands.seen
        )
        assertEquals(List<Miss?>(5) { null }, misses)
    }

    @Test
    fun shouldRefuseKeysAndShortcutsThatItDoesNotKnow() = runTest {
        val misses = computer()
            .doing(SkydiveCommand.Press("hyper"), SkydiveCommand.Shortcut("screenshot"))

        assertEquals(List<Miss?>(2) { Miss.UNSUPPORTED }, misses)
    }

    @Test
    fun shouldMoveThePointerBackBeforeAClickIfTheUserMovedIt() = runTest {
        val computer = computer()
        computer.doing(moveTo(100, 50))
        computer.contentMoved()

        computer.doing(click)

        assertEquals(listOf("move 201,101", "move 201,101"), hands.seen.take(2))
    }

    @Test
    fun shouldOnlyMoveTheRealPointerOnceTheUserHasAgreed() = runTest {
        val computer = computer()

        computer.move(Step(100.0), Step(50.0))
        assertEquals(emptyList(), hands.seen)
        computer.click()

        assertEquals(listOf("move 201,101", "LEFT down 1", "LEFT up 1"), hands.seen)
    }

    @Test
    fun shouldNotClickWhereItCouldNotGo() = runTest {
        hands.misses = mapOf("move 201,101" to Miss.NOT_ALLOWED)
        val computer = computer()
        computer.move(Step(100.0), Step(50.0))

        assertEquals(Miss.NOT_ALLOWED, computer.click())
        assertEquals(listOf("move 201,101", "release all"), hands.seen)
    }

    @Test
    fun shouldLetGoOfEverythingAfterAMiss() = runTest {
        hands.misses = mapOf("ENTER up" to Miss.PROTECTED)
        val computer = computer()

        val misses = computer.doing(SkydiveCommand.HoldKey("cmd"), SkydiveCommand.Press("enter"))

        assertEquals(listOf(null, Miss.PROTECTED), misses)
        assertEquals("release all", hands.seen.last())
        assertEquals(emptySet(), computer.held)
    }

    @Test
    fun shouldLetGoInTheMiddleOfADrag() = runTest {
        val computer = computer()
        computer.doing(moveTo(0, 0), SkydiveCommand.HoldKey("shift"), SkydiveCommand.Grab)
        val drag = launch { computer.doing(moveTo(500, 100)) }
        delay(40)

        drag.cancel()
        computer.letGo()
        computer.doing(SkydiveCommand.Release)

        assertEquals("release all", hands.seen.last())
        assertEquals(emptySet(), computer.held)
    }
}
