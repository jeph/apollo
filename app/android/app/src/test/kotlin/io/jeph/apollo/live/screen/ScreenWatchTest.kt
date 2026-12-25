package io.jeph.apollo.live.screen

import io.jeph.apollo.assistant.PictureArea
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

private val HIDDEN = ScreenLook.Unseen(ScreenObstacle.HIDDEN)
private val BLOCKED = ScreenLook.Unseen(ScreenObstacle.BLOCKED)

class ScreenWatchTest {
    private val article = DrawnScreen().withText(PictureArea(0, 200, 720, 1500))
    private val next = DrawnScreen().withText(PictureArea(0, 200, 720, 1500), scrolled = 5_000)
    private val clock = FakeClock()
    private val view = FakeView()
    private val events = mutableListOf<ScreenEvent>()
    private val watch = ScreenWatch(view, clock, events::add)

    private class FakeClock : ScreenClock {
        private var wake: Pair<Long, () -> Unit>? = null
        override var now = 0L
        val isResting get() = wake == null

        override fun wakeAt(time: Long, onWake: () -> Unit) {
            wake = time to onWake
        }

        override fun cancel() {
            wake = null
        }

        fun run(until: Long) {
            while (true) {
                val (time, onWake) = wake?.takeIf { it.first <= until } ?: break
                now = maxOf(now, time)
                wake = null
                onWake()
            }
            now = until
        }
    }

    private class FakeView : ScreenView {
        var screen: DrawnScreen? = null
        var look: ScreenLook = BLOCKED
        val unfinished = mutableListOf<() -> Unit>()
        var isSlow = false

        override fun sample() = screen?.sample()

        override fun picture(onTaken: (ScreenLook) -> Unit) {
            val taken = look
            if (isSlow) unfinished += { onTaken(taken) } else onTaken(taken)
        }
    }

    private fun show(screen: DrawnScreen) {
        view.screen = screen
        watch.frameArrived()
    }

    @Test
    fun shouldTellWhatIsOnTheScreenAndRestUntilSomethingChanges() {
        val picture = ScreenLook.Picture(byteArrayOf(1))
        view.look = picture
        show(article)
        clock.run(until = 1_000)

        assertEquals(listOf(ScreenEvent.Seen(picture)), events)
        assertEquals(true, clock.isResting)

        show(next)
        clock.run(until = 1_000)

        assertEquals(listOf(ScreenEvent.Seen(picture), ScreenEvent.Changed), events)
    }

    @Test
    fun shouldLookOnlyTenTimesASecondHoweverManyFramesCome() {
        view.look = BLOCKED
        show(article)
        clock.run(until = 1_000)
        show(next)
        clock.run(until = 1_001)
        show(article)
        clock.run(until = 1_099)

        assertEquals(listOf(ScreenEvent.Seen(BLOCKED), ScreenEvent.Changed), events)
        assertEquals(false, clock.isResting)
    }

    @Test
    fun shouldDropAPictureThatTheNextChangeOvertakes() {
        view.isSlow = true
        show(article)
        clock.run(until = 1_000)
        show(next)
        clock.run(until = 1_100)

        view.unfinished.single()()

        assertEquals(listOf(ScreenEvent.Changed), events)
    }

    @Test
    fun shouldAnswerALookAtOnceWhileTheScreenMoves() {
        val looks = mutableListOf<ScreenLook?>()
        show(article)
        clock.run(until = 1_000)
        show(next)
        clock.run(until = 1_050)

        watch.look(looks::add)
        clock.run(until = 1_050)

        assertEquals(listOf(BLOCKED), looks)
    }

    @Test
    fun shouldHoldBackTheFirstLookUntilAndroidsQuestionIsGone() {
        val looks = mutableListOf<ScreenLook?>()
        show(article)
        watch.look(looks::add)
        clock.run(until = 200)
        show(next)
        clock.run(until = 500)
        assertEquals(emptyList<Any>(), looks)

        clock.run(until = 700)

        assertEquals(listOf(BLOCKED), looks)
    }

    @Test
    fun shouldAnswerALookOnceThereIsAFrameWithoutTheDraggedBubble() {
        val looks = mutableListOf<ScreenLook?>()
        watch.look(looks::add)
        clock.run(until = 500)
        assertEquals(emptyList<Any>(), looks)

        view.screen = article
        clock.run(until = 1_100)

        assertEquals(listOf(BLOCKED), looks)
    }

    @Test
    fun shouldSayThatTheSharedAppIsHiddenAndLookAgainWhenItIsBack() {
        val looks = mutableListOf<ScreenLook?>()
        show(article)
        clock.run(until = 1_000)
        events.clear()

        watch.setHidden(true)
        watch.frameArrived()
        watch.look(looks::add)
        assertEquals(listOf(ScreenEvent.Seen(HIDDEN)), events)
        assertEquals(listOf(HIDDEN), looks)
        assertEquals(true, clock.isResting)

        watch.setHidden(false)
        clock.run(until = 2_000)
        assertEquals(listOf(ScreenEvent.Seen(HIDDEN), ScreenEvent.Seen(BLOCKED)), events)
    }

    @Test
    fun shouldReportATurnedScreenAtOnce() {
        show(article)
        clock.run(until = 1_000)
        events.clear()

        watch.startOver()
        show(article)
        clock.run(until = 2_000)

        assertEquals(listOf(ScreenEvent.Changed, ScreenEvent.Seen(BLOCKED)), events)
    }

    @Test
    fun shouldGiveAwayNoPictureThatIsStillBeingMadeWhenItCloses() {
        val looks = mutableListOf<ScreenLook?>()
        view.isSlow = true
        view.look = ScreenLook.Picture(byteArrayOf(1))
        show(article)
        clock.run(until = 1_000)
        watch.look(looks::add)
        clock.run(until = 1_000)

        watch.close()
        view.unfinished.last()()

        assertEquals(listOf<ScreenLook?>(null), looks)
    }

    @Test
    fun shouldLeaveNothingBehindWhenItIsClosed() {
        val looks = mutableListOf<ScreenLook?>()
        view.isSlow = true
        show(article)
        clock.run(until = 1_000)
        view.screen = null
        watch.look(looks::add)

        watch.close()
        view.unfinished.forEach { it() }

        assertNull(looks.single())
        assertEquals(true, clock.isResting)
        assertEquals(emptyList<ScreenEvent>(), events)
    }
}
