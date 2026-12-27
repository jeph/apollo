package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HatChangerTest {
    private val stored = mutableMapOf<String, Any>("style" to "pip", "pip.hat" to "fez")
    private val prepared = mutableListOf<PipHat>()
    private var now = 1_700_000_000_000L
    private val worn get() = BubbleMemory(stored).outfit.hat
    private val changer = HatChanger(
        rotation = { BubbleMemory(stored).hatRotation },
        prepare = prepared::add,
        wear = { hat, now ->
            stored["pip.hat"] = hat.name.lowercase()
            stored["pip.hat.changed"] = now
        },
        random = Random(7),
        clock = { now }
    )

    @Test
    fun shouldKeepTheChosenHatUnlessPipChangesHatsByItself() {
        listOf(emptyMap(), mapOf("pip.hat.every" to -1L)).forEach { never ->
            stored += never

            changer.assistantOpens()
            changer.changeIfDue()
            changer.prepareNext()

            assertEquals(PipHat.FEZ to emptyList<PipHat>(), worn to prepared)
        }
    }

    @Test
    fun shouldPutOnAnotherHatWheneverTheAssistantOpensAndOnlyThen() {
        stored["pip.hat.every"] = 0L

        repeat(200) {
            val before = worn
            now += 30 * DAY
            changer.changeIfDue()
            assertEquals(before, worn)
            changer.assistantOpens()
            assertTrue(before != worn)
        }
    }

    @Test
    fun shouldChangeOnceTheTimeIsUpHoweverLongAgoThatWas() {
        for (minutes in listOf(10L, 30L, 60L, 360L, 1_440L, 10_080L)) {
            stored += mapOf("pip.hat.every" to minutes, "pip.hat.changed" to now)
            val before = worn
            now += minutes * MINUTE - 1
            changer.changeIfDue()
            changer.assistantOpens()
            assertEquals(before, worn)

            now += 5 * minutes * MINUTE
            assertTrue(changer.isDue)
            changer.changeIfDue()

            assertTrue(before != worn)
            assertFalse(changer.isDue)
        }
    }

    @Test
    fun shouldAlsoChangeWhenTheTimeIsUpAsTheAssistantOpens() {
        stored += mapOf("pip.hat.every" to 60L, "pip.hat.changed" to now)
        now += 61 * MINUTE

        changer.assistantOpens()

        assertTrue(worn != PipHat.FEZ)
    }

    @Test
    fun shouldNotGetStuckWhenTheClockIsSetBack() {
        stored += mapOf("pip.hat.every" to 60L, "pip.hat.changed" to now)
        now -= DAY

        changer.changeIfDue()

        assertTrue(worn != PipHat.FEZ)
        assertFalse(changer.isDue)
    }

    @Test
    fun shouldPickEveryHatThatIsNotLeftOutAndNoOther() {
        stored += mapOf("pip.hat.every" to 0L, "pip.hat.leftOut" to "santa,crown,from later")

        val seen = List(2_000) {
            changer.assistantOpens()
            worn
        }.toSet()

        assertEquals(PipHat.entries.toSet() - setOf(PipHat.SANTA, PipHat.CROWN), seen)
    }

    @Test
    fun shouldTakeOffAHatOnceItIsLeftOut() {
        stored += mapOf("pip.hat.every" to 0L, "pip.hat.leftOut" to "fez")

        assertTrue(changer.isDue)
        changer.changeIfDue()

        assertTrue(worn != PipHat.FEZ)
        assertFalse(changer.isDue)
    }

    @Test
    fun shouldPutOnAHatWhenPipHadNone() {
        stored += mapOf("pip.hat.every" to 0L, "pip.hat" to "none")

        changer.changeIfDue()

        assertTrue(worn != null)
    }

    @Test
    fun shouldKeepWearingTheOnlyHatThatIsLeft() {
        stored += mapOf("pip.hat.every" to 60L, "pip.hat.leftOut" to allBut(PipHat.FEZ))

        changer.changeIfDue()

        assertEquals(PipHat.FEZ to false, worn to changer.isDue)
    }

    @Test
    fun shouldKeepItsHatWhenEveryHatIsLeftOutOrAnotherStyleIsChosen() {
        listOf("pip.hat.leftOut" to allBut(null), "style" to "classic").forEach { change ->
            stored += mapOf("style" to "pip", "pip.hat.leftOut" to "", "pip.hat.every" to 0L)
            stored += change

            changer.assistantOpens()

            assertEquals(PipHat.FEZ, worn)
        }
    }

    @Test
    fun shouldPutOnTheHatThatIsPrepared() {
        stored["pip.hat.every"] = 0L

        repeat(20) {
            changer.prepareNext()
            changer.prepareNext()
            changer.assistantOpens()
            assertEquals(prepared.last(), worn)
        }

        assertEquals(20, prepared.size)
    }

    @Test
    fun shouldNotPutOnAPreparedHatThatWasLeftOutMeanwhile() {
        stored["pip.hat.every"] = 0L
        changer.prepareNext()
        stored["pip.hat.leftOut"] = prepared.single().name.lowercase()

        changer.assistantOpens()

        assertTrue(worn != prepared.single() && worn != PipHat.FEZ)
    }

    private fun allBut(hat: PipHat?) =
        (PipHat.entries - setOfNotNull(hat)).joinToString(",") { it.name.lowercase() }
}

private const val MINUTE = 60_000L
private const val DAY = 24 * 60 * MINUTE
