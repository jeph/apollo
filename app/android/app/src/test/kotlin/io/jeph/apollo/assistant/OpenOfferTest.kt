package io.jeph.apollo.assistant

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OpenOfferTest {
    private val sharing = SharingLook(SharingState.ON)
    private val stop = SharingOffer("Stop sharing", icon = 0, BubbleGesture.STOP_SHARING)
    private val offer = OpenOffer()

    @Test
    fun shouldStayOpenWhileNothingChanges() {
        offer.follow(sharing, isHermesAsking = false)
        offer.open(stop)

        assertEquals(stop, offer.follow(sharing, isHermesAsking = false))
    }

    @Test
    fun shouldNotComeBackAfterAQuestionOfHermes() {
        offer.follow(sharing, isHermesAsking = false)
        offer.open(stop)

        assertNull(offer.follow(sharing, isHermesAsking = true))
        assertNull(offer.follow(sharing, isHermesAsking = false))
    }

    @Test
    fun shouldSayAfterTheQuestionWhatWentWrongDuringIt() {
        val problem = SharingProblem("Couldn’t share. Try again", canRetry = true)
        val lost = SharingLook(SharingState.OFF, problem)
        offer.follow(sharing, isHermesAsking = false)

        assertNull(offer.follow(lost, isHermesAsking = true))
        assertEquals(problem.offer(), offer.follow(lost, isHermesAsking = false))
    }
}
