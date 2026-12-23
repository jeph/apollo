package io.jeph.apollo.speech

import org.junit.Assert.assertEquals
import org.junit.Test

class TimerTest {
    private val timers = mutableListOf<() -> Unit>()
    private val replies = mutableListOf<String>()
    private val reply = replyWithin(1000, { _, action -> timers += action }, "none", replies::add)

    @Test
    fun shouldReplyWithTheFallbackAndIgnoreALateAnswer() {
        timers.single()()
        reply("late")

        assertEquals(listOf("none"), replies)
    }

    @Test
    fun shouldNotReplyAgainAfterAnAnswerInTime() {
        reply("ready")
        timers.single()()

        assertEquals(listOf("ready"), replies)
    }
}
