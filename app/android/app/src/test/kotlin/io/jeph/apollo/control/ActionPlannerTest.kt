package io.jeph.apollo.control

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

private val LANDSCAPE = ScreenArea(0, 0, 2400, 1080)
private val ROW_AREA = ScreenArea(0, 200, 1080, 400)
private val STALE_PLACE = AndroidControlError.STALE to
    "The screen has changed since the last picture. Look at it again for a new one."

class ActionPlannerTest {
    private val planner = ActionPlanner(FakeApps())

    private fun plan(action: AndroidAction, now: Sight, seen: Sight? = now): Plan {
        var plan: Plan? = null
        runTest { plan = planner.plan(action, now, seen, pictured = seen) }
        return requireNotNull(plan)
    }

    private fun refusal(action: AndroidAction, now: Sight, seen: Sight? = now) =
        assertThrows(ActionRefused::class.java) { plan(action, now, seen) }
            .let { it.error to it.detail }

    private fun tapAt(x: Int, y: Int) =
        AndroidAction.Tap(TapTarget.Point(PicturePoint(x, y)), TapGesture.TAP)

    private fun touch(x: Int, y: Int, manner: TouchManner = TouchManner.TAP) =
        ScreenPoint(x, y).let { Deed.Touch(it, it, manner) }

    private fun Sight.tap(label: String, gesture: TapGesture = TapGesture.TAP) =
        AndroidAction.Tap(TapTarget.Element(numberOf(label)), gesture)

    @Test
    fun shouldDoubleTapTheMiddleOfAnElement() {
        val now = sightOf(window(button("Open", bounds = ScreenArea(100, 200, 300, 400))))

        val plan = plan(now.tap("Open", TapGesture.DOUBLE_TAP), now)

        assertEquals(touch(200, 300, TouchManner.DOUBLE_TAP), plan.deed)
    }

    @Test
    fun shouldTouchTheUncoveredPartOfAnElement() {
        val bubble = ScreenWindow(
            "io.jeph.apollo",
            ScreenArea(150, 200, 300, 400),
            layer = 2,
            root = null,
            kind = WindowKind.APOLLO
        )
        val open = button("Open", bounds = ScreenArea(100, 200, 260, 400))
        val now = sightOf(window(open), bubble)

        val plan = plan(now.tap("Open", TapGesture.DOUBLE_TAP), now)

        assertEquals(touch(140, 300, TouchManner.DOUBLE_TAP), plan.deed)
    }

    private fun item(vararg children: ScreenNode) = button("Row", bounds = ROW_AREA).copy(
        isClickable = false,
        actions = listOf(NodeAction(id = 9, kind = ActionKind.CUSTOM, label = "Archive")),
        children = children.toList()
    )

    @Test
    fun shouldTouchAnElementBesideTheOnesInsideIt() {
        val inner = button("Delete", bounds = ScreenArea(400, 200, 700, 400))
        val now = sightOf(window(item(inner)))

        val plan = plan(now.tap("Row"), now)

        assertEquals(touch(270, 300) to "Row", plan.deed to plan.target)
    }

    @Test
    fun shouldNotTouchAnElementThatOthersFill() {
        val now = sightOf(window(item(button("Delete", bounds = ROW_AREA))))

        assertEquals(
            AndroidControlError.FAILED to "Other elements fill this one. Use one of those instead.",
            refusal(now.tap("Row"), now)
        )
    }

    @Test
    fun shouldNotTapADisabledElement() {
        val now = sightOf(window(button("Open").copy(isEnabled = false)))
        val number = now.numberOf("Open")

        assertEquals(
            AndroidControlError.FAILED to "Element $number is disabled.",
            refusal(now.tap("Open"), now)
        )
    }

    @Test
    fun shouldOnlyActOnElementsThatHermesHasSeen() {
        val now = sightOf(window(button("Open")))

        assertEquals(
            AndroidControlError.STALE to "This element is gone or has changed. Use the new list.",
            refusal(now.tap("Open"), now, seen = null)
        )
    }

    @Test
    fun shouldTapThePlaceThatAPictureShows() {
        val upright = sightOf(window(button("Open")))
        val sideways =
            sightOf(window(button("Open"), bounds = LANDSCAPE), display = LANDSCAPE)

        assertEquals(touch(540, 1200), plan(tapAt(352, 784), upright).deed)
        assertEquals(touch(1200, 540), plan(tapAt(784, 352), sideways).deed)
    }

    @Test
    fun shouldNotTapPlacesFromAnOutdatedPicture() {
        val now = sightOf(window(button("Open")))
        val touched = sightOf(window(button("Open"))).also { it.isOutdated = true }
        val turned = sightOf(window(button("Open"), bounds = LANDSCAPE), display = LANDSCAPE)
        val otherApp = sightOf(window(button("Open"), packageName = "com.maps"))

        assertEquals(
            List(4) { STALE_PLACE },
            listOf(null, touched, turned, otherApp).map { refusal(tapAt(300, 700), now, it) }
        )
    }

