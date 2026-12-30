package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ScreenListerTest {
    private val lister = newLister()

    private fun look(vararg nodes: ScreenNode) = lister.list(screenOf(*nodes)).description.elements

    @Test
    fun shouldKeepTheNumberOfAnUnchangedElement() {
        look(button("Archive"), button("Send"))

        assertEquals("[2] button \"Send\"", look(button("Send")))
    }

    @Test
    fun shouldKeepTheNumberOfAnElementThatMoved() {
        look(button("Archive"), button("Send"))

        assertEquals(
            """
            [2] button "Send"
            [1] button "Archive"
            """.trimIndent(),
            look(button("Send", bounds = row(1)), button("Archive", bounds = row(8)))
        )
    }

    @Test
    fun shouldGiveANewNumberWhenTheLabelChanges() {
        look(button("Follow", key = "a"), button("Share"))

        assertEquals(
            """
            [3] button "Following"
            [2] button "Share"
            """.trimIndent(),
            look(button("Following", key = "a"), button("Share"))
        )
    }

    @Test
    fun shouldGiveANewNumberWhenTheRoleChanges() {
        look(text("Save", key = "a"))

        assertEquals("[2] button \"Save\"", look(button("Save", key = "a")))
    }

    @Test
    fun shouldGiveANewNumberWhenARowIsRecycledForOtherContent() {
        look(list(button("Sam", key = "row a"), button("Kim", key = "row b")))

        assertEquals(
            """
            [1] list scrollable
              [4] button "Kim"
              [5] button "Lee"
            """.trimIndent(),
            look(list(button("Kim", key = "row a"), button("Lee", key = "row b")))
        )
    }

    @Test
    fun shouldKeepTheNumberOfAFieldWhileItsTextChanges() {
        val field = ScreenNode(
            key = "field",
            bounds = row(1),
            text = "Hel",
            hint = "Message",
            isEditable = true
        )
        look(field)

        assertEquals(
            """[1] text field "Message" value "Hello"""",
            look(field.copy(text = "Hello"))
        )
    }

    @Test
    fun shouldKeepTheNumberOfASwitchThatIsFlipped() {
        val switch = ScreenNode(
            key = "switch",
            bounds = row(1),
            className = "android.widget.Switch",
            text = "Sound",
            checked = CheckedState.OFF
        )
        look(switch)

        assertEquals("[1] switch \"Sound\" on", look(switch.copy(checked = CheckedState.ON)))
    }

    @Test
    fun shouldNeverUseANumberAgain() {
        look(button("One"), button("Two"))
        look()

        assertEquals("[3] button \"Three\"", look(button("Three")))
    }

    @Test
    fun shouldForgetElementsThatLeftTheScreen() {
        lister.list(screenOf(button("Send")))

        val screen = lister.list(screenOf(button("Cancel")))

        assertEquals(setOf(2), screen.listed.keys)
    }

    @Test
    fun shouldTellWhatIsNeededToActOnAnElement() {
        val field = ScreenNode(
            key = "field",
            bounds = row(1),
            packageName = "com.mail",
            text = "secret",
            hint = "PIN",
            contentDescription = "Card PIN",
            isEditable = true,
            isPassword = true,
            actions = listOf(NodeAction(32768, ActionKind.PASTE))
        )

        val element = lister.list(screenOf(field)).listed.getValue(1).element

        assertEquals(ElementRole.TEXT_FIELD, element.role)
        assertEquals("Card PIN", element.label)
        assertEquals("PIN", element.hint)
        assertEquals("com.mail", element.packageName)
        assertEquals("field", element.key)
        assertEquals(mapOf("Paste" to 32768), element.actions)
        assertTrue(element.isPassword)
        assertTrue(element.isEditable)
        assertNull(element.value)
    }

    @Test
    fun shouldNameTheRowThatHoldsAControl() {
        val row = container(text("Apollo"), button("Uninstall")).copy(isCollectionItem = true)

        val screen = lister.list(screenOf(list(row)))

        assertEquals("Apollo", screen.listed.getValue(3).rowLabel)
    }

    @Test
    fun shouldFindTheDeepestElementUnderAPixel() {
        val star = button("Star", bounds = ScreenArea(980, 100, 1080, 200))
        val row = container(text("Sam"), star).copy(isClickable = true)
        val screen = lister.list(screenOf(list(row)))

        assertEquals("Star", screen.elementAt(1000, 150)?.element?.label)
        assertEquals("Sam", screen.elementAt(500, 150)?.element?.label)
        assertEquals(ElementRole.LIST, screen.elementAt(500, 900)?.element?.role)
        assertEquals("com.mail", screen.packageAt(500, 900))
    }

    @Test
    fun shouldFindTheElementDrawnLastWhereTwoOverlap() {
        val row = container(text("Sam"), bounds = row(5)).copy(isClickable = true)
        val compose = button("Compose", bounds = ScreenArea(800, 450, 1080, 650))

        val screen = lister.list(screenOf(list(row), compose))

        assertEquals("Compose", screen.elementAt(900, 550)?.element?.label)
    }

    @Test
    fun shouldFindNothingUnderAPixelWithoutAnElement() {
        val screen = lister.list(screenOf(button("Send", bounds = row(1))))

        assertNull(screen.elementAt(500, 2000))
        assertNull(screen.elementAt(-1, 150))
        assertEquals("com.mail", screen.packageAt(500, 2000))
    }

    @Test
    fun shouldNotLookThroughAWindowThatLiesOnTop() {
        val mail = window(button("Delete", bounds = row(1)), packageName = "com.mail", layer = 1)
        val popup = window(packageName = "com.maps", bounds = row(1), layer = 2)

        val screen = lister.list(ScreenCapture(fullScreen, listOf(mail, popup)))

        assertNull(screen.elementAt(500, 150))
        assertEquals("com.maps", screen.packageAt(500, 150))
    }

    @Test
    fun shouldTellThinSystemBarsFromOpenSystemPanels() {
        assertTrue(isSystemBar(ScreenArea(0, 0, 1080, 140), fullScreen))
        assertTrue(isSystemBar(ScreenArea(2280, 0, 2400, 1080), ScreenArea(0, 0, 2400, 1080)))
        assertFalse(isSystemBar(ScreenArea(0, 0, 1080, 1500), fullScreen))
        assertFalse(isSystemBar(ScreenArea(0, 100, 1080, 380), fullScreen))
    }

    @Test
    fun shouldRenumberTheControlsOfAListedRowThatNowShowsAnotherEntry() {
        fun row(name: String) = container(text(name, key = "name"), button("Delete"))
            .copy(isClickable = true, isCollectionItem = true)
        look(list(row("Sam")))

        assertEquals(
            """
            [1] list scrollable
              [4] item "Kim"
                [5] button "Delete"
            """.trimIndent(),
            look(list(row("Kim")))
        )
    }

    @Test
    fun shouldRenumberTheControlsOfAnUnlistedRowThatNowShowsAnotherEntry() {
        fun row(name: String) = container(
            container(text(name, key = "name"), key = "texts"),
            container(button("Star"), button("Delete"), key = "buttons")
        )
        look(row("Sam"))

        assertEquals(
            """
            [4] text "Kim"
            [5] button "Star"
            [6] button "Delete"
            """.trimIndent(),
            look(row("Kim"))
        )
    }

    @Test
    fun shouldRenumberTheControlsOfARowThatIsNamedByAButton() {
        fun row(name: String) = container(
            button(name, key = "name"),
            container(button("Star"), button("Delete"), key = "buttons")
        )
        look(row("Sam"))

        assertEquals(
            """
            [4] button "Kim"
            [5] button "Star"
            [6] button "Delete"
            """.trimIndent(),
            look(row("Kim"))
        )
    }

    @Test
    fun shouldRenumberTheControlsOfAReusedPostThatFillsMostOfTheList() {
        val large = ScreenArea(0, 0, 1080, 2000)

        fun post(name: String) = container(
            text(name, key = "name"),
            container(text("0 likes"), button("Delete"), key = "bar"),
            bounds = large
        )
        look(list(post("Sam")))

        assertEquals(
            """
            [1] list scrollable
              [5] text "Kim"
              [6] text "0 likes"
              [7] button "Delete"
            """.trimIndent(),
            look(list(post("Kim")))
        )
    }

    @Test
    fun shouldRenumberChipsInsideARowThatNowShowsAnotherEntry() {
        fun row(name: String) = container(
            text(name, key = "name"),
            list(button("Allow"), button("Deny")).copy(key = "chips", bounds = row(1))
        ).copy(isCollectionItem = true)
        look(list(row("Sam")))

        assertEquals(setOf(1, 3, 6, 7, 8), lister.list(screenOf(list(row("Kim")))).listed.keys)
    }

    @Test
    fun shouldKeepTheOtherNumbersWhenAClockOrACounterChanges() {
        fun screen(time: String, unread: String) = arrayOf(
            text(time, key = "clock"),
            container(text(unread, key = "unread"), key = "header"),
            container(text("Draft"), button("Send"), key = "draft"),
            list(
                container(text("Sam"), button("Delete"), key = "sam").copy(isCollectionItem = true)
            )
        )
        look(*screen("9:41", "5 unread"))

        assertEquals(
            """
            [8] text "9:42"
            [9] text "6 unread"
            [3] text "Draft"
            [4] button "Send"
            [5] list scrollable
              [6] item "Sam"
                [7] button "Delete"
            """.trimIndent(),
            look(*screen("9:42", "6 unread"))
        )
    }

    @Test
    fun shouldKeepTheNumbersOfPlayerControlsWhileTheTimeRuns() {
        fun player(time: String) = container(
            text("My song"),
            text(time, key = "time"),
            ScreenNode(
                key = "position",
                bounds = row(1),
                className = "android.widget.SeekBar",
                contentDescription = "At $time"
            ),
            button("Pause")
        )
        look(player("1:02"))

        assertEquals(
            """
            [1] text "My song"
            [5] text "1:03"
            [6] slider "At 1:03"
            [4] button "Pause"
            """.trimIndent(),
            look(player("1:03"))
        )
    }

    @Test
    fun shouldKeepHidingAPasswordWhoseFieldNoLongerSaysItIsOne() {
        val hidden = ScreenNode(
            key = "field",
            bounds = row(1),
            text = "•••",
            hint = "PIN",
            isEditable = true,
            isPassword = true
        )
        val revealed = hidden.copy(
            text = "hunter2",
            contentDescription = "hunter2",
            stateDescription = "hunter2",
            isPassword = false,
            children = listOf(text("hunter2"))
        )
        look(hidden)
        look()

        val screen = lister.list(screenOf(revealed))

        assertEquals("[2] text field \"PIN\" password", screen.description.elements)
        assertTrue(screen.listed.getValue(2).element.isPassword)
    }

    @Test
    fun shouldTreatAFieldNamedAfterAPasswordAsOne() {
        val field = ScreenNode(
            key = "field",
            bounds = row(1),
            text = "hunter2",
            labelledBy = "Neues Passwort",
            isEditable = true
        )

        assertEquals("[1] text field \"Neues Passwort\" password", look(field))
        assertEquals(
            """[2] text field "Search" value "hunter2"""",
            look(field.copy(key = "search", labelledBy = "Search"))
        )
    }

    @Test
    fun shouldTellWhenThePixelIsOnTheKeyboardOrOnApollo() {
        val mail = window(button("Delete", bounds = fullScreen))
        val keyboard = ScreenWindow(
            packageName = null,
            bounds = ScreenArea(0, 1600, 1080, 2400),
            layer = 3,
            root = null,
            kind = WindowKind.KEYBOARD
        )
        val bubble = ScreenWindow(
            packageName = "io.jeph.apollo",
            bounds = ScreenArea(900, 1500, 1080, 1700),
            layer = 4,
            root = null,
            kind = WindowKind.APOLLO
        )

        val screen = lister.list(ScreenCapture(fullScreen, listOf(bubble, keyboard, mail)))

        assertEquals(WindowKind.KEYBOARD, screen.windowKindAt(500, 2000))
        assertNull(screen.elementAt(500, 2000))
        assertNull(screen.packageAt(500, 2000))
        assertEquals(WindowKind.APOLLO, screen.windowKindAt(1000, 1650))
        assertNull(screen.elementAt(1000, 1650))
        assertEquals("io.jeph.apollo", screen.packageAt(1000, 1650))
        assertEquals(WindowKind.APP, screen.windowKindAt(500, 500))
        assertEquals("com.mail", screen.packageName)
        assertEquals(
            """
            The keyboard is open.
            [1] button "Delete"
            """.trimIndent(),
            screen.description.elements
        )
    }

    @Test
    fun shouldRenumberControlsWhenAListWithoutRowNodesReusesThem() {
        fun entry(name: String, slot: Int) = arrayOf(
            text(name, key = "name $slot"),
            ScreenNode(
                key = "check $slot",
                bounds = row(1),
                className = "android.widget.CheckBox",
                checked = CheckedState.OFF
            ),
            button("Delete", key = "delete $slot")
        )
        look(list(*entry("Sam", 1), *entry("Kim", 2)))

        assertEquals(
            """
            [1] list scrollable
              [8] text "Kim"
              [9] checkbox not checked
              [10] button "Delete"
              [11] text "Lee"
              [12] checkbox not checked
              [13] button "Delete"
            """.trimIndent(),
            look(list(*entry("Kim", 1), *entry("Lee", 2)))
        )
    }

    @Test
    fun shouldRenumberControlsThatSwapPlacesInAListWithoutRowNodes() {
        fun screen(first: String, second: String) = list(
            text("Sam"),
            button("Delete", key = first),
            text("Kim"),
            button("Delete", key = second)
        )
        val before = lister.list(screenOf(screen("a", "b"))).listed.keys

        val after = lister.list(screenOf(screen("b", "a"))).listed

        val deletes = after.values.filter { it.element.label == "Delete" }.map { it.number }
        assertEquals(emptySet<Int>(), before intersect deletes.toSet())
    }

    @Test
    fun shouldRenumberControlsOfPressableEntriesInAListWithoutRowNodes() {
        fun entry(name: String) = arrayOf(
            container(text(name, key = "name"), text("Online"), key = "entry")
                .copy(isClickable = true),
            container(text("Buy"), text("€5"), key = "buy").copy(isClickable = true)
        )
        look(list(*entry("Sam")))

        assertEquals(
            """
            [1] list scrollable
              [4] item "Kim, Online"
              [5] item "Buy, €5"
            """.trimIndent(),
            look(list(*entry("Kim")))
        )
    }

    @Test
    fun shouldRenumberControlsOfAReusedRowInASmallScrollAreaThatIsNoList() {
        fun screen(name: String) = container(
            container(
                container(button(name, key = "name"), button("Delete"), key = "row"),
                key = "content"
            ),
            key = "scroller",
            bounds = ScreenArea(0, 0, 1080, 1000)
        ).copy(isScrollable = true)
        look(screen("Sam"))

        assertEquals(
            """
            [1] area scrollable
              [4] button "Kim"
              [5] button "Delete"
            """.trimIndent(),
            look(screen("Kim"))
        )
    }

    @Test
    fun shouldRenumberControlsOfAFlatScrollAreaThatIsNoList() {
        fun screen(name: String) = container(
            container(
                button(name, key = "name"),
                button("Delete"),
                key = "content",
                bounds = fullScreen
            ),
            key = "scroller",
            bounds = fullScreen
        ).copy(isScrollable = true)
        look(screen("Sam"))

        assertEquals(
            """
            [1] area scrollable
              [4] button "Kim"
              [5] button "Delete"
            """.trimIndent(),
            look(screen("Kim"))
        )
    }

    @Test
    fun shouldKeepTheNumbersOfPlayerControlsInARowWhileTheTimeRuns() {
        fun screen(time: String, loaded: String) = list(
            container(
                text("My song"),
                text(time, key = "time"),
                text(loaded, key = "loaded"),
                button("Pause"),
                key = "player"
            ).copy(isCollectionItem = true, itemPosition = ItemPosition(0, 0)),
            container(text("Next song"), button("Remove"), key = "next")
                .copy(isCollectionItem = true, itemPosition = ItemPosition(1, 0))
        )
        look(screen("1:02", "45%"))

        assertEquals(
            """
            [1] list scrollable
              [6] item "My song, 1:03, 46%"
                [3] button "Pause"
              [4] item "Next song"
                [5] button "Remove"
            """.trimIndent(),
            look(screen("1:03", "46%"))
        )
    }

    @Test
    fun shouldRenumberASwitchWhoseRowOnlyDiffersByItsTime() {
        fun alarm(time: String, slot: Int, position: Int) = container(
            text(time, key = "time $slot"),
            text("Every day", key = "days $slot"),
            button("Turn off", key = "switch $slot"),
            key = "alarm $slot"
        ).copy(isCollectionItem = true, itemPosition = ItemPosition(position, 0))
        val before = lister.list(
            screenOf(list(alarm("7:00", 1, position = 0), alarm("8:00", 2, position = 1)))
        )

        val moved = lister.list(screenOf(list(alarm("8:00", 1, position = 0))))
        val scrolled = lister.list(screenOf(list(alarm("9:00", 1, position = 2))))

        assertEquals(setOf(1), before.listed.keys intersect moved.listed.keys)
        assertEquals(setOf(1), moved.listed.keys intersect scrolled.listed.keys)
    }
}
