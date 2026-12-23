package io.jeph.apollo.speech

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val TRAM =
    "Tram 28 leaves from the square every ten minutes. Get off at Portas do Sol and walk up " +
        "the hill. From there you can see the whole river, the old castle and the bridge. " +
        "The last one goes back at eleven, so don't wait too long after dinner."

class InterruptionTest {
    @Test
    fun shouldStartOnceThreeNewWordsAreHeard() {
        val interruption = interruption(spokenTo = "the whole river")

        assertFalse(interruption.hear("what about"))
        assertEquals("", interruption.userWords("what about"))
        assertTrue(interruption.hear("what about tomorrow"))
        assertEquals("what about tomorrow", interruption.userWords("what about tomorrow"))
    }

    @Test
    fun shouldIgnoreAnEchoAtEveryStepOfTheReply() {
        val reply = SpokenReply(TRAM)
        val interruption = Interruption(reply)

        words(TRAM).drop(1).forEach { next ->
            reply.progress(next.start)
            val heard = TRAM.substring(0, next.start)
            assertFalse(heard, interruption.hear(heard))
        }
    }

    @Test
    fun shouldIgnoreALongEchoThatArrivesAllAtOnce() {
        val spoken = TRAM.substringBefore(" The last one")
        val interruption = interruption(spokenTo = "and the bridge.")

        assertFalse(interruption.hear(spoken))
    }

    @Test
    fun shouldIgnoreAnEchoWithSmallRecognitionMistakes() {
        val interruption = interruption(spokenTo = "walk up the hill")

        listOf(
            "get of",
            "get of at porters",
            "get of at porters do soul and work",
            "minutes get off at part does sol and walk up",
            "10 minutes. Get off at Portas dossel, and walk up the",
            "Portas do Sol and walk up the hill from there"
        ).forEach { assertFalse(it, interruption.hear(it)) }
    }

    @Test
    fun shouldAcceptOneWordCommands() {
        listOf("Stop", "stop.", "Wait", "WAIT!", "please stop", "hold on", "Never mind").forEach {
            assertTrue(it, interruption(spokenTo = "the whole river").hear(it))
        }
    }

    @Test
    fun shouldIgnoreCommandsAndTheirBeginningsWhileTheReplySaysThem() {
        val stopping = SpokenReply("The tram is stopping at the museum").apply { progress(15) }

        assertFalse(interruption(spokenTo = "so don't wait").hear("wait"))
        assertFalse(Interruption(stopping).hear("stop"))
    }

    @Test
    fun shouldAcceptACommandTheReplySaidLongAgo() {
        val reply = SpokenReply("Wait for the tram. " + "Then look at the river. ".repeat(4))
        reply.progress(80)

        assertTrue(Interruption(reply).hear("wait"))
    }

    @Test
    fun shouldIgnoreOtherShortUtterances() {
        listOf("hm", "yes okay", "é", "🚋", "").forEach {
            assertFalse(it, interruption(spokenTo = "the whole river").hear(it))
        }
    }

    @Test
    fun shouldKeepWordsTheUserRepeatsFromTheReply() {
        val interruption = interruption(spokenTo = "walk up")

        assertFalse(interruption.hear("Portas do Sol"))
        assertTrue(interruption.hear("Portas do Sol, is that near"))
        assertEquals(
            "Portas do Sol, is that near the hill?",
            interruption.userWords("Portas do Sol, is that near the hill?")
        )
    }

    @Test
    fun shouldDropTheEchoHeardBeforeTheUser() {
        val interruption = interruption(spokenTo = "see the whole river")
        val heard = "From there you can see the whole river how much is the ticket"

        assertTrue(interruption.hear(heard))
        assertEquals("how much is the ticket", interruption.userWords(heard))
    }

    @Test
    fun shouldNeedMoreNewWordsOnceThePhoneLeaksTheReply() {
        val interruption = interruption(spokenTo = "see the whole river")
        val echo = "From there you can see the whole river"

        assertFalse(interruption.hear("$echo it holds gas"))
        assertTrue(interruption.hear("$echo stop"))
    }

    @Test
    fun shouldKeepEverythingSaidAfterTheInterruption() {
        val interruption = interruption(spokenTo = "walk up the hill")
        interruption.hear("sorry which stop was")

        assertEquals(
            "Sorry, which stop was it? From there you can see the whole river",
            interruption.userWords(
                "Sorry, which stop was it? From there you can see the whole river"
            )
        )
    }

    @Test
    fun shouldTreatTheWholeReplyAsSpokenWhenTheVoiceReportsNoProgress() {
        val reply = SpokenReply(TRAM)

        assertFalse(Interruption(reply).hear("the old castle and the bridge"))
        assertTrue(Interruption(reply).hear("the old castle how much is it"))
    }

    @Test
    fun shouldWorkWithoutSpacesBetweenWords() {
        val reply = SpokenReply("电车每十分钟从广场出发。在太阳门站下车，然后走上山。").apply { progress(18) }

        assertFalse(Interruption(reply).hear("在太阳们站下车"))
        assertFalse(Interruption(reply).hear("分钟从广场出发在太阳"))
        val interruption = Interruption(reply)
        assertTrue(interruption.hear("太阳门附近有什么好吃的"))
        assertEquals("太阳门附近有什么好吃的", interruption.userWords("太阳门附近有什么好吃的"))
    }

    @Test
    fun shouldIgnoreHebrewVowelMarks() {
        val reply = SpokenReply("הַחַשְׁמַלִּית יוֹצֵאת מֵהַכִּכָּר כָּל עֶשֶׂר דַּקּוֹת")

        assertFalse(Interruption(reply).hear("החשמלית יוצאת מהכיכר כל עשר דקות"))
        assertTrue(Interruption(reply).hear("כמה עולה הכרטיס"))
    }

    @Test
    fun shouldRecognizeStopOnItsOwnOrAfterAnEcho() {
        val interruption = interruption(spokenTo = "see the whole river")

        listOf(" Stop. ", "From there you can stop").forEach {
            assertTrue(it, interruption.onlyStops(it))
        }
        listOf("", "stop it", "Which stop?", "wait", "From there you can").forEach {
            assertFalse(it, interruption.onlyStops(it))
        }
    }
}

private fun interruption(spokenTo: String) = Interruption(
    SpokenReply(TRAM).apply { progress(TRAM.indexOf(spokenTo) + spokenTo.length) }
)
