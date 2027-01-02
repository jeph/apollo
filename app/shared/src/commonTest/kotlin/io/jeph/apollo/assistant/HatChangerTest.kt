package io.jeph.apollo.assistant

import io.jeph.apollo.assistant.orb.pip.hat.PipHat
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class HatChangerTest {
    private val stored = mutableMapOf<String, Any>("pip.hat" to "fez")
    private val prepared = mutableListOf<PipHat>()
    private var now = 1_700_000_000_000L
    private var today = Day(2026, 12, 23)
    private var rememberedDay = today
    private val worn get() = hats(rememberedDay).hat
    private val changer: HatChanger = HatChanger(
        recall = ::hats,
        rotation = { hats(rememberedDay).rotation },
        prepare = prepared::add,
        wear = { hat, now ->
            stored["pip.hat"] = hat.name.lowercase()
            stored["pip.hat.changed"] = now
        },
        onNewDay = { rememberedDay = changer.day },
        random = Random(7),
        clock = { now },
        today = { today }
    )

    private fun hats(day: Day) = HatWishes(
        usual = stored["pip.hat"] as String?,
        every = (stored["pip.hat.every"] as Long?)?.takeIf { it >= 0 },
        leftOut = stored["pip.hat.leftOut"] as String?,
        changed = stored["pip.hat.changed"] as Long?,
        birthday = stored["pip.hat.birthday"] as String?,
        holidays = stored["pip.hat.holidays"] == true
    ).on(day)

    @Test
    fun shouldKeepTheChosenHatUnlessPipChangesHatsByItself() {
        listOf(emptyMap(), mapOf("pip.hat.every" to -1L)).forEach { never ->
            stored += never

            changer.assistantOpens(isSeen = false)
            changer.changeIfDue()
            changer.prepareNext()

            assertEquals(PipHat.FEZ, worn)
            assertEquals(emptyList(), prepared)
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
            changer.assistantOpens(isSeen = false)
            assertTrue(before != worn)
        }
    }

    @Test
    fun shouldKeepItsHatOnTheWayIntoTheAssistantAndChangeOnceAfterwards() {
        listOf(0L, 60L).forEach { minutes ->
            stored += mapOf("pip.hat.every" to minutes, "pip.hat.changed" to now)
            now += 61 * MINUTE
            val before = worn

            repeat(5) { changer.assistantOpens(isSeen = true) }
            val meanwhile = worn
            val announced = changer.isDue to changer.prepareAnother()
            changer.changeIfDue()

            assertEquals(before to (true to true), meanwhile to announced)
            assertEquals(prepared.last(), worn)
            assertFalse(changer.isDue)
        }
    }

    @Test
    fun shouldArriveInTheNewHatWhenItWasOutOfSightSinceTheLastUse() {
        stored["pip.hat.every"] = 0L
        changer.assistantOpens(isSeen = true)

        changer.assistantOpens(isSeen = false)

        assertTrue(worn != PipHat.FEZ)
        assertFalse(changer.isDue)
    }

    @Test
    fun shouldKeepTheHatOfAHolidayThatEndsUntilTheAssistantHasClosed() {
        stored["pip.hat.holidays"] = true
        today = Day(2026, 12, 25)
        changer.changeIfDue()
        today = Day(2026, 12, 26)

        changer.assistantOpens(isSeen = true)
        val meanwhile = worn
        changer.changeIfDue()

        assertEquals(PipHat.SANTA to PipHat.FEZ, meanwhile to worn)
    }

    @Test
    fun shouldChangeOnceTheTimeIsUpHoweverLongAgoThatWas() {
        for (minutes in listOf(10L, 30L, 60L, 360L, 1_440L, 10_080L)) {
            stored += mapOf("pip.hat.every" to minutes, "pip.hat.changed" to now)
            val before = worn
            now += minutes * MINUTE - 1
            changer.changeIfDue()
            changer.assistantOpens(isSeen = false)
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

        changer.assistantOpens(isSeen = false)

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
            changer.assistantOpens(isSeen = false)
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
    fun shouldAnnounceAnotherHatOnceTheTimeForItIsUpAndThenPutOnThatOne() {
        stored += mapOf("pip.hat.every" to 60L, "pip.hat.changed" to now)

        val announced = listOf(59, 2).map { minutes ->
            now += minutes * MINUTE
            changer.prepareAnother()
        }
        val wornMeanwhile = worn
        changer.changeIfDue()

        assertEquals(listOf(false, true), announced)
        assertEquals(PipHat.FEZ to prepared.single(), wornMeanwhile to worn)
    }

    @Test
    fun shouldNotAnnounceTheOnlyHatThatIsLeftUnlessPipWearsAnother() {
        stored += mapOf("pip.hat.every" to 60L, "pip.hat.leftOut" to allBut(PipHat.FEZ))

        val announced = listOf("fez", "crown").map { hat ->
            stored["pip.hat"] = hat
            changer.isDue to changer.prepareAnother()
        }

        assertEquals(listOf(true to false, true to true), announced)
    }

    @Test
    fun shouldAnnounceOnlyTheDaysThatBringAnotherHat() {
        stored["pip.hat.holidays"] = true

        val announced = listOf(22, 24, 25, 26).map { day ->
            today = Day(2026, 12, day)
            (changer.isDue to changer.prepareAnother()).also { changer.changeIfDue() }
        }

        assertEquals(
            listOf(true to false, true to true, true to false, true to true),
            announced
        )
    }

    @Test
    fun shouldNotAnnounceAHolidayWhoseHatPipWearsAlready() {
        stored += mapOf("pip.hat" to "santa", "pip.hat.holidays" to true)
        today = Day(2026, 12, 24)

        assertEquals(true to false, changer.isDue to changer.prepareAnother())
    }

    @Test
    fun shouldNotAnnounceTheHatOfAHolidayThatIsPickedAgainRightAfterIt() {
        stored += mapOf(
            "pip.hat.every" to 60L,
            "pip.hat.leftOut" to allBut(PipHat.FEZ, PipHat.SANTA),
            "pip.hat.holidays" to true
        )
        today = Day(2026, 12, 25)
        changer.changeIfDue()
        today = Day(2026, 12, 26)

        val announced = changer.isDue to changer.prepareAnother()
        changer.changeIfDue()

        assertEquals(true to false, announced)
        assertEquals(PipHat.SANTA, worn)
    }

    @Test
    fun shouldKeepItsHatWhenEveryHatIsLeftOut() {
        stored += mapOf("pip.hat.leftOut" to allBut(), "pip.hat.every" to 0L)

        changer.assistantOpens(isSeen = false)

        assertEquals(PipHat.FEZ, worn)
    }

    @Test
    fun shouldPutOnTheHatThatIsPrepared() {
        stored["pip.hat.every"] = 0L

        repeat(20) {
            changer.prepareNext()
            changer.prepareNext()
            changer.assistantOpens(isSeen = false)
            assertEquals(prepared.last(), worn)
        }

        assertEquals(20, prepared.size)
    }

    @Test
    fun shouldNotPutOnAPreparedHatThatWasLeftOutMeanwhile() {
        stored["pip.hat.every"] = 0L
        changer.prepareNext()
        stored["pip.hat.leftOut"] = prepared.single().name.lowercase()

        changer.assistantOpens(isSeen = false)

        assertTrue(worn != prepared.single() && worn != PipHat.FEZ)
    }

    @Test
    fun shouldWearTheHatOfAHolidayAndThenTheChosenOneAgain() {
        stored["pip.hat.holidays"] = true

        val hats = listOf(23, 24, 25, 26).map { day ->
            today = Day(2026, 12, day)
            changer.changeIfDue()
            worn to changer.isDue
        }

        assertEquals(
            listOf(
                PipHat.FEZ to false,
                PipHat.SANTA to false,
                PipHat.SANTA to false,
                PipHat.FEZ to false
            ),
            hats
        )
    }

    @Test
    fun shouldNoticeAHolidayThatStartsWhileNobodyOpensTheAssistant() {
        stored["pip.hat.holidays"] = true
        today = Day(2026, 12, 24)

        assertTrue(changer.isDue)
        assertEquals(PipHat.FEZ, worn)
    }

    @Test
    fun shouldWearTheHatOfAHolidayInPlaceOfRandomOnesEvenIfItIsLeftOut() {
        stored += mapOf(
            "pip.hat.every" to 0L,
            "pip.hat.leftOut" to "santa",
            "pip.hat.holidays" to true
        )
        today = Day(2026, 12, 24)

        repeat(3) {
            changer.assistantOpens(isSeen = false)
            changer.prepareNext()
            assertEquals(PipHat.SANTA, worn)
        }
        assertEquals(emptyList<PipHat>(), prepared)

        today = Day(2026, 12, 26)
        changer.assistantOpens(isSeen = false)
        assertTrue(worn != PipHat.SANTA && worn != PipHat.FEZ)
    }

    @Test
    fun shouldWearTheCakeOnABirthdayInPlaceOfRandomHatsEvenIfItIsLeftOut() {
        stored += mapOf(
            "pip.hat.every" to 0L,
            "pip.hat.leftOut" to "cake",
            "pip.hat.birthday" to "--03-07"
        )
        today = Day(2027, 3, 7)

        repeat(3) {
            changer.assistantOpens(isSeen = false)
            changer.prepareNext()
            assertEquals(PipHat.CAKE, worn)
        }
        assertEquals(emptyList<PipHat>(), prepared)

        today = Day(2027, 3, 8)
        changer.assistantOpens(isSeen = false)
        assertTrue(worn != PipHat.CAKE && worn != PipHat.FEZ)
    }

    @Test
    fun shouldSwapTheHatOfAHolidayForTheCakeOnABirthdayInBetween() {
        stored += mapOf("pip.hat.holidays" to true, "pip.hat.birthday" to "--12-25")

        val hats = listOf(24, 25, 26).map { day ->
            today = Day(2026, 12, day)
            val announced = changer.prepareAnother()
            changer.changeIfDue()
            announced to worn
        }

        assertEquals(
            listOf(true to PipHat.SANTA, true to PipHat.CAKE, true to PipHat.FEZ),
            hats
        )
    }

    @Test
    fun shouldKeepChangingHatsOnAHolidayWithoutTheOverride() {
        stored["pip.hat.every"] = 0L
        today = Day(2026, 12, 25)

        val seen = List(50) {
            changer.assistantOpens(isSeen = false)
            worn
        }

        assertTrue(seen.toSet().size > 1)
    }

    private fun allBut(vararg hats: PipHat) =
        (PipHat.entries - hats.toSet()).joinToString(",") { it.name.lowercase() }
}

private const val MINUTE = 60_000L
private const val DAY = 24 * 60 * MINUTE
