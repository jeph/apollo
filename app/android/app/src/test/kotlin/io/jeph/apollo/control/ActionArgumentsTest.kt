package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class ActionArgumentsTest {
    private fun order(vararg arguments: Pair<String, Any?>) =
        ActionArguments(mapOf("task" to TASK, *arguments)).order()

    @Test
    fun shouldReadEveryKindOfAction() {
        val from = PicturePoint(1, 2)
        val to = PicturePoint(3, 4)

        assertEquals(
            listOf(
                AndroidAction.OpenApp("Maps"),
                AndroidAction.OpenLink("https://example.com"),
                AndroidAction.Tap(TapTarget.Element(7), TapGesture.LONG_PRESS),
                AndroidAction.Tap(TapTarget.Point(from), TapGesture.TAP),
                AndroidAction.TypeText("hi", element = null, replace = false, submit = true),
                AndroidAction.Scroll(ScrollDirection.DOWN, element = 7),
                AndroidAction.Swipe(from, to, hold = true),
                AndroidAction.Pinch(TapTarget.Element(7), scale = 2.5f, rotation = 0),
                AndroidAction.Pinch(TapTarget.Point(from), scale = 1f, rotation = -90),
                AndroidAction.Pinch(target = null, scale = 0.5f, rotation = 45),
                AndroidAction.PressKey(AndroidKey.QUICK_SETTINGS),
                AndroidAction.Perform(7, "Archive", value = null)
            ),
            listOf(
                order("kind" to "open_app", "app" to "Maps"),
                order("kind" to "open_link", "link" to "https://example.com"),
                order("kind" to "tap", "element" to 7, "gesture" to "long_press"),
                order("kind" to "tap", "x" to 1, "y" to 2, "gesture" to "tap"),
                order(
                    "kind" to "type",
                    "text" to "hi",
                    "element" to null,
                    "replace" to false,
                    "submit" to true
                ),
                order("kind" to "scroll", "direction" to "down", "element" to 7),
                order(
                    "kind" to "swipe",
                    "x" to 1,
                    "y" to 2,
                    "toX" to 3,
                    "toY" to 4,
                    "hold" to true
                ),
                order("kind" to "pinch", "element" to 7, "scalePercent" to 250, "rotation" to 0),
                order(
                    "kind" to "pinch",
                    "x" to 1,
                    "y" to 2,
                    "scalePercent" to 100,
                    "rotation" to -90
                ),
                order("kind" to "pinch", "scalePercent" to 50, "rotation" to 45),
                order("kind" to "press_key", "key" to "quick_settings"),
                order("kind" to "perform", "element" to 7, "name" to "Archive", "value" to null)
            ).map { it.action }
        )
    }

    @Test
    fun shouldNameWhatIsWrongWithBadArguments() {
        val bad = listOf(
            listOf("kind" to "tap", "x" to 1, "gesture" to "tap"),
            listOf("kind" to "tap", "element" to "7", "gesture" to "tap"),
            listOf("kind" to "pinch", "scalePercent" to 0, "rotation" to 0),
            listOf("kind" to "press_key", "key" to "power"),
            listOf("kind" to "fly")
        )

        assertEquals(
            listOf(
                "The action's \"y\" is missing or invalid.",
                "The action's \"element\" is missing or invalid.",
                "The action's \"scalePercent\" is missing or invalid.",
                "The action's \"key\" is missing or invalid.",
                "Apollo doesn't know the action \"fly\"."
            ).map { AndroidControlError.FAILED to it },
            bad.map { arguments ->
                assertThrows(ActionRefused::class.java) { order(*arguments.toTypedArray()) }
                    .let { it.error to it.detail }
            }
        )
    }
}
