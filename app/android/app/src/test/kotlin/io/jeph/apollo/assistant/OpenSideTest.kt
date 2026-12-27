package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OpenSideTest {
    private val side = OpenSide()

    @Test
    fun shouldOpenTheButtonsWithATapAndCloseThemWithTheNext() {
        side.toggleButtons()
        assertEquals(SideContent.BUTTONS, side.follow(question = null))

        side.toggleButtons()
        assertNull(side.follow(question = null))
    }

    @Test
    fun shouldPutANewQuestionOfHermesInPlaceOfTheButtons() {
        side.toggleButtons()

        assertEquals(SideContent.QUESTION, side.follow(question = "delete"))
        assertNull(side.follow(question = null))
    }

    @Test
    fun shouldOpenTheButtonsOverAQuestionThatComesBackAfterwards() {
        side.follow(question = "delete")

        side.toggleButtons()
        assertEquals(SideContent.BUTTONS, side.follow(question = "delete"))

        side.close()
        assertEquals(SideContent.QUESTION, side.follow(question = "delete"))
    }
}
