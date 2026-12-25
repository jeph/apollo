package io.jeph.apollo.live.screen

import org.junit.Assert.assertEquals
import org.junit.Test

private val HIDDEN = ScreenLook.Unseen(ScreenObstacle.HIDDEN)
private val BLOCKED = ScreenLook.Unseen(ScreenObstacle.BLOCKED)

class ScreenFindingsTest {
    private val events = mutableListOf<ScreenEvent>()
    private val findings = ScreenFindings(events::add)

    @Test
    fun shouldTellNothingThatArrivesAfterTheShareEnded() {
        findings.tell(ScreenEvent.Changed)
        findings.close()
        findings.tell(ScreenEvent.Ended(ScreenEnd.LOCKED))

        assertEquals(listOf<ScreenEvent>(ScreenEvent.Changed), events)
    }

    @Test
    fun shouldGiveEachQuestionItsOwnAnswer() {
        val first = mutableListOf<ScreenLook?>()
        val second = mutableListOf<ScreenLook?>()
        val answerFirst = findings.ask(first::add)
        val answerSecond = findings.ask(second::add)

        answerSecond(BLOCKED)
        answerFirst(HIDDEN)
        findings.close()

        assertEquals(listOf<ScreenLook?>(HIDDEN), first)
        assertEquals(listOf<ScreenLook?>(BLOCKED), second)
    }

    @Test
    fun shouldAnswerWithoutAPictureWhenTheShareEndsBeforeThePictureIsReady() {
        val looks = mutableListOf<ScreenLook?>()
        val answer = findings.ask(looks::add)

        findings.close()
        answer(ScreenLook.Picture(byteArrayOf(1)))

        assertEquals(listOf<ScreenLook?>(null), looks)
    }
}
