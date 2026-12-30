package io.jeph.apollo.control

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Test

class MarkTest {
    private val planner = ActionPlanner(FakeApps())
    private val bigArea = ScreenArea(0, 0, 1080, 1400)
    private val keyboard = ScreenWindow(
        null,
        ScreenArea(0, 1600, 1080, 2400),
        layer = 2,
        root = null,
        kind = WindowKind.KEYBOARD
    )

    private fun Sight.markOf(action: AndroidAction): Mark? {
        val now = this
        var mark: Mark? = null
        runTest { mark = planner.plan(action, now, now, now).mark(now) }
        return mark
    }

    private fun Sight.elementOf(label: String) =
        screen.listed.values.single { it.element.label == label }

    private fun Sight.tap(label: String, gesture: TapGesture = TapGesture.TAP) =
        AndroidAction.Tap(TapTarget.Element(numberOf(label)), gesture)

    private fun field(bounds: ScreenArea) = text("Hi", key = "field", bounds = bounds).copy(
        className = "android.widget.EditText",
        hint = "Message",
        isEditable = true,
        isFocused = true
    )

    @Test
    fun shouldOutlineAnElement() {
        val now = sightOf(window(button("Open")))
        val open = now.elementOf("Open")

        assertEquals(
            listOf(
                Mark.Outline(open, row(1)),
                Mark.Outline(open, row(1), TouchManner.DOUBLE_TAP),
                Mark.Outline(open, row(1), TouchManner.LONG_PRESS)
            ),
            listOf(TapGesture.TAP, TapGesture.DOUBLE_TAP, TapGesture.LONG_PRESS)
                .map { now.markOf(now.tap("Open", it)) }
        )
    }

    @Test
    fun shouldMarkThePlaceInsteadOfAnElementThatFillsMostOfTheScreen() {
        val now = sightOf(window(button("Open", bounds = bigArea)))

        assertEquals(
            Mark.Spot(ScreenPoint(540, 700), TouchManner.LONG_PRESS),
            now.markOf(now.tap("Open", TapGesture.LONG_PRESS))
        )
    }

    @Test
    fun shouldMarkThePlaceThatATapGoesTo() {
        val now = sightOf(window(button("Open")))
        val tap = AndroidAction.Tap(TapTarget.Point(PicturePoint(352, 784)), TapGesture.TAP)

        assertEquals(Mark.Spot(ScreenPoint(540, 1200), TouchManner.TAP), now.markOf(tap))
    }

    @Test
    fun shouldOutlineOnlyWhatIsInItsWindowAndAboveTheKeyboard() {
        val dialog = window(
            button("Open", bounds = ScreenArea(0, 900, 1080, 1100)),
            bounds = ScreenArea(100, 400, 980, 1000)
        )
        val behindKeyboard = sightOf(window(field(ScreenArea(0, 1500, 1080, 2300))), keyboard)
        val inDialog = sightOf(dialog)

        assertEquals(
            ScreenArea(100, 900, 980, 1000),
            (inDialog.markOf(inDialog.tap("Open")) as Mark.Outline).area
        )
        assertEquals(
            ScreenArea(0, 1500, 1080, 1600),
            (behindKeyboard.markOf(AndroidAction.PressKey(AndroidKey.ENTER)) as Mark.Outline).area
        )
    }

    @Test
    fun shouldKnowWhichMarksWouldLieOnTheKeyboardThatTheyOpen() {
        val field = field(ScreenArea(0, 1000, 1080, 1100))
        val without = sightOf(window(field, button("Open")))
        val with = sightOf(window(field, button("Open")), keyboard)
        val type = AndroidAction.TypeText("Hey", null, replace = false, submit = false)

        assertEquals(
            listOf(true, false, false),
            listOf(without.markOf(type), with.markOf(type), without.markOf(without.tap("Open")))
                .map { (it as Mark.Outline).opensKeyboard }
        )
    }

    @Test
    fun shouldMarkNothingOfAnElementThatIsAllBehindTheKeyboard() {
        val now = sightOf(window(field(ScreenArea(0, 1700, 1080, 1800))), keyboard)

        assertEquals(null, now.markOf(AndroidAction.PressKey(AndroidKey.ENTER)))
    }

    @Test
    fun shouldNameTheChosenActionOfAnElement() {
        val archive = NodeAction(id = 9, kind = ActionKind.CUSTOM, label = "Archive")
        val now = sightOf(window(button("Mail").copy(actions = listOf(archive))))

        assertEquals(
            Mark.Outline(now.elementOf("Mail"), row(1), action = "Archive"),
            now.markOf(AndroidAction.Perform(now.numberOf("Mail"), "Archive", value = null))
        )
    }

    @Test
    fun shouldShowTheWayOfASwipeAndOfADrag() {
        val now = sightOf(window(button("Open")))
        val from = PicturePoint(352, 784)
        val to = PicturePoint(352, 392)
        val way = listOf(listOf(ScreenPoint(540, 1200), ScreenPoint(540, 600)))

        assertEquals(
            listOf(
                Mark.Way(way, GestureTiming.SWIPE_MS),
                Mark.Way(way, GestureTiming.DRAG_MS, isHeld = true)
            ),
            listOf(false, true).map { now.markOf(AndroidAction.Swipe(from, to, hold = it)) }
        )
    }

    @Test
    fun shouldPointWhereAScrollGoesAboveTheKeyboard() {
        val now = sightOf(window(button("Open")), keyboard)

        assertEquals(
            Mark.Sign(ScrollDirection.DOWN, ScreenArea(0, 0, 1080, 1600)),
            now.markOf(AndroidAction.Scroll(ScrollDirection.DOWN, element = null))
        )
    }

    @Test
    fun shouldShowNothingWhenTheWholeScreenChanges() {
        val now = sightOf(window(button("Open")))
        val actions =
            AndroidKey.entries.map(AndroidAction::PressKey) + AndroidAction.OpenApp("Maps")

        assertEquals(
            actions.map { null },
            actions.filter { it != AndroidAction.PressKey(AndroidKey.ENTER) }
                .map { now.markOf(it) } + null
        )
    }
}
