package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OpenSideTest {
    private val sharing = SharingLook(SharingState.ON)
    private val lost = SharingLook(
        SharingState.OFF,
        SharingProblem("Couldn’t share. Try again", canRetry = true)
    )
    private val side = OpenSide()

    @Test
    fun shouldOpenTheButtonsWithATapAndCloseThemWithTheNext() {
        side.toggleButtons()
        assertEquals(SideContent.BUTTONS, side.follow(sharing, question = null))

        side.toggleButtons()
        assertNull(side.follow(sharing, question = null))
    }

    @Test
    fun shouldKeepTheButtonsOpenWhenSharingStartsMeanwhile() {
        side.follow(SharingLook(SharingState.OFF), question = null)
        side.toggleButtons()

        assertEquals(SideContent.BUTTONS, side.follow(sharing, question = null))
    }

    @Test
    fun shouldPutANewQuestionOfHermesInPlaceOfTheButtons() {
        side.toggleButtons()

        assertEquals(SideContent.QUESTION, side.follow(sharing, question = "delete"))
        assertNull(side.follow(sharing, question = null))
    }

    @Test
    fun shouldOpenTheButtonsOverAQuestionThatComesBackAfterwards() {
        side.follow(sharing, question = "delete")

        side.toggleButtons()
        assertEquals(SideContent.BUTTONS, side.follow(sharing, question = "delete"))

        side.close()
        assertEquals(SideContent.QUESTION, side.follow(sharing, question = "delete"))
    }

    @Test
    fun shouldSayAfterTheQuestionWhatWentWrongDuringIt() {
        side.follow(sharing, question = null)

        assertEquals(SideContent.QUESTION, side.follow(lost, question = "delete"))
        assertEquals(SideContent.PROBLEM, side.follow(lost, question = null))
    }

    @Test
    fun shouldOpenTheButtonsInPlaceOfAProblem() {
        side.follow(lost, question = null)

        side.toggleButtons()

        assertEquals(SideContent.BUTTONS, side.follow(lost, question = null))
    }
}