    @Test
    fun shouldNotTapTheKeyboardOrApollo() {
        val keyboard = ScreenArea(0, 1600, 1080, 2400)
        val bubble = ScreenArea(900, 800, 1080, 980)
        val now = sightOf(
            window(button("Open")),
            ScreenWindow(null, keyboard, layer = 2, root = null, kind = WindowKind.KEYBOARD),
            ScreenWindow("io.jeph.apollo", bubble, 3, root = null, kind = WindowKind.APOLLO)
        )

        assertEquals(
            listOf(
                AndroidControlError.FAILED to
                    "The keyboard is there. Use mobile_type to enter text.",
                AndroidControlError.FAILED to "Apollo's bubble is there."
            ),
            listOf(tapAt(300, 1200), tapAt(640, 580)).map { refusal(it, now) }
        )
    }

    @Test
    fun shouldInsertTextAtTheCursorOfTheFocusedField() {
        val field = text("Hello you").copy(
            isEditable = true,
            isFocused = true,
            selectionStart = 6,
            selectionEnd = 6
        )
        val now = sightOf(window(field))
        val action =
            AndroidAction.TypeText("dear ", element = null, replace = false, submit = false)

        val deed = plan(action, now).deed as Deed.Type

        assertEquals(TypedText("Hello dear you", cursor = 11), deed.result)
    }

    @Test
    fun shouldNotTypeWithoutATextField() {
        val now = sightOf(window(button("Open")))
        val number = now.numberOf("Open")
        val action = AndroidAction.TypeText("hi", element = null, replace = false, submit = false)

        assertEquals(
            listOf(
                AndroidControlError.NOT_FOUND to
                    "No text field is focused. Tap one, or name its element.",
                AndroidControlError.NOT_FOUND to "Element $number is not a text field."
            ),
            listOf(action, action.copy(element = number)).map { refusal(it, now) }
        )
    }

    @Test
    fun shouldTellWhenAnAppHidesTheFieldThatTheKeyboardTypesIn() {
        val keyboard = ScreenArea(0, 1600, 1080, 2400)
        val now = sightOf(
            window(button("Open")),
            ScreenWindow(null, keyboard, layer = 2, root = null, kind = WindowKind.KEYBOARD)
        )
        val typing = AndroidAction.TypeText("hi", element = null, replace = false, submit = false)

        assertEquals(
            AndroidControlError.NOT_FOUND to
                "The keyboard is open, but the app hides its text field from Apollo. " +
                "Only the user can type there.",
            refusal(typing, now)
        )
    }

    @Test
    fun shouldOnlySetSlidersToValuesInTheirRange() {
        val slider = ScreenNode(
            key = "slider",
            bounds = row(1),
            className = "android.widget.SeekBar",
            contentDescription = "Volume",
            range = ValueRange(current = 3f, min = 0f, max = 10f),
            actions = listOf(NodeAction(id = 42, kind = ActionKind.SET_VALUE))
        )
        val now = sightOf(window(slider))

        fun setTo(value: String?) =
            AndroidAction.Perform(now.numberOf("Volume"), "Set value", value)

        val plan = plan(setTo("7.5"), now)
        val notANumber = AndroidControlError.FAILED to "This action needs a number as its value."

        assertEquals(42 to 7.5f, (plan.deed as Deed.Act).run { actionId to progress })
        assertEquals(
            listOf(
                AndroidControlError.FAILED to "The value has to be from 0.0 to 10.0.",
                notANumber,
                notANumber,
                notANumber
            ),
            listOf("11", "loud", "NaN", null).map { refusal(setTo(it), now) }
        )
    }

    @Test
    fun shouldNameTheActionsAnElementHas() {
        val archive = NodeAction(id = 9, kind = ActionKind.CUSTOM, label = "Archive")
        val now = sightOf(window(button("Open").copy(actions = listOf(archive))))

        assertEquals(
            AndroidControlError.NOT_FOUND to
                "This element has no action \"Fly\". Its actions: Archive.",
            refusal(AndroidAction.Perform(now.numberOf("Open"), "Fly", null), now)
        )
    }

    @Test
    fun shouldTreatWhatIsDoneInTheShadeAsDoneInTheSystem() {
        fun shadeWith(packageName: String) = sightOf(
            window(
                button("Reply").copy(packageName = packageName),
                packageName = SYSTEM_UI_PACKAGE
            ).copy(kind = WindowKind.PANEL)
        )
        val systemUi = ControlledApp(SYSTEM_UI_PACKAGE, SYSTEM_UI_PACKAGE)
        val apollo = ControlledApp("io.jeph.apollo", "io.jeph.apollo")

        val apps = listOf("com.mail", "io.jeph.apollo").map(::shadeWith)
            .map { plan(it.tap("Reply"), it).app }

        assertEquals(listOf(systemUi, apollo), apps)
    }

    @Test
    fun shouldOnlyOpenSafeLinksThatAnAppHandles() {
        val now = sightOf(window(button("Open")))

        assertEquals(
            listOf(AndroidControlError.FORBIDDEN, AndroidControlError.NOT_FOUND),
            listOf("intent://example.com#Intent;end", "https://example.com")
                .map { refusal(AndroidAction.OpenLink(it), now).first }
        )
    }
}
