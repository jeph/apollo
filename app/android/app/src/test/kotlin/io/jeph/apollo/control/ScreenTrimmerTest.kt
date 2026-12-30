package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class ScreenTrimmerTest {
    @Test
    fun shouldDropInvisibleElementsWithEverythingInside() {
        val otherTab = container(
            button("Hidden").copy(isVisible = false),
            container(button("Deeper"), key = "inner").copy(isVisible = false)
        ).copy(isVisible = false)
        val scrolledAway = button("Below").copy(isVisible = false)

        assertEquals(
            "[1] button \"Send\"",
            textOf(otherTab, list(button("Send"), scrolledAway, isScrollable = false))
        )
    }

    @Test
    fun shouldKeepAVisibleFieldInAHostThatAndroidCallsInvisible() {
        val field = text("", key = "field").copy(
            className = "android.widget.EditText",
            hint = "First name",
            isEditable = true
        )
        val host = container(field, key = "host").copy(isVisible = false, isClickable = true)

        assertEquals("[1] text field \"First name\"", textOf(host))
    }

    @Test
    fun shouldDropThePageOfAnInvisibleWebView() {
        val page = container(button("Buy"), key = "page")
        val webView = container(page, key = "web view")
            .copy(isVisible = false, className = "android.webkit.WebView")

        assertEquals("[1] button \"Send\"", textOf(webView, button("Send")))
    }

    @Test
    fun shouldDropAnInvisibleContainerOfSeveralElements() {
        val group = container(button("One"), button("Two")).copy(isVisible = false)

        assertEquals("[1] button \"Send\"", textOf(group, button("Send")))
    }

    @Test
    fun shouldDropElementsWithoutSizeButKeepTheirVisibleChildren() {
        val empty = ScreenArea(0, 100, 1080, 100)

        assertEquals(
            "[1] button \"Send\"",
            textOf(button("Flat", bounds = empty), container(button("Send"), bounds = empty))
        )
    }

    @Test
    fun shouldDropElementsOutsideTheDisplay() {
        val nextPage = ScreenArea(1080, 100, 2160, 200)

        assertEquals(
            "[1] text \"Here\"",
            textOf(button("Next page", bounds = nextPage), text("Here"))
        )
    }

    @Test
    fun shouldCollapseContainersThatCarryNoInformation() {
        assertEquals(
            """
            [1] text "Total"
            [2] button "Pay"
            """.trimIndent(),
            textOf(container(container(text("Total")), container(button("Pay"))))
        )
    }

    @Test
    fun shouldNameAClickableContainerAfterTheTextInside() {
        val card =
            container(text("Sam"), container(text("Lunch tomorrow?"))).copy(isClickable = true)

        assertEquals("[1] item \"Sam, Lunch tomorrow?\"", textOf(card))
    }

    @Test
    fun shouldCallAClickableContainerWithOneShortTextAButton() {
        assertEquals(
            "[1] button \"Continue\"",
            textOf(container(text("Continue")).copy(isClickable = true))
        )
    }

    @Test
    fun shouldKeepARealButtonInsideAListRowAButton() {
        val row = container(button("Delete")).copy(isCollectionItem = true)

        assertEquals(
            """
            [1] list scrollable
              [2] button "Delete"
            """.trimIndent(),
            textOf(list(row))
        )
    }

    @Test
    fun shouldKeepControlsInsideAClickableContainer() {
        val card = container(text("Sam"), button("Call")).copy(isClickable = true)

        assertEquals(
            """
            [1] item "Sam"
              [2] button "Call"
            """.trimIndent(),
            textOf(card)
        )
    }

    @Test
    fun shouldNameATextFieldAfterTheTextsInside() {
        val field = container(text("Phone (Mobile)"), text("+1"), button("Country")).copy(
            className = "android.widget.EditText",
            text = "+1",
            isEditable = true
        )

        assertEquals(
            """
            [1] text field "Phone (Mobile)" value "+1"
              [2] button "Country"
            """.trimIndent(),
            textOf(field)
        )
    }

    @Test
    fun shouldNotRepeatTextThatIsInTheLabelOfItsParent() {
        val row = container(text("Sam"), text("12:30"), text("1")).copy(
            contentDescription = "Unread, Sam, Lunch, 12:30",
            isClickable = true
        )

        assertEquals("[1] item \"Unread, Sam, Lunch, 12:30, 1\"", textOf(row))
    }

    @Test
    fun shouldKeepEqualTextsThatStandNextToEachOther() {
        val match = container(
            text("Arsenal"),
            text("2", key = "home"),
            text("Chelsea"),
            text("2", key = "away")
        ).copy(isClickable = true)

        assertEquals("[1] item \"Arsenal, 2, Chelsea, 2\"", textOf(match))
    }

    @Test
    fun shouldNotRepeatAnImageThatIsNamedLikeTheTextBesideIt() {
        val photo = ScreenNode(
            key = "photo",
            bounds = row(1),
            className = "android.widget.ImageView",
            contentDescription = "Sam"
        )

        assertEquals(
            "[1] item \"Sam, Online\"",
            textOf(container(photo, text("Sam"), text("Online")).copy(isClickable = true))
        )
    }

    @Test
    fun shouldTurnARowWithASwitchIntoThatSwitch() {
        val toggle = ScreenNode(
            key = "toggle",
            bounds = row(1),
            className = "android.widget.Switch",
            checked = CheckedState.ON
        )
        val row = container(text("Wi-Fi"), toggle).copy(isClickable = true)

        assertEquals("[1] switch \"Wi-Fi\" on", textOf(row))
    }

    @Test
    fun shouldKeepASwitchThatWorksSeparatelyFromItsRow() {
        val toggle = ScreenNode(
            key = "toggle",
            bounds = row(1),
            className = "android.widget.Switch",
            checked = CheckedState.OFF,
            isClickable = true
        )
        val row = container(text("Hotspot"), toggle).copy(isClickable = true)

        assertEquals(
            """
            [1] item "Hotspot"
              [2] switch off
            """.trimIndent(),
            textOf(row)
        )
    }

    @Test
    fun shouldNotSwallowAWholeScreenThatHappensToBeClickable() {
        val screen = container(text("Welcome"), button("Start"), bounds = fullScreen)
            .copy(isClickable = true)

        assertEquals(
            """
            [1] text "Welcome"
            [2] button "Start"
            """.trimIndent(),
            textOf(screen)
        )
    }

    @Test
    fun shouldNotSwallowAFormThatHappensToBeClickable() {
        val field = ScreenNode(key = "field", bounds = row(1), hint = "Name", isEditable = true)

        assertEquals(
            """
            [1] text "Your details"
            [2] text field "Name"
            """.trimIndent(),
            textOf(container(text("Your details"), field).copy(isClickable = true))
        )
    }

    @Test
    fun shouldNestTheRowsOfAList() {
        val passive = container(text("Today"), key = "header").copy(isCollectionItem = true)
        val clickable = container(text("Lunch"), key = "row").copy(isClickable = true)
        val wrapped = container(
            container(text("Dinner"), key = "card").copy(isClickable = true),
            key = "wrapper"
        ).copy(isCollectionItem = true)

        assertEquals(
            """
            [1] list scrollable
              [2] item "Today"
              [3] item "Lunch"
              [4] item "Dinner"
            """.trimIndent(),
            textOf(list(passive, clickable, wrapped))
        )
    }

    @Test
    fun shouldCollapseAListOfOneThatCannotScroll() {
        assertEquals("[1] text \"Only\"", textOf(list(text("Only"), isScrollable = false)))
    }

    @Test
    fun shouldNestADialogUnderItsTitleWithoutRepeatingTheTitle() {
        val dialog = container(text("Delete chat?"), button("Delete")).copy(
            className = "android.app.Dialog",
            paneTitle = "Delete chat?"
        )

        assertEquals(
            """
            [1] dialog "Delete chat?"
              [2] button "Delete"
            """.trimIndent(),
            textOf(dialog)
        )
    }

    @Test
    fun shouldListAWebPageOnceWithItsContent() {
        val link = ScreenNode(
            key = "link",
            bounds = row(2),
            className = "android.view.View",
            roleNames = listOf("link"),
            isClickable = true,
            children = listOf(text("More", bounds = row(2)))
        )
        val heading = container(text("Welcome")).copy(roleNames = listOf("heading", "heading 1"))
        val page = ScreenNode(
            key = "page",
            bounds = fullScreen,
            className = "android.webkit.WebView",
            text = "Example",
            children = listOf(heading, link)
        )
        val view = ScreenNode(
            key = "view",
            bounds = fullScreen,
            className = "android.webkit.WebView",
            children = listOf(page)
        )

        assertEquals(
            """
            [1] web page "Example"
              [2] heading "Welcome"
              [3] link "More"
            """.trimIndent(),
            textOf(view)
        )
    }

    @Test
    fun shouldDropImagesWithoutADescriptionUnlessTheyCanBeTapped() {
        val decoration = ScreenNode(
            key = "decoration",
            bounds = row(1),
            className = "android.widget.ImageView"
        )

        assertEquals(
            "[1] button",
            textOf(decoration, decoration.copy(key = "icon", isClickable = true))
        )
    }
}
